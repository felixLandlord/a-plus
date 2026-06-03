//+------------------------------------------------------------------+
//|                                               BBMA_Autoresearch.mq5 |
//|                                         AutoResearch-compatible EA  |
//|  Entry TF  : M1  (candle pattern fires first)                      |
//|  Confirm TF: M5  (BBMA cross must exist within last 3 M5 bars)     |
//+------------------------------------------------------------------+
#property copyright "autoresearch"
#property version   "2.00"
#property strict

//--- Symbol & Timeframes
input string             InpSymbol      = "USA100";    // Trading Symbol
input ENUM_TIMEFRAMES    InpSignalTF    = PERIOD_M5;   // Signal (Confirm) Timeframe
input ENUM_TIMEFRAMES    InpEntryTF     = PERIOD_M1;   // Entry Timeframe

//--- Bollinger Bands (applied to close)
input int                InpBB_Period   = 20;          // BB Period
input int                InpBB_Shift    = 0;           // BB Shift
input double             InpBB_Dev      = 2.1;         // BB Deviations

//--- MA50 — Exponential, applied to close
input int                InpMA50_Period = 50;          // MA50 Period

//--- MA5 High / MA5 Low — Linear Weighted
input int                InpMA5_Period  = 6;           // MA5 Period

//--- MA10 High / MA10 Low — Linear Weighted
input int                InpMA10_Period = 10;          // MA10 Period

//--- Risk management
input double             InpLotSize     = 0.01;        // Lot Size
input long               InpSL_Points   = 5000;        // Stop Loss (points)
input long               InpTP_Points   = 22000;       // Take Profit (points)
input long               InpBE_Points   = 1500;        // Break-Even trigger (points from entry)
input long               InpTrailStep   = 1500;        // Price must move this much more to trail again
input long               InpTrailDist   = 800;         // SL is trailed to this distance behind

//--- M5 lookback: how many closed M5 bars back to search for a signal
input int                InpM5Lookback  = 1;           // M5 Signal Lookback (bars)

//--- Trade management
input int                InpMagicNumber = 88200;       // Magic Number

//+------------------------------------------------------------------+
//| Indicator handles (all on signal TF = M5)                        |
//+------------------------------------------------------------------+
int hBB;        // Bollinger Bands
int hMA50;      // MA50 EMA  — close
int hMA5H;      // MA5  LWMA — high
int hMA10H;     // MA10 LWMA — high
int hMA5L;      // MA5  LWMA — low
int hMA10L;     // MA10 LWMA — low

//+------------------------------------------------------------------+
//| State (minimal — only what we absolutely need)                   |
//+------------------------------------------------------------------+
datetime g_lastM1Bar     = 0;
datetime g_cooldownM5Bar = 0;   // M5 bar open time when last trade closed

//+------------------------------------------------------------------+
int OnInit()
{
   hBB    = iBands(InpSymbol, InpSignalTF, InpBB_Period, InpBB_Shift, InpBB_Dev, PRICE_CLOSE);
   hMA50  = iMA(InpSymbol, InpSignalTF, InpMA50_Period, 0, MODE_EMA,  PRICE_CLOSE);
   hMA5H  = iMA(InpSymbol, InpSignalTF, InpMA5_Period,  0, MODE_LWMA, PRICE_HIGH);
   hMA10H = iMA(InpSymbol, InpSignalTF, InpMA10_Period, 0, MODE_LWMA, PRICE_HIGH);
   hMA5L  = iMA(InpSymbol, InpSignalTF, InpMA5_Period,  0, MODE_LWMA, PRICE_LOW);
   hMA10L = iMA(InpSymbol, InpSignalTF, InpMA10_Period, 0, MODE_LWMA, PRICE_LOW);

   if(hBB    == INVALID_HANDLE || hMA50  == INVALID_HANDLE ||
      hMA5H  == INVALID_HANDLE || hMA10H == INVALID_HANDLE ||
      hMA5L  == INVALID_HANDLE || hMA10L == INVALID_HANDLE)
   {
      Print("ERROR: Failed to create one or more indicator handles.");
      return INIT_FAILED;
   }

   Print("BBMA EA v2 initialised — symbol:", InpSymbol,
         "  entry:", EnumToString(InpEntryTF),
         "  confirm:", EnumToString(InpSignalTF),
         "  M5 lookback:", InpM5Lookback, " bars");
   return INIT_SUCCEEDED;
}

