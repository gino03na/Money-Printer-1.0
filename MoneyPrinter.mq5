#property strict
#property version "1.00"
#property description "Money Printer 1.0 - 15m trend and aggressive 5m candlestick entries"

#include <Trade/Trade.mqh>

input group "Money Printer 1.0"
input ulong InpMagicNumber = 1101501;
input string InpComment = "Money Printer 1.0";

input group "Timeframes and trend"
input ENUM_TIMEFRAMES InpTrendTimeframe = PERIOD_M15;
input ENUM_TIMEFRAMES InpEntryTimeframe = PERIOD_M5;
input bool InpUseHigherTimeframe = true;
input ENUM_TIMEFRAMES InpHigherTimeframe = PERIOD_H1;
input int InpFastEMA = 50;
input int InpSlowEMA = 200;

input group "Candlestick signals"
input bool InpUseEngulfing = true;
input bool InpUsePinBar = true;
input bool InpUseInsideBar = true;

input group "Confluence filters"
input bool InpUseRSI = true;
input int InpRSIPeriod = 14;
input double InpRSIThreshold = 50.0;
input bool InpUseMACD = true;
input int InpMACDFast = 12;
input int InpMACDSlow = 26;
input int InpMACDSignal = 9;
input bool InpUseATRFilter = true;
input double InpMinATRPercent = 0.01;
input double InpMaxATRPercent = 1.0;

input group "Risk and exits"
input double InpRiskPercent = 1.0;
input int InpATRPeriod = 14;
input double InpStopATR = 1.5;
input double InpRewardRisk = 2.0;
input double InpMaxSpreadATR = 0.1;
input double InpMaxDailyLossPercent = 3.0;
input bool InpBreakEvenEnabled = true;
input double InpBreakEvenR = 1.0;
input bool InpUseTrailingStop = true;
input double InpTrailStartR = 1.5;
input double InpTrailDistanceATR = 1.0;
input bool InpUsePartialClose = false;
input double InpPartialCloseR = 1.0;
input double InpPartialClosePercent = 50.0;

input group "Trading session"
input bool InpUseSessionFilter = false;
input int InpSessionStartHour = 8;
input int InpSessionEndHour = 16;
input bool InpAvoidRollover = true;
input int InpRolloverHour = 0;
input int InpRolloverMinute = 0;
input int InpRolloverWindowMinutes = 15;

input group "Dashboard"
input bool InpDashboardEnabled = true;
input int InpDashboardRefreshSeconds = 30;

struct Candle
{
   datetime time;
   double open;
   double high;
   double low;
   double close;
};

CTrade trade;
datetime LastEntryBarTime = 0;
int DayYear = -1;
int DayMonth = -1;
int DayDay = -1;
double DayStartEquity = 0.0;
bool DailyHalted = false;
ulong PartialClosedTickets[];
int FastEMAHandle = INVALID_HANDLE;
int SlowEMAHandle = INVALID_HANDLE;
int HigherFastEMAHandle = INVALID_HANDLE;
int HigherSlowEMAHandle = INVALID_HANDLE;
int RSIHandle = INVALID_HANDLE;
int MACDHandle = INVALID_HANDLE;
int ATRHandle = INVALID_HANDLE;
double DashboardClosedProfit = 0.0;
double DashboardWinRate = 0.0;
double DashboardMaxDrawdown = 0.0;
double PeakEquity = 0.0;
int DashboardClosedDeals = 0;
int DashboardOpenCount = 0;
int DashboardOpenLinesCount = 0;
string DashboardOpenLines[5];
int DashboardRecentCount = 0;
ulong DashboardRecentTickets[5];
datetime DashboardRecentTimes[5];
double DashboardRecentProfits[5];

void ReadCandle(ENUM_TIMEFRAMES timeframe, int shift, Candle &candle)
{
   candle.time = iTime(_Symbol, timeframe, shift);
   candle.open = iOpen(_Symbol, timeframe, shift);
   candle.high = iHigh(_Symbol, timeframe, shift);
   candle.low = iLow(_Symbol, timeframe, shift);
   candle.close = iClose(_Symbol, timeframe, shift);
}

bool BullishEngulfing(const Candle &current, const Candle &previous)
{
   return current.close > current.open &&
          previous.close < previous.open &&
          current.open <= previous.close &&
          current.close >= previous.open;
}

