"""BBMA Oma Ally forward-test engine for XAUUSD.

Rules are explicit research interpretations, not a claim of canonical Oma Ally
rules. Published signals remain experimental and are tracked against live quotes.
"""
from __future__ import annotations
from dataclasses import dataclass
from math import sqrt
from statistics import mean
from typing import Iterable
import csv
import json

TIMEFRAMES = {"M15": 900, "H1": 3600, "H4": 14400}
MIN_BARS = 60
RULE_VERSION = "bbma-research-0.3"


@dataclass(frozen=True)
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


def validate_bars(bars: list[Candle], timeframe: str | None = None) -> None:
    previous = None
    seconds = TIMEFRAMES.get(timeframe) if timeframe else None
    for bar in bars:
        vals = (bar.open, bar.high, bar.low, bar.close)
        if not all(v > 0 for v in vals) or bar.high < max(bar.open, bar.close) or bar.low > min(bar.open, bar.close) or bar.high < bar.low:
            raise ValueError("Invalid OHLC candle")
        if previous is not None:
            if bar.timestamp <= previous:
                raise ValueError("Candle timestamps must be strictly increasing")
        previous = bar.timestamp


def sma_series(values: list[float], period: int) -> list[float | None]:
    out = [None] * len(values)
    for i in range(period - 1, len(values)):
        out[i] = mean(values[i - period + 1:i + 1])
    return out


def ema_series(values: list[float], period: int) -> list[float | None]:
    out = [None] * len(values)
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
    mid = sma_series(closes, 20)
    upper, lower = [None] * len(bars), [None] * len(bars)
    for i in range(19, len(bars)):
        w = closes[i - 19:i + 1]
        sd = sqrt(sum((x - mean(w)) ** 2 for x in w) / 20)
        upper[i], lower[i] = mid[i] + 2 * sd, mid[i] - 2 * sd
    e5h, e5l = ema_series(highs, 5), ema_series(lows, 5)
    e10h, e10l = ema_series(highs, 10), ema_series(lows, 10)
    ma50 = sma_series(closes, 50)
    tr = []
    for i, b in enumerate(bars):
        tr.append(b.high - b.low if i == 0 else max(
            b.high - b.low, abs(b.high - bars[i-1].close), abs(b.low - bars[i-1].close)))
    atr = sma_series(tr, 14)
    return {"upper": upper, "lower": lower, "middle": mid, "ma50": ma50,
            "ema5h": e5h, "ema5l": e5l, "ema10h": e10h, "ema10l": e10l, "atr": atr}


def _ready(ind: dict, i: int) -> bool:
    return all(ind[k][i] is not None for k in ("upper", "lower", "ma50", "ema5h", "ema5l", "ema10h", "ema10l", "atr"))


def trend_at(bars: list[Candle], ind: dict, i: int = -1) -> str:
    if i < 0:
        i += len(bars)
    if i < 0 or not _ready(ind, i):
        return "NEUTRAL"
    b = bars[i]
    bull = b.close > ind["ma50"][i] and ind["ema5l"][i] > ind["ema10h"][i]
    bear = b.close < ind["ma50"][i] and ind["ema5h"][i] < ind["ema10l"][i]
    return "BUY" if bull else "SELL" if bear else "NEUTRAL"


def trend_of(bars: list[Candle]) -> str | None:
    if len(bars) < MIN_BARS:
        return None
    return trend_at(bars, indicators(bars))


def _intersects(b: Candle, lo: float, hi: float) -> bool:
    return b.low <= hi and b.high >= lo


