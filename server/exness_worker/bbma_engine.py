"""Conservative, test-first BBMA Oma Ally signal research engine.

This module emits RESEARCH CANDIDATES only. It never publishes to the member API.
A strategy must pass walk-forward validation before a separate activation switch
may be implemented. Prices are supplied by the Exness worker as closed OHLC bars.
"""
from __future__ import annotations

from dataclasses import dataclass, asdict
from math import sqrt
from statistics import mean
from typing import Iterable

TIMEFRAMES = {"M15": 900, "H1": 3600, "H4": 14400}
MIN_BARS = 60


@dataclass
class Candle:
    timestamp: int
    open: float
    high: float
    low: float
    close: float
    ticks: int = 0

    @classmethod
    def from_worker(cls, value: dict) -> "Candle":
        return cls(int(value["start"]), float(value["open"]), float(value["high"]),
                   float(value["low"]), float(value["close"]), int(value.get("ticks", 0)))


def sma(values: list[float], period: int) -> float | None:
    return mean(values[-period:]) if len(values) >= period else None


def ema_series(values: list[float], period: int) -> list[float | None]:
    out: list[float | None] = [None] * len(values)
    if len(values) < period:
        return out
    current = mean(values[:period])
    out[period - 1] = current
    alpha = 2.0 / (period + 1)
    for i in range(period, len(values)):
        current = values[i] * alpha + current * (1 - alpha)
        out[i] = current
    return out


def indicators(bars: list[Candle]) -> dict:
    closes = [b.close for b in bars]
    highs = [b.high for b in bars]
    lows = [b.low for b in bars]
    mid = sma(closes, 20)
    sd = None
    if len(closes) >= 20 and mid is not None:
        window = closes[-20:]
        sd = sqrt(sum((x - mean(window)) ** 2 for x in window) / 20)
    e5h, e5l = ema_series(highs, 5), ema_series(lows, 5)
    e10h, e10l = ema_series(highs, 10), ema_series(lows, 10)
    return {
        "upper": mid + 2 * sd if mid is not None and sd is not None else None,
        "lower": mid - 2 * sd if mid is not None and sd is not None else None,
        "middle": mid, "ma50": sma(closes, 50),
        "ema5h": e5h[-1], "ema5l": e5l[-1],
        "ema10h": e10h[-1], "ema10l": e10l[-1],
        "prev_ema5h": e5h[-2], "prev_ema5l": e5l[-2],
        "prev_ema10h": e10h[-2], "prev_ema10l": e10l[-2],
    }


def trend_of(bars: list[Candle]) -> str | None:
    if len(bars) < MIN_BARS:
        return None
    ind = indicators(bars)
    last = bars[-1]
    if ind["ma50"] is None:
        return None
    if last.close > ind["ma50"] and ind["ema5l"] > ind["ema10h"]:
        return "BUY"
    if last.close < ind["ma50"] and ind["ema5h"] < ind["ema10l"]:
        return "SELL"
    return "NEUTRAL"


def _zone_touched(bar: Candle, low: float, high: float) -> bool:
    return bar.low <= high and bar.high >= low


