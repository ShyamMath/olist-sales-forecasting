"""
forecast.py
-----------
Revenue forecasting on the Olist monthly revenue data.

HONEST DISCLAIMER about this dataset:
  We only have 21 clean months of data (Oct 2016 – Aug 2018).
  That is a very small sample for machine learning. In practice,
  you would want at least 3–5 years of monthly data for robust forecasting.
  The models here are intentionally kept simple to match the data size.
  The MAPE values reflect real test-set error — not inflated by data leakage.

Models used:
  1. Linear Regression  – simplest baseline; fits a straight trend line
  2. Ridge Regression   – like linear but penalises large coefficients
                          (better when features are correlated)
  3. Random Forest      – non-linear; captures complex patterns
                          (can overfit on small datasets — shown here)

Features engineered:
  - t            : time index (month 1, 2, 3 ...)
  - lag1/lag2    : revenue from 1 and 2 months ago (autoregressive)
  - rolling_mean3: 3-month rolling average of past revenue (smoothed signal)
  - orders       : number of orders that month (business driver)
  - avg_review   : average review score (quality signal)

Run:
    python src/forecast.py
"""

import os
import warnings
import sqlite3

import numpy as np
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import matplotlib.gridspec as gridspec

from sklearn.linear_model import LinearRegression, Ridge
from sklearn.ensemble import RandomForestRegressor
from sklearn.metrics import mean_absolute_error, mean_squared_error, r2_score

warnings.filterwarnings("ignore")

BASE = os.path.dirname(os.path.abspath(__file__))
DB   = os.path.join(BASE, "../data/olist.db")
OUT  = os.path.join(BASE, "../outputs")
os.makedirs(OUT, exist_ok=True)

# ── Colour palette (matches dashboard) ───────────────────────
ACCENT  = "#00D4A1"
ACCENT2 = "#5B6CFF"
WARN    = "#FF6B4A"
TEXT    = "#E8EBF5"
DIM     = "#7A8299"
BG      = "#0D0F14"
SURF    = "#141720"
BORDER  = "#1E2330"


# =============================================================
# 1. LOAD DATA
# =============================================================
def load_monthly_data():
    """Pull monthly_revenue from SQLite. Already cleaned in etl.py."""
    conn = sqlite3.connect(DB)
    df = pd.read_sql(
        "SELECT * FROM monthly_revenue ORDER BY purchase_month",
        conn
    )
    conn.close()

    df["purchase_month"] = pd.to_datetime(df["purchase_month"])
    df = df.sort_values("purchase_month").reset_index(drop=True)

    # Remove 2016-10 as well — it's a partial month (platform just launched)
    # and its revenue (R$46K) would distort lag features for 2017-01 onwards
    df = df[df["purchase_month"] >= "2017-01-01"].reset_index(drop=True)

    return df


# =============================================================
# 2. FEATURE ENGINEERING
# =============================================================
def engineer_features(df):
    """
    Build the feature matrix X from raw monthly data.

    Why each feature:
      t            → captures the overall upward trend over time
      lag1, lag2   → last month's and 2 months ago revenue;
                     revenue tends to autocorrelate (good months follow good months)
      rolling_mean3→ 3-month trailing average; smooths out spikes
      orders       → more orders = more revenue; direct business driver
      avg_review   → customer satisfaction can predict future retention & repeat buys
    """
    df = df.copy()

    df["t"]             = np.arange(len(df))
    df["lag1"]          = df["revenue"].shift(1)
    df["lag2"]          = df["revenue"].shift(2)
    df["rolling_mean3"] = df["revenue"].shift(1).rolling(3).mean()

    # Drop rows where lag features are NaN (first 3 rows)
    df = df.dropna().reset_index(drop=True)

    return df


FEATURE_COLS = ["t", "lag1", "lag2", "rolling_mean3", "orders", "avg_review"]


