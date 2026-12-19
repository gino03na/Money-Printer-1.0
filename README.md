# Money Printer 1.0

Money Printer 1.0 is an MQL5 Expert Advisor for MetaTrader 5. It combines higher-timeframe trend analysis with aggressive 5-minute candlestick entries, confluence filters, and active trade management.

## Strategy

- **Trend filter:** the last closed 15-minute candle must be above the 50 EMA with the 50 EMA above the 200 EMA for buy setups, or below both for sell setups.
- **Higher-timeframe confirmation:** optional 1-hour EMA trend confirmation is enabled by default.
- **Entry timeframe:** 5 minutes by default.
- **Signals:** bullish/bearish engulfing candles, pin bars, and inside-bar breakouts.
- **Confluence:** optional RSI(14), MACD(12,26,9), and ATR-volatility filters are enabled by default.
- **Aggressive execution:** a market order is sent after the signal candle closes, without waiting for an additional confirmation candle.
- **Stops:** 1.5 times the 5-minute ATR(14).
- **Target:** 2 times the initial risk.
- **Position sizing:** risks 1% of account equity per trade, adjusted for tick value, tick size, and broker volume limits.
- **Trade management:** break-even after 1R profit, an ATR trailing stop after 1.5R profit, and optional partial profit taking.
- **Safety controls:** allows one position per symbol and magic number, filters excessive spread, and halts trading for the rest of the day after a 3% equity loss.
- **Session controls:** optional trading-hours filter and configurable broker-rollover blackout.

## Installation

1. Open MetaEditor and create a new Expert Advisor named `MoneyPrinter`.
2. Replace its contents with `MoneyPrinter.mq5` and compile it.
3. Attach the compiled EA to a MetaTrader 5 chart.
4. Enable **Algo Trading** and confirm that the EA is allowed to trade.
5. Start with the Strategy Tester and a demo account before using a live account.

The EA uses the timeframe inputs rather than depending on the chart timeframe, but a 5-minute chart is recommended for monitoring.

## Main inputs

| Input | Default | Purpose |
|---|---:|---|
| `InpTrendTimeframe` | `PERIOD_M15` | Primary trend filter |
| `InpEntryTimeframe` | `PERIOD_M5` | Candlestick signal timeframe |
| `InpUseHigherTimeframe` | `true` | Enables 1-hour trend confirmation |
| `InpHigherTimeframe` | `PERIOD_H1` | Higher-timeframe confirmation chart |
| `InpUseRSI` | `true` | Enables RSI confluence |
| `InpRSIThreshold` | `50.0` | RSI must be above this for buys and below it for sells |
| `InpUseMACD` | `true` | Enables MACD main/signal confluence |
| `InpUseATRFilter` | `true` | Filters trades by ATR as a percentage of price |
| `InpMinATRPercent` | `0.01` | Minimum ATR volatility |
| `InpMaxATRPercent` | `1.0` | Maximum ATR volatility |
| `InpRiskPercent` | `1.0` | Equity risked per trade |
| `InpStopATR` | `1.5` | Stop distance in ATR units |
| `InpRewardRisk` | `2.0` | Take-profit reward/risk ratio |
| `InpBreakEvenEnabled` | `true` | Enables break-even stop management |
| `InpBreakEvenR` | `1.0` | Profit required before break-even |
| `InpUseTrailingStop` | `true` | Enables ATR trailing stops |
| `InpTrailStartR` | `1.5` | Profit required before trailing starts |
| `InpTrailDistanceATR` | `1.0` | Trailing distance in ATR units |
| `InpUsePartialClose` | `false` | Enables partial profit taking on hedging accounts |
| `InpPartialCloseR` | `1.0` | Profit required before partial close |
| `InpPartialClosePercent` | `50.0` | Position percentage to close partially |
| `InpUseSessionFilter` | `false` | Restricts entries to a daily hours window |
| `InpAvoidRollover` | `true` | Blocks entries around broker rollover |
| `InpMaxDailyLossPercent` | `3.0` | Daily equity loss halt; set to `0` to disable |
| `InpDashboardEnabled` | `true` | Enables the on-chart dashboard |
| `InpDashboardRefreshSeconds` | `30` | Dashboard refresh interval |

Partial closing uses `PositionClosePartial`, which MQL5 supports for hedging accounts. It is disabled by default and does not run on netting accounts. Session and rollover controls use broker server time and do not read an economic calendar.

## On-chart dashboard

The EA displays an on-chart dashboard using MQL5 `Comment()`. It shows trading status, account equity, EA closed profit, deal win rate, session maximum drawdown, open positions, and the last five closed deals for the current symbol and magic number. The dashboard refreshes every 30 seconds by default and is cleared when the EA is removed. Press **Ctrl+B** in MetaTrader 5 to toggle chart comments.

## Verification

The repository includes static source checks that can be run with Python:

```bash
python3 -m unittest discover -s tests -v
```

These checks do not replace compiling in MetaEditor, Strategy Tester backtests, or demo-account validation. No live profit or loss outcome is guaranteed.

## Risk warning

Five-minute candlestick signals can be noisy, and aggressive entries can produce frequent losses. Adding more filters can reduce trade frequency without improving expectancy. Test all inputs on historical data and a demo account, use appropriate position sizing, and never risk money you cannot afford to lose.
