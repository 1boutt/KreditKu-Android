"""Three-timeframe offline BBMA backtest.
Usage: python backtest_bbma.py xauusd_m15.csv xauusd_h1.csv xauusd_h4.csv report.json
"""
import sys
from bbma_engine import load_csv, generate_candidates, walk_forward, write_report

def main():
    if len(sys.argv) != 5:
        raise SystemExit("Usage: python backtest_bbma.py <M15.csv> <H1.csv> <H4.csv> <report.json>")
    m15_path, h1_path, h4_path, target = sys.argv[1:]
    data = {
        "M15": load_csv(m15_path, "M15"),
        "H1": load_csv(h1_path, "H1"),
        "H4": load_csv(h4_path, "H4"),
    }
    reports = {}
    for tf in ("H4", "H1", "M15"):
        higher = {"H1": data["H1"], "H4": data["H4"]}
        candidates = generate_candidates(tf, data[tf], higher)
        reports[tf] = {
            "bars": len(data[tf]),
            "candidate_count": len(candidates),
            "validation": walk_forward(candidates, data[tf]),
        }
    report = {
        "symbol": "XAUUSD", "rule_version": "bbma-research-0.2",
        "timeframes": reports, "publication_enabled": False,
        "note": "Research only. Historical performance does not guarantee future results.",
    }
    write_report(report, target)
    print(f"Wrote {target}; M15/H1/H4 processed; publication_enabled=false")

if __name__ == "__main__":
    main()