def _candidate(bars: list[Candle], timeframe: str, i: int, direction: str,
               setup: str, higher_trend: str | None, ind: dict) -> dict | None:
    b = bars[i]
    # Use only bars available at signal close. SL is beyond recent five-bar swing.
    recent = bars[max(0, i - 5):i + 1]
    atr = ind["atr"][i]
    buffer = max(atr * 0.15, b.close * 0.00005)
    if direction == "BUY":
        stop = min(x.low for x in recent) - buffer
        risk = b.close - stop
        targets = [b.close + risk * r for r in (1.0, 1.5, 2.0)]
    else:
        stop = max(x.high for x in recent) + buffer
        risk = stop - b.close
        targets = [b.close - risk * r for r in (1.0, 1.5, 2.0)]
    if risk <= 0 or risk > max(atr * 4.0, b.close * 0.01):
        return None
    if higher_trend and higher_trend != direction:
        return None
    return {
        "symbol": "XAUUSD", "timeframe": timeframe, "direction": direction,
        "setup": setup, "entry": round(b.close, 3), "stop_loss": round(stop, 3),
        "take_profits": [round(x, 3) for x in targets], "risk": round(risk, 5),
        "bar_timestamp": b.timestamp, "status": "RESEARCH_CANDIDATE",
        "rule_version": RULE_VERSION, "higher_timeframe_confirmation": higher_trend or "NOT_REQUIRED",
        "signal_bar": {
            "timestamp": b.timestamp, "open": round(b.open, 3),
            "high": round(b.high, 3), "low": round(b.low, 3),
            "close": round(b.close, 3), "ticks": b.ticks,
        },
        "indicator_snapshot": {
            "bollinger_upper": round(ind["upper"][i], 3),
            "bollinger_middle": round(ind["middle"][i], 3),
            "bollinger_lower": round(ind["lower"][i], 3),
            "ma50": round(ind["ma50"][i], 3),
            "ema5_high": round(ind["ema5h"][i], 3),
            "ema5_low": round(ind["ema5l"][i], 3),
            "ema10_high": round(ind["ema10h"][i], 3),
            "ema10_low": round(ind["ema10l"][i], 3),
            "atr14": round(atr, 3),
        },
        "publication_enabled": True,
    }


def evaluate_all(timeframe: str, bars: list[Candle], higher_trend: str | None = None) -> list[dict]:
    """Return all research candidates found at the latest closed candle only."""
    if timeframe not in TIMEFRAMES or len(bars) < MIN_BARS:
        return []
    validate_bars(bars, timeframe=None)
    ind = indicators(bars)
    i, b = len(bars) - 1, bars[-1]
    if not _ready(ind, i):
        return []
    p = bars[i - 1]
    upper, lower = ind["upper"][i], ind["lower"][i]
    e5h, e5l, e10h, e10l = (ind[k][i] for k in ("ema5h", "ema5l", "ema10h", "ema10l"))
    trend = trend_at(bars, ind, i)
    prev_trend = trend_at(bars, ind, i - 1)
    candidates = []

    # Extreme: price and fast EMA envelope stretch beyond Bollinger band.
    extreme_buy = b.low < lower and e5l < lower
    extreme_sell = b.high > upper and e5h > upper
    # MHV: after an extreme, price returns inside the band and fails to extend
    # the previous swing. This is a setup confirmation, not a blind reversal.
    mhv_buy = (p.low < ind["lower"][i-1] and b.low > p.low and b.close > b.open and b.close > lower)
    mhv_sell = (p.high > ind["upper"][i-1] and b.high < p.high and b.close < b.open and b.close < upper)

    # CSA/CSAK: close crosses EMA5 High/Low; CSAK additionally crosses EMA10 edge.
    csak_buy = p.close <= ind["ema5h"][i-1] and b.close > e5h and b.close > e10h
    csak_sell = p.close >= ind["ema5l"][i-1] and b.close < e5l and b.close < e10l
    csa_buy = p.close <= ind["ema5h"][i-1] and b.close > e5h
    csa_sell = p.close >= ind["ema5l"][i-1] and b.close < e5l

    # CSM: momentum candle closes outside BB while EMA5/10 envelope is also
    # beyond the band and price is on the correct side of MA50.
    csm_buy = b.close > upper and e5h > upper and e10h > upper and b.close > ind["ma50"][i] and b.close > b.open
    csm_sell = b.close < lower and e5l < lower and e10l < lower and b.close < ind["ma50"][i] and b.close < b.open

    # Reentry: pullback touches EMA5/10 ribbon and closes back with trend.
    zone_lo, zone_hi = min(e5l, e10l), max(e5h, e10h)
    reentry_buy = trend == "BUY" and _intersects(b, zone_lo, zone_hi) and b.close > b.open and b.close > e5h
    reentry_sell = trend == "SELL" and _intersects(b, zone_lo, zone_hi) and b.close < b.open and b.close < e5l

    # Diamond research interpretation: an Extreme is a WATCH condition only.
    # It must not become a trade by itself; a later MHV plus CSAK/CSM
    # confirmation is required before a candidate can be considered.
    diamond_buy = mhv_buy and (csak_buy or csm_buy)
    diamond_sell = mhv_sell and (csak_sell or csm_sell)

    checks = [
        ("DIAMOND", "BUY", diamond_buy and trend == "BUY"),
        ("DIAMOND", "SELL", diamond_sell and trend == "SELL"),
        ("MHV", "BUY", mhv_buy and trend == "BUY"),
        ("MHV", "SELL", mhv_sell and trend == "SELL"),
        ("CSAK", "BUY", csak_buy and trend == "BUY"),
        ("CSAK", "SELL", csak_sell and trend == "SELL"),
        ("CSA", "BUY", csa_buy and trend == "BUY"),
        ("CSA", "SELL", csa_sell and trend == "SELL"),
        ("CSM", "BUY", csm_buy and trend == "BUY"),
        ("CSM", "SELL", csm_sell and trend == "SELL"),
        ("REENTRY", "BUY", reentry_buy),
        ("REENTRY", "SELL", reentry_sell),
        ("MOMENTUM", "BUY", csm_buy),
        ("MOMENTUM", "SELL", csm_sell),
    ]
    seen = set()
    for setup, side, matched in checks:
        if not matched or (setup, side) in seen:
            continue
        seen.add((setup, side))
        item = _candidate(bars, timeframe, i, side, setup, higher_trend, ind)
        if item:
            candidates.append(item)
    # Extreme-only events are watch conditions and never become trade signals.
    if extreme_buy:
        candidates.append({"symbol":"XAUUSD","timeframe":timeframe,"direction":"WATCH_BUY",
                           "setup":"EXTREME","bar_timestamp":b.timestamp,
                           "status":"WATCH_ONLY","rule_version":RULE_VERSION,
                           "publication_enabled":False})
    if extreme_sell:
        candidates.append({"symbol":"XAUUSD","timeframe":timeframe,"direction":"WATCH_SELL",
                           "setup":"EXTREME","bar_timestamp":b.timestamp,
                           "status":"WATCH_ONLY","rule_version":RULE_VERSION,
                           "publication_enabled":False})
    return candidates