//+------------------------------------------------------------------+
void OnDeinit(const int reason)
{
   IndicatorRelease(hBB);
   IndicatorRelease(hMA50);
   IndicatorRelease(hMA5H);
   IndicatorRelease(hMA10H);
   IndicatorRelease(hMA5L);
   IndicatorRelease(hMA10L);
}

//+------------------------------------------------------------------+
//| Utility: read one value from an indicator buffer                 |
//+------------------------------------------------------------------+
double Buf(int handle, int buffer, int shift)
{
   double arr[];
   ArraySetAsSeries(arr, true);
   if(CopyBuffer(handle, buffer, shift, 1, arr) <= 0) return 0.0;
   return arr[0];
}

//+------------------------------------------------------------------+
//| Utility: read OHLC of a closed bar on the entry TF              |
//+------------------------------------------------------------------+
bool GetBar(int shift, double &o, double &h, double &l, double &c)
{
   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(CopyRates(InpSymbol, InpEntryTF, shift, 1, r) <= 0) return false;
   o = r[0].open;  h = r[0].high;
   l = r[0].low;   c = r[0].close;
   return true;
}

//+------------------------------------------------------------------+
//| M5 SIGNAL CONFIRMATION                                           |
//| Scans back InpM5Lookback closed M5 bars for the cross condition. |
//| No state needed — just look at recent M5 history right now.     |
//+------------------------------------------------------------------+

// Buy confirmation: any of the last N closed M5 bars shows MA5_Low crossed below BB lower
// (i.e. bar[i] MA5L < BBL, bar[i+1] MA5L >= BBL+1 — cross on that bar)
bool M5_HasRecentBuySignal()
{
   for(int i = 1; i <= InpM5Lookback; i++)
   {
      double ma5l_cur  = Buf(hMA5L, 0, i);
      double ma5l_prev = Buf(hMA5L, 0, i + 1);
      double bbl_cur   = Buf(hBB,   2, i);
      double bbl_prev  = Buf(hBB,   2, i + 1);

      if(ma5l_prev >= bbl_prev && ma5l_cur < bbl_cur)
      {
         Print("M5 buy signal confirmed at bar[", i, "]  MA5L:", ma5l_cur, " < BBL:", bbl_cur);
         return true;
      }
   }
   return false;
}

// Sell confirmation: any of the last N closed M5 bars shows MA5_High crossed above BB upper
bool M5_HasRecentSellSignal()
{
   for(int i = 1; i <= InpM5Lookback; i++)
   {
      double ma5h_cur  = Buf(hMA5H, 0, i);
      double ma5h_prev = Buf(hMA5H, 0, i + 1);
      double bbu_cur   = Buf(hBB,   1, i);
      double bbu_prev  = Buf(hBB,   1, i + 1);

      if(ma5h_prev <= bbu_prev && ma5h_cur > bbu_cur)
      {
         Print("M5 sell signal confirmed at bar[", i, "]  MA5H:", ma5h_cur, " > BBU:", bbu_cur);
         return true;
      }
   }
   return false;
}

//+------------------------------------------------------------------+
//| M5 ALIGNMENT CHECK                                               |
//| The first candle of a pattern must open exactly 1 minute after  |
//| a 5-minute boundary — i.e. at :01, :06, :11, :16, :21, :26...  |
//| Valid: 09:01, 09:06, 09:11 ...                                  |
//| Invalid: 09:02, 09:03, 09:23 ...                                |
//|                                                                  |
//| firstBarShift = bar index of the pattern's FIRST candle:        |
//|   Pattern A/B (4 bars) → firstBarShift = 4                      |
//|   Pattern C   (5 bars) → firstBarShift = 5                      |
//+------------------------------------------------------------------+
bool IsM5Aligned(int firstBarShift)
{
   MqlRates r[];
   ArraySetAsSeries(r, true);
   if(CopyRates(InpSymbol, InpEntryTF, firstBarShift, 1, r) <= 0) return false;

   MqlDateTime dt;
   TimeToStruct(r[0].time, dt);

   // Valid open minutes: 1, 6, 11, 16, 21, 26, 31, 36, 41, 46, 51, 56
   // i.e. (minute % 5) == 1
   bool aligned = (dt.min % 5 == 1);
   if(!aligned)
      Print("Pattern rejected — first bar opens at :", dt.min, " (not M5-aligned)");
   return aligned;
}