bool BearishEngulfing(const Candle &current, const Candle &previous)
{
   return current.close < current.open &&
          previous.close > previous.open &&
          current.open >= previous.close &&
          current.close <= previous.open;
}

bool BullishPinBar(const Candle &candle)
{
   double body = MathAbs(candle.close - candle.open);
   double range = candle.high - candle.low;
   if(body <= 0.0 || range <= 0.0)
      return false;
   double upperWick = candle.high - MathMax(candle.open, candle.close);
   double lowerWick = MathMin(candle.open, candle.close) - candle.low;
   double midpoint = (candle.high + candle.low) * 0.5;
   return lowerWick >= 2.0 * body && upperWick <= body && candle.close > midpoint;
}

bool BearishPinBar(const Candle &candle)
{
   double body = MathAbs(candle.close - candle.open);
   double range = candle.high - candle.low;
   if(body <= 0.0 || range <= 0.0)
      return false;
   double upperWick = candle.high - MathMax(candle.open, candle.close);
   double lowerWick = MathMin(candle.open, candle.close) - candle.low;
   double midpoint = (candle.high + candle.low) * 0.5;
   return upperWick >= 2.0 * body && lowerWick <= body && candle.close < midpoint;
}

bool BullishInsideBreakout(const Candle &current, const Candle &previous, const Candle &prior)
{
   bool inside = previous.high < prior.high && previous.low > prior.low;
   return inside && current.high > previous.high;
}

bool BearishInsideBreakout(const Candle &current, const Candle &previous, const Candle &prior)
{
   bool inside = previous.high < prior.high && previous.low > prior.low;
   return inside && current.low < previous.low;
}

bool CopyIndicatorBufferValue(int handle, int bufferNumber, int shift, double &value)
{
   if(handle == INVALID_HANDLE)
      return false;
   double buffer[1];
   if(CopyBuffer(handle, bufferNumber, shift, 1, buffer) != 1)
      return false;
   value = buffer[0];
   return true;
}

double ReadATR()
{
   double atr = 0.0;
   if(!CopyIndicatorBufferValue(ATRHandle, 0, 1, atr))
      return 0.0;
   return atr;
}

void ReleaseHandle(int &handle)
{
   if(handle != INVALID_HANDLE)
   {
      IndicatorRelease(handle);
      handle = INVALID_HANDLE;
   }
}

void ReleaseIndicators()
{
   ReleaseHandle(FastEMAHandle);
   ReleaseHandle(SlowEMAHandle);
   ReleaseHandle(HigherFastEMAHandle);
   ReleaseHandle(HigherSlowEMAHandle);
   ReleaseHandle(RSIHandle);
   ReleaseHandle(MACDHandle);
   ReleaseHandle(ATRHandle);
}

bool BullTrend()
{
   double fast = 0.0;
   double slow = 0.0;
   if(!CopyIndicatorBufferValue(FastEMAHandle, 0, 1, fast) ||
      !CopyIndicatorBufferValue(SlowEMAHandle, 0, 1, slow))
      return false;
   double closePrice = iClose(_Symbol, InpTrendTimeframe, 1);
   return closePrice > fast && fast > slow;
}

bool BearTrend()
{
   double fast = 0.0;
   double slow = 0.0;
   if(!CopyIndicatorBufferValue(FastEMAHandle, 0, 1, fast) ||
      !CopyIndicatorBufferValue(SlowEMAHandle, 0, 1, slow))
      return false;
   double closePrice = iClose(_Symbol, InpTrendTimeframe, 1);
   return closePrice < fast && fast < slow;
}

bool TrendConfirmed(bool buy)
{
   if(buy && !BullTrend())
      return false;
   if(!buy && !BearTrend())
      return false;
   if(!InpUseHigherTimeframe)
      return true;
   double fast = 0.0;
   double slow = 0.0;
   if(!CopyIndicatorBufferValue(HigherFastEMAHandle, 0, 1, fast) ||
      !CopyIndicatorBufferValue(HigherSlowEMAHandle, 0, 1, slow))
      return false;
   double closePrice = iClose(_Symbol, InpHigherTimeframe, 1);
   if(buy)
      return closePrice > fast && fast > slow;
   return closePrice < fast && fast < slow;
}