def evaluate(timeframe: str, bars: list[Candle], higher_trend: str | None = None) -> dict | None:
    candidates = [x for x in evaluate_all(timeframe, bars, higher_trend)
                  if x["status"] == "RESEARCH_CANDIDATE"]
    return candidates[0] if candidates else None


def load_csv(path: str, timeframe: str) -> list[Candle]:
    bars = []
    with open(path, newline="", encoding="utf-8-sig") as f:
        for row in csv.DictReader(f):
            stamp = row.get("timestamp") or row.get("time") or row.get("datetime")
            if stamp is None:
                raise ValueError("CSV requires timestamp/time/datetime column")
            try:
                ts = int(float(stamp))
            except ValueError:
                from datetime import datetime, timezone
                dt = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
                if dt.tzinfo is None:
                    dt = dt.replace(tzinfo=timezone.utc)
                ts = int(dt.timestamp())
            bars.append(Candle(ts, float(row["open"]), float(row["high"]),
                               float(row["low"]), float(row["close"]),
                               int(float(row.get("ticks") or 0))))
    # Weekend/session closures naturally create timestamp gaps.
    validate_bars(bars)
    return bars


def generate_candidates(timeframe: str, bars: list[Candle], higher_bars: dict[str, list[Candle]] | None = None) -> list[dict]:
    """Generate no-lookahead candidates; higher-TF context uses bars closed by signal time."""
    out = []
    higher_bars = higher_bars or {}
    for i in range(MIN_BARS, len(bars)):
        prefix = bars[:i+1]
        stamp = prefix[-1].timestamp
        higher_trend = None
        if timeframe == "M15":
            closed_at = stamp + TIMEFRAMES["M15"]
            h1 = [x for x in higher_bars.get("H1", []) if x.timestamp + TIMEFRAMES["H1"] <= closed_at]
            h4 = [x for x in higher_bars.get("H4", []) if x.timestamp + TIMEFRAMES["H4"] <= closed_at]
            if h1 and h4:
                t1, t4 = trend_of(h1), trend_of(h4)
                if t1 not in ("BUY", "SELL") or t1 != t4:
                    continue
                higher_trend = t1
        elif timeframe == "H1":
            closed_at = stamp + TIMEFRAMES["H1"]
            h4 = [x for x in higher_bars.get("H4", []) if x.timestamp + TIMEFRAMES["H4"] <= closed_at]
            if h4:
                higher_trend = trend_of(h4)
                if higher_trend not in ("BUY", "SELL"):
                    continue
        out.extend(evaluate_all(timeframe, prefix, higher_trend))
    return out


