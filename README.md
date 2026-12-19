# Money Printer 1.0

Money Printer 1.0 is an MQL5 Expert Advisor for MetaTrader 5. It combines a 15-minute trend filter with aggressive 5-minute candlestick entries.

## Strategy

- **Trend filter:** the last closed 15-minute candle must be above the 50 EMA with the 50 EMA above the 200 EMA for buy setups, or below both for sell setups.
- **Entry timeframe:** 5 minutes by default.
- **Signals:** bullish/bearish engulfing candles, pin bars, and inside-bar breakouts.
- **Aggressive execution:** a market order is sent after the signal candle closes, without waiting for an additional confirmation candle.
- **Stops:** 1.5 times the 5-minute ATR(14).
- **Target:** 2 times the initial risk.
- **Position sizing:** risks 1% of account equity per trade, adjusted for tick value, tick size, and broker volume limits.
- **Trade management:** moves the stop to break-even after 1R profit.
- **Safety controls:** allows one position per symbol and magic number, filters excessive spread, and halts trading for the rest of the day after a 3% equity loss.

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
| `InpTrendTimeframe` | `PERIOD_M15` | Higher-timeframe trend filter |
| `InpEntryTimeframe` | `PERIOD_M5` | Candlestick signal timeframe |
| `InpFastEMA` | `50` | Fast trend EMA |
| `InpSlowEMA` | `200` | Slow trend EMA |
| `InpRiskPercent` | `1.0` | Equity risked per trade |
| `InpStopATR` | `1.5` | Stop distance in ATR units |
| `InpRewardRisk` | `2.0` | Take-profit reward/risk ratio |
| `InpMaxDailyLossPercent` | `3.0` | Daily equity loss halt; set to `0` to disable |
| `InpBreakEvenEnabled` | `true` | Enables break-even stop management |
| `InpBreakEvenR` | `1.0` | Profit required before break-even |

## Verification

The repository includes static source checks that can be run with Python:

```bash
python3 -m unittest discover -s tests -v
```

These checks do not replace compiling in MetaEditor, Strategy Tester backtests, or demo-account validation. No live profit or loss outcome is guaranteed.

## Risk warning

Five-minute candlestick signals can be noisy, and aggressive entries can produce frequent losses. Test all inputs on historical data and a demo account, use appropriate position sizing, and never risk money you cannot afford to lose.