bool ConfluenceConfirmed(bool buy, double atr)
{
   double price = buy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(price == 0.0 || atr <= 0.0)
      return false;
   if(InpUseATRFilter)
   {
      double atrPercent = atr / MathAbs(price) * 100.0;
      if(atrPercent < InpMinATRPercent || atrPercent > InpMaxATRPercent)
         return false;
   }
   if(InpUseRSI)
   {
      double rsi = 0.0;
      if(!CopyIndicatorBufferValue(RSIHandle, 0, 1, rsi))
         return false;
      if(buy && rsi <= InpRSIThreshold)
         return false;
      if(!buy && rsi >= InpRSIThreshold)
         return false;
   }
   if(InpUseMACD)
   {
      double main = 0.0;
      double signal = 0.0;
      if(!CopyIndicatorBufferValue(MACDHandle, 0, 1, main) ||
         !CopyIndicatorBufferValue(MACDHandle, 1, 1, signal))
         return false;
      if(buy && main <= signal)
         return false;
      if(!buy && main >= signal)
         return false;
   }
   return true;
}

bool WithinTradingSession()
{
   MqlDateTime now;
   TimeToStruct(TimeCurrent(), now);
   int currentMinute = now.hour * 60 + now.min;
   if(InpAvoidRollover && InpRolloverWindowMinutes > 0)
   {
      int rolloverMinute = InpRolloverHour * 60 + InpRolloverMinute;
      int distance = currentMinute - rolloverMinute;
      if(distance < 0)
         distance = -distance;
      int circularDistance = 24 * 60 - distance;
      if(circularDistance < distance)
         distance = circularDistance;
      if(distance < InpRolloverWindowMinutes)
         return false;
   }
   if(!InpUseSessionFilter || InpSessionStartHour == InpSessionEndHour)
      return true;
   int startMinute = InpSessionStartHour * 60;
   int endMinute = InpSessionEndHour * 60;
   if(startMinute < endMinute)
      return currentMinute >= startMinute && currentMinute < endMinute;
   return currentMinute >= startMinute || currentMinute < endMinute;
}

double NormalizePrice(double price)
{
   return NormalizeDouble(price, (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS));
}

int LotDigits(double step)
{
   int digits = 0;
   while(step < 1.0 && digits < 8)
   {
      step *= 10.0;
      digits++;
   }
   return digits;
}

bool CalculateLot(double entry, double stopLoss, double &lot)
{
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double maxLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(tickSize <= 0.0 || tickValue <= 0.0 || stepLot <= 0.0)
      return false;
   double riskMoney = AccountInfoDouble(ACCOUNT_EQUITY) * InpRiskPercent / 100.0;
   double priceDistance = MathAbs(entry - stopLoss);
   double lossPerLot = (priceDistance / tickSize) * tickValue;
   if(riskMoney <= 0.0 || lossPerLot <= 0.0)
      return false;
   lot = riskMoney / lossPerLot;
   lot = MathFloor(lot / stepLot) * stepLot;
   if(lot > maxLot)
      lot = maxLot;
   lot = NormalizeDouble(lot, LotDigits(stepLot));
   if(lot < minLot)
   {
      Print("Money Printer 1.0: calculated lot ", lot, " is below the minimum ", minLot);
      return false;
   }
   return true;
}

bool HasOpenPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == (long)InpMagicNumber)
         return true;
   }
   return false;
}

void OpenTrade(bool buy, double atr)
{
   if(HasOpenPosition())
      return;
   double entry = buy ? SymbolInfoDouble(_Symbol, SYMBOL_ASK) : SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double stopDistance = atr * InpStopATR;
   double targetDistance = stopDistance * InpRewardRisk;
   double stopLoss = NormalizePrice(buy ? entry - stopDistance : entry + stopDistance);
   double takeProfit = NormalizePrice(buy ? entry + targetDistance : entry - targetDistance);
   entry = NormalizePrice(entry);
   double minDistance = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   if(MathAbs(entry - stopLoss) < minDistance || MathAbs(takeProfit - entry) < minDistance)
   {
      Print("Money Printer 1.0: stops are inside the broker minimum distance");
      return;
   }
   double lot = 0.0;
   if(!CalculateLot(entry, stopLoss, lot))
      return;
   bool sent = buy ? trade.Buy(lot, _Symbol, 0.0, stopLoss, takeProfit, InpComment)
                   : trade.Sell(lot, _Symbol, 0.0, stopLoss, takeProfit, InpComment);
   if(!sent)
   {
      Print("Money Printer 1.0: order request failed: ", trade.ResultRetcodeDescription());
      return;
   }
   uint retcode = trade.ResultRetcode();
   if(retcode != TRADE_RETCODE_DONE && retcode != TRADE_RETCODE_PLACED)
      Print("Money Printer 1.0: order rejected: ", trade.ResultRetcodeDescription());
   else
      Print("Money Printer 1.0: ", buy ? "buy" : "sell", " position opened at lot ", lot);
}

