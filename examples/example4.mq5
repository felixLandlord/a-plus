//+------------------------------------------------------------------+
//| Volume-confirmed engulfing — highest probability entry          |
//| Requires: bullish engulfing AND tick volume spike (>1.5x avg)  |
//| US session only. Trail 0.5/0.3. Max lots 0.50.                |
//+------------------------------------------------------------------+
#property copyright "autoresearch"
#property version   "1.00"
#property strict

input int    InpAtrPeriod    = 14;
input int    InpVolLookback  = 15;
input double InpVolSpikeMul  = 1.5;
input double InpAtrMulSL     = 1.0;
input double InpTrailAct     = 0.55;
input double InpTrailDist    = 0.17;
input double InpBaseLots     = 0.16;
input double InpLotScale     = 1.5;
input double InpLotDown      = 1.6;  // lot divisor on loss (higher = faster decay)
input double InpMaxLots      = 13.5;
input double InpMaxLotsDiv   = 0.0;   // 0=off, else dynMax = min(InpMaxLots, balance/div)
input int    InpEmaFilter     = 0;   // 0=off, else EMA period to confirm trend (close>EMA)

#define MAGIC_NUMBER  20240601
#define RR_RATIO      1.5

int    g_atr;
int    g_ema;
double g_currentLots;
bool   g_firstTrade;
datetime g_lastBar;
double g_entryPrice;
bool   g_trailActive;
double g_lastTrailSL;
bool   g_breakevenDone;

int OnInit()
{
    g_atr = iATR(_Symbol, PERIOD_M5, InpAtrPeriod);
    if(g_atr == INVALID_HANDLE) return INIT_FAILED;
    g_ema = INVALID_HANDLE;
    if(InpEmaFilter > 0)
    {
        g_ema = iMA(_Symbol, PERIOD_M5, InpEmaFilter, 0, MODE_EMA, PRICE_CLOSE);
        if(g_ema == INVALID_HANDLE) return INIT_FAILED;
    }
    g_currentLots = InpBaseLots; g_firstTrade = true; g_lastBar = 0;
    g_entryPrice = 0; g_trailActive = false; g_lastTrailSL = 0; g_breakevenDone = false;
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    IndicatorRelease(g_atr);
}

double NormLots(double lots)
{
    double s = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double mx = MathMin(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), InpMaxLots);
    lots = MathRound(lots / s) * s;
    return MathMax(MathMin(lots, mx), mn);
}

void TrailPosition()
{
    if(!PositionSelect(_Symbol)) return;
    double atr[1];
    if(CopyBuffer(g_atr, 0, 0, 1, atr) < 1) return;
    double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
    double profit = bid - g_entryPrice;
    int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);

    if(!g_trailActive && profit >= atr[0] * InpTrailAct)
    {
        g_trailActive = true;
        double newSL = NormalizeDouble(bid - atr[0] * InpTrailDist, dg);
        if(newSL > g_lastTrailSL + _Point)
        {
            g_lastTrailSL = newSL;
            MqlTradeRequest rq = {}; MqlTradeResult rs = {};
            rq.action = TRADE_ACTION_SLTP; rq.symbol = _Symbol;
            rq.position = PositionGetInteger(POSITION_TICKET);
            rq.sl = newSL; rq.tp = PositionGetDouble(POSITION_TP);
            OrderSend(rq, rs);
        }
    }
    else if(g_trailActive)
    {
        double newSL = NormalizeDouble(bid - atr[0] * InpTrailDist, dg);
        if(newSL > g_lastTrailSL + _Point)
        {
            g_lastTrailSL = newSL;
            MqlTradeRequest rq = {}; MqlTradeResult rs = {};
            rq.action = TRADE_ACTION_SLTP; rq.symbol = _Symbol;
            rq.position = PositionGetInteger(POSITION_TICKET);
            rq.sl = newSL; rq.tp = PositionGetDouble(POSITION_TP);
            OrderSend(rq, rs);
        }
    }
}