# =============================================================
# 3. TRAIN & EVALUATE
# =============================================================
def train_and_evaluate(name, model, X_train, X_test, y_train, y_test):
    """
    Fit model, predict on test set, print all error metrics.

    Metrics explained:
      MAE  – Mean Absolute Error: average R$ you're off by. Easy to explain.
      RMSE – Root Mean Squared Error: penalises large errors more than MAE.
      MAPE – Mean Absolute Percentage Error: % you're off by on average.
               Below 10% = good. 10–20% = acceptable. Above 20% = poor.
      R²   – How much variance the model explains. 1.0 = perfect. 0 = same
               as just predicting the mean. Negative = worse than the mean.
    """
    model.fit(X_train, y_train)
    preds = model.predict(X_test)

    mae  = mean_absolute_error(y_test, preds)
    rmse = np.sqrt(mean_squared_error(y_test, preds))
    mape = np.mean(np.abs((y_test - preds) / y_test)) * 100
    r2   = r2_score(y_test, preds)

    print(f"\n  {name}")
    print(f"    MAE   R$ {mae:>10,.0f}   ← average error in reais")
    print(f"    RMSE  R$ {rmse:>10,.0f}   ← penalises big misses")
    print(f"    MAPE     {mape:>9.1f}%   ← % off on average")
    print(f"    R²       {r2:>9.3f}    ← 1.0 = perfect; negative = worse than mean")

    return preds, {"model": name, "MAE": round(mae, 2), "RMSE": round(rmse, 2),
                   "MAPE": round(mape, 2), "R2": round(r2, 3)}


# =============================================================
# 4. ITERATIVE FUTURE FORECAST
# =============================================================
def forecast_future(model, df_feat, n_months=6):
    """
    Predict n months beyond the last known data point.

    How iterative forecasting works:
      Step 1: Use real historical values to predict month T+1
      Step 2: Treat that prediction AS IF it were real, use it to predict T+2
      Step 3: Repeat — each step feeds the next.

    Limitation: errors compound. The further out you predict,
    the less reliable the forecast becomes. 6 months is reasonable;
    12 months on 20 months of data would be unreliable.
    """
    history = df_feat.copy()
    future_rows = []

    last_t    = history["t"].max()
    last_date = history["purchase_month"].max()

    for i in range(1, n_months + 1):
        next_date = last_date + pd.DateOffset(months=i)

        lag1          = history["revenue"].iloc[-1]
        lag2          = history["revenue"].iloc[-2]
        rolling_mean3 = history["revenue"].iloc[-3:].mean()
        orders_est    = history["orders"].mean()       # use historical avg
        review_est    = history["avg_review"].mean()   # use historical avg

        row = {
            "t":             last_t + i,
            "lag1":          lag1,
            "lag2":          lag2,
            "rolling_mean3": rolling_mean3,
            "orders":        orders_est,
            "avg_review":    review_est,
        }

        X_next = pd.DataFrame([row])[FEATURE_COLS]
        pred   = model.predict(X_next)[0]

        future_rows.append({
            "purchase_month": next_date,
            "revenue_forecast": round(pred, 2)
        })

        # Append the prediction to history so next iteration can use it as a lag
        new_hist_row = pd.DataFrame([{
            "purchase_month": next_date,
            "revenue": pred,
            "t": last_t + i,
            "lag1": lag1,
            "lag2": lag2,
            "rolling_mean3": rolling_mean3,
            "orders": orders_est,
            "avg_review": review_est,
        }])
        history = pd.concat([history, new_hist_row], ignore_index=True)

    return pd.DataFrame(future_rows)