void EvaluateEntry()
{
   if(HasOpenPosition() || !WithinTradingSession())
      return;
   Candle signal;
   Candle previous;
   Candle prior;
   ReadCandle(InpEntryTimeframe, 1, signal);
   ReadCandle(InpEntryTimeframe, 2, previous);
   ReadCandle(InpEntryTimeframe, 3, prior);
   if(signal.time == 0 || previous.time == 0 || prior.time == 0)
      return;
   double atr = ReadATR();
   if(atr <= 0.0)
      return;
   double spread = SymbolInfoDouble(_Symbol, SYMBOL_ASK) - SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(spread > atr * InpMaxSpreadATR)
      return;
   bool buySignal = false;
   bool sellSignal = false;
   if(InpUseEngulfing)
   {
      buySignal = buySignal || BullishEngulfing(signal, previous);
      sellSignal = sellSignal || BearishEngulfing(signal, previous);
   }
   if(InpUsePinBar)
   {
      buySignal = buySignal || BullishPinBar(signal);
      sellSignal = sellSignal || BearishPinBar(signal);
   }
   if(InpUseInsideBar)
   {
      buySignal = buySignal || BullishInsideBreakout(signal, previous, prior);
      sellSignal = sellSignal || BearishInsideBreakout(signal, previous, prior);
   }
   if(buySignal == sellSignal)
      return;
   if(buySignal && TrendConfirmed(true) && ConfluenceConfirmed(true, atr))
      OpenTrade(true, atr);
   else if(sellSignal && TrendConfirmed(false) && ConfluenceConfirmed(false, atr))
      OpenTrade(false, atr);
}

bool WasPartialClosed(ulong ticket)
{
   for(int i = 0; i < ArraySize(PartialClosedTickets); i++)
   {
      if(PartialClosedTickets[i] == ticket)
         return true;
   }
   return false;
}

void MarkPartialClosed(ulong ticket)
{
   if(WasPartialClosed(ticket))
      return;
   int size = ArraySize(PartialClosedTickets);
   ArrayResize(PartialClosedTickets, size + 1);
   PartialClosedTickets[size] = ticket;
}

bool LastTradeSucceeded()
{
   uint retcode = trade.ResultRetcode();
   return retcode == TRADE_RETCODE_DONE || retcode == TRADE_RETCODE_PLACED;
}

double InitialRiskMoney(double entry, double takeProfit, double volume)
{
   if(takeProfit == 0.0 || volume <= 0.0 || InpRewardRisk <= 0.0)
      return 0.0;
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0.0 || tickValue <= 0.0)
      return 0.0;
   double initialRiskPrice = MathAbs(takeProfit - entry) / InpRewardRisk;
   return (initialRiskPrice / tickSize) * tickValue * volume;
}

