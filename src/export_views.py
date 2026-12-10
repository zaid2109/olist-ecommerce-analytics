"""Write every Power BI view to data/exports/<view>.csv.

Usage:  python src/export_views.py [--db olist.db] [--out data/exports]

Run sql/06_views_for_powerbi.sql first (python src/run_queries.py sql/06_views_for_powerbi.sql);
this script runs it automatically if the views are missing.
Dates are already YYYY-MM-DD text in the views; numeric columns are written without index.
"""
import argparse
import sqlite3
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent

VIEWS = [
    "vw_orders_fact",
    "vw_order_items_fact",
    "vw_monthly_kpis",
    "vw_customer_rfm",
    "vw_cohort_retention",
    "vw_seller_scorecard",
    "vw_delivery_by_state",
]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--db", default=str(ROOT / "olist.db"))
    ap.add_argument("--out", default=str(ROOT / "data" / "exports"))
    args = ap.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(args.db)

    existing = {r[0] for r in con.execute("SELECT name FROM sqlite_master WHERE type = 'view'")}
    if not set(VIEWS) <= existing:
        con.executescript((ROOT / "sql" / "06_views_for_powerbi.sql").read_text(encoding="utf-8"))
        con.commit()

    for view in VIEWS:
        # convert_dtypes keeps integer columns that contain NULLs as integers (no "0.0" in the CSV)
        df = pd.read_sql_query(f"SELECT * FROM {view}", con).convert_dtypes()
        path = out / f"{view}.csv"
        df.to_csv(path, index=False, encoding="utf-8", lineterminator="\n")
        size_mb = path.stat().st_size / 1_048_576
        print(f"{view:<24}{len(df):>9,} rows  {size_mb:6.2f} MB  -> {path.relative_to(ROOT)}")
        if size_mb >= 25:
            print(f"  warning: {path.name} is over 25 MB; do not commit it")
    con.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