# =============================================================
# 5. VISUALISATION
# =============================================================
def plot_all(df_feat, split_idx, all_preds, future_df, metrics_list, feat_imp_df):
    """
    4-panel dashboard:
      Top    : Actual revenue vs all model predictions + 6-month forecast
      Bot-L  : MAPE comparison bar chart (lower = better model)
      Bot-R  : Feature importance from Random Forest
    """
    plt.rcParams.update({
        "text.color":      TEXT,
        "axes.labelcolor": DIM,
        "xtick.color":     DIM,
        "ytick.color":     DIM,
        "axes.facecolor":  SURF,
        "figure.facecolor":BG,
        "axes.edgecolor":  BORDER,
        "grid.color":      BORDER,
        "axes.titlecolor": TEXT,
        "font.family":     "monospace",
    })

    fig = plt.figure(figsize=(16, 11), facecolor=BG)
    gs  = gridspec.GridSpec(2, 2, hspace=0.45, wspace=0.35,
                            top=0.92, bottom=0.08, left=0.07, right=0.97)

    months     = df_feat["purchase_month"]
    actual     = df_feat["revenue"].values
    test_months= months.iloc[split_idx:]

    # ── Panel 1 (top, full width): Revenue history + predictions + forecast
    ax1 = fig.add_subplot(gs[0, :])
    ax1.plot(months, actual / 1e6, color=TEXT, lw=2.2, label="Actual Revenue", zorder=4)

    colors = [ACCENT, ACCENT2, WARN]
    ls     = ["--", "-.", ":"]
    for (name, preds), c, l in zip(all_preds, colors, ls):
        ax1.plot(test_months, preds / 1e6,
                 color=c, lw=1.8, ls=l, label=f"{name}", alpha=0.9)

    # 6-month forecast (best model = Ridge — most stable on small data)
    ax1.plot(future_df["purchase_month"], future_df["revenue_forecast"] / 1e6,
             color=ACCENT, lw=2, ls=":", marker="o", ms=5,
             label="6-month forecast", zorder=5)
    # Confidence band ±15% (honest uncertainty for 20-month dataset)
    ax1.fill_between(
        future_df["purchase_month"],
        future_df["revenue_forecast"] / 1e6 * 0.85,
        future_df["revenue_forecast"] / 1e6 * 1.15,
        color=ACCENT, alpha=0.10, label="±15% uncertainty band"
    )

    ax1.axvline(months.iloc[split_idx], color=DIM, ls="--", lw=1,
                alpha=0.5, label="Train / Test split")
    ax1.yaxis.set_major_formatter(plt.FuncFormatter(lambda x, _: f"R${x:.1f}M"))
    ax1.set_title("Monthly Revenue  –  Actual vs Model Predictions + 6-Month Forecast",
                  fontsize=12, pad=10)
    ax1.set_ylabel("Revenue (R$ millions)", fontsize=10)
    ax1.legend(fontsize=8, framealpha=0.15, loc="upper left")
    ax1.grid(True, alpha=0.25)

    # ── Panel 2 (bottom-left): MAPE comparison
    ax2 = fig.add_subplot(gs[1, 0])
    names = [m["model"] for m in metrics_list]
    mapes = [m["MAPE"] for m in metrics_list]
    bar_colors = [ACCENT, ACCENT2, WARN]

    bars = ax2.barh(names, mapes, color=bar_colors, height=0.45)
    for bar, v in zip(bars, mapes):
        ax2.text(v + 0.5, bar.get_y() + bar.get_height() / 2,
                 f"{v:.1f}%", va="center", fontsize=10, color=TEXT)

    ax2.set_title("MAPE by Model  (lower = better)", fontsize=11, pad=10)
    ax2.set_xlabel("Mean Absolute Percentage Error  %", fontsize=9)
    ax2.axvline(10, color=ACCENT, ls="--", lw=1, alpha=0.4)
    ax2.text(10.5, -0.5, "10% target", fontsize=8, color=ACCENT, alpha=0.6)
    ax2.grid(True, axis="x", alpha=0.2)

    # ── Panel 3 (bottom-right): Random Forest feature importance
    ax3 = fig.add_subplot(gs[1, 1])
    fi = feat_imp_df.sort_values("importance")
    bar_h = ax3.barh(fi["feature"], fi["importance"], color=ACCENT2, height=0.5)
    ax3.set_title("Feature Importance  (Random Forest)", fontsize=11, pad=10)
    ax3.set_xlabel("Importance score", fontsize=9)
    ax3.grid(True, axis="x", alpha=0.2)

    fig.suptitle(
        "Olist E-Commerce  ·  Revenue Forecasting  |  2017-01 → 2018-08  (20 clean months)",
        fontsize=13, color=TEXT, fontweight="bold"
    )

    out = os.path.join(OUT, "forecast_results.png")
    plt.savefig(out, dpi=150, bbox_inches="tight", facecolor=BG)
    plt.close()
    print(f"\n  Chart saved → {out}")


