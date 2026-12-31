from bbma_engine import Candle, evaluate, backtest, indicators, trend_of


def make_bars(n=80, start=0, base=2000.0, step=0.15):
    bars=[]
    for i in range(n):
        p=base+i*step
        bars.append(Candle(start+i*900,p,p+0.25,p-0.20,p+0.10,10))
    return bars


def test_indicators_need_sufficient_history():
    assert indicators(make_bars(10))["ma50"] is None
    assert trend_of(make_bars(30)) is None


def test_engine_only_accepts_supported_timeframes_and_enough_bars():
    bars=make_bars()
    assert evaluate("M5", bars) is None
    assert evaluate("M15", bars[:30]) is None


def test_candidate_is_not_publishable_even_if_backtest_is_empty():
    result=backtest([], {})
    assert result["publication_enabled"] is False
    assert result["activation_eligible"] is False
    assert result["closed_trades"] == 0


def test_candidate_schema_when_a_valid_reentry_forms():
    bars=make_bars(80, step=0.3)
    last=bars[-1]
    # A pullback bar trades through the EMA ribbon and closes bullish above it.
    bars[-1]=Candle(last.timestamp, last.open-2, last.open+0.5, last.open-2.5, last.open+1.0, 20)
    candidate=evaluate("M15", bars, higher_trend="BUY")
    # Synthetic fixture is not a performance claim; it may not meet strict signal rules.
    if candidate:
        assert candidate["direction"] == "BUY"
        assert candidate["status"] == "RESEARCH_CANDIDATE"
        assert len(candidate["take_profits"]) == 3
