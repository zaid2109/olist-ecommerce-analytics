-- =====================================================================
-- 02_revenue_growth.sql  |  Revenue and growth
-- Run: python src/run_queries.py sql/02_revenue_growth.sql
--
-- Definitions used in every query below (see docs/data_quality.md)
--   Revenue       = SUM(order_items.price), freight excluded.
--   Valid orders  = order_status NOT IN ('canceled', 'unavailable').
--   Time window   = purchases from 2017-01 to 2018-08 (the only full months).
--                   Applied to the monthly trend queries (Q1 to Q3). The category,
--                   state and payment queries (Q4 to Q6) use all valid orders, because
--                   they are not month-based and the edge months add very little.
--
-- Portability: SQLite syntax. For PostgreSQL replace
--   SUBSTR(ts, 1, 7)                 with  TO_CHAR(ts::timestamp, 'YYYY-MM')
--   (and cast the TEXT timestamps to TIMESTAMP when loading).
--   Everything else (CTEs, LAG, window frames, NULLIF) runs unchanged.
-- =====================================================================


-- Q1. How much revenue, how many orders and what average order value (AOV) each month?
-- Technique: GROUP BY with date functions.
WITH valid_items AS (
    SELECT i.order_id,
           i.price,
           SUBSTR(o.order_purchase_timestamp, 1, 7) AS order_month
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
      AND SUBSTR(o.order_purchase_timestamp, 1, 7) BETWEEN '2017-01' AND '2018-08'
)
SELECT order_month,
       COUNT(DISTINCT order_id)                          AS orders,
       ROUND(SUM(price), 2)                              AS revenue,
       ROUND(SUM(price) / COUNT(DISTINCT order_id), 2)   AS avg_order_value
FROM valid_items
GROUP BY order_month
ORDER BY order_month;


-- Q2. How fast is revenue growing month over month (MoM) and year over year (YoY)?
-- Technique: LAG window function (1 month back and 12 months back).
WITH monthly AS (
    SELECT SUBSTR(o.order_purchase_timestamp, 1, 7) AS order_month,
           SUM(i.price)                             AS revenue
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
      AND SUBSTR(o.order_purchase_timestamp, 1, 7) BETWEEN '2017-01' AND '2018-08'
    GROUP BY SUBSTR(o.order_purchase_timestamp, 1, 7)
)
SELECT order_month,
       ROUND(revenue, 2)                                                           AS revenue,
       ROUND(100.0 * (revenue - LAG(revenue, 1)  OVER w) / NULLIF(LAG(revenue, 1)  OVER w, 0), 1) AS mom_growth_pct,
       ROUND(100.0 * (revenue - LAG(revenue, 12) OVER w) / NULLIF(LAG(revenue, 12) OVER w, 0), 1) AS yoy_growth_pct
FROM monthly
WINDOW w AS (ORDER BY order_month)
ORDER BY order_month;


