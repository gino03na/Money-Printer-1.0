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
input int InpFastEMA = 50;
input int InpSlowEMA = 200;

input group "Candlestick signals"
input bool InpUseEngulfing = true;
input bool InpUsePinBar = true;
input bool InpUseInsideBar = true;

input group "Risk and exits"
input double InpRiskPercent = 1.0;
input int InpATRPeriod = 14;
input double InpStopATR = 1.5;
input double InpRewardRisk = 2.0;
input double InpMaxSpreadATR = 0.1;
input double InpMaxDailyLossPercent = 3.0;
input bool InpBreakEvenEnabled = true;
input double InpBreakEvenR = 1.0;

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

Candle ReadCandle(ENUM_TIMEFRAMES timeframe, int shift)
{
   Candle candle;
   candle.time = iTime(_Symbol, timeframe, shift);
   candle.open = iOpen(_Symbol, timeframe, shift);
   candle.high = iHigh(_Symbol, timeframe, shift);
   candle.low = iLow(_Symbol, timeframe, shift);
   candle.close = iClose(_Symbol, timeframe, shift);
   return candle;
}

bool BullishEngulfing(Candle current, Candle previous)
{
   return current.close > current.open &&
          previous.close < previous.open &&
          current.open <= previous.close &&
          current.close >= previous.open;
}

bool BearishEngulfing(Candle current, Candle previous)
{
   return current.close < current.open &&
          previous.close > previous.open &&
          current.open >= previous.close &&
          current.close <= previous.open;
}

bool BullishPinBar(Candle candle)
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

bool BearishPinBar(Candle candle)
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

bool BullishInsideBreakout(Candle current, Candle previous, Candle prior)
{
   bool inside = previous.high < prior.high && previous.low > prior.low;
   return inside && current.high > previous.high;
}

bool BearishInsideBreakout(Candle current, Candle previous, Candle prior)
{
   bool inside = previous.high < prior.high && previous.low > prior.low;
   return inside && current.low < previous.low;
}

bool BullTrend()
{
   double closePrice = iClose(_Symbol, InpTrendTimeframe, 1);
   double fast = iMA(_Symbol, InpTrendTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double slow = iMA(_Symbol, InpTrendTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   return closePrice > fast && fast > slow;
}

bool BearTrend()
{
   double closePrice = iClose(_Symbol, InpTrendTimeframe, 1);
   double fast = iMA(_Symbol, InpTrendTimeframe, InpFastEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   double slow = iMA(_Symbol, InpTrendTimeframe, InpSlowEMA, 0, MODE_EMA, PRICE_CLOSE, 1);
   return closePrice < fast && fast < slow;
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
   if(HasOpenPosition())
      return;
   Candle signal = ReadCandle(InpEntryTimeframe, 1);
   Candle previous = ReadCandle(InpEntryTimeframe, 2);
   Candle prior = ReadCandle(InpEntryTimeframe, 3);
   if(signal.time == 0 || previous.time == 0 || prior.time == 0)
      return;
   double atr = iATR(_Symbol, InpEntryTimeframe, InpATRPeriod, 1);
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
   bool bull = BullTrend();
   bool bear = BearTrend();
   if(buySignal && bull && !bear)
      OpenTrade(true, atr);
   else if(sellSignal && bear && !bull)
      OpenTrade(false, atr);
}

void ManageBreakEven()
{
   if(!InpBreakEvenEnabled)
      return;
   double tickSize = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   double tickValue = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
   if(tickSize <= 0.0 || tickValue <= 0.0)
      return;
   long stopsLevel = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDistance = stopsLevel * _Point;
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
      if(stopLoss <= 0.0 || volume <= 0.0)
         continue;
      double riskMoney = (MathAbs(entry - stopLoss) / tickSize) * tickValue * volume;
      if(riskMoney <= 0.0 || profit < riskMoney * InpBreakEvenR)
         continue;
      if(type == POSITION_TYPE_BUY)
      {
         if(stopLoss >= entry)
            continue;
         double closePrice = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         if(closePrice - entry < minDistance)
            continue;
      }
      else if(type == POSITION_TYPE_SELL)
      {
         if(stopLoss <= entry)
            continue;
         double closePrice = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         if(entry - closePrice < minDistance)
            continue;
      }
      else
         continue;
      if(!trade.PositionModify(ticket, NormalizePrice(entry), takeProfit))
         Print("Money Printer 1.0: break-even modification failed: ", trade.ResultRetcodeDescription());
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
         if(!trade.PositionClose(ticket))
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

int OnInit()
{
   if(InpRiskPercent <= 0.0 || InpRiskPercent > 10.0 ||
      InpATRPeriod < 1 || InpFastEMA < 1 || InpSlowEMA <= InpFastEMA ||
      InpStopATR <= 0.0 || InpRewardRisk < 1.0 ||
      InpMaxSpreadATR <= 0.0 || InpMaxDailyLossPercent < 0.0 ||
      InpMaxDailyLossPercent >= 100.0 || InpBreakEvenR <= 0.0)
      return INIT_PARAMETERS_INCORRECT;
   trade.SetExpertMagicNumber(InpMagicNumber);
   trade.SetDeviationInPoints(50);
   trade.SetTypeFillingBySymbol(_Symbol);
   LastEntryBarTime = iTime(_Symbol, InpEntryTimeframe, 0);
   DayStartEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   Print("Money Printer 1.0 initialized");
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   Print("Money Printer 1.0 removed");
}

void OnTick()
{
   UpdateDailyLoss();
   if(DailyHalted)
      return;
   ManageBreakEven();
   datetime entryBarTime = iTime(_Symbol, InpEntryTimeframe, 0);
   if(entryBarTime <= 0)
      return;
   if(entryBarTime != LastEntryBarTime)
   {
      LastEntryBarTime = entryBarTime;
      EvaluateEntry();
   }
}
