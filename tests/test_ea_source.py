from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "MoneyPrinter.mq5").read_text(encoding="utf-8")


def code_only(source):
    output = []
    index = 0
    state = "code"
    while index < len(source):
        char = source[index]
        following = source[index + 1] if index + 1 < len(source) else ""
        if state == "code":
            if char == '"':
                state = "string"
                output.append(" ")
            elif char == "/" and following == "/":
                state = "line_comment"
                output.extend("  ")
                index += 1
            elif char == "/" and following == "*":
                state = "block_comment"
                output.extend("  ")
                index += 1
            else:
                output.append(char)
        elif state == "string":
            if char == "\\":
                output.append(" ")
                index += 1
                if index < len(source):
                    output.append(" ")
            elif char == '"':
                state = "code"
                output.append(" ")
            else:
                output.append("\n" if char == "\n" else " ")
        elif state == "line_comment":
            if char == "\n":
                state = "code"
                output.append("\n")
            else:
                output.append(" ")
        elif state == "block_comment":
            if char == "*" and following == "/":
                state = "code"
                output.extend("  ")
                index += 1
            else:
                output.append("\n" if char == "\n" else " ")
        index += 1
    return "".join(output)


def delimiters_are_balanced(source):
    stack = []
    pairs = {")": "(", "]": "[", "}": "{"}
    for char in code_only(source):
        if char in "([{":
            stack.append(char)
        elif char in pairs:
            if not stack or stack.pop() != pairs[char]:
                return False
    return not stack


class MoneyPrinterSourceTests(unittest.TestCase):
    def test_required_strategy_components(self):
        required = [
            "#property strict",
            "#include <Trade/Trade.mqh>",
            "input ENUM_TIMEFRAMES InpTrendTimeframe = PERIOD_M15;",
            "input ENUM_TIMEFRAMES InpEntryTimeframe = PERIOD_M5;",
            "BullishEngulfing",
            "BearishEngulfing",
            "BullishPinBar",
            "BearishPinBar",
            "BullishInsideBreakout",
            "BearishInsideBreakout",
            "iATR",
            "iRSI",
            "iMACD",
            "CopyBuffer",
            "IndicatorRelease",
            "const Candle &current",
            "CalculateLot",
            "TrendConfirmed",
            "ConfluenceConfirmed",
            "ManagePositions",
            "UpdateDailyLoss",
        ]
        for token in required:
            with self.subTest(token=token):
                self.assertIn(token, SOURCE)

    def test_risk_controls_are_present(self):
        required = [
            "ACCOUNT_EQUITY",
            "SYMBOL_TRADE_TICK_SIZE",
            "SYMBOL_TRADE_TICK_VALUE",
            "SYMBOL_VOLUME_STEP",
            "SYMBOL_TRADE_STOPS_LEVEL",
            "DailyHalted",
        ]
        for token in required:
            with self.subTest(token=token):
                self.assertIn(token, SOURCE)

    def test_advanced_management_components(self):
        required = [
            "InpUseTrailingStop",
            "InpUsePartialClose",
            "PositionModify",
            "PositionClosePartial",
            "ACCOUNT_MARGIN_MODE_RETAIL_HEDGING",
            "WithinTradingSession",
            "InpAvoidRollover",
        ]
        for token in required:
            with self.subTest(token=token):
                self.assertIn(token, SOURCE)

    def test_indicator_handles_and_references(self):
        required = [
            "CopyBuffer",
            "IndicatorRelease",
            "const Candle &current",
            "const Candle &previous",
            "const Candle &candle",
            "const Candle &prior",
        ]
        for token in required:
            with self.subTest(token=token):
                self.assertIn(token, SOURCE)
        for forbidden in ["MODE_MAIN", "MODE_SIGNAL", "PRICE_CLOSE, 1)"]:
            with self.subTest(forbidden=forbidden):
                self.assertNotIn(forbidden, SOURCE)

    def test_dashboard_components(self):
        required = [
            "InpDashboardEnabled",
            "InpDashboardRefreshSeconds",
            "UpdateDashboard",
            "UpdateHistoryStats",
            "UpdateOpenPositions",
            "UpdateEquityStats",
            "HistorySelect",
            "OnTimer",
            "Comment",
        ]
        for token in required:
            with self.subTest(token=token):
                self.assertIn(token, SOURCE)

    def test_delimiters_are_balanced(self):
        self.assertTrue(delimiters_are_balanced(SOURCE))

    def test_no_unfinished_markers(self):
        self.assertNotIn("TODO", SOURCE)
        self.assertNotIn("FIXME", SOURCE)


if __name__ == "__main__":
    unittest.main()
