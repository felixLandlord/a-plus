//+------------------------------------------------------------------+
//| Strategy: Opening Range Breakout (ORB) — long-only               |
//| File:     strategy.mq5                                           |
//|                                                                  |
//| M1 long-only opening range breakout:                             |
//|   - At start of US session (15:30 UTC server time), wait 15 min |
//|     to define the opening range (high/low of first 15 M1 bars). |
//|   - On breakout above range_high + buffer, BUY.                  |
//|   - SL = entry - fixed SL distance.                              |
//|   - TP = entry + 1.5 * SL distance.                              |
//|                                                                  |
//| Hard constraints: fixed SL/TP, 1:1.5 RR, no mods after open.    |
//| Base lot from SL distance, 1.5x ladder, 300 cap.                |
//+------------------------------------------------------------------+
#property copyright "autoresearch"
#property version   "1.00"
#property strict

//--- Inputs
input int    InpSessionHour   = 15;       // session start hour (server time)
input int    InpSessionMin    = 30;       // session start minute
input int    InpRangeMinutes  = 6;        // opening range duration
input int    InpRangeMinPts   = 1900;     // minimum range width (points)
input int    InpUptrendBars   = 10;       // M15 EMA must be above value this many bars ago
input int    InpSlPoints      = 6000;     // SL fixed distance in points
input int    InpMagicNumber   = 203001;
input int    InpEmaTrendPeriod= 30;       // EMA for trend filter (M15)
input int    InpEmaD1Period   = 10;       // EMA for daily regime filter (D1)

#define RR_RATIO  1.5

int      g_handleEmaM15;
int      g_handleEmaD1;
int      g_lastDay;
datetime g_lastBar;
double   g_baseLots, g_currentLots;
bool     g_firstTrade;
double   g_slDistance, g_tpDistance;
bool     g_strategyDone;

double   g_rangeHigh, g_rangeLow;
bool     g_rangeReady;
bool     g_tradedToday;

//+------------------------------------------------------------------+
double ComputeBaseLots(int slPoints)
{
    double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    if(tickValue <= 0 || tickSize <= 0 || point <= 0) return 0.0;
    double tickValuePerPoint = tickValue * (point / tickSize);
    if(tickValuePerPoint <= 0) return 0.0;
    double raw = 10.0 / (slPoints * tickValuePerPoint);
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double minV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double maxV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    double f = MathFloor(raw / step) * step;
    f = MathFloor(f * 100.0) / 100.0;
    if(f < minV) f = minV;
    if(f > maxV) f = maxV;
    return f;
}

//+------------------------------------------------------------------+
double NormLots(double lots)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double minV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double maxV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    if(minV <= 0) minV = step;
    if(maxV <= 0) maxV = 1000.0;
    lots = MathFloor(lots * 100.0) / 100.0;
    lots = MathFloor(lots / step) * step;
    if(lots < minV) lots = minV;
    if(lots > maxV) lots = maxV;
    return lots;
}

//+------------------------------------------------------------------+
double CurrentExposure()
{
    double total = 0.0;
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(PositionGetSymbol(i) != _Symbol) continue;
        if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
        total += PositionGetDouble(POSITION_VOLUME);
    }
    return total;
}

//+------------------------------------------------------------------+
bool HasOpenPosition()
{
    for(int i = PositionsTotal() - 1; i >= 0; i--)
    {
        if(PositionGetSymbol(i) != _Symbol) continue;
        if(PositionGetInteger(POSITION_MAGIC) != InpMagicNumber) continue;
        return true;
    }
    return false;
}

//+------------------------------------------------------------------+
int OnInit()
{
    g_handleEmaM15 = iMA(_Symbol, PERIOD_M15, InpEmaTrendPeriod, 0, MODE_EMA, PRICE_CLOSE);
    if(g_handleEmaM15 == INVALID_HANDLE) { Print("Bad M15 EMA handle"); return INIT_FAILED; }
    g_handleEmaD1 = iMA(_Symbol, PERIOD_D1, InpEmaD1Period, 0, MODE_EMA, PRICE_CLOSE);
    if(g_handleEmaD1 == INVALID_HANDLE) { Print("Bad D1 EMA handle"); return INIT_FAILED; }

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    g_slDistance = InpSlPoints * point;
    g_tpDistance = g_slDistance * RR_RATIO;

    g_baseLots = ComputeBaseLots(InpSlPoints);
    if(g_baseLots <= 0) return INIT_FAILED;
    g_currentLots = g_baseLots;
    g_firstTrade = true;
    g_lastBar = 0;
    g_lastDay = -1;
    g_rangeHigh = 0;
    g_rangeLow  = 0;
    g_rangeReady = false;
    g_tradedToday = false;
    g_strategyDone = false;

    Print("BaseLots=", g_baseLots, " SL=", g_slDistance, " TP=", g_tpDistance);
    return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
    IndicatorRelease(g_handleEmaM15);
    IndicatorRelease(g_handleEmaD1);
}

//+------------------------------------------------------------------+
//+------------------------------------------------------------------+
bool OpenTrade(ENUM_ORDER_TYPE type, double lots)
{
    double price, sl, tp;
    int    dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
    if(type == ORDER_TYPE_BUY)
    {
        price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
        sl = NormalizeDouble(price - g_slDistance, dg);
        tp = NormalizeDouble(price + g_tpDistance, dg);
    }
    else
    {
        price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
        sl = NormalizeDouble(price + g_slDistance, dg);
        tp = NormalizeDouble(price - g_tpDistance, dg);
    }
    MqlTradeRequest rq = {};
    MqlTradeResult  rs = {};
    rq.action    = TRADE_ACTION_DEAL;
    rq.symbol    = _Symbol;
    rq.volume    = lots;
    rq.type      = type;
    rq.price     = price;
    rq.sl        = sl;
    rq.tp        = tp;
    rq.deviation = 10;
    rq.magic     = InpMagicNumber;
    rq.comment   = "ORB long";
    if(!OrderSend(rq, rs))
    {
        Print("OrderSend failed err=", GetLastError());
        return false;
    }
    return true;
}

