# Olist Sales Analytics & Revenue Forecasting
![Forecast Chart](outputs/forecast_results.png)
End-to-end data science project on the [Olist Brazilian E-Commerce dataset](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) — 99,440 real orders across 2016–2018.

The goal was to understand what drives revenue on the platform, analyse customer and seller behaviour through SQL, and build a forecasting model for the next 6 months.

**Stack: Python · SQL Server · scikit-learn · pandas · matplotlib**

---

## Project structure

```
olist-sales-forecasting/
├── data/
│   └── olist_*.csv                   ← raw Kaggle CSVs (not committed to git)
├── sql/
│   ├── setup.sql                     ← builds all tables in SQL Server (run first)
│   └── analysis_sqlserver.sql        ← 10 analytical queries
├── src/
│   ├── etl.py                        ← reads CSVs, cleans data, feeds forecast.py
│   └── forecast.py                   ← feature engineering + ML models + chart
├── outputs/
│   ├── forecast_results.png          ← model comparison chart
│   ├── model_metrics.csv             ← MAE / RMSE / MAPE / R² per model
│   ├── feature_importance.csv        ← feature scores
│   └── forecast_6months.csv          ← predicted revenue Sep 2018 – Feb 2019
└── README.md
```

---

## How to run

### Part 1 — SQL Analysis (SQL Server)

**Step 1:** Download the Olist dataset from [Kaggle](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce)

**Step 2:** Open SQL Server Management Studio (SSMS) and create the database:
```sql
CREATE DATABASE olist_sales;
```

**Step 3:** Import all 7 CSV files using SSMS Import Wizard
Right click `olist_sales` → Tasks → Import Flat File

| CSV file | Table name |
|---|---|
| olist_orders_dataset.csv | orders |
| olist_order_items_dataset.csv | order_items |
| olist_order_payments_dataset.csv | payments |
| olist_customers_dataset.csv | customers |
| olist_sellers_dataset.csv | sellers |
| olist_products_dataset.csv | products |
| product_category_name_translation.csv | category_translation |

Import settings:
- First Row Has Headers: YES
- Allow Nulls: YES on all columns
- Primary key: first column only
- For `order_items` and `payments`: NO primary key (multiple rows per order)

**Step 4:** Run `sql/setup.sql` in SSMS — this builds `master_orders` and `monthly_revenue`

**Step 5:** Run queries from `sql/analysis_sqlserver.sql` one by one

---

### Part 2 — Forecasting (Python)

**Step 1:** Install dependencies
```
pip install pandas numpy scikit-learn matplotlib
```

**Step 2:** Put all Olist CSV files in the `data/` folder

**Step 3:** Run ETL — cleans and prepares the data
```
python src/etl.py
```

**Step 4:** Run forecasting models
```
python src/forecast.py
```

Results go to `outputs/`.

---

## What each file does

**`sql/setup.sql`**
Builds the two main analysis tables from the raw imported CSVs. Fully commented — explains every SQL Server command used (FORMAT, DATEDIFF, SELECT INTO, LAG, IIF) and why each one was chosen.

**`sql/analysis_sqlserver.sql`**
10 analytical queries written for SQL Server. Each query has a comment explaining the technique used and the actual business insight from the data.

**`src/etl.py`**
Reads all 8 raw CSV files, engineers features (delivery days, late delivery flag, purchase month), joins everything into one clean master table, and builds a monthly revenue summary. Handles real data quality issues — removes two anomaly months from 2016, collapses multi-row payment and review records to one row per order, translates product categories from Portuguese to English.

**`src/forecast.py`**
Engineers time-series features (lag terms, rolling averages, time index), trains and compares three models on a proper time-based train/test split, then generates a 6-month iterative forecast. All output saved to `outputs/`.

---

## SQL analysis — 10 queries

