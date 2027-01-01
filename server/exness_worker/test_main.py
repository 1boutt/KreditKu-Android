import base64
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

sys.path.insert(0, str(Path(__file__).resolve().parent))
import main


def test_candle_aggregation_closes_m15_and_preserves_ohlc():
    agg = main.CandleAggregator()
    agg.add(2000.0, datetime.fromtimestamp(899, timezone.utc))
    agg.add(2005.0, datetime.fromtimestamp(899, timezone.utc))
    closed = agg.add(1998.0, datetime.fromtimestamp(900, timezone.utc))
    m15 = [c for tf, c in closed if tf == "M15"]
    assert len(m15) == 1
    assert m15[0] == {
        "start": 0, "open": 2000.0, "high": 2005.0,
        "low": 2000.0, "close": 2005.0, "ticks": 2,
    }


def test_late_tick_does_not_roll_candle_back_or_change_current_ohlc():
    agg = main.CandleAggregator()
    agg.add(2000.0, datetime.fromtimestamp(900, timezone.utc))
    closed = agg.add(1990.0, datetime.fromtimestamp(899, timezone.utc))
    assert closed == []
    assert agg.current["M15"]["start"] == 900
    assert agg.current["M15"]["close"] == 2000.0


def test_find_tick_accepts_explicit_symbol_and_midpoint():
    tick = main.find_tick({
        "data": {
            "symbol": "XAUUSD", "bid": "2650.10", "ask": "2650.30",
            "timestamp": 1735689600000,
        }
    })
    assert tick is not None
    assert tick[0] == pytest.approx(2650.10)
    assert tick[1] == pytest.approx(2650.30)
    assert tick[2].tzinfo == timezone.utc


@pytest.mark.parametrize("message", [
    None,
    {"symbol": "EURUSD", "bid": 1.1, "ask": 1.2},
    {"symbol": "XAUUSD", "bid": 0, "ask": 1},
    {"symbol": "XAUUSD", "bid": 2, "ask": 1},
])
def test_find_tick_rejects_invalid_or_other_instrument(message):
    assert main.find_tick(message) is None


def test_signing_headers_are_verifiable(monkeypatch):
    private = Ed25519PrivateKey.generate()
    raw = private.private_bytes(
        serialization.Encoding.Raw,
        serialization.PrivateFormat.Raw,
        serialization.NoEncryption(),
    )
    public = private.public_key().public_bytes(
        serialization.Encoding.Raw, serialization.PublicFormat.Raw
    )
    monkeypatch.setenv("EXN_API_KEY", "test-key-id")
    monkeypatch.setenv("EXN_ACCOUNT_ID", "123456")
    monkeypatch.setenv("EXN_DISCOVERY_BASE_URL", "https://gateway.example")
    monkeypatch.setenv("EXN_PRIVATE_KEY", (raw + public).hex())
    monkeypatch.setattr(main.time, "time", lambda: 1735689600.0)
    client = main.ExnessReadOnly()
    headers = client.headers("/v1/test")
    payload = base64.urlsafe_b64decode(headers["EXN-DATA"] + "==")
    private.public_key().verify(
        base64.urlsafe_b64decode(headers["EXN-SIGN"] + "=="), payload
    )
    decoded = json.loads(payload)
    assert decoded["api_key"] == "test-key-id"
    assert decoded["path"] == "/v1/test"
    assert decoded["method"] == "GET"


def test_gateway_must_be_https_origin():
    assert main.https_origin("https://gateway.example/") == "https://gateway.example"
    with pytest.raises(ValueError):
        main.https_origin("http://gateway.example")
    with pytest.raises(ValueError):
        main.https_origin("https://gateway.example/path")


def test_parse_historical_candles_uses_bid_ask_midpoint_and_closed_bars():
    now = datetime.fromtimestamp(1800, timezone.utc)
    payload = {
        "candles": [
            {
                "time": "1970-01-01T00:00:00+00:00",
                "bid": {"open": 2000, "high": 2004, "low": 1998, "close": 2002},
                "ask": {"open": 2002, "high": 2006, "low": 2000, "close": 2004},
                "volume": 12,
            },
            {
                "time": "1970-01-01T00:30:00+00:00",
                "bid": {"open": 2002, "high": 2005, "low": 2001, "close": 2004},
                "ask": {"open": 2004, "high": 2007, "low": 2003, "close": 2006},
                "volume": 8,
            },
        ]
    }
    candles = main.parse_historical_candles(payload, "M15", now=now)
    assert len(candles) == 1
    assert candles[0] == {
        "start": 0, "open": 2001.0, "high": 2005.0,
        "low": 1999.0, "close": 2003.0, "ticks": 12,
    }


def test_historical_candle_request_signs_exact_query_path(monkeypatch):
    monkeypatch.setenv("EXN_API_KEY", "test-key-id")
    monkeypatch.setenv("EXN_ACCOUNT_ID", "123456")
    monkeypatch.setenv("EXN_DISCOVERY_BASE_URL", "https://gateway.example")
    private = Ed25519PrivateKey.generate()
    raw = private.private_bytes(
        serialization.Encoding.Raw,
        serialization.PrivateFormat.Raw,
        serialization.NoEncryption(),
    )
    public = private.public_key().public_bytes(
        serialization.Encoding.Raw, serialization.PublicFormat.Raw
    )
    monkeypatch.setenv("EXN_PRIVATE_KEY", (raw + public).hex())
    client = main.ExnessReadOnly()
    client.access_point = "https://access.example"
    captured = {}
    monkeypatch.setattr(client, "get", lambda host, path: captured.update(host=host, path=path) or {"candles": []})
    client.candle_history("H1", count=120)
    assert captured["host"] == "https://access.example"
    assert captured["path"].startswith("/v1/market-data/accounts/123456/candles?")
    assert "instrument=XAUUSD" in captured["path"]
    assert "price_type=both" in captured["path"]
    assert "timeframe=H1" in captured["path"]
    assert "count=120" in captured["path"]


def test_h4_is_enabled_for_higher_timeframe_confirmation():
    assert main.TIMEFRAMES["H4"] == 14400
    now = datetime.fromtimestamp(14400 * 3, timezone.utc)
    payload = {"candles": [{
        "time": "1970-01-01T00:00:00+00:00",
        "bid": {"open": 2000, "high": 2004, "low": 1998, "close": 2002},
        "ask": {"open": 2002, "high": 2006, "low": 2000, "close": 2004},
        "volume": 12,
    }]}
    assert len(main.parse_historical_candles(payload, "H4", now=now)) == 1


def test_background_backfill_does_not_block_live_tick_loop():
    import threading

    entered = threading.Event()
    release = threading.Event()

    class SlowExness:
        max_candles_per_request = 1000

        def candle_history(self, timeframe, count=120, from_epoch=None, to_epoch=None):
            entered.set()
            release.wait(timeout=2)
            assert from_epoch is not None and to_epoch is not None
            assert from_epoch < to_epoch
            return {"candles": []}

    class NullDb:
        def save_candle(self, timeframe, candle):
            raise AssertionError("empty fixture should not write candles")

    history = {tf: __import__("collections").deque(maxlen=600) for tf in main.TIMEFRAMES}
    thread = main.start_backfill_background(SlowExness(), NullDb(), history)
    assert entered.wait(timeout=1)
    assert thread.is_alive()
    # The caller has already returned while historical HTTP work remains blocked.
    release.set()
    thread.join(timeout=8)
    assert not thread.is_alive()