void ManagePositions()
{
   double atr = ReadATR();
   long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDistance = stopsLevel * _Point;
   double minLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double stepLot = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   bool hedging = AccountInfoInteger(ACCOUNT_MARGIN_MODE) == ACCOUNT_MARGIN_MODE_RETAIL_HEDGING;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
         continue;
      long type = PositionGetInteger(POSITION_TYPE);
      double entry = PositionGetDouble(POSITION_PRICE_OPEN);
      double stopLoss = PositionGetDouble(POSITION_SL);
      double takeProfit = PositionGetDouble(POSITION_TP);
      double volume = PositionGetDouble(POSITION_VOLUME);
      double profit = PositionGetDouble(POSITION_PROFIT);
      if(entry == 0.0 || volume <= 0.0 || takeProfit == 0.0)
         continue;
      double riskMoney = InitialRiskMoney(entry, takeProfit, volume);
      if(riskMoney <= 0.0)
         continue;
      if(InpUsePartialClose && hedging && !WasPartialClosed(ticket) &&
         profit >= riskMoney * InpPartialCloseR && volume > minLot && stepLot > 0.0)
      {
         double closeVolume = NormalizeDouble(volume * InpPartialClosePercent / 100.0, LotDigits(stepLot));
         if(closeVolume >= minLot && closeVolume < volume)
         {
            bool sent = trade.PositionClosePartial(ticket, closeVolume);
            if(sent && LastTradeSucceeded())
               MarkPartialClosed(ticket);
            else
               Print("Money Printer 1.0: partial close failed: ", trade.ResultRetcodeDescription());
         }
         continue;
      }
      bool trailActive = InpUseTrailingStop && atr > 0.0 && profit >= riskMoney * InpTrailStartR;
      if(trailActive)
      {
         double trailDistance = atr * InpTrailDistanceATR;
         if(type == POSITION_TYPE_BUY)
         {
            double closePrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            double candidate = NormalizePrice(closePrice - trailDistance);
            if((stopLoss == 0.0 || candidate > stopLoss) && closePrice - candidate >= minDistance)
            {
               bool sent = trade.PositionModify(ticket, candidate, takeProfit);
               if(sent && LastTradeSucceeded())
                  continue;
               Print("Money Printer 1.0: trailing stop failed: ", trade.ResultRetcodeDescription());
            }
         }
         else if(type == POSITION_TYPE_SELL)
         {
            double closePrice = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            double candidate = NormalizePrice(closePrice + trailDistance);
            if((stopLoss == 0.0 || candidate < stopLoss) && candidate - closePrice >= minDistance)
            {
               bool sent = trade.PositionModify(ticket, candidate, takeProfit);
               if(sent && LastTradeSucceeded())
                  continue;
               Print("Money Printer 1.0: trailing stop failed: ", trade.ResultRetcodeDescription());
            }
         }
         else
            continue;
      }
      if(InpBreakEvenEnabled && profit >= riskMoney * InpBreakEvenR)
      {
         double breakEven = NormalizePrice(entry);
         if(type == POSITION_TYPE_BUY)
         {
            if(stopLoss != 0.0 && stopLoss >= breakEven)
               continue;
            double closePrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);
            if(closePrice - breakEven < minDistance)
               continue;
         }
         else if(type == POSITION_TYPE_SELL)
         {
            if(stopLoss != 0.0 && stopLoss <= breakEven)
               continue;
            double closePrice = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
            if(breakEven - closePrice < minDistance)
               continue;
         }
         else
            continue;
         bool sent = trade.PositionModify(ticket, breakEven, takeProfit);
         if(!sent || !LastTradeSucceeded())
            Print("Money Printer 1.0: break-even modification failed: ", trade.ResultRetcodeDescription());
      }
   }
}

void CloseAllPositions()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol &&
         PositionGetInteger(POSITION_MAGIC) == (long)InpMagicNumber)
      {
         bool sent = trade.PositionClose(ticket);
         if(!sent || !LastTradeSucceeded())
            Print("Money Printer 1.0: position close failed: ", trade.ResultRetcodeDescription());
      }
   }
}

void UpdateDailyLoss()
{
   MqlDateTime now;
   TimeToStruct(TimeCurrent(), now);
   if(now.year != DayYear || now.mon != DayMonth || now.day != DayDay)
   {
      DayYear = now.year;
      DayMonth = now.mon;
      DayDay = now.day;
      DayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
      DailyHalted = false;
   }
   if(DailyHalted || InpMaxDailyLossPercent <= 0.0)
      return;
   double limit = DayStartEquity * (1.0 - InpMaxDailyLossPercent / 100.0);
   if(AccountInfoDouble(ACCOUNT_EQUITY) <= limit)
   {
      DailyHalted = true;
      Print("Money Printer 1.0: daily loss limit reached; closing positions and halting until next day");
      CloseAllPositions();
   }
}

void AddRecentDeal(ulong ticket, datetime time, double profit)
{
   for(int i = 0; i < 4; i++)
   {
      DashboardRecentTickets[i] = DashboardRecentTickets[i + 1];
      DashboardRecentTimes[i] = DashboardRecentTimes[i + 1];
      DashboardRecentProfits[i] = DashboardRecentProfits[i + 1];
   }
   DashboardRecentTickets[4] = ticket;
   DashboardRecentTimes[4] = time;
   DashboardRecentProfits[4] = profit;
   if(DashboardRecentCount < 5)
      DashboardRecentCount++;
}

