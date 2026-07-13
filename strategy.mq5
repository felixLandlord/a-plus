//+------------------------------------------------------------------+
//| Strategy: Overnight-Range Breakout + Midpoint Filter (USA100)    |
//| File:     strategy.mq5                                           |
//|                                                                  |
//| Research edge: on NQ, when the RTH open is above the overnight   |
//| range midpoint the overnight HIGH breaks first ~76% of the time  |
//| (and symmetrically for the low). Trade the breakout of the       |
//| overnight extreme in that predicted direction. Fixed 1:5 SL/TP, |
//| one position. EXPERIMENTAL: does NOT stop at the 60-lot ceiling; |
//| the 5x ladder is tracked uncapped but traded volume is capped at |
//| 60, so trading continues until the backtest ends.               |
//+------------------------------------------------------------------+
#property copyright "autoresearch"
#property version   "2.10"
#property strict

input int    InpOnStartH      = 1;      // overnight window start (server hour)
input int    InpRthStartH     = 16;     // RTH (cash) open hour
input int    InpRthStartM     = 30;     // RTH open minute
input int    InpRthEndH       = 18;     // stop taking entries after this hour
input int    InpMaxEntryMin   = 15;     // max minutes after RTH open to allow entry
input int    InpSkipBarMin     = 10;    // skip this exact minute-offset bar (-1=none)
input bool   InpLongOnly      = true;   // take long breakouts only (shorts underperform)
input int    InpD1Ema         = 10;     // daily trend EMA (longs only above it)
input bool   InpUseD1Trend    = true;   // require D1 uptrend for long entries
input double InpMinRangeMult  = 1.0;    // min overnight range as x SL distance
input int    InpBreakBuffer   = 0;      // breakout confirmation buffer (points)
input double InpMidMarginFrac = 0.0;    // open must clear midpoint by this x range
input int    InpSlPoints      = 4000;   // fixed SL distance (points)
input int    InpMagicNumber   = 207301;

#define RR_RATIO       5.0
#define LOT_SCALE      5.0
#define MAX_LOTS       60.0
#define BALANCE_FLOOR  10.0
#define RISK_USD       2.0

int      g_d1EmaHandle;
datetime g_lastBar;
int      g_lastDay;
double   g_onHigh, g_onLow;
bool     g_onReady;          // overnight range captured for the day
int      g_dir;              // +1 long bias, -1 short bias, 0 none
bool     g_tradedToday;
double   g_baseLots;
double   g_currentLots;
bool     g_firstTrade;
double   g_slDistance;
double   g_tpDistance;
bool     g_strategyDone;

//+------------------------------------------------------------------+
double TruncateLots(double lots)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double minV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double maxV = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    if(step <= 0) step = 0.01;
    if(minV <= 0) minV = step;
    if(maxV <= 0) maxV = MAX_LOTS;

    lots = MathFloor(lots * 100.0) / 100.0;
    lots = MathFloor(lots / step) * step;
    if(lots < minV) lots = minV;
    if(lots > maxV) lots = maxV;
    return lots;
}

