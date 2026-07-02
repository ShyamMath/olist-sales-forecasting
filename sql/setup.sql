-- =============================================================
-- setup.sql
-- Olist Brazilian E-Commerce  |  Database Setup
-- Author: [Your Name]
-- Database: Microsoft SQL Server
-- =============================================================
--
-- PURPOSE:
--   This script builds the entire database from scratch.
--   Run this file ONCE before running analysis.sql.
--   After this runs successfully you will have 9 tables ready.
--
-- PRE-REQUISITES:
--   1. Download the Olist dataset from Kaggle:
--      https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce
--   2. Import these 7 CSV files into SQL Server using the
--      SSMS Import Wizard (Right click database -> Tasks -> Import Flat File):
--
--      CSV File                              -> Table Name
--      ------------------------------------     ----------
--      olist_orders_dataset.csv             -> orders
--      olist_order_items_dataset.csv        -> order_items
--      olist_order_payments_dataset.csv     -> payments
--      olist_customers_dataset.csv          -> customers
--      olist_sellers_dataset.csv            -> sellers
--      olist_products_dataset.csv           -> products
--      product_category_name_translation    -> category_translation
--
--   IMPORT SETTINGS:
--     - First Row Has Headers: YES
--     - Primary Key: tick only the first column of each table
--     - Allow Nulls: YES for all other columns
--     - Exception: order_items and payments -> NO primary key
--       (these tables have multiple rows per order_id so
--        order_id alone is not unique)
--
--   3. Then run this setup.sql file top to bottom (F5)
--
-- HOW LONG IT TAKES:
--   About 2-3 minutes on a standard laptop.
--
-- OUTPUT TABLES CREATED BY THIS SCRIPT:
--   master_orders   — 99,440 rows — one row per order, fully joined
--   monthly_revenue — 21 rows    — monthly revenue summary (2016-2018)
-- =============================================================


-- =============================================================
-- STEP 1: Select the database
-- =============================================================
-- Makes sure all subsequent commands run inside olist_sales.
-- If you named your database something else, change it here.

USE olist_sales;
GO


-- =============================================================
-- STEP 2: Fix category_translation column names
-- =============================================================
-- WHY: When the CSV was imported via the SSMS Import Wizard,
--   the column headers were not detected properly.
--   They came in as 'column1' and 'column2' instead of their
--   real names from the CSV header row.
--
-- WHAT sp_rename DOES:
--   sp_rename is a SQL Server stored procedure that renames
--   database objects. Syntax:
--   sp_rename 'table.old_column_name', 'new_name', 'COLUMN'
--
-- NOTE: You will see a "Caution" warning — that is normal.
--   It is not an error. The rename still completes successfully.
-- =============================================================

-- Only run if columns are still named column1/column2
-- (skip this step if you already ran it before)
IF EXISTS (
    SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_NAME = 'category_translation'
    AND COLUMN_NAME = 'column1'
)
BEGIN
    EXEC sp_rename 'category_translation.column1',
                   'product_category_name',
                   'COLUMN';

    EXEC sp_rename 'category_translation.column2',
                   'product_category_name_english',
                   'COLUMN';

    PRINT 'category_translation columns renamed successfully.';
END
ELSE
BEGIN
    PRINT 'category_translation columns already correctly named. Skipping.';
END
GO


-- =============================================================
-- STEP 3: Build master_orders table
-- =============================================================
-- WHY: The raw CSVs are split across 7 separate tables.
--   For analysis we need one wide table where each row
--   represents one complete order with all its details.
--
-- WHAT THIS DOES:
--   Joins orders + customers + payments + order_items +
--   reviews + products + category_translation into one table.
--
-- KEY TECHNIQUES USED:
--   SELECT ... INTO new_table
--     Creates a new table directly from a SELECT result.
--     No need to write CREATE TABLE first.
--     SQL Server specific — PostgreSQL uses CREATE TABLE AS SELECT.
--
--   Subqueries in FROM clause (derived tables)
--     payments, order_items, reviews are aggregated in subqueries
--     before joining because they have multiple rows per order.
--     We collapse them to one row per order_id first.
--
--   DATEDIFF(day, start, end)
--     SQL Server function to calculate the number of days
--     between two dates. Used for delivery time calculation.
--     SQLite equivalent: julianday(end) - julianday(start)
--
--   FORMAT(date, 'yyyy-MM')
--     SQL Server function to extract year-month from a timestamp.
--     Used to group orders by calendar month.
--     SQLite equivalent: strftime('%Y-%m', date)
--
--   CASE WHEN ... THEN ... END
--     Standard SQL — works in all databases.
--     Used to create the late_delivery flag (1=late, 0=on time).
--
-- DATA QUALITY DECISIONS:
--   WHERE pay.total_payment IS NOT NULL
--     Removes orders with no payment record (~1 order).
--     These are incomplete/cancelled before payment.
-- =============================================================

