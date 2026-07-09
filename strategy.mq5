//+------------------------------------------------------------------+
//| Strategy: M1 EMA cross with M5 trend filter (USA100)            |
//|                                                                  |
//| v5 - multi-timeframe trend following.                            |
//|   - M1 EMA(fast) cross M1 EMA(slow) -> signal direction          |
//|   - M5 EMA(trend) determines allowed direction                   |
//|   - SL = ATR(14) * InpAtrMulSL (wider for gap tolerance)         |
//|   - TP = SL * 1.5                                                |
//+------------------------------------------------------------------+
#property copyright "autoresearch"
#property version   "1.00"
#property strict

input int    InpFastPeriod    = 9;         // M1 fast EMA
input int    InpSlowPeriod    = 21;        // M1 slow EMA
input int    InpTrendPeriod   = 50;        // M5 trend EMA
input int    InpAtrPeriod     = 14;        // ATR period (M1)
input double InpAtrMulSL      = 4.0;       // SL distance = ATR * this
input double InpRiskUsd       = 10.0;      // Base risk in USD
input double InpLotScale      = 1.5;       // Win/loss scaling
input double InpMaxLotsPerPos = 60.0;
input double InpMaxLotsTotal  = 300.0;
input int    InpMagic         = 20260709;

#define RR_RATIO 1.5

int      g_fastHandle;
int      g_slowHandle;
int      g_trendHandle;
int      g_atrHandle;
datetime g_lastBar;
double   g_currentLots;
bool     g_firstTrade;
double   g_totalLotsEver;
bool     g_strategyDone;

int OnInit()
{
   g_fastHandle  = iMA(_Symbol, PERIOD_M1,  InpFastPeriod,  0, MODE_EMA, PRICE_CLOSE);
   g_slowHandle  = iMA(_Symbol, PERIOD_M1,  InpSlowPeriod,  0, MODE_EMA, PRICE_CLOSE);
   g_trendHandle = iMA(_Symbol, PERIOD_M5,  InpTrendPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_atrHandle   = iATR(_Symbol, PERIOD_M1, InpAtrPeriod);

   if(g_fastHandle == INVALID_HANDLE || g_slowHandle == INVALID_HANDLE ||
      g_trendHandle == INVALID_HANDLE || g_atrHandle == INVALID_HANDLE)
   {
      Print("Failed to create indicator handles");
      return INIT_FAILED;
   }

   g_lastBar       = 0;
   g_currentLots   = 0.0;
   g_firstTrade    = true;
   g_totalLotsEver = 0.0;
   g_strategyDone  = false;

   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   IndicatorRelease(g_fastHandle);
   IndicatorRelease(g_slowHandle);
   IndicatorRelease(g_trendHandle);
   IndicatorRelease(g_atrHandle);
}

double NormLots(double lots)
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx   = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0) step = 0.01;
   lots = MathFloor(lots / step + 0.5) * step;
   if(lots < mn) lots = mn;
   if(lots > mx) lots = mx;
   return NormalizeDouble(lots, 2);
}

double CalcBaseLots(double slDistancePrice)
{
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickValue <= 0 || tickSize <= 0 || slDistancePrice <= 0)
      return SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

   double lots = InpRiskUsd * tickSize / (slDistancePrice * tickValue);
   return NormLots(lots);
}

bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(PositionGetSymbol(i) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == InpMagic)
         return true;
   }
   return false;
}

void OnTick()
{
   if(g_strategyDone) return;

   datetime t = iTime(_Symbol, PERIOD_M1, 0);
   if(t == g_lastBar) return;
   g_lastBar = t;

   if(HasOpenPosition()) return;

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   if(balance < 0.01) return;

   double fast[3], slow[3], trend[1], atr[1];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   if(CopyBuffer(g_fastHandle,  0, 0, 3, fast)  < 3) return;
   if(CopyBuffer(g_slowHandle,  0, 0, 3, slow)  < 3) return;
   if(CopyBuffer(g_trendHandle, 0, 0, 1, trend) < 1) return;
   if(CopyBuffer(g_atrHandle,   0, 0, 1, atr)   < 1) return;

   bool crossUp   = fast[2] <= slow[2] && fast[1] > slow[1];
   bool crossDown = fast[2] >= slow[2] && fast[1] < slow[1];
   if(!crossUp && !crossDown) return;

   // M5 trend gate
   if(crossUp   && trend[0] <= 0) return;
   if(crossDown && trend[0] >= 0) return;

   int    dg      = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double slDist  = atr[0] * InpAtrMulSL;
   double minStop = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(slDist < minStop) slDist = minStop;

   double lots;
   if(g_firstTrade || balance < 50.0 || g_currentLots <= 0.0)
      lots = CalcBaseLots(slDist);
   else
      lots = NormLots(g_currentLots);

   double remaining = InpMaxLotsTotal - g_totalLotsEver;
   if(remaining <= 0) return;
   if(lots > remaining) lots = NormLots(remaining);
   if(lots > InpMaxLotsPerPos) lots = NormLots(InpMaxLotsPerPos);
   if(lots <= 0) return;

   double price = crossUp ? SymbolInfoDouble(_Symbol, SYMBOL_ASK)
                          : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double sl = crossUp ? NormalizeDouble(price - slDist, dg)
                       : NormalizeDouble(price + slDist, dg);
   double tp = crossUp ? NormalizeDouble(price + slDist * RR_RATIO, dg)
                       : NormalizeDouble(price - slDist * RR_RATIO, dg);

   MqlTradeRequest rq = {};
   MqlTradeResult  rs = {};
   rq.action    = TRADE_ACTION_DEAL;
   rq.symbol    = _Symbol;
   rq.volume    = lots;
   rq.type      = crossUp ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   rq.price     = price;
   rq.sl        = sl;
   rq.tp        = tp;
   rq.deviation = 30;  // allow wider slippage
   rq.magic     = InpMagic;

   if(OrderSend(rq, rs))
   {
      g_currentLots   = lots;
      g_firstTrade    = false;
      g_totalLotsEver += lots;
      Print((crossUp ? "BUY" : "SELL"), " lots=", lots, " SL=", sl, " TP=", tp);
   }
   else
      Print("OrderSend failed: ", GetLastError());
}

void OnTradeTransaction(const MqlTradeTransaction& tr,
                        const MqlTradeRequest& rq,
                        const MqlTradeResult& rs)
{
   if(tr.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong tk = tr.deal;
   if(!HistoryDealSelect(tk)) return;
   if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagic) return;
   long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;

   double profit  = HistoryDealGetDouble(tk, DEAL_PROFIT);
   double balance = AccountInfoDouble(ACCOUNT_BALANCE);

   if(g_totalLotsEver >= InpMaxLotsTotal - 0.001 && !HasOpenPosition())
   {
      g_strategyDone = true;
      return;
   }

   if(balance < 50.0)
   {
      g_currentLots = 0.0;
      return;
   }

   if(profit > 0)
      g_currentLots = NormLots(g_currentLots * InpLotScale);
   else
      g_currentLots = NormLots(g_currentLots / InpLotScale);
}
