//+------------------------------------------------------------------+
//| EMA + RSI baseline — trend-confirmed entries on M1             |
//| Entry: price > EMA(20) && RSI(14) > 50 (long only)            |
//| Exit: fixed 1:1.5 RR, trailing at 0.5 ATR profit              |
//+------------------------------------------------------------------+
#property copyright "autoresearch"
#property version   "1.00"
#property strict

input int    InpEmaPeriod    = 20;
input int    InpRsiPeriod    = 14;
input int    InpAtrPeriod    = 14;
input double InpRsiThreshold = 50.0;
input double InpAtrMulSL     = 1.0;
input double InpBaseLots     = 0.16;
input double InpLotScale     = 1.5;
input double InpTrailAct     = 0.5;
input double InpTrailDist    = 0.3;

#define MAGIC_NUMBER  20260701
#define RR_RATIO      1.5

int    g_ema;
int    g_rsi;
int    g_atr;
double g_currentLots;
bool   g_firstTrade;
datetime g_lastBar;
double g_entryPrice;
bool   g_trailActive;

int OnInit()
{
    g_ema = iMA(_Symbol, PERIOD_M1, InpEmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
    g_rsi = iRSI(_Symbol, PERIOD_M1, InpRsiPeriod, PRICE_CLOSE);
    g_atr = iATR(_Symbol, PERIOD_M1, InpAtrPeriod);
    if(g_ema == INVALID_HANDLE || g_rsi == INVALID_HANDLE || g_atr == INVALID_HANDLE)
        return INIT_FAILED;
    g_currentLots = InpBaseLots;
    g_firstTrade = true;
    g_lastBar = 0;
    g_entryPrice = 0;
    g_trailActive = false;
    return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
    IndicatorRelease(g_ema);
    IndicatorRelease(g_rsi);
    IndicatorRelease(g_atr);
}

double NormLots(double lots)
{
    double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
    double min  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
    double max  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
    lots = MathRound(lots / step) * step;
    return MathMax(MathMin(lots, max), min);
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
        MqlTradeRequest rq = {};
        MqlTradeResult rs = {};
        rq.action = TRADE_ACTION_SLTP;
        rq.symbol = _Symbol;
        rq.position = PositionGetInteger(POSITION_TICKET);
        rq.sl = newSL;
        rq.tp = PositionGetDouble(POSITION_TP);
        OrderSend(rq, rs);
    }
    else if(g_trailActive)
    {
        double newSL = NormalizeDouble(bid - atr[0] * InpTrailDist, dg);
        double currentSL = PositionGetDouble(POSITION_SL);
        if(newSL > currentSL + _Point)
        {
            MqlTradeRequest rq = {};
            MqlTradeResult rs = {};
            rq.action = TRADE_ACTION_SLTP;
            rq.symbol = _Symbol;
            rq.position = PositionGetInteger(POSITION_TICKET);
            rq.sl = newSL;
            rq.tp = PositionGetDouble(POSITION_TP);
            OrderSend(rq, rs);
        }
    }
}

void OnTick()
{
    TrailPosition();

    datetime t = iTime(_Symbol, PERIOD_M1, 0);
    if(t == g_lastBar) return;
    g_lastBar = t;

    if(PositionSelect(_Symbol)) return;
    g_trailActive = false;

    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    if(balance < 0.01) return;

    double ema[1], rsi[1], atr[1];
    if(CopyBuffer(g_ema, 0, 0, 1, ema) < 1) return;
    if(CopyBuffer(g_rsi, 0, 0, 1, rsi) < 1) return;
    if(CopyBuffer(g_atr, 0, 0, 1, atr) < 1) return;

    double close = iClose(_Symbol, PERIOD_M1, 1);
    if(close <= ema[0]) return;
    if(rsi[0] < InpRsiThreshold) return;

    double lots = (g_firstTrade || balance < 50.0) ? InpBaseLots : g_currentLots;
    lots = NormLots(lots);
    if(lots <= 0) return;

    double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
    int dg = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
    double slDist = atr[0] * InpAtrMulSL;
    double minStop = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
    if(slDist < minStop * 2) slDist = minStop * 2;
    double sl = NormalizeDouble(ask - slDist, dg);
    double tp = NormalizeDouble(ask + slDist * RR_RATIO, dg);

    MqlTradeRequest rq = {};
    MqlTradeResult rs = {};
    rq.action = TRADE_ACTION_DEAL;
    rq.symbol = _Symbol;
    rq.volume = lots;
    rq.type = ORDER_TYPE_BUY;
    rq.price = ask;
    rq.sl = sl;
    rq.tp = tp;
    rq.deviation = 5;
    rq.magic = MAGIC_NUMBER;

    if(OrderSend(rq, rs))
    {
        Print("Buy ", lots, " RSI=", rsi[0]);
        g_currentLots = lots;
        g_firstTrade = false;
        g_entryPrice = ask;
    }
}

void OnTradeTransaction(const MqlTradeTransaction& tr,
                        const MqlTradeRequest& rq, const MqlTradeResult& rs)
{
    if(tr.type != TRADE_TRANSACTION_DEAL_ADD) return;
    ulong tk = tr.deal;
    if(!HistoryDealSelect(tk)) return;
    if(HistoryDealGetInteger(tk, DEAL_MAGIC) != MAGIC_NUMBER) return;
    long entry = HistoryDealGetInteger(tk, DEAL_ENTRY);
    if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;
    double profit = HistoryDealGetDouble(tk, DEAL_PROFIT);
    double balance = AccountInfoDouble(ACCOUNT_BALANCE);
    if(balance < 50.0)
    {
        g_currentLots = InpBaseLots;
        return;
    }
    if(profit > 0)
        g_currentLots = NormLots(g_currentLots * InpLotScale);
    else
        g_currentLots = NormLots(g_currentLots / InpLotScale);
}
