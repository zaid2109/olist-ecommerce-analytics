"""Build olist.db from the nine Olist CSV files.

Usage:  python src/load_data.py [--raw data/raw] [--db olist.db]

The table definitions (types, keys, indexes) live in sql/00_schema.sql.
Indexes are created after the bulk insert, which is much faster.
"""
import argparse
import re
import sqlite3
import sys
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent

FILES = {
    "customers": "olist_customers_dataset.csv",
    "orders": "olist_orders_dataset.csv",
    "sellers": "olist_sellers_dataset.csv",
    "products": "olist_products_dataset.csv",
    "product_category_name_translation": "product_category_name_translation.csv",
    "order_items": "olist_order_items_dataset.csv",
    "order_payments": "olist_order_payments_dataset.csv",
    "order_reviews": "olist_order_reviews_dataset.csv",
    "geolocation": "olist_geolocation_dataset.csv",
}

DATE_COLS = {
    "orders": [
        "order_purchase_timestamp", "order_approved_at",
        "order_delivered_carrier_date", "order_delivered_customer_date",
        "order_estimated_delivery_date",
    ],
    "order_items": ["shipping_limit_date"],
    "order_reviews": ["review_creation_date", "review_answer_timestamp"],
}

# Zip prefixes are identifiers, not numbers: keep leading zeros.
STRING_COLS = {
    "customers": ["customer_zip_code_prefix"],
    "sellers": ["seller_zip_code_prefix"],
    "geolocation": ["geolocation_zip_code_prefix"],
}


def split_schema(sql: str):
    """Return (create_table_statements, create_index_statements)."""
    statements = [s.strip() for s in re.sub(r"--[^\n]*", "", sql).split(";") if s.strip()]
    tables = [s for s in statements if s.upper().startswith("CREATE TABLE")]
    indexes = [s for s in statements if s.upper().startswith("CREATE INDEX")]
    return tables, indexes


def read_csv(raw: Path, table: str) -> pd.DataFrame:
    df = pd.read_csv(raw / FILES[table], dtype={c: "string" for c in STRING_COLS.get(table, [])})
    for col in DATE_COLS.get(table, []):
        df[col] = pd.to_datetime(df[col], errors="coerce").dt.strftime("%Y-%m-%d %H:%M:%S")
    return df


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", default=str(ROOT / "data" / "raw"))
    ap.add_argument("--db", default=str(ROOT / "olist.db"))
    args = ap.parse_args()
    raw, db = Path(args.raw), Path(args.db)

    missing = [f for f in FILES.values() if not (raw / f).exists()]
    if missing:
        print("Missing CSV files in", raw, ":", *missing, sep="\n  ")
        return 1

    if db.exists():
        db.unlink()
    tables, indexes = split_schema((ROOT / "sql" / "00_schema.sql").read_text(encoding="utf-8"))

    con = sqlite3.connect(db)
    for stmt in tables:
        con.execute(stmt)

    data = {t: read_csv(raw, t) for t in FILES}

    # Products: rename misspelled columns, apply the category translation.
    translation = data["product_category_name_translation"]
    products = data["products"].rename(columns={
        "product_name_lenght": "product_name_length",
        "product_description_lenght": "product_description_length",
    })
    products = products.merge(translation, on="product_category_name", how="left")
    products["category_en"] = (
        products["product_category_name_english"]
        .fillna(products["product_category_name"])
        .fillna("unknown")
    )
    untranslated = products.loc[
        products["product_category_name"].notna() & products["product_category_name_english"].isna(),
        "product_category_name",
    ].unique()
    if len(untranslated):
        print("Categories with no English translation (Portuguese name kept):", ", ".join(untranslated))
    products = products.drop(columns=["product_category_name_english"])
    data["products"] = products

    for table in FILES:
        df = data[table]
        cols = [r[1] for r in con.execute(f"PRAGMA table_info({table})")]
        df = df[cols]
        df.to_sql(table, con, if_exists="append", index=False, chunksize=50_000)
        print(f"loaded {table:<36}{len(df):>10,} rows")

    for stmt in indexes:
        con.execute(stmt)
    con.commit()

    fk = con.execute("PRAGMA foreign_key_check").fetchall()
    print("foreign key violations:", len(fk))
    con.execute("ANALYZE")
    con.close()
    print("created", db)
    return 0


if __name__ == "__main__":
    sys.exit(main())
