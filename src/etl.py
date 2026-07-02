"""
etl.py
------
Loads and cleans the Olist Brazilian E-Commerce dataset into a SQLite database.

What this script does step by step:
  1. Reads all 8 raw CSV files
  2. Parses date columns properly
  3. Engineers useful features (delivery days, late flag, time fields)
  4. Joins everything into one master_orders table
  5. Builds a clean monthly_revenue summary table
  6. Writes all tables to data/olist.db

Run:
    python src/etl.py
"""

import os
import sqlite3
import pandas as pd
import numpy as np

# Paths
BASE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.join(BASE, "../data")
DB   = os.path.join(DATA, "olist.db")


def load_raw_csvs():
    """Read all 8 CSV files into dataframes."""
    print("Step 1: Reading CSVs...")

    date_cols_orders = [
        "order_purchase_timestamp", "order_approved_at",
        "order_delivered_carrier_date", "order_delivered_customer_date",
        "order_estimated_delivery_date"
    ]

    orders    = pd.read_csv(f"{DATA}/olist_orders_dataset.csv",
                            parse_dates=date_cols_orders)
    items     = pd.read_csv(f"{DATA}/olist_order_items_dataset.csv",
                            parse_dates=["shipping_limit_date"])
    payments  = pd.read_csv(f"{DATA}/olist_order_payments_dataset.csv")
    customers = pd.read_csv(f"{DATA}/olist_customers_dataset.csv")
    reviews   = pd.read_csv(f"{DATA}/olist_order_reviews_dataset.csv",
                            parse_dates=["review_creation_date", "review_answer_timestamp"])
    products  = pd.read_csv(f"{DATA}/olist_products_dataset.csv")
    sellers   = pd.read_csv(f"{DATA}/olist_sellers_dataset.csv")
    cats      = pd.read_csv(f"{DATA}/product_category_name_translation.csv")

    return orders, items, payments, customers, reviews, products, sellers, cats


def engineer_order_features(orders):
    """
    Add useful columns to the orders table.

    - delivery_days: how long from purchase to delivery
    - late_delivery:  1 if it arrived after the estimated date, else 0
    - purchase_year / purchase_month / purchase_dow: time breakdowns
    """
    print("Step 2: Engineering order features...")
    df = orders.copy()

    # How many days did delivery take?
    df["delivery_days"] = (
        df["order_delivered_customer_date"] - df["order_purchase_timestamp"]
    ).dt.days

    # Was it late? (1 = yes, 0 = no)
    df["late_delivery"] = (
        df["order_delivered_customer_date"] > df["order_estimated_delivery_date"]
    ).astype("Int64")   # Int64 supports NaN (for undelivered orders)

    # Time breakdown columns
    df["purchase_year"]  = df["order_purchase_timestamp"].dt.year
    df["purchase_month"] = df["order_purchase_timestamp"].dt.to_period("M").astype(str)
    df["purchase_dow"]   = df["order_purchase_timestamp"].dt.day_name()

    return df


def build_master_table(orders, items, payments, customers, reviews, products, sellers, cats):
    """
    Join all tables into one wide master_orders table.
    Each row = one order.
    """
    print("Step 3: Building master table...")

    # --- Aggregate payments per order ---
    # Some orders have multiple payment rows (e.g. credit card + voucher)
    pay_agg = (
        payments
        .groupby("order_id")
        .agg(
            total_payment    = ("payment_value", "sum"),
            num_installments = ("payment_installments", "max"),
            payment_type     = ("payment_type", "first")   # primary payment method
        )
        .reset_index()
    )

    # --- Aggregate items per order ---
    # An order can have multiple products
    item_agg = (
        items
        .groupby("order_id")
        .agg(
            num_items     = ("order_item_id", "max"),   # max item_id = item count
            total_price   = ("price", "sum"),
            total_freight = ("freight_value", "sum")
        )
        .reset_index()
    )

    # --- Get best review score per order ---
    rev_agg = (
        reviews
        .groupby("order_id")
        .agg(review_score=("review_score", "max"))
        .reset_index()
    )

    # --- Translate product categories to English ---
    products_en = products.merge(cats, on="product_category_name", how="left")

    # --- Get the top (most common) product category per order ---
    items_with_cat = items.merge(
        products_en[["product_id", "product_category_name_english"]],
        on="product_id", how="left"
    )

    def safe_mode(x):
        """Return the most frequent value; handles ties and NaNs."""
        m = x.dropna().mode()
        return m.iloc[0] if len(m) > 0 else None

    top_cat = (
        items_with_cat
        .groupby("order_id")["product_category_name_english"]
        .agg(safe_mode)
        .reset_index()
        .rename(columns={"product_category_name_english": "top_category"})
    )

    # --- Join everything together ---
    master = (
        orders
        .merge(customers[["customer_id", "customer_unique_id", "customer_state"]],
               on="customer_id", how="left")
        .merge(pay_agg,  on="order_id", how="left")
        .merge(item_agg, on="order_id", how="left")
        .merge(rev_agg,  on="order_id", how="left")
        .merge(top_cat,  on="order_id", how="left")
    )

    # Drop rows with no payment info (unprocessed orders)
    master = master.dropna(subset=["total_payment"])

    return master


