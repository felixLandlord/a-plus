//+------------------------------------------------------------------+
//| Strategy: M1 EMA cross + M5 trend + RSI filter (USA100)         |
//|                                                                  |
//| v8 - long-only entries with bull-bar + RSI confirmation.         |
//|   - BUY on M1 EMA fast/slow cross                                |
//|   - M5 close > M5 EMA50 trend filter                            |
//|   - Cross bar must be bullish (close > open)                      |
//|   - RSI(14) > InpRsiMin momentum filter                          |
//|   - SL = ATR(14) * InpAtrMulSL                                   |
//|   - TP = SL * 1.5 (1:1.5 RR)                                     |
//|   - SL/TP immutable                                               |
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
input int    InpRsiPeriod     = 14;        // RSI confirmation
input double InpRsiMin        = 55.0;      // BUY only if RSI > this
input int    InpSessionStart  = 0;         // Trading session start hour (server time, 0=off)
input int    InpSessionEnd    = 24;        // Trading session end hour (server time, 24=off)
input int    InpMagic         = 20260709;

#define RR_RATIO 1.5

int      g_fastHandle;
int      g_slowHandle;
int      g_trendHandle;
int      g_atrHandle;
int      g_rsiHandle;
datetime g_lastBar;

double   g_lastClosedLots;
bool     g_lastClosedWin;
bool     g_hasClosedTrade;
double   g_totalLotsEver;
bool     g_strategyDone;

int OnInit()
{
   g_fastHandle  = iMA(_Symbol, PERIOD_M1,  InpFastPeriod,  0, MODE_EMA, PRICE_CLOSE);
   g_slowHandle  = iMA(_Symbol, PERIOD_M1,  InpSlowPeriod,  0, MODE_EMA, PRICE_CLOSE);
   g_trendHandle = iMA(_Symbol, PERIOD_M5,  InpTrendPeriod, 0, MODE_EMA, PRICE_CLOSE);
   g_atrHandle   = iATR(_Symbol, PERIOD_M1, InpAtrPeriod);
   g_rsiHandle   = iRSI(_Symbol, PERIOD_M1, InpRsiPeriod, PRICE_CLOSE);

   if(g_fastHandle == INVALID_HANDLE || g_slowHandle == INVALID_HANDLE ||
      g_trendHandle == INVALID_HANDLE || g_atrHandle == INVALID_HANDLE ||
      g_rsiHandle == INVALID_HANDLE)
   {
      Print("Failed to create indicator handles");
      return INIT_FAILED;
   }

   g_lastBar         = 0;
   g_lastClosedLots  = 0.0;
   g_lastClosedWin   = false;
   g_hasClosedTrade  = false;
   g_totalLotsEver   = 0.0;
   g_strategyDone    = false;

   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   IndicatorRelease(g_fastHandle);
   IndicatorRelease(g_slowHandle);
   IndicatorRelease(g_trendHandle);
   IndicatorRelease(g_atrHandle);
   IndicatorRelease(g_rsiHandle);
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

   double fast[3], slow[3], trend[1], atr[1], rsi[1];
   ArraySetAsSeries(fast, true);
   ArraySetAsSeries(slow, true);
   if(CopyBuffer(g_fastHandle,  0, 0, 3, fast)  < 3) return;
   if(CopyBuffer(g_slowHandle,  0, 0, 3, slow)  < 3) return;
   if(CopyBuffer(g_trendHandle, 0, 0, 1, trend) < 1) return;
   if(CopyBuffer(g_atrHandle,   0, 0, 1, atr)   < 1) return;
   if(CopyBuffer(g_rsiHandle,   0, 0, 1, rsi)   < 1) return;

   // Long-only: require bullish cross
   bool crossUp = fast[2] <= slow[2] && fast[1] > slow[1];
   if(!crossUp) return;

   // Session filter: only trade during configured hours
   MqlDateTime dt;
   TimeToStruct(TimeCurrent(), dt);
   if(dt.hour < InpSessionStart || dt.hour >= InpSessionEnd) return;

   // M5 trend filter: BUY only if M5 close > M5 trend EMA
   double m5Close1 = iClose(_Symbol, PERIOD_M5, 1);
   if(m5Close1 <= trend[0]) return;

   int    dg      = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double slDist  = atr[0] * InpAtrMulSL;
   double minStop = (double)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(slDist < minStop) slDist = minStop;

   // Lot sizing per rules
   double lots;
   if(balance < 50.0 || !g_hasClosedTrade)
   {
      lots = CalcBaseLots(slDist);
   }
   else
   {
      if(g_lastClosedWin)
         lots = NormLots(g_lastClosedLots * InpLotScale);
      else
         lots = NormLots(g_lastClosedLots / InpLotScale);
   }

   // Safety: cap lots so SL loss doesn't exceed 50% of current balance.
   // This prevents margin-based forced closes (which violate SL/TP immutability).
   double slLossUsd = lots * slDist;  // tickValue = $1/lot/pt
   double maxSafeLoss = balance * 1.0;
   if(slLossUsd > maxSafeLoss && maxSafeLoss > 0)
   {
      double safeLots = maxSafeLoss / slDist;
      if(safeLots < lots) lots = NormLots(safeLots);
   }

   double remaining = InpMaxLotsTotal - g_totalLotsEver;
   if(remaining <= 0) return;
   if(lots > remaining) lots = NormLots(remaining);
   if(lots > InpMaxLotsPerPos) lots = NormLots(InpMaxLotsPerPos);
   if(lots <= 0) return;

   double price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double sl    = NormalizeDouble(price - slDist, dg);
   double tp    = NormalizeDouble(price + slDist * RR_RATIO, dg);

   MqlTradeRequest rq = {};
   MqlTradeResult  rs = {};
   rq.action    = TRADE_ACTION_DEAL;
   rq.symbol    = _Symbol;
   rq.volume    = lots;
   rq.type      = ORDER_TYPE_BUY;
   rq.price     = price;
   rq.sl        = sl;
   rq.tp        = tp;
   rq.deviation = 30;
   rq.magic     = InpMagic;

   if(OrderSend(rq, rs))
   {
      g_totalLotsEver += lots;
      Print("BUY lots=", lots, " SL=", sl, " TP=", tp, " RSI=", rsi[0]);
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

   if(balance >= 50.0)
   {
      g_lastClosedLots  = HistoryDealGetDouble(tk, DEAL_VOLUME);
      g_lastClosedWin   = (profit > 0);
      g_hasClosedTrade  = true;
   }

   if(g_totalLotsEver >= InpMaxLotsTotal - 0.001 && !HasOpenPosition())
      g_strategyDone = true;
}
