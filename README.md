# Olist Sales Analytics & Revenue Forecasting

![Revenue Forecast](outputs/forecast_results.png)

End-to-end data analytics and machine learning project on the **Olist Brazilian E-Commerce Dataset** (99,440 real orders, 2016–2018).

This project combines **SQL analytics** and **time-series forecasting** to uncover business insights, analyse customer and seller behaviour, and predict the next six months of revenue.

**Tech Stack:** Python • SQL Server • pandas • NumPy • scikit-learn • matplotlib

---

## Project Workflow

```
Raw CSV Files
      │
      ▼
SQL Server Database
      │
      ▼
Exploratory SQL Analysis
      │
      ▼
Feature Engineering
      │
      ▼
Model Training & Evaluation
      │
      ▼
6-Month Revenue Forecast
```

---

## Repository Structure

```
olist-sales-forecasting/
│
├── data/
│   └── Raw Olist CSV files (not included)
│
├── sql/
│   ├── setup.sql
│   └── analysis_sqlserver.sql
│
├── src/
│   ├── etl.py
│   └── forecast.py
│
├── outputs/
│   ├── forecast_results.png
│   ├── forecast_6months.csv
│   ├── feature_importance.csv
│   └── model_metrics.csv
│
└── README.md
```

---

## Features

- Data cleaning and preprocessing
- SQL-based business analytics
- Feature engineering for time-series forecasting
- Comparison of multiple machine learning models
- Six-month revenue prediction
- Visualisation of forecasting results

---

## Business Insights

- Revenue increased from **R$46K** (Oct 2016) to **R$1.15M** (Nov 2017).
- **São Paulo** generated **37.4%** of total revenue.
- **Health & Beauty** was the highest revenue-generating product category.
- Only **3.1%** of customers made repeat purchases.
- Late deliveries reduced average review ratings from **4.30** to **2.57** stars.
- Credit cards accounted for **75.8%** of all transactions.

---

## Model Performance

A chronological train-test split was used to avoid data leakage.

| Model | MAE | MAPE | R² |
|------|------:|------:|------:|
| Linear Regression | R$113,786 | 11.3% | -6.65 |
| **Ridge Regression** | **R$48,107** | **4.6%** | **0.13** |
| Random Forest | R$56,429 | 5.3% | -0.49 |

**Best Model:** Ridge Regression

---

## Six-Month Revenue Forecast

| Month | Forecast Revenue |
|------|-----------------:|
| Sep 2018 | R$895,636 |
| Oct 2018 | R$892,098 |
| Nov 2018 | R$891,961 |
| Dec 2018 | R$901,183 |
| Jan 2019 | R$905,458 |
| Feb 2019 | R$910,013 |

The model predicts a stable monthly revenue of approximately **R$900K**, consistent with the plateau observed during the final months of the dataset.

---

## Getting Started

### Clone the repository

```bash
git clone https://github.com/shyammath/olist-sales-forecasting.git
cd olist-sales-forecasting
```

### Install dependencies

```bash
pip install pandas numpy scikit-learn matplotlib
```

### Download the Dataset

Download the Olist dataset from Kaggle and place all CSV files inside the `data/` folder.

### Run the Project

Execute the ETL pipeline:

```bash
python src/etl.py
```

Train the forecasting models:

```bash
python src/forecast.py
```

Run the SQL analysis using:

- `sql/setup.sql`
- `sql/analysis_sqlserver.sql`

---

## Future Improvements

- Seasonal forecasting using SARIMA or Prophet
- Customer Lifetime Value (CLV) modelling
- Cohort analysis
- Seller churn prediction
- Interactive Power BI dashboard
- Forecasting with longer historical data

---

## Dataset

**Olist Brazilian E-Commerce Public Dataset**

- Source: Kaggle
- Orders: 99,440
- Period: 2016–2018
- License: CC BY-NC-SA 4.0

---

## Author

**Shyam Veer Yadav**

M.Sc. Mathematics | Data Analytics & Machine Learning

GitHub: https://github.com/shyammath