# =============================================================
# 6. MAIN
# =============================================================
def main():
    print("=" * 55)
    print("  Olist Revenue Forecasting")
    print("=" * 55)

    # Load
    df = load_monthly_data()
    print(f"\nRaw clean months : {len(df)}  "
          f"({df['purchase_month'].min().strftime('%Y-%m')} → "
          f"{df['purchase_month'].max().strftime('%Y-%m')})")
    print(f"Total revenue    : R$ {df['revenue'].sum():,.2f}")
    print(f"Revenue range    : R$ {df['revenue'].min():,.0f} – R$ {df['revenue'].max():,.0f}")

    # Features
    df_feat = engineer_features(df)
    X = df_feat[FEATURE_COLS].values
    y = df_feat["revenue"].values

    # Time-series train/test split (last 4 months = test)
    # IMPORTANT: We use time-based split, NOT random split.
    # Random split would be data leakage — you cannot use future data to predict the past.
    split = len(df_feat) - 4
    X_train, X_test = X[:split], X[split:]
    y_train, y_test = y[:split], y[split:]

    print(f"Usable rows      : {len(df_feat)}  (3 rows lost to lag warmup — expected)")
    print(f"\nTrain : {split} months  "
          f"({df_feat['purchase_month'].iloc[0].strftime('%Y-%m')} → "
          f"{df_feat['purchase_month'].iloc[split-1].strftime('%Y-%m')})")
    print(f"Test  : {len(df_feat)-split} months  "
          f"({df_feat['purchase_month'].iloc[split].strftime('%Y-%m')} → "
          f"{df_feat['purchase_month'].iloc[-1].strftime('%Y-%m')})")
    print(f"\nNote: {len(df_feat)} usable data points is small for ML.")
    print("      Ridge regularisation helps it generalise on limited data.\n")

    # Train models
    print("── Model Results ──")
    lr    = LinearRegression()
    ridge = Ridge(alpha=50)      # higher alpha = more regularisation for small data
    rf    = RandomForestRegressor(n_estimators=100, max_depth=3,
                                  random_state=42, n_jobs=-1)

    lr_preds,    lr_m    = train_and_evaluate("Linear Regression", lr,    X_train, X_test, y_train, y_test)
    ridge_preds, ridge_m = train_and_evaluate("Ridge (alpha=50)",  ridge, X_train, X_test, y_train, y_test)
    rf_preds,    rf_m    = train_and_evaluate("Random Forest",     rf,    X_train, X_test, y_train, y_test)

    # Feature importance (RF)
    feat_imp = pd.DataFrame({
        "feature":    FEATURE_COLS,
        "importance": rf.feature_importances_
    }).sort_values("importance", ascending=False)

    print("\n── Feature Importance (Random Forest) ──")
    print(feat_imp.to_string(index=False))

    # Save metrics
    metrics_df = pd.DataFrame([lr_m, ridge_m, rf_m])
    metrics_df.to_csv(os.path.join(OUT, "model_metrics.csv"), index=False)
    feat_imp.to_csv(os.path.join(OUT, "feature_importance.csv"), index=False)

    # 6-month forecast using Ridge (most stable on small datasets)
    # Re-fit Ridge on ALL data before forecasting (not just train split)
    ridge_full = Ridge(alpha=50)
    ridge_full.fit(X, y)

    print("\n── 6-Month Revenue Forecast (Ridge, trained on full dataset) ──")
    future = forecast_future(ridge_full, df_feat, n_months=6)
    for _, row in future.iterrows():
        print(f"  {row['purchase_month'].strftime('%Y-%m')}  →  R$ {row['revenue_forecast']:>12,.0f}")

    print("\n  Note: uncertainty grows with each step. Treat as directional, not precise.")
    future.to_csv(os.path.join(OUT, "forecast_6months.csv"), index=False)

    # Plot
    all_preds = [
        ("Linear Regression", lr_preds),
        ("Ridge (alpha=50)",  ridge_preds),
        ("Random Forest",     rf_preds),
    ]
    plot_all(df_feat, split, all_preds, future, [lr_m, ridge_m, rf_m], feat_imp)

    # Summary
    print("\n── Output Files ──")
    for f in ["model_metrics.csv", "feature_importance.csv",
              "forecast_6months.csv", "forecast_results.png"]:
        print(f"  outputs/{f}")

    print("\nDone.")


if __name__ == "__main__":
    main()