//+------------------------------------------------------------------+
//| M1 ENTRY PATTERN DETECTION                                       |
//| No position counting — just check recent closed bars for valid   |
//| patterns. M5 alignment + M5 confirmation handle context gating. |
//+------------------------------------------------------------------+

// BUY patterns (checked against last 4-5 closed M1 bars):
//   Pattern A — 4 consecutive bullish candles  (bar[4], bar[3], bar[2], bar[1])
//               first bar = bar[4] → firstBarShift = 4
//   Pattern B — bar[2] bearish, bar[1] bullish engulf (close > bar[2].high)
//               first bar = bar[4] → firstBarShift = 4  (same 4-bar window)
//   Pattern C — bar[2] bearish, bar[1] bullish engulf — detected one bar later
//               first bar = bar[5] → firstBarShift = 5
bool M1_BuyPattern()
{
   double o1,h1,l1,c1, o2,h2,l2,c2, o3,h3,l3,c3, o4,h4,l4,c4, o5,h5,l5,c5;
   if(!GetBar(1,o1,h1,l1,c1)) return false;
   if(!GetBar(2,o2,h2,l2,c2)) return false;

   // Pattern B (4-bar window) — bearish bar[2], bullish engulf bar[1]
   if(IsM5Aligned(4))
   {
      bool patB = (c2 < o2) && (c1 > o1) && (c1 > h2) && ((c1 - o1) > (h1 - l1) * 0.5);
      if(patB) { Print("M1 BUY Pattern B detected"); return true; }
   }

   // Pattern C (5-bar window) — same engulf shape but starts one bar earlier
   if(IsM5Aligned(5))
   {
      if(GetBar(5,o5,h5,l5,c5))
      {
         bool patC = (c2 < o2) && (c1 > o1) && (c1 > h2) && ((c1 - o1) > (h1 - l1) * 0.5);
         if(patC) { Print("M1 BUY Pattern C detected"); return true; }
      }
   }

   // Pattern A (4-bar window) — 4 consecutive bullish
   if(IsM5Aligned(4))
   {
      if(!GetBar(3,o3,h3,l3,c3)) return false;
      if(!GetBar(4,o4,h4,l4,c4)) return false;
      bool patA = (c1 > o1) && (c2 > o2) && (c3 > o3) && (c4 > o4)
                && (c1 - o1) > 200 * SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
      if(patA) { Print("M1 BUY Pattern A detected"); return true; }
   }

   return false;
}

// SELL patterns — mirror of buy:
//   Pattern A — 4 consecutive bearish candles         (firstBarShift = 4)
//   Pattern B — bar[2] bullish, bar[1] bearish engulf (firstBarShift = 4)
//   Pattern C — same engulf one bar later             (firstBarShift = 5)
bool M1_SellPattern()
{
   double o1,h1,l1,c1, o2,h2,l2,c2, o3,h3,l3,c3, o4,h4,l4,c4, o5,h5,l5,c5;
   if(!GetBar(1,o1,h1,l1,c1)) return false;
   if(!GetBar(2,o2,h2,l2,c2)) return false;

   // Pattern B (4-bar window) — bullish bar[2], bearish engulf bar[1]
   if(IsM5Aligned(4))
   {
      bool patB = (c2 > o2) && (c1 < o1) && (c1 < l2) && ((o1 - c1) > (h1 - l1) * 0.5);
      if(patB) { Print("M1 SELL Pattern B detected"); return true; }
   }

   // Pattern C (5-bar window) — same engulf shape but starts one bar earlier
   if(IsM5Aligned(5))
   {
      if(GetBar(5,o5,h5,l5,c5))
      {
         bool patC = (c2 > o2) && (c1 < o1) && (c1 < l2) && ((o1 - c1) > (h1 - l1) * 0.5);
         if(patC) { Print("M1 SELL Pattern C detected"); return true; }
      }
   }

   // Pattern A (4-bar window) — 4 consecutive bearish
   if(IsM5Aligned(4))
   {
      if(!GetBar(3,o3,h3,l3,c3)) return false;
      if(!GetBar(4,o4,h4,l4,c4)) return false;
      bool patA = (c1 < o1) && (c2 < o2) && (c3 < o3) && (c4 < o4)
                && (o1 - c1) > 200 * SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
      if(patA) { Print("M1 SELL Pattern A detected"); return true; }
   }

   return false;
}

