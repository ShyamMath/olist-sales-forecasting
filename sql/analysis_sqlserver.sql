-- =============================================================
-- analysis_sqlserver.sql
-- Olist Brazilian E-Commerce  |  Sales Analytics
-- Author: [Your Name]
-- Database: Microsoft SQL Server
-- =============================================================
--
-- WHY SQL SERVER SPECIFIC COMMANDS WERE USED
-- -------------------------------------------
-- This project was originally designed for SQLite but migrated
-- to Microsoft SQL Server. Below are the key differences and
-- the reasoning behind each command choice:
--
-- 1. TOP(n) instead of LIMIT n
--    SQLite/MySQL use LIMIT at the end of a query.
--    SQL Server uses TOP(n) right after SELECT.
--    Both do the same thing — restrict how many rows come back.
--    Example: SELECT TOP(10) * FROM table
--
-- 2. FORMAT(date, 'yyyy-MM') instead of strftime('%Y-%m', date)
--    SQLite uses strftime() for date formatting.
--    SQL Server uses FORMAT() which follows .NET date patterns.
--    We use this to group orders by month (e.g. '2017-01').
--
-- 3. DATEDIFF(day, start_date, end_date) for date differences
--    SQLite does date math with julianday().
--    SQL Server has DATEDIFF() which is cleaner and more readable.
--    We use it to calculate how many days delivery took.
--
-- 4. CAST(x AS FLOAT) instead of CAST(x AS REAL)
--    SQLite uses REAL for decimal numbers.
--    SQL Server uses FLOAT. Same concept, different keyword.
--    We need this when averaging a 0/1 column like late_delivery
--    to get a percentage (e.g. 0.08 = 8% late).
--
-- 5. IIF(condition, true_val, false_val)
--    This is SQL Server shorthand for a 2-branch CASE expression.
--    IIF(late_delivery=0, 'On Time', 'Late') is cleaner than
--    CASE WHEN late_delivery=0 THEN 'On Time' ELSE 'Late' END.
--    Both produce identical results.
--
-- 6. SELECT ... INTO new_table (used in setup scripts)
--    SQL Server allows creating a new table directly from a SELECT.
--    This is how we built master_orders and monthly_revenue
--    without writing a separate CREATE TABLE statement.
--
-- 7. SUM(COUNT(*)) OVER() for percentage calculations
--    This is a window function — it calculates the grand total
--    across all groups without needing a subquery.
--    Used to calculate each group's % share of total orders/revenue.
--
-- 8. LAG(column) OVER (ORDER BY column)
--    Window function that looks at the previous row's value.
--    Used to calculate month-over-month revenue growth by
--    comparing each month to the one before it.
--
-- 9. WITH cte AS (...) — Common Table Expressions
--    Works identically in SQLite and SQL Server.
--    Used in Query 9 to pre-calculate per-customer order counts
--    before bucketing them into groups.
--
-- 10. ROWS BETWEEN N PRECEDING AND CURRENT ROW
--     Window frame clause — also identical in both databases.
--     Used in Query 10 for rolling averages (3-month, 6-month).
--     Standard SQL syntax supported by all major databases.
--
-- =============================================================
-- HOW TO USE THIS FILE
--   Open in SSMS, run each query block one at a time (F5).
--   All queries assume database: olist_sales
-- =============================================================

USE olist_sales;
GO


-- -------------------------------------------------------------
-- QUERY 1: Monthly Revenue Trend
-- -------------------------------------------------------------
-- What it tells you: Is revenue growing month over month?
-- Key technique: LAG() window function compares each month to
--   the previous one without needing a self-join.
-- Real insight: Revenue grew from R$127K (Jan 2017) to R$1.15M
--   (Nov 2017) — nearly 8x in 10 months.
-- -------------------------------------------------------------
SELECT
    purchase_month,
    ROUND(revenue, 2)                                           AS revenue,
    orders,
    customers,
    ROUND(avg_order_value, 2)                                   AS avg_order_value,
    ROUND(avg_review, 2)                                        AS avg_review_score,
    ROUND(mom_growth_pct, 2)                                    AS mom_growth_pct,
    late_deliveries
FROM monthly_revenue
ORDER BY purchase_month;


-- -------------------------------------------------------------
-- QUERY 2: Revenue by Brazilian State (Top 10)
-- -------------------------------------------------------------
-- What it tells you: Which states are the biggest markets?
-- Key technique: TOP(10) — SQL Server syntax for limiting rows.
--   In SQLite/MySQL this would be LIMIT 10 at the end.
--   SUM(SUM(total_payment)) OVER() is a window function that
--   gives the grand total across all states for % calculation.
-- Real insight: SP alone drives ~40% of all revenue.
--   Top 3 states (SP, RJ, MG) = ~65% of total revenue.
-- -------------------------------------------------------------
SELECT TOP (10)
    c.customer_state                                            AS state,
    COUNT(DISTINCT m.order_id)                                  AS total_orders,
    ROUND(SUM(m.total_payment), 2)                              AS total_revenue,
    ROUND(AVG(m.total_payment), 2)                              AS avg_order_value,
    ROUND(AVG(m.review_score), 2)                               AS avg_review_score,
    ROUND(
        100.0 * SUM(m.total_payment)
        / SUM(SUM(m.total_payment)) OVER(),
        2
    )                                                           AS revenue_share_pct
