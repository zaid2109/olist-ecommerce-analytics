"""Run a .sql file against olist.db and print every result set.

Usage:  python src/run_queries.py sql/01_data_quality.sql [--db olist.db] [--rows 40]

Statements are separated by semicolons. Each statement is printed with the
comment block that precedes it, so the output reads like a report.
Statements that return no rows (CREATE VIEW, DROP VIEW, ...) are executed silently.
"""
import argparse
import sqlite3
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent


def split_statements(sql: str):
    """Split on ';' using sqlite3.complete_statement so quoted/commented ';' are safe."""
    buf = ""
    for line in sql.splitlines(keepends=True):
        buf += line
        if sqlite3.complete_statement(buf):
            yield buf.strip()
            buf = ""
    if buf.strip():
        yield buf.strip()


def header_of(stmt: str) -> str:
    lines = []
    for line in stmt.splitlines():
        if line.strip().startswith("--"):
            lines.append(line.strip().lstrip("-").strip())
        elif line.strip():
            break
    return " | ".join(l for l in lines if l and not set(l) <= {"=", "-"})[:160]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("sql_file")
    ap.add_argument("--db", default=str(ROOT / "olist.db"))
    ap.add_argument("--rows", type=int, default=40, help="max rows printed per result")
    args = ap.parse_args()

    con = sqlite3.connect(args.db)
    pd.set_option("display.width", 200)
    pd.set_option("display.max_columns", 40)
    n = 0
    for stmt in split_statements(Path(args.sql_file).read_text(encoding="utf-8")):
        body = "\n".join(l for l in stmt.splitlines() if not l.strip().startswith("--")).strip().rstrip(";")
        if not body:
            continue
        cur = con.execute(stmt)
        if cur.description is None:
            continue
        n += 1
        cols = [d[0] for d in cur.description]
        rows = cur.fetchall()
        print(f"\n[{n}] {header_of(stmt)}")
        df = pd.DataFrame(rows, columns=cols)
        print(df.head(args.rows).to_string(index=False))
        if len(df) > args.rows:
            print(f"... {len(df) - args.rows} more rows ({len(df)} total)")
    con.commit()
    con.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