//+------------------------------------------------------------------+
//| POSITION HELPERS                                                 |
//+------------------------------------------------------------------+
bool HasPosition(ENUM_POSITION_TYPE type)
{
   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(PositionSelectByTicket(ticket) &&
         PositionGetString(POSITION_SYMBOL)  == InpSymbol &&
         PositionGetInteger(POSITION_MAGIC)  == InpMagicNumber &&
         PositionGetInteger(POSITION_TYPE)   == type)
         return true;
   }
   return false;
}

void OpenBuy()
{
   double point = SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
   double ask   = SymbolInfoDouble(InpSymbol, SYMBOL_ASK);

   MqlTradeRequest req = {};
   MqlTradeResult  res = {};
   req.action    = TRADE_ACTION_DEAL;
   req.symbol    = InpSymbol;
   req.volume    = InpLotSize;
   req.type      = ORDER_TYPE_BUY;
   req.price     = ask;
   req.sl        = ask - InpSL_Points * point;
   req.tp        = ask + InpTP_Points * point;
   req.deviation = 10;
   req.magic     = InpMagicNumber;
   req.comment   = "BBMA_Buy";

   if(OrderSend(req, res))
      Print("BUY opened  ticket:", res.order, "  price:", req.price,
            "  SL:", req.sl, "  TP:", req.tp);
   else
      Print("BUY failed  retcode:", res.retcode);
}

void OpenSell()
{
   double point = SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
   double bid   = SymbolInfoDouble(InpSymbol, SYMBOL_BID);

   MqlTradeRequest req = {};
   MqlTradeResult  res = {};
   req.action    = TRADE_ACTION_DEAL;
   req.symbol    = InpSymbol;
   req.volume    = InpLotSize;
   req.type      = ORDER_TYPE_SELL;
   req.price     = bid;
   req.sl        = bid + InpSL_Points * point;
   req.tp        = bid - InpTP_Points * point;
   req.deviation = 10;
   req.magic     = InpMagicNumber;
   req.comment   = "BBMA_Sell";

   if(OrderSend(req, res))
      Print("SELL opened  ticket:", res.order, "  price:", req.price,
            "  SL:", req.sl, "  TP:", req.tp);
   else
      Print("SELL failed  retcode:", res.retcode);
}