FROM master_orders AS m
JOIN customers AS c
    ON m.customer_id = c.customer_id
WHERE m.order_status = 'delivered'
GROUP BY c.customer_state
ORDER BY total_revenue DESC;


-- -------------------------------------------------------------
-- QUERY 3: Top Product Categories by Revenue
-- -------------------------------------------------------------
-- What it tells you: Which categories should get more investment?
-- Key technique: TOP(15) limits results to top 15 categories.
--   top_category column was engineered in master_orders by
--   joining order_items -> products -> category_translation.
-- Real insight: health_beauty leads at R$1.41M, ahead of
--   watches_gifts and bed_bath_table. Electronics not in top 3
--   which is surprising for an e-commerce platform.
-- -------------------------------------------------------------
SELECT TOP (15)
    top_category,
    COUNT(*)                                                    AS total_orders,
    ROUND(SUM(total_payment), 2)                                AS total_revenue,
    ROUND(AVG(total_payment), 2)                                AS avg_order_value,
    ROUND(AVG(review_score), 2)                                 AS avg_review_score
FROM master_orders
WHERE top_category IS NOT NULL
  AND order_status = 'delivered'
GROUP BY top_category
ORDER BY total_revenue DESC;


-- -------------------------------------------------------------
-- QUERY 4: Payment Method Breakdown
-- -------------------------------------------------------------
-- What it tells you: How do customers prefer to pay?
-- Key technique: CAST(num_installments AS FLOAT) needed because
--   num_installments is stored as integer — AVG of integers
--   in SQL Server returns an integer, losing the decimal.
--   Casting to FLOAT gives us the correct average (e.g. 3.5).
-- Real insight: 76% use credit card with avg 3.5 installments.
--   High installment count = customers spreading cost = price
--   sensitivity signal worth noting for pricing strategy.
-- -------------------------------------------------------------
SELECT
    payment_type,
    COUNT(*)                                                    AS order_count,
    ROUND(SUM(total_payment), 2)                                AS total_value,
    ROUND(AVG(CAST(num_installments AS FLOAT)), 1)              AS avg_installments,
    ROUND(
        100.0 * COUNT(*)
        / SUM(COUNT(*)) OVER(),
        2
    )                                                           AS pct_of_orders
FROM master_orders
WHERE payment_type IS NOT NULL
  AND payment_type <> 'not_defined'
GROUP BY payment_type
ORDER BY order_count DESC;


-- -------------------------------------------------------------
-- QUERY 5: Delivery Performance by Status
-- -------------------------------------------------------------
-- What it tells you: How reliable is fulfillment overall?
-- Key technique: CAST(delivery_days AS FLOAT) and
--   CAST(late_delivery AS FLOAT) needed for AVG to return
--   decimal values instead of rounded integers.
--   DATEDIFF(day,...) was used when building master_orders
--   to calculate delivery_days — SQL Server specific function.
--   SQLite equivalent would be julianday(end) - julianday(start).
-- Real insight: 96.9% of orders deliver successfully.
--   Average delivery = 12 days across the platform.
-- -------------------------------------------------------------
SELECT
    order_status,
    COUNT(*)                                                    AS total_orders,
    ROUND(AVG(CAST(delivery_days AS FLOAT)), 1)                 AS avg_delivery_days,
    ROUND(AVG(CAST(late_delivery AS FLOAT)) * 100, 1)           AS late_pct,
    ROUND(AVG(review_score), 2)                                 AS avg_review_score
FROM master_orders
WHERE delivery_days IS NOT NULL
GROUP BY order_status
ORDER BY total_orders DESC;


-- -------------------------------------------------------------
-- QUERY 6: Review Score Distribution
-- -------------------------------------------------------------
-- What it tells you: Overall shape of customer satisfaction.
-- Key technique: CAST(review_score AS INT) in both SELECT and
--   GROUP BY because review_score is stored as FLOAT.
--   SQL Server requires GROUP BY to match the SELECT expression
--   exactly — you cannot use the alias 'score' in GROUP BY.
-- Real insight: 57% give 5 stars but 11% give 1 star.
--   Bimodal distribution — customers either love or hate it.
--   Very few middle ratings (2-3 stars = only 11% combined).
-- -------------------------------------------------------------
SELECT
    CAST(review_score AS INT)                                   AS score,
    COUNT(*)                                                    AS review_count,
    ROUND(
        100.0 * COUNT(*)
        / SUM(COUNT(*)) OVER(),
        2
    )                                                           AS pct_of_total
FROM master_orders
WHERE review_score IS NOT NULL
GROUP BY CAST(review_score AS INT)
ORDER BY score DESC;