-- Q3. What is the underlying revenue trend once monthly noise is smoothed out?
-- Technique: 3-month rolling average with an explicit window frame.
-- months_in_window shows 1 and 2 for the first rows, where the frame is not yet full.
WITH monthly AS (
    SELECT SUBSTR(o.order_purchase_timestamp, 1, 7) AS order_month,
           SUM(i.price)                             AS revenue
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
      AND SUBSTR(o.order_purchase_timestamp, 1, 7) BETWEEN '2017-01' AND '2018-08'
    GROUP BY SUBSTR(o.order_purchase_timestamp, 1, 7)
)
SELECT order_month,
       ROUND(revenue, 2) AS revenue,
       ROUND(AVG(revenue) OVER (ORDER BY order_month
                                ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2) AS rolling_3m_avg,
       COUNT(*) OVER (ORDER BY order_month
                      ROWS BETWEEN 2 PRECEDING AND CURRENT ROW)               AS months_in_window
FROM monthly
ORDER BY order_month;


-- Q4. Which product categories make up 80% of revenue (Pareto)?
-- Technique: SUM() OVER for share of total and running cumulative share.
-- in_top_80_pct = 1 for every category needed to first reach 80% of revenue.
WITH category_revenue AS (
    SELECT p.category_en AS category,
           SUM(i.price)  AS revenue
    FROM order_items i
    JOIN orders   o ON o.order_id   = i.order_id
    JOIN products p ON p.product_id = i.product_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY p.category_en
),
ranked AS (
    SELECT category,
           revenue,
           100.0 * revenue / SUM(revenue) OVER ()                          AS share_pct,
           100.0 * SUM(revenue) OVER (ORDER BY revenue DESC
                                      ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
                 / SUM(revenue) OVER ()                                    AS cumulative_share_pct,
           ROW_NUMBER() OVER (ORDER BY revenue DESC)                       AS rank_no
    FROM category_revenue
)
SELECT rank_no,
       category,
       ROUND(revenue, 2)              AS revenue,
       ROUND(share_pct, 2)            AS share_pct,
       ROUND(cumulative_share_pct, 2) AS cumulative_share_pct,
       CASE WHEN cumulative_share_pct - share_pct < 80 THEN 1 ELSE 0 END AS in_top_80_pct
FROM ranked
ORDER BY rank_no;


-- Q5. Which customer states generate the most revenue and orders?
-- Technique: JOIN across four tables with GROUP BY; share of total via window.
SELECT c.customer_state,
       COUNT(DISTINCT o.order_id)                              AS orders,
       ROUND(SUM(i.price), 2)                                  AS revenue,
       ROUND(SUM(i.price) / COUNT(DISTINCT o.order_id), 2)     AS avg_order_value,
       ROUND(100.0 * SUM(i.price) / SUM(SUM(i.price)) OVER (), 2) AS revenue_share_pct
FROM order_items i
JOIN orders    o ON o.order_id    = i.order_id
JOIN customers c ON c.customer_id = o.customer_id
WHERE o.order_status NOT IN ('canceled', 'unavailable')
GROUP BY c.customer_state
ORDER BY revenue DESC;


-- Q6. How do customers pay, and how many instalments do they use per payment type?
-- Payment rows are the grain here (one order can hold several payment rows),
-- so "orders" counts distinct orders using each payment type.
-- Technique: GROUP BY, conditional share via window, AVG.
SELECT p.payment_type,
       COUNT(DISTINCT p.order_id)                                   AS orders,
       ROUND(SUM(p.payment_value), 2)                               AS payment_value,
       ROUND(100.0 * SUM(p.payment_value) / SUM(SUM(p.payment_value)) OVER (), 2) AS value_share_pct,
       ROUND(AVG(p.payment_installments), 2)                        AS avg_installments,
       ROUND(AVG(p.payment_value), 2)                               AS avg_payment_value
FROM order_payments p
JOIN orders o ON o.order_id = p.order_id
WHERE o.order_status NOT IN ('canceled', 'unavailable')
  AND p.payment_type <> 'not_defined'
GROUP BY p.payment_type
ORDER BY payment_value DESC;


-- Q7. Which product categories grew fastest, comparing the first half of 2018 with the first half of 2017?
-- Same months (Jan to Jun) in both years, so seasonality is held equal.
-- Only categories with at least 20,000 revenue in H1 2017 are shown, to avoid tiny bases.
-- Technique: conditional aggregation, ratio of period sums.
WITH category_half AS (
    SELECT p.category_en AS category,
           SUM(CASE WHEN SUBSTR(o.order_purchase_timestamp, 1, 7) BETWEEN '2017-01' AND '2017-06' THEN i.price ELSE 0 END) AS revenue_h1_2017,
           SUM(CASE WHEN SUBSTR(o.order_purchase_timestamp, 1, 7) BETWEEN '2018-01' AND '2018-06' THEN i.price ELSE 0 END) AS revenue_h1_2018
    FROM order_items i
    JOIN orders   o ON o.order_id   = i.order_id
    JOIN products p ON p.product_id = i.product_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY p.category_en
)
SELECT category,
       ROUND(revenue_h1_2017, 2) AS revenue_h1_2017,
       ROUND(revenue_h1_2018, 2) AS revenue_h1_2018,
       ROUND(100.0 * (revenue_h1_2018 - revenue_h1_2017) / revenue_h1_2017, 1) AS growth_pct
FROM category_half
WHERE revenue_h1_2017 >= 20000
ORDER BY growth_pct DESC;