void UpdateHistoryStats()
{
   DashboardClosedProfit = 0.0;
   DashboardWinRate = 0.0;
   DashboardClosedDeals = 0;
   DashboardRecentCount = 0;
   int wins = 0;
   if(!HistorySelect(0, TimeCurrent()))
      return;
   int total = HistoryDealsTotal();
   for(int i = 0; i < total; i++)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0)
         continue;
      if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol)
         continue;
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != (long)InpMagicNumber)
         continue;
      long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry == DEAL_ENTRY_IN)
         continue;
      double net = HistoryDealGetDouble(ticket, DEAL_PROFIT) +
                   HistoryDealGetDouble(ticket, DEAL_SWAP) +
                   HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      DashboardClosedProfit += net;
      DashboardClosedDeals++;
      if(net > 0.0)
         wins++;
      AddRecentDeal(ticket, (datetime)HistoryDealGetInteger(ticket, DEAL_TIME), net);
   }
   if(DashboardClosedDeals > 0)
      DashboardWinRate = (double)wins / (double)DashboardClosedDeals * 100.0;
}

void UpdateOpenPositions()
{
   DashboardOpenCount = 0;
   DashboardOpenLinesCount = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol ||
         PositionGetInteger(POSITION_MAGIC) != (long)InpMagicNumber)
         continue;
      DashboardOpenCount++;
      if(DashboardOpenLinesCount < 5)
      {
         long type = PositionGetInteger(POSITION_TYPE);
         double volume = PositionGetDouble(POSITION_VOLUME);
         double profit = PositionGetDouble(POSITION_PROFIT);
         DashboardOpenLines[DashboardOpenLinesCount] = StringFormat("#%I64u %s %.2f P/L %.2f",
            ticket, type == POSITION_TYPE_BUY ? "BUY" : "SELL", volume, profit);
         DashboardOpenLinesCount++;
      }
   }
}

void UpdateEquityStats()
{
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   if(PeakEquity <= 0.0 || equity > PeakEquity)
      PeakEquity = equity;
   if(PeakEquity > 0.0)
   {
      double drawdown = (PeakEquity - equity) / PeakEquity * 100.0;
      if(drawdown > DashboardMaxDrawdown)
         DashboardMaxDrawdown = drawdown;
   }
}

void UpdateDashboard()
{
   if(!InpDashboardEnabled)
   {
      Comment("");
      return;
   }
   UpdateEquityStats();
   UpdateOpenPositions();
   UpdateHistoryStats();
   string text = "Money Printer 1.0 Dashboard\n";
   if(DailyHalted)
      text += "Status: HALTED - daily loss limit\n";
   else if(!WithinTradingSession())
      text += "Status: Outside trading session\n";
   else
      text += "Status: Trading\n";
   text += StringFormat("Equity: %.2f\n", AccountInfoDouble(ACCOUNT_EQUITY));
   text += StringFormat("EA closed P/L: %.2f\n", DashboardClosedProfit);
   text += StringFormat("Win rate: %.1f%% (%d deals)\n", DashboardWinRate, DashboardClosedDeals);
   text += StringFormat("Max DD (session): %.2f%%\n", DashboardMaxDrawdown);
   text += StringFormat("Open positions: %d\n", DashboardOpenCount);
   if(DashboardOpenCount == 0)
      text += "Open: none\n";
   for(int i = 0; i < DashboardOpenLinesCount; i++)
      text += DashboardOpenLines[i] + "\n";
   text += "Recent closed deals (last 5):\n";
   if(DashboardRecentCount == 0)
      text += "  none\n";
   for(int i = 0; i < DashboardRecentCount; i++)
      text += StringFormat("  %s #%I64u P/L %.2f\n",
         TimeToString(DashboardRecentTimes[i], TIME_DATE | TIME_MINUTES),
         DashboardRecentTickets[i], DashboardRecentProfits[i]);
   text += StringFormat("Refresh: %d seconds", InpDashboardRefreshSeconds);
   Comment(text);
}

void OnTimer()
{
   if(InpDashboardEnabled)
      UpdateDashboard();
}