-- -------------------------------------------------------------
-- QUERY 7: Late Delivery Impact on Review Scores
-- -------------------------------------------------------------
-- What it tells you: Does being late actually hurt satisfaction?
-- Key technique: IIF() is SQL Server shorthand for a 2-branch
--   CASE expression. IIF(late_delivery=0,'On Time','Late') is
--   identical to CASE WHEN late_delivery=0 THEN 'On Time'
--   ELSE 'Late' END — just cleaner to read.
--   IIF does not exist in SQLite or PostgreSQL.
-- Real insight: On-time orders average 4.30 stars.
--   Late orders average 2.57 stars — nearly half the score.
--   This is the strongest operational finding in the dataset.
-- -------------------------------------------------------------
SELECT
    IIF(late_delivery = 0, 'On Time', 'Late')                  AS delivery_status,
    COUNT(*)                                                    AS orders,
    ROUND(AVG(review_score), 3)                                 AS avg_review_score,
    ROUND(AVG(total_payment), 2)                                AS avg_order_value,
    ROUND(AVG(CAST(delivery_days AS FLOAT)), 1)                 AS avg_delivery_days
FROM master_orders
WHERE late_delivery IS NOT NULL
  AND review_score IS NOT NULL
  AND order_status = 'delivered'
GROUP BY late_delivery
ORDER BY late_delivery;


-- -------------------------------------------------------------
-- QUERY 8: Top 20 Sellers by Revenue
-- -------------------------------------------------------------
-- What it tells you: Who are the platform's most valuable sellers?
-- Key technique: TOP(20) after SELECT — SQL Server syntax.
--   Two-table JOIN (order_items -> sellers) to enrich seller
--   data with location. COUNT(DISTINCT) for unique products
--   and orders avoids double counting from the join.
-- -------------------------------------------------------------
SELECT TOP (20)
    i.seller_id,
    s.seller_state,
    COUNT(DISTINCT i.order_id)                                  AS orders_fulfilled,
    ROUND(SUM(i.price), 2)                                      AS total_revenue,
    ROUND(AVG(i.price), 2)                                      AS avg_item_price,
    COUNT(DISTINCT i.product_id)                                AS unique_products
FROM order_items AS i
JOIN sellers AS s
    ON i.seller_id = s.seller_id
GROUP BY i.seller_id, s.seller_state
ORDER BY total_revenue DESC;


-- -------------------------------------------------------------
-- QUERY 9: Customer Repeat Purchase Rate
-- -------------------------------------------------------------
-- What it tells you: Is Olist acquisition or retention driven?
-- Key technique: CTE (WITH clause) pre-aggregates order counts
--   per customer, then the outer query buckets them.
--   SQL Server requires the CASE expression to be repeated in
--   GROUP BY — you cannot use a column alias in GROUP BY.
--   This is different from some other databases.
-- Real insight: 96.9% of customers buy only once.
--   Almost zero retention — entirely acquisition driven.
--   Classic problem for marketplace e-commerce platforms.
-- -------------------------------------------------------------
WITH customer_order_counts AS (
    SELECT
        customer_unique_id,
        COUNT(DISTINCT order_id)                                AS num_orders
    FROM master_orders
    GROUP BY customer_unique_id
)
SELECT
    CASE
        WHEN num_orders = 1             THEN '1 order  (one-time)'
        WHEN num_orders = 2             THEN '2 orders'
        WHEN num_orders BETWEEN 3 AND 5 THEN '3-5 orders'
        ELSE                                 '6+ orders (loyal)'
    END                                                         AS purchase_bucket,
    COUNT(*)                                                    AS customers,
    ROUND(
        100.0 * COUNT(*)
        / SUM(COUNT(*)) OVER(),
        2
    )                                                           AS pct_of_customers
FROM customer_order_counts
GROUP BY
    CASE
        WHEN num_orders = 1             THEN '1 order  (one-time)'
        WHEN num_orders = 2             THEN '2 orders'
        WHEN num_orders BETWEEN 3 AND 5 THEN '3-5 orders'
        ELSE                                 '6+ orders (loyal)'
    END
ORDER BY MIN(num_orders);


-- -------------------------------------------------------------
-- QUERY 10: Rolling 3-Month and 6-Month Revenue Averages
-- -------------------------------------------------------------
-- What it tells you: Smoothed revenue trend removing monthly noise.
-- Key technique: ROWS BETWEEN N PRECEDING AND CURRENT ROW is a
--   window frame — standard SQL supported by all major databases
--   including SQL Server, PostgreSQL, SQLite, and BigQuery.
--   Rolling 3-month smooths out one-off spikes (e.g. Black Friday).
--   Rolling 6-month shows the broader growth direction.
--   Both are plotted alongside raw revenue in the forecast chart.
-- -------------------------------------------------------------
SELECT
    purchase_month,
    ROUND(revenue, 2)                                           AS revenue,
    ROUND(
        AVG(revenue) OVER (
            ORDER BY purchase_month
            ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
        ),
        2
    )                                                           AS rolling_3m_avg,
    ROUND(
        AVG(revenue) OVER (
            ORDER BY purchase_month
            ROWS BETWEEN 5 PRECEDING AND CURRENT ROW
        ),
        2
    )                                                           AS rolling_6m_avg
FROM monthly_revenue
ORDER BY purchase_month;