def evaluate(timeframe: str, bars: list[Candle], higher_trend: str | None = None) -> dict | None:
    """Return one candidate at the latest fully closed candle; no execution/publication."""
    if timeframe not in TIMEFRAMES or len(bars) < MIN_BARS:
        return None
    ind = indicators(bars)
    b, prev = bars[-1], bars[-2]
    required = ("upper", "lower", "ma50", "ema5h", "ema5l", "ema10h", "ema10l")
    if any(ind[k] is None for k in required):
        return None

    direction = None
    setup = None
    # BBMA Reentry: established MA50/EMA trend, pullback into EMA5-EMA10
    # ribbon, then close back in the trend direction.
    bullish = b.close > ind["ma50"] and ind["ema5l"] > ind["ema10h"]
    bearish = b.close < ind["ma50"] and ind["ema5h"] < ind["ema10l"]
    zone_low = min(ind["ema5l"], ind["ema10l"])
    zone_high = max(ind["ema5h"], ind["ema10h"])
    if bullish and _zone_touched(b, zone_low, zone_high) and b.close > b.open and b.close > ind["ema5h"]:
        direction, setup = "BUY", "REENTRY"
    elif bearish and _zone_touched(b, zone_low, zone_high) and b.close < b.open and b.close < ind["ema5l"]:
        direction, setup = "SELL", "REENTRY"

    # BBMA Momentum: decisive close outside Bollinger with MA50 and ribbon aligned.
    if direction is None and bullish and b.close > ind["upper"] and b.close > b.open:
        direction, setup = "BUY", "MOMENTUM"
    elif direction is None and bearish and b.close < ind["lower"] and b.close < b.open:
        direction, setup = "SELL", "MOMENTUM"

    # Extreme is deliberately a watch/setup label, not a reversal trade by itself.
    # MHV/CSA/CSAK/CSM are recorded as research context only until formal rule review.
    if direction is None:
        if b.high > ind["upper"] and b.close < ind["upper"]:
            setup = "EXTREME_WATCH_SELL"
        elif b.low < ind["lower"] and b.close > ind["lower"]:
            setup = "EXTREME_WATCH_BUY"
        return None

    # Multi-timeframe confirmation: lower TF must agree with the higher trend.
    if higher_trend and higher_trend != direction:
        return None

    recent = bars[-6:-1]
    if direction == "BUY":
        swing = min(x.low for x in recent)
        risk = b.close - swing
        if risk <= 0:
            return None
        stop = swing
        targets = [b.close + risk * r for r in (1.0, 1.5, 2.0)]
    else:
        swing = max(x.high for x in recent)
        risk = swing - b.close
        if risk <= 0:
            return None
        stop = swing
        targets = [b.close - risk * r for r in (1.0, 1.5, 2.0)]

    return {
        "symbol": "XAUUSD", "timeframe": timeframe, "direction": direction,
        "setup": setup, "entry": round(b.close, 3), "stop_loss": round(stop, 3),
        "take_profits": [round(x, 3) for x in targets],
        "bar_timestamp": b.timestamp, "status": "RESEARCH_CANDIDATE",
        "rule_version": "bbma-research-0.1",
        "higher_timeframe_confirmation": higher_trend or "NOT_REQUIRED",
    }


def backtest(candidates: Iterable[dict], future_bars: dict[int, list[Candle]]) -> dict:
    """Conservative single-position outcome check; stop wins ties within one OHLC bar."""
    trades = []
    for signal in candidates:
        bars = future_bars.get(signal["bar_timestamp"], [])
        side = signal["direction"]
        entry, stop, tp = signal["entry"], signal["stop_loss"], signal["take_profits"][0]
        outcome = None
        for bar in bars:
            hit_sl = bar.low <= stop if side == "BUY" else bar.high >= stop
            hit_tp = bar.high >= tp if side == "BUY" else bar.low <= tp
            if hit_sl:
                outcome = -1.0
                break
            if hit_tp:
                outcome = 1.0
                break
        if outcome is not None:
            trades.append(outcome)
    wins = sum(1 for x in trades if x > 0)
    losses = sum(1 for x in trades if x < 0)
    gross_profit, gross_loss = float(wins), float(losses)
    expectancy = mean(trades) if trades else 0.0
    profit_factor = gross_profit / gross_loss if gross_loss else (float("inf") if wins else 0.0)
    # Publication gate is intentionally strict and defaults to OFF.
    passed = (len(trades) >= 100 and expectancy > 0 and profit_factor >= 1.2
              and wins / len(trades) >= 0.45)
    return {
        "closed_trades": len(trades), "wins": wins, "losses": losses,
        "win_rate": wins / len(trades) if trades else 0.0,
        "expectancy_r": expectancy, "profit_factor": profit_factor,
        "activation_eligible": passed,
        "publication_enabled": False,
        "gate_reason": "INSUFFICIENT_OR_UNPROVEN_BACKTEST" if not passed else "REQUIRES_WALK_FORWARD_AND_LIVE_PAPER_REVIEW",
    }