int OnInit()
{
   if(InpRiskPercent <= 0.0 || InpRiskPercent > 10.0 ||
      InpATRPeriod < 1 || InpFastEMA < 1 || InpSlowEMA <= InpFastEMA ||
      InpStopATR <= 0.0 || InpRewardRisk < 1.0 ||
      InpMaxSpreadATR <= 0.0 || InpMaxDailyLossPercent < 0.0 ||
      InpMaxDailyLossPercent >= 100.0 || InpBreakEvenR <= 0.0)
      return INIT_PARAMETERS_INCORRECT;
   if(InpUseRSI && (InpRSIPeriod < 1 || InpRSIThreshold < 0.0 || InpRSIThreshold > 100.0))
      return INIT_PARAMETERS_INCORRECT;
   if(InpUseMACD && (InpMACDFast < 1 || InpMACDSlow <= InpMACDFast || InpMACDSignal < 1))
      return INIT_PARAMETERS_INCORRECT;
   if(InpUseATRFilter && (InpMinATRPercent < 0.0 || InpMaxATRPercent <= InpMinATRPercent))
      return INIT_PARAMETERS_INCORRECT;
   if(InpUseTrailingStop && (InpTrailStartR <= 0.0 || InpTrailDistanceATR <= 0.0))
      return INIT_PARAMETERS_INCORRECT;
   if(InpUsePartialClose &&
      (InpPartialCloseR <= 0.0 || InpPartialClosePercent <= 0.0 || InpPartialClosePercent >= 100.0))
      return INIT_PARAMETERS_INCORRECT;
   if(InpUseSessionFilter &&
      (InpSessionStartHour < 0 || InpSessionStartHour > 23 ||
       InpSessionEndHour < 0 || InpSessionEndHour > 23))
      return INIT_PARAMETERS_INCORRECT;
   if(InpAvoidRollover &&
      (InpRolloverHour < 0 || InpRolloverHour > 23 ||
       InpRolloverMinute < 0 || InpRolloverMinute > 59 ||
       InpRolloverWindowMinutes < 0 || InpRolloverWindowMinutes > 720))
      return INIT_PARAMETERS_INCORRECT;
   if(InpDashboardRefreshSeconds < 5 || InpDashboardRefreshSeconds > 3600)
      return INIT_PARAMETERS_INCORRECT;
   FastEMAHandle = iMA(_Symbol, InpTrendTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
   SlowEMAHandle = iMA(_Symbol, InpTrendTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
   ATRHandle = iATR(_Symbol, InpEntryTimeframe, InpATRPeriod);
   bool invalidHandle = FastEMAHandle == INVALID_HANDLE ||
                        SlowEMAHandle == INVALID_HANDLE ||
                        ATRHandle == INVALID_HANDLE;
   if(InpUseHigherTimeframe)
   {
      HigherFastEMAHandle = iMA(_Symbol, InpHigherTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE);
      HigherSlowEMAHandle = iMA(_Symbol, InpHigherTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE);
      invalidHandle = invalidHandle || HigherFastEMAHandle == INVALID_HANDLE ||
                      HigherSlowEMAHandle == INVALID_HANDLE;
   }
   if(InpUseRSI)
   {
      RSIHandle = iRSI(_Symbol, InpEntryTimeframe, InpRSIPeriod, PRICE_CLOSE);
      invalidHandle = invalidHandle || RSIHandle == INVALID_HANDLE;
   }
   if(InpUseMACD)
   {
      MACDHandle = iMACD(_Symbol, InpEntryTimeframe, InpMACDFast, InpMACDSlow, InpMACDSignal, PRICE_CLOSE);
      invalidHandle = invalidHandle || MACDHandle == INVALID_HANDLE;
   }
   if(invalidHandle)
   {
      Print("Money Printer 1.0: indicator handle creation failed: ", GetLastError());
      ReleaseIndicators();
      return INIT_FAILED;
   }
   if(InpUsePartialClose &&
      AccountInfoInteger(ACCOUNT_MARGIN_MODE) != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING)
      Print("Money Printer 1.0: partial close requires a hedging account");
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);
   LastEntryBarTime = iTime(_Symbol, InpEntryTimeframe, 0);
   DayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   PeakEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   DashboardMaxDrawdown = 0.0;
   ArrayResize(PartialClosedTickets, 0);
   if(InpDashboardEnabled)
   {
      EventSetTimer(InpDashboardRefreshSeconds);
      UpdateDashboard();
   }
   else
      Comment("");
   Print("Money Printer 1.0 initialized");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   Comment("");
   ReleaseIndicators();
   Print("Money Printer 1.0 removed");
}

void OnTick()
{
   UpdateDailyLoss();
   if(DailyHalted)
      return;
   ManagePositions();
   datetime entryBarTime = iTime(_Symbol, InpEntryTimeframe, 0);
   if(entryBarTime <= 0)
      return;
   if(entryBarTime != LastEntryBarTime)
   {
      LastEntryBarTime = entryBarTime;
      EvaluateEntry();
   }
}