//+------------------------------------------------------------------+
double ComputeBaseLots(int slPoints)
{
    double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
    double tickSize  = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
    double point     = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    if(tickValue <= 0 || tickSize <= 0 || point <= 0) return 0.0;
    double tickValuePerPoint = tickValue * (point / tickSize);
    if(tickValuePerPoint <= 0) return 0.0;
    return TruncateLots(RISK_USD / (slPoints * tickValuePerPoint));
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
double NextLots()
{
    if(g_strategyDone) return 0.0;
    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    if(g_firstTrade || balance < BALANCE_FLOOR) return g_baseLots;
    // Return the raw (uncapped) ladder value; the 60-lot cap is applied to
    // the traded volume only, so the ladder can climb above and descend back
    // through 60 across multiple trades.
    return g_currentLots;
}

//+------------------------------------------------------------------+
bool StopsValid(double price, double sl, double tp)
{
    double minDist = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
    if(minDist <= 0) return true;
    return (MathAbs(price - sl) >= minDist && MathAbs(tp - price) >= minDist);
}

//+------------------------------------------------------------------+
bool OpenTrade(ENUM_ORDER_TYPE type, double lots)
{
    int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
    double price, sl, tp;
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
    if(!StopsValid(price, sl, tp)) return false;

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
    rq.comment   = "on breakout";
    if(!OrderSend(rq, rs)) return false;

    // Do NOT overwrite g_currentLots with the (capped) traded volume — the
    // ladder is maintained separately in OnTradeTransaction.
    g_firstTrade = false;
    return true;
}

//+------------------------------------------------------------------+
int MinutesOfDay(const MqlDateTime &dt) { return dt.hour * 60 + dt.min; }

//+------------------------------------------------------------------+
//| Build overnight range from OnStartH:00 up to the RTH open.        |
//+------------------------------------------------------------------+
bool BuildOvernightRange(const MqlDateTime &dt, double &hi, double &lo)
{
    datetime dayStart = StringToTime(StringFormat("%04d.%02d.%02d %02d:00:00",
        dt.year, dt.mon, dt.day, InpOnStartH));
    datetime rthOpen = StringToTime(StringFormat("%04d.%02d.%02d %02d:%02d:00",
        dt.year, dt.mon, dt.day, InpRthStartH, InpRthStartM));

    MqlRates r[];
    ArraySetAsSeries(r, true);
    int n = CopyRates(_Symbol, PERIOD_M5, dayStart, rthOpen - 1, r);
    if(n < 3) return false;

    hi = r[0].high; lo = r[0].low;
    for(int i = 1; i < n; i++)
    {
        if(r[i].high > hi) hi = r[i].high;
        if(r[i].low  < lo) lo = r[i].low;
    }
    return true;
}

//+------------------------------------------------------------------+
int OnInit()
{
    g_d1EmaHandle = iMA(_Symbol, PERIOD_D1, InpD1Ema, 0, MODE_EMA, PRICE_CLOSE);
    if(g_d1EmaHandle == INVALID_HANDLE) return INIT_FAILED;

    double point = SymbolInfoDouble(_Symbol, SYMBOL_POINT);
    g_slDistance = InpSlPoints * point;
    g_tpDistance = g_slDistance * RR_RATIO;

    g_baseLots = ComputeBaseLots(InpSlPoints);
    if(g_baseLots <= 0) return INIT_FAILED;

    g_currentLots = g_baseLots;
    g_firstTrade = true;
    g_lastBar = 0;
    g_lastDay = -1;
    g_onReady = false;
    g_dir = 0;
    g_tradedToday = false;
    g_strategyDone = false;
    return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason) { IndicatorRelease(g_d1EmaHandle); }

//+------------------------------------------------------------------+
void OnTick()
{
    if(g_strategyDone) return;

    datetime t = iTime(_Symbol, PERIOD_M5, 0);
    if(t == g_lastBar) return;
    g_lastBar = t;
    if(HasOpenPosition()) return;

    MqlDateTime dt;
    TimeToStruct(t, dt);

    if(dt.day != g_lastDay)
    {
        g_lastDay = dt.day;
        g_onReady = false;
        g_dir = 0;
        g_tradedToday = false;
    }

    if(g_tradedToday) return;

    int mod = MinutesOfDay(dt);
    int rthOpenMin = InpRthStartH * 60 + InpRthStartM;
    if(mod < rthOpenMin) return;                 // still in overnight/pre-open
    if(dt.hour >= InpRthEndH) return;            // too late in the day
    // Only the opening drive is high quality: skip once too long after open.
    if(mod - rthOpenMin > InpMaxEntryMin) { g_tradedToday = true; return; }
    // The 2nd opening bar is uniquely low quality; skip it but keep later bars.
    if(mod - rthOpenMin == InpSkipBarMin) return;

    // At RTH open: capture overnight range and midpoint bias (once/day).
    if(!g_onReady)
    {
        if(!BuildOvernightRange(dt, g_onHigh, g_onLow)) return;
        double range = g_onHigh - g_onLow;
        double mid = (g_onHigh + g_onLow) / 2.0;
        double margin = range * InpMidMarginFrac;
        double openPx = iOpen(_Symbol, PERIOD_M5, 1);

        // Conviction filter: only trade when the RTH open gaps decisively
        // beyond the overnight midpoint; a marginal open gives an unreliable
        // directional read and produces the low-quality failed breakouts.
        if(openPx > mid + margin)      g_dir = 1;
        else if(openPx < mid - margin) g_dir = -1;
        else                           g_dir = 0;

        // Skip low-conviction days: an overnight range narrower than the SL
        // distance tends to produce choppy, failed breakouts.
        if(range < g_slDistance * InpMinRangeMult) g_dir = 0;

        // Shorts underperform on the opening-drive breakout; optionally skip.
        if(InpLongOnly && g_dir == -1) g_dir = 0;

        // Long breakouts run further in a confirmed daily uptrend.
        if(InpUseD1Trend && g_dir == 1)
        {
            double d1Close = iClose(_Symbol, PERIOD_D1, 1);
            double d1ema[];
            ArraySetAsSeries(d1ema, true);
            if(CopyBuffer(g_d1EmaHandle, 0, 1, 1, d1ema) < 1 || d1Close <= d1ema[0])
                g_dir = 0;
        }

        g_onReady = true;
    }
    if(g_dir == 0) { g_tradedToday = true; return; }

    double close1 = iClose(_Symbol, PERIOD_M5, 1);
    double buffer = InpBreakBuffer * _Point;

    double lots = NextLots();
    if(lots <= 0) return;
    lots = TruncateLots(MathMin(lots, MAX_LOTS));   // cap traded volume at 60

    if(g_dir == 1 && close1 > g_onHigh + buffer)
    {
        if(OpenTrade(ORDER_TYPE_BUY, lots)) g_tradedToday = true;
    }
    else if(g_dir == -1 && close1 < g_onLow - buffer)
    {
        if(OpenTrade(ORDER_TYPE_SELL, lots)) g_tradedToday = true;
    }
}

//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest& request,
                        const MqlTradeResult& result)
{
    if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;

    ulong deal = trans.deal;
    if(!HistoryDealSelect(deal)) return;
    if(HistoryDealGetInteger(deal, DEAL_MAGIC) != InpMagicNumber) return;

    long entry = HistoryDealGetInteger(deal, DEAL_ENTRY);
    if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;

    long reason = HistoryDealGetInteger(deal, DEAL_REASON);
    bool isWin = (reason == DEAL_REASON_TP);
    bool isLoss = (reason == DEAL_REASON_SL);
    if(!isWin && !isLoss) return;

    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    if(balance < BALANCE_FLOOR)
    {
        g_currentLots = g_baseLots;
        return;
    }

    // Maintain the raw (uncapped) ladder with plain 2-decimal truncation so
    // it can grow beyond 60 and later descend back through it. Traded volume
    // is capped at 60 separately in OnTick.
    if(isWin)
        g_currentLots = MathFloor(g_currentLots * LOT_SCALE * 100.0) / 100.0;
    else
        g_currentLots = MathMax(g_baseLots,
                                MathFloor(g_currentLots / LOT_SCALE * 100.0) / 100.0);
}