-- Drop table if it already exists so we can rebuild cleanly
IF OBJECT_ID('master_orders', 'U') IS NOT NULL
    DROP TABLE master_orders;
GO

SELECT
    o.order_id,
    o.customer_id,
    o.order_status,
    o.order_purchase_timestamp,
    o.order_delivered_customer_date,
    o.order_estimated_delivery_date,

    -- How many days did delivery take?
    DATEDIFF(
        day,
        o.order_purchase_timestamp,
        o.order_delivered_customer_date
    )                                                           AS delivery_days,

    -- Was it delivered after the estimated date? 1=yes, 0=no
    CASE
        WHEN o.order_delivered_customer_date
             > o.order_estimated_delivery_date THEN 1
        ELSE 0
    END                                                         AS late_delivery,

    -- Extract year-month for grouping (e.g. '2017-06')
    FORMAT(o.order_purchase_timestamp, 'yyyy-MM')               AS purchase_month,

    -- From customers table
    c.customer_unique_id,
    c.customer_state,

    -- From payments (aggregated to one row per order)
    pay.total_payment,
    pay.num_installments,
    pay.payment_type,

    -- From order_items (aggregated to one row per order)
    itm.num_items,
    itm.total_price,
    itm.total_freight,

    -- From reviews (best score if multiple reviews exist)
    rev.review_score,

    -- From products + category_translation (English category name)
    cat.top_category

INTO master_orders

FROM orders o

-- Join customers for state and unique ID
LEFT JOIN customers c
    ON o.customer_id = c.customer_id

-- Aggregate payments: sum value, take max installments and type
-- WHY LEFT JOIN: some orders may have no payment record yet
LEFT JOIN (
    SELECT
        order_id,
        SUM(payment_value)          AS total_payment,
        MAX(payment_installments)   AS num_installments,
        MAX(payment_type)           AS payment_type
    FROM payments
    GROUP BY order_id
) pay ON o.order_id = pay.order_id

-- Aggregate items: count items, sum price and freight
LEFT JOIN (
    SELECT
        order_id,
        MAX(order_item_id)          AS num_items,
        SUM(price)                  AS total_price,
        SUM(freight_value)          AS total_freight
    FROM order_items
    GROUP BY order_id
) itm ON o.order_id = itm.order_id

-- Get best review score per order
LEFT JOIN (
    SELECT
        order_id,
        MAX(review_score)           AS review_score
    FROM reviews
    GROUP BY order_id
) rev ON o.order_id = rev.order_id

-- Get English product category for each order
LEFT JOIN (
    SELECT
        i.order_id,
        MAX(t.product_category_name_english) AS top_category
    FROM order_items i
    JOIN products p
        ON i.product_id = p.product_id
    JOIN category_translation t
        ON p.product_category_name = t.product_category_name
    GROUP BY i.order_id
) cat ON o.order_id = cat.order_id

-- Remove orders with no payment info
WHERE pay.total_payment IS NOT NULL;
GO

PRINT 'master_orders created: ' +
      CAST((SELECT COUNT(*) FROM master_orders) AS VARCHAR) +
      ' rows.';
GO


-- =============================================================
-- STEP 4: Build monthly_revenue table
-- =============================================================
-- WHY: Analysis queries need pre-aggregated monthly totals.
--   Building this once is faster than aggregating in every query.
--
-- DATA QUALITY DECISIONS:
--   WHERE order_status = 'delivered'
--     Only count revenue from actually delivered orders.
--     Cancelled, processing, and unavailable orders are excluded
--     so they don't inflate revenue figures.
--
--   NOT IN ('2016-09', '2016-12')
--     Two anomaly months are removed:
--       2016-09: Only 3 orders — platform was just launching,
--                not representative of real trading.
--       2016-12: Only 1 order worth R$19 — clearly incomplete data.
--     Keeping these would cause MoM growth to show +4,000% in
--     Jan 2017 which would be misleading and wrong.
--
-- KEY TECHNIQUES:
--   SELECT ... INTO new_table — same as Step 3.
--   FORMAT(date, 'yyyy-MM')   — groups by calendar month.
--   COUNT(DISTINCT ...)       — avoids double counting.
--   SUM(late_delivery)        — counts late deliveries since
--                               late_delivery is 0 or 1.
-- =============================================================

-- Drop if exists
IF OBJECT_ID('monthly_revenue', 'U') IS NOT NULL
    DROP TABLE monthly_revenue;