//+------------------------------------------------------------------+
//| TRAILING / BREAK-EVEN MANAGEMENT (called on every tick)         |
//+------------------------------------------------------------------+
void ManagePositions()
{
   double point     = SymbolInfoDouble(InpSymbol, SYMBOL_POINT);
   double beDist    = InpBE_Points  * point;
   double stepDist  = InpTrailStep  * point;
   double trailDist = InpTrailDist  * point;

   for(int i = PositionsTotal()-1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(!PositionSelectByTicket(ticket)) continue;
      if(PositionGetString(POSITION_SYMBOL)  != InpSymbol)      continue;
      if(PositionGetInteger(POSITION_MAGIC)  != InpMagicNumber)  continue;

      ENUM_POSITION_TYPE pType  = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      double curSL     = PositionGetDouble(POSITION_SL);
      double curTP     = PositionGetDouble(POSITION_TP);
      double bid       = SymbolInfoDouble(InpSymbol, SYMBOL_BID);
      double ask       = SymbolInfoDouble(InpSymbol, SYMBOL_ASK);

      double newSL = curSL;

      if(pType == POSITION_TYPE_BUY)
      {
         double profitDist = bid - openPrice;
         if(profitDist >= beDist)
         {
            if(openPrice > newSL)
               newSL = openPrice;

            double extraDist = profitDist - beDist;
            if(extraDist > 0)
            {
               double steps   = MathFloor(extraDist / stepDist);
               double trailSL = openPrice + steps * trailDist;
               if(trailSL > newSL)
                  newSL = trailSL;
            }
         }
      }
      else if(pType == POSITION_TYPE_SELL)
      {
         double profitDist = openPrice - ask;
         if(profitDist >= beDist)
         {
            if(openPrice < newSL || curSL == 0.0)
               newSL = openPrice;

            double extraDist = profitDist - beDist;
            if(extraDist > 0)
            {
               double steps   = MathFloor(extraDist / stepDist);
               double trailSL = openPrice - steps * trailDist;
               if(trailSL < newSL)
                  newSL = trailSL;
            }
         }
      }

      if(MathAbs(newSL - curSL) > point * 0.5)
      {
         MqlTradeRequest req = {};
         MqlTradeResult  res = {};
         req.action   = TRADE_ACTION_SLTP;
         req.symbol   = InpSymbol;
         req.position = ticket;
         req.sl       = newSL;
         req.tp       = curTP;
         if(!OrderSend(req, res))
            Print("SL modify failed  retcode:", res.retcode);
      }
   }
}

//+------------------------------------------------------------------+
//| MAIN TICK                                                        |
//+------------------------------------------------------------------+
void OnTick()
{
   // --- Trailing / break-even runs on every tick for accuracy
   ManagePositions();

   // --- Gate everything else to new M1 bar closes only
   datetime curM1 = iTime(InpSymbol, InpEntryTF, 0);
   if(curM1 == g_lastM1Bar) return;
   g_lastM1Bar = curM1;

   // --- Post-trade cooldown: skip entries for 10 M5 bars after any close
   if(g_cooldownM5Bar > 0)
   {
      int barsSinceClose = iBarShift(InpSymbol, InpSignalTF, g_cooldownM5Bar);
      if(barsSinceClose < 18)
         return;
   }

   // --- BUY: check M1 pattern first, then confirm with M5
   if(!HasPosition(POSITION_TYPE_BUY) && M1_BuyPattern())
   {
      if(M5_HasRecentBuySignal())
      {
         OpenBuy();
      }
      else
      {
         Print("M1 BUY pattern found but no M5 confirmation within ", InpM5Lookback, " bars — skipped");
      }
   }

   // --- SELL: check M1 pattern first, then confirm with M5
   if(!HasPosition(POSITION_TYPE_SELL) && M1_SellPattern())
   {
      if(M5_HasRecentSellSignal())
      {
         OpenSell();
      }
      else
      {
         Print("M1 SELL pattern found but no M5 confirmation within ", InpM5Lookback, " bars — skipped");
      }
   }
}

//+------------------------------------------------------------------+
//| TRADE TRANSACTION — detect position close, start cooldown        |
//+------------------------------------------------------------------+
void OnTradeTransaction(const MqlTradeTransaction& trans,
                        const MqlTradeRequest&     request,
                        const MqlTradeResult&      result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   if(!HistoryDealSelect(trans.deal)) return;

   string dealSymbol = HistoryDealGetString(trans.deal,  DEAL_SYMBOL);
   long   dealMagic  = HistoryDealGetInteger(trans.deal, DEAL_MAGIC);
   long   dealEntry  = HistoryDealGetInteger(trans.deal, DEAL_ENTRY);

   if(dealSymbol != InpSymbol)       return;
   if(dealMagic  != InpMagicNumber)  return;
   if(dealEntry != DEAL_ENTRY_OUT && dealEntry != DEAL_ENTRY_INOUT) return;

   g_cooldownM5Bar = iTime(InpSymbol, InpSignalTF, 0);
   Print("Trade closed — 10 M5-bar cooldown starts at ", TimeToString(g_cooldownM5Bar));
}
//+------------------------------------------------------------------+
