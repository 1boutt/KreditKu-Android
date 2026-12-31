"""Offline BBMA backtest CLI. Usage: python backtest_bbma.py M15 data.csv report.json"""
import sys
from bbma_engine import load_csv, generate_candidates, walk_forward

def main():
    if len(sys.argv) != 4:
        raise SystemExit("Usage: python backtest_bbma.py <M15|H1|H4> <ohlc.csv> <report.json>")
    tf, source, target = sys.argv[1:]
    bars = load_csv(source, tf)
    candidates = generate_candidates(tf, bars)
    report = {"symbol":"XAUUSD","timeframe":tf,"bars":len(bars),
              "candidate_count":len(candidates),
              "validation":walk_forward(candidates, bars),
              "note":"Research only; historical results do not guarantee future performance."}
    from bbma_engine import write_report
    write_report(report, target)
    print(f"Wrote {target}; candidates={len(candidates)}; publication_enabled=false")

if __name__ == "__main__":
    main()