GO

SELECT
    FORMAT(order_purchase_timestamp, 'yyyy-MM')     AS purchase_month,
    ROUND(SUM(total_payment), 2)                    AS revenue,
    COUNT(DISTINCT order_id)                        AS orders,
    COUNT(DISTINCT customer_unique_id)              AS customers,
    ROUND(AVG(total_payment), 2)                    AS avg_order_value,
    ROUND(AVG(review_score), 2)                     AS avg_review,
    SUM(late_delivery)                              AS late_deliveries
INTO monthly_revenue
FROM master_orders
WHERE order_status = 'delivered'
  AND FORMAT(order_purchase_timestamp, 'yyyy-MM')
      NOT IN ('2016-09', '2016-12')
GROUP BY FORMAT(order_purchase_timestamp, 'yyyy-MM');
GO

PRINT 'monthly_revenue created: ' +
      CAST((SELECT COUNT(*) FROM monthly_revenue) AS VARCHAR) +
      ' rows.';
GO


-- =============================================================
-- STEP 5: Add month-over-month growth column
-- =============================================================
-- WHY: MoM growth is a key business metric. We calculate it
--   once here and store it so analysis queries don't need to
--   recalculate it every time.
--
-- KEY TECHNIQUES:
--   ALTER TABLE ... ADD column — adds a new column to existing table.
--
--   LAG(revenue) OVER (ORDER BY purchase_month)
--     Window function that returns the previous row's revenue.
--     This lets us compare each month to the one before it
--     without writing a self-join.
--     LAG is standard SQL — works in SQL Server, PostgreSQL,
--     SQLite (3.25+), MySQL (8.0+), and BigQuery.
--
--   WITH cte AS (...)  — Common Table Expression
--     Pre-calculates current and previous month revenue,
--     then the UPDATE uses those values.
--     Cleaner than a nested subquery.
--
--   UPDATE ... FROM ... JOIN
--     SQL Server syntax for updating a table using values
--     from another table or CTE.
--     PostgreSQL uses UPDATE ... FROM instead.
-- =============================================================

-- Add the column (skip if already exists)
IF NOT EXISTS (
    SELECT 1 FROM INFORMATION_SCHEMA.COLUMNS
    WHERE TABLE_NAME = 'monthly_revenue'
    AND COLUMN_NAME = 'mom_growth_pct'
)
BEGIN
    ALTER TABLE monthly_revenue
    ADD mom_growth_pct FLOAT;

    PRINT 'mom_growth_pct column added.';
END
GO

-- Calculate and fill the values
WITH cte AS (
    SELECT
        purchase_month,
        revenue,
        LAG(revenue) OVER (ORDER BY purchase_month) AS prev_revenue
    FROM monthly_revenue
)
UPDATE m
SET m.mom_growth_pct = ROUND(
    100.0 * (c.revenue - c.prev_revenue) / c.prev_revenue,
    2
)
FROM monthly_revenue m
JOIN cte c
    ON m.purchase_month = c.purchase_month
WHERE c.prev_revenue IS NOT NULL;
GO

PRINT 'mom_growth_pct calculated and filled.';
GO


-- =============================================================
-- STEP 6: Verify everything built correctly
-- =============================================================
-- Run these checks to confirm all tables exist and have the
-- right number of rows before running analysis.sql

SELECT 'master_orders'   AS table_name, COUNT(*) AS rows FROM master_orders
UNION ALL
SELECT 'monthly_revenue' AS table_name, COUNT(*) AS rows FROM monthly_revenue
UNION ALL
SELECT 'orders'          AS table_name, COUNT(*) AS rows FROM orders
UNION ALL
SELECT 'customers'       AS table_name, COUNT(*) AS rows FROM customers
UNION ALL
SELECT 'order_items'     AS table_name, COUNT(*) AS rows FROM order_items
UNION ALL
SELECT 'payments'        AS table_name, COUNT(*) AS rows FROM payments
UNION ALL
SELECT 'sellers'         AS table_name, COUNT(*) AS rows FROM sellers
UNION ALL
SELECT 'products'        AS table_name, COUNT(*) AS rows FROM products
UNION ALL
SELECT 'category_translation' AS table_name, COUNT(*) AS rows FROM category_translation;
GO

-- Expected output:
-- master_orders        99440
-- monthly_revenue         21
-- orders               99441
-- customers            99441
-- order_items         112650
-- payments            103886
-- sellers               3095
-- products             32951
-- category_translation    71
-- =============================================================

PRINT 'Setup complete. You can now run analysis_sqlserver.sql';
GO
