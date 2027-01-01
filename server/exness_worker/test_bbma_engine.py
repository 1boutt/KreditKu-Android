from bbma_engine import (Candle, backtest, evaluate, evaluate_all, indicators,
                          load_csv, trend_of, validate_bars, walk_forward)
import pytest


def make_bars(n=100, start=0, base=2000.0, step=0.1):
    out=[]
    for i in range(n):
        p=base+i*step
        out.append(Candle(start+i*900,p,p+0.5,p-0.5,p+0.1,20))
    return out


def test_indicator_warmup():
    assert indicators(make_bars(10))["ma50"][-1] is None
    assert trend_of(make_bars(30)) is None


def test_timeframe_and_minimum_bars():
    bars=make_bars()
    assert evaluate("M5",bars) is None
    assert evaluate("M15",bars[:30]) is None


def test_ohlc_validation_rejects_bad_and_duplicate_bars():
    with pytest.raises(ValueError): validate_bars([Candle(1,10,9,8,10)])
    with pytest.raises(ValueError): validate_bars([Candle(1,10,11,9,10),Candle(1,10,11,9,10)])


def test_all_setup_labels_are_represented_in_engine():
    import inspect, bbma_engine
    src=inspect.getsource(bbma_engine.evaluate_all)
    for name in ("EXTREME","MHV","CSAK","CSA","CSM","DIAMOND","REENTRY","MOMENTUM"):
        assert name in src


def test_publication_always_disabled_for_empty_backtest():
    r=backtest([], {})
    assert r["publication_enabled"] is False
    assert r["activation_eligible"] is False
    assert r["closed_trades"] == 0


def test_backtest_uses_next_bar_open_and_stop_wins_ambiguous_bar():
    signal={"status":"RESEARCH_CANDIDATE","direction":"BUY","setup":"TEST",
            "bar_timestamp":100,"entry":100,"stop_loss":98,"take_profits":[102,103,104]}
    future={100:[Candle(200,100,103,97,101)]}
    r=backtest([signal],future)
    assert r["trades"][0]["exit"]=="SL"
    assert r["trades"][0]["r"]==-1


def test_walk_forward_is_chronological_and_disabled():
    bars=make_bars(120)
    r=walk_forward([],bars)
    assert r["split_timestamp"]==bars[72].timestamp
    assert r["publication_enabled"] is False


def test_candidate_is_marked_for_experimental_forward_test_publication():
    bars=make_bars(100)
    for tf in ("M15","H1","H4"):
        for candidate in evaluate_all(tf,bars):
            assert candidate["publication_enabled"] is True
            assert "signal_bar" in candidate
            assert "indicator_snapshot" in candidate
            assert candidate["status"] == "RESEARCH_CANDIDATE"
