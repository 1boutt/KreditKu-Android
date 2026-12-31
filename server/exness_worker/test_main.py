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