def build_monthly_revenue(master):
    """
    Summarise revenue, orders, and key metrics by calendar month.

    Only uses 'delivered' orders so cancelled/unavailable don't inflate numbers.
    Removes two anomaly months:
      - 2016-09: only 3 test orders placed during platform launch
      - 2016-12: a single R$19 order — clearly incomplete data
    Those months would distort MoM growth calculations by thousands of percent.
    """
    print("Step 4: Building monthly revenue table...")

    delivered = master[master["order_status"] == "delivered"].copy()

    monthly = (
        delivered
        .groupby("purchase_month")
        .agg(
            revenue          = ("total_payment",  "sum"),
            orders           = ("order_id",        "nunique"),
            customers        = ("customer_unique_id", "nunique"),
            avg_order_value  = ("total_payment",  "mean"),
            avg_review       = ("review_score",   "mean"),
            late_deliveries  = ("late_delivery",  "sum")
        )
        .reset_index()
        .sort_values("purchase_month")
    )

    # Remove known anomaly months
    anomalies = ["2016-09", "2016-12"]
    monthly = monthly[~monthly["purchase_month"].isin(anomalies)].reset_index(drop=True)

    # Month-over-month revenue growth %
    monthly["mom_growth_pct"] = monthly["revenue"].pct_change() * 100

    return monthly


def write_to_sqlite(tables: dict):
    """Write all dataframes to the SQLite database."""
    print("\nStep 5: Writing to SQLite...")
    conn = sqlite3.connect(DB)

    for table_name, df in tables.items():
        # Convert datetime columns to strings (SQLite has no datetime type)
        df = df.copy()
        for col in df.select_dtypes(include=["datetime64[ns]"]).columns:
            df[col] = df[col].astype(str)
        # Int64 (nullable int) -> regular int/float for SQLite
        for col in df.select_dtypes(include=["Int64"]).columns:
            df[col] = df[col].astype(float)

        df.to_sql(table_name, conn, if_exists="replace", index=False)
        print(f"  ✓  {table_name:<25} {len(df):>7,} rows")

    conn.close()
    print(f"\n  Database saved → {DB}")


if __name__ == "__main__":
    print("=" * 50)
    print("  Olist ETL Pipeline")
    print("=" * 50 + "\n")

    orders, items, payments, customers, reviews, products, sellers, cats = load_raw_csvs()
    orders  = engineer_order_features(orders)
    master  = build_master_table(orders, items, payments, customers, reviews, products, sellers, cats)
    monthly = build_monthly_revenue(master)

    write_to_sqlite({
        "orders":          orders,
        "order_items":     items,
        "payments":        payments,
        "customers":       customers,
        "reviews":         reviews,
        "products":        products,
        "sellers":         sellers,
        "master_orders":   master,
        "monthly_revenue": monthly,
    })

    print("\nETL complete.")
    print(f"  Total orders processed : {len(master):,}")
    print(f"  Clean monthly periods  : {len(monthly)}")
    print(f"  Date range             : {monthly['purchase_month'].min()} → {monthly['purchase_month'].max()}")