void OnTick()
{
    TrailPosition();
    datetime t = iTime(_Symbol, PERIOD_M5, 0);
    if(t == g_lastBar) return;
    g_lastBar = t;
    if(PositionSelect(_Symbol)) return;
    g_trailActive = false; g_lastTrailSL = 0; g_breakevenDone = false;

    double b = AccountInfoDouble(ACCOUNT_BALANCE);
    if(b < 0.01) return;

    MqlDateTime dt; TimeGMT(dt);
    if(dt.hour < 13 || dt.hour > 20) return;

    // Tick volume spike
    long vol1 = (long)iVolume(_Symbol, PERIOD_M5, 1);
    long volAvg = 0;
    for(int i = 1; i <= InpVolLookback; i++)
        volAvg += (long)iVolume(_Symbol, PERIOD_M5, i);
    volAvg /= InpVolLookback;
    if(vol1 < volAvg * InpVolSpikeMul) return;

    // Bullish engulfing pattern on bars 1 and 2
    double open1 = iOpen(_Symbol, PERIOD_M5, 1);
    double close1 = iClose(_Symbol, PERIOD_M5, 1);
    double open2 = iOpen(_Symbol, PERIOD_M5, 2);
    double close2 = iClose(_Symbol, PERIOD_M5, 2);

    if(close2 >= open2) return;         // bar 2 bearish
    if(close1 <= open1) return;         // bar 1 bullish
    if(close1 <= open2) return;         // body engulfed
    if(open1 >= close2) return;         // body engulfed

    double atr[1];
    if(CopyBuffer(g_atr, 0, 0, 1, atr) < 1) return;

    if(g_ema != INVALID_HANDLE)
    {
        double ema[1];
        if(CopyBuffer(g_ema, 0, 0, 1, ema) < 1) return;
        if(close1 < ema[0]) return;
    }

    double lots = NormLots((g_firstTrade || b < 50.0) ? InpBaseLots : g_currentLots);
    if(lots <= 0) return;

    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
    double slD = atr[0] * InpAtrMulSL;
    double ms = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
    if(slD < ms * 2) slD = ms * 2;
    double sl = NormalizeDouble(ask - slD, dg);
    double tp = NormalizeDouble(ask + slD * RR_RATIO, dg);

    MqlTradeRequest rq = {}; MqlTradeResult rs = {};
    rq.action = TRADE_ACTION_DEAL; rq.symbol = _Symbol;
    rq.volume = lots; rq.type = ORDER_TYPE_BUY;
    rq.price = ask; rq.sl = sl; rq.tp = tp;
    rq.deviation = 5; rq.magic = MAGIC_NUMBER;

    if(OrderSend(rq, rs))
    {
        Print("Buy ", lots, " vol=", vol1, " avg=", volAvg);
        g_currentLots = lots; g_firstTrade = false; g_entryPrice = ask;
    }
}

void OnTradeTransaction(const MqlTradeTransaction& tr,
                        const MqlTradeRequest& rq, const MqlTradeResult& rs)
{
    if(tr.type != TRADE_TRANSACTION_DEAL_ADD) return;
    ulong tk = tr.deal;
    if(!HistoryDealSelect(tk)) return;
    if(HistoryDealGetInteger(tk, DEAL_MAGIC) != MAGIC_NUMBER) return;
    long en = HistoryDealGetInteger(tk, DEAL_ENTRY);
    if(en != DEAL_ENTRY_OUT && en != DEAL_ENTRY_INOUT) return;
    double p = HistoryDealGetDouble(tk, DEAL_PROFIT);
    double bl = AccountInfoDouble(ACCOUNT_BALANCE);
    if(bl < 50.0) { g_currentLots = InpBaseLots; return; }
    if(p > 0) g_currentLots = NormLots(g_currentLots * InpLotScale);
    else      g_currentLots = NormLots(g_currentLots / InpLotDown);
}