def backtest(candidates: Iterable[dict], future_bars: dict[int, list[Candle]],
             spread: float = 0.0, slippage: float = 0.0, max_holding_bars: int = 96) -> dict:
    """Conservative next-bar-open simulation. SL wins same-bar SL/TP ambiguity."""
    trades = []
    for s in candidates:
        if s.get("status") != "RESEARCH_CANDIDATE":
            continue
        future = future_bars.get(s["bar_timestamp"], [])
        if not future:
            continue
        side = s["direction"]
        entry = future[0].open + (spread / 2 + slippage if side == "BUY" else -spread / 2 - slippage)
        stop = s["stop_loss"]
        targets = s["take_profits"]
        risk = abs(entry - stop)
        if risk <= 0:
            continue
        result_r, exit_reason = None, "TIME_EXIT"
        for bar in future[:max_holding_bars]:
            if side == "BUY":
                hit_sl, hit_tp = bar.low <= stop, bar.high >= targets[0]
            else:
                hit_sl, hit_tp = bar.high >= stop, bar.low <= targets[0]
            if hit_sl:
                result_r, exit_reason = -1.0, "SL"
                break
            if hit_tp:
                result_r, exit_reason = abs(targets[0] - entry) / risk, "TP1"
                break
        if result_r is None:
            last = future[min(len(future), max_holding_bars)-1].close
            result_r = ((last-entry) if side == "BUY" else (entry-last)) / risk
        trades.append({"timestamp":s["bar_timestamp"],"setup":s["setup"],
                       "direction":side,"r":result_r,"exit":exit_reason})
    rs = [x["r"] for x in trades]
    wins = [x for x in rs if x > 0]
    losses = [x for x in rs if x < 0]
    gross_win, gross_loss = sum(wins), abs(sum(losses))
    equity, peak, max_dd = 0.0, 0.0, 0.0
    for r in rs:
        equity += r
        peak = max(peak, equity)
        max_dd = max(max_dd, peak - equity)
    pf = gross_win / gross_loss if gross_loss else (999.0 if gross_win else 0.0)
    expectancy = mean(rs) if rs else 0.0
    n = len(rs)
    passed = n >= 100 and expectancy > 0 and pf >= 1.2 and n and len(wins)/n >= 0.45
    return {"closed_trades":n,"wins":len(wins),"losses":len(losses),
            "win_rate":len(wins)/n if n else 0.0,"expectancy_r":expectancy,
            "profit_factor":pf,"max_drawdown_r":max_dd,
            "activation_eligible":bool(passed),"publication_enabled":False,
            "trades":trades,
            "gate_reason":"REQUIRES_WALK_FORWARD_AND_LIVE_PAPER_REVIEW" if passed else "INSUFFICIENT_OR_UNPROVEN_BACKTEST"}


def walk_forward(candidates: list[dict], bars: list[Candle], train_ratio: float = 0.6) -> dict:
    """Chronological 60/40 split. No random shuffling."""
    split = int(len(bars) * train_ratio)
    if split < 1 or split >= len(bars):
        raise ValueError("Invalid walk-forward split")
    train_end, test_start = bars[split-1].timestamp, bars[split].timestamp
    train_signals = [s for s in candidates if s["bar_timestamp"] < train_end]
    test_signals = [s for s in candidates if s["bar_timestamp"] >= test_start]
    def future_map(signals, end_index):
        result = {}
        for s in signals:
            idx = next((i for i,b in enumerate(bars) if b.timestamp == s["bar_timestamp"]), None)
            if idx is not None:
                result[s["bar_timestamp"]] = bars[idx+1:min(idx+97, end_index)]
        return result
    train = backtest(train_signals, future_map(train_signals, split))
    test = backtest(test_signals, future_map(test_signals, len(bars)))
    return {"train":{k:v for k,v in train.items() if k!="trades"},
            "out_of_sample":{k:v for k,v in test.items() if k!="trades"},
            "split_timestamp":test_start,"publication_enabled":False,
            "gate_reason":"OUT_OF_SAMPLE_REQUIRES_INDEPENDENT_REVIEW"}


def write_report(report: dict, path: str) -> None:
    with open(path, "w", encoding="utf-8") as f:
        json.dump(report, f, indent=2, allow_nan=False)