| # | Query | Key technique |
|---|---|---|
| 1 | Monthly revenue trend | LAG() window function for MoM growth |
| 2 | Revenue by state (top 10) | Multi-table JOIN + SUM() OVER() for % share |
| 3 | Top product categories | GROUP BY on engineered column |
| 4 | Payment method breakdown | CAST to FLOAT for accurate AVG |
| 5 | Delivery performance | AVG of 0/1 flag for late % |
| 6 | Review score distribution | Window SUM for % without subquery |
| 7 | Late delivery vs review scores | IIF() binary grouping |
| 8 | Top 20 sellers | JOIN across order_items and sellers |
| 9 | Repeat purchase rate | CTE + CASE bucketing |
| 10 | Rolling 3 and 6 month averages | ROWS BETWEEN window frame |

---

## Key findings

**Revenue grew from R$46K (Oct 2016) to R$1.15M (Nov 2017)** — a 24x increase in 13 months, driven almost entirely by new customer acquisition rather than repeat purchases.

**São Paulo drives 37.4% of all revenue** — the top 3 states (SP, RJ, MG) account for 62.5% of total revenue. Growth outside these states is the biggest geographic opportunity.

**health_beauty is the #1 category** at R$1.41M, ahead of watches_gifts (R$1.26M) and bed_bath_table (R$1.24M). Electronics not in the top 5 — unexpected for an e-commerce platform.

**Late deliveries cut review scores nearly in half** — on-time orders average 4.30 stars; late orders average 2.57. Out of 95,831 delivered orders, 7,660 (8.0%) were late. The strongest operational finding in the dataset.

**96.9% of customers buy only once** — only 3.1% of customers ever place a second order. Olist is almost entirely acquisition-driven with almost no retention — meaning lifetime value equals the first purchase value.

**Credit card dominates at 75.8%** of orders with an average of 3.5 installments. High installment count reflects Brazilian consumer credit norms — a key pricing and affordability signal.

---

## Forecasting results

**Data:** 20 clean months (Jan 2017 – Aug 2018). 17 usable rows after lag feature warmup.
Train: 13 months (Apr 2017 – Apr 2018). Test: 4 months (May 2018 – Aug 2018).

| Model | MAE | MAPE | R² |
|---|---|---|---|
| Linear Regression | R$113,786 | 11.3% | -6.65 |
| **Ridge (alpha=50)** | **R$48,107** | **4.6%** | **0.13** |
| Random Forest | R$56,429 | 5.3% | -0.49 |

Ridge performed best. Linear Regression had a negative R² — meaning it performed worse than simply predicting the mean every month. This happened because the revenue growth trend in training data stopped in the test period (revenue plateaued from mid-2018). Ridge's regularisation helped it generalise better.

A strict time-based split was used throughout — no random splits — to avoid data leakage. You cannot use future months to train a model that predicts the past.

**6-month forecast (Ridge, retrained on full dataset):**

| Month | Forecast |
|---|---|
| Sep 2018 | R$895,636 |
| Oct 2018 | R$892,098 |
| Nov 2018 | R$891,961 |
| Dec 2018 | R$901,183 |
| Jan 2019 | R$905,458 |
| Feb 2019 | R$910,013 |

The forecast shows a plateau around R$890K–R$910K, reflecting the actual plateau visible in mid-2018 data. Confidence band: ±15%. Treat as directional — 17 data points is small for time-series ML.

---

## Things I would do with more data

- Seasonal decomposition — need at least 2–3 full years for reliable seasonality
- SARIMA or Prophet — better suited for monthly time-series than linear models
- Cohort analysis — track retention by the month customers first ordered
- Seller churn model — which sellers are at risk of leaving the platform?
- CLV modelling — limited now by 97% one-time purchase rate
- Geographic expansion analysis — which underserved states have growth potential?

---

## Tech stack

Python 3 · pandas · scikit-learn · matplotlib · Microsoft SQL Server

---

## Dataset

Olist Store, [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce), Kaggle.
License: CC BY-NC-SA 4.0