//+------------------------------------------------------------------+
double NextLots()
{
    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    if(g_firstTrade || balance < 50.0) return NormLots(g_baseLots);
    return NormLots(g_currentLots);
}

//+------------------------------------------------------------------+
//| Helper: get high/low of range starting at session start for given day
//+------------------------------------------------------------------+
bool BuildRange(MqlDateTime &dt, double &high, double &low)
{
    datetime sessionStart = StringToTime(StringFormat("%04d.%02d.%02d %02d:%02d:00",
        dt.year, dt.mon, dt.day, InpSessionHour, InpSessionMin));
    int rangeBars = InpRangeMinutes;
    MqlRates r[];
    ArraySetAsSeries(r, true);
    if(CopyRates(_Symbol, PERIOD_M1, sessionStart, sessionStart + rangeBars*60 - 1, r) < rangeBars)
        return false;
    high = r[0].high; low = r[0].low;
    for(int i = 1; i < ArraySize(r); i++)
    {
        if(r[i].high > high) high = r[i].high;
        if(r[i].low  < low)  low  = r[i].low;
    }
    return true;
}

//+------------------------------------------------------------------+
void OnTick()
{
    if(g_strategyDone) return;

    datetime t = iTime(_Symbol, PERIOD_M1, 0);
    if(t == g_lastBar) return;
    g_lastBar = t;
    if(HasOpenPosition()) return;

    // Current bar time
    MqlDateTime dt;
    TimeToStruct(t, dt);

    // New day: reset range + traded flag
    if(dt.day != g_lastDay)
    {
        g_lastDay = dt.day;
        g_rangeReady = false;
        g_tradedToday = false;
        g_rangeHigh = 0; g_rangeLow = 0;
    }
    // (no day-of-week filter)

    if(g_tradedToday) return; // only one breakout per day

    // Decide phase: building range or breakout
    int minutesIntoSession = (dt.hour - InpSessionHour) * 60 + (dt.min - InpSessionMin);
    if(minutesIntoSession < 0 || minutesIntoSession >= 75) return; // first 75 min of session

    if(!g_rangeReady)
    {
        if(minutesIntoSession < InpRangeMinutes) return; // still building
        if(!BuildRange(dt, g_rangeHigh, g_rangeLow)) return;
        // Require range to be at least 1900 points wide (filter low-conviction ranges)
        double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
        if((g_rangeHigh - g_rangeLow) < InpRangeMinPts * point) return;
        g_rangeReady = true;
    }

    // After range is built, look for long breakout with 2-bar confirmation
    double close1 = iClose(_Symbol, PERIOD_M1, 1);
    double close2 = iClose(_Symbol, PERIOD_M1, 2);
    if(close1 <= g_rangeHigh) return; // not broken out yet
    if(close2 <= g_rangeHigh) return; // require 2 consecutive bars above range high
    // Volume confirmation: require the breakout bar to have above-average volume
    long vol1 = iVolume(_Symbol, PERIOD_M1, 1);
    long vol2 = iVolume(_Symbol, PERIOD_M1, 2);
    long vol3 = iVolume(_Symbol, PERIOD_M1, 3);
    if(vol1 <= 0 || vol2 <= 0 || vol3 <= 0) return;
    double avgVol = (vol2 + vol3) / 2.0;
    if(vol1 < avgVol) return; // breakout bar volume below recent average

    // Daily regime filter: prior daily close above the daily EMA
    double d1Close = iClose(_Symbol, PERIOD_D1, 1);
    double emaD1[1];
    if(CopyBuffer(g_handleEmaD1, 0, 1, 1, emaD1) < 1) return;
    if(d1Close <= emaD1[0]) return;

    // Multi-TF trend filter: M1 close above a gently rising M15 EMA
    int ub = InpUptrendBars + 1;
    double emaM15[];
    ArrayResize(emaM15, ub);
    if(CopyBuffer(g_handleEmaM15, 0, 1, ub, emaM15) < ub) return;
    if(close1 <= emaM15[0]) return;
    if(emaM15[0] <= emaM15[InpUptrendBars]) return;

    double lots = NextLots();
    if(lots <= 0) return;
    double cap = 300.00 - CurrentExposure();
    if(cap <= 0) { g_strategyDone = true; return; }
    if(lots > cap) lots = NormLots(cap);
    if(lots <= 0) return;

    if(OpenTrade(ORDER_TYPE_BUY, lots))
    {
        g_currentLots = lots;
        g_firstTrade = false;
        g_tradedToday = true;
        Print("ORB entry: lots=", lots, " rangeH=", g_rangeHigh, " rangeL=", g_rangeLow, " close1=", close1);
    }
}

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest& request,
                        const MqlTradeResult& result)
{
    if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
    ulong tk = trans.deal;
    if(!HistoryDealSelect(tk)) return;
    if(HistoryDealGetInteger(tk, DEAL_MAGIC) != InpMagicNumber) return;
    long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
    if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;
    double profit = HistoryDealGetDouble(tk, DEAL_PROFIT) + HistoryDealGetDouble(tk, DEAL_COMMISSION) + HistoryDealGetDouble(tk, DEAL_SWAP);
    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    if(balance < 50.0) g_currentLots = g_baseLots;
    else if(profit > 0) g_currentLots = NormLots(g_currentLots * 1.5);
    else                g_currentLots = NormLots(g_currentLots / 1.5);
}
