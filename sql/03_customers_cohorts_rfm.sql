-- =====================================================================
-- 03_customers_cohorts_rfm.sql  |  Customers, retention cohorts and RFM
-- Run: python src/run_queries.py sql/03_customers_cohorts_rfm.sql
--
-- A customer is a real person = customer_unique_id (customer_id is per order).
-- Customer population = people with at least one VALID order that has items
-- (valid = order_status NOT IN ('canceled', 'unavailable')).
-- Revenue = SUM(order_items.price), freight excluded.
--
-- Portability: SQLite syntax. For PostgreSQL replace
--   SUBSTR(ts, 1, 7)            with  TO_CHAR(ts::timestamp, 'YYYY-MM')
--   JULIANDAY(a) - JULIANDAY(b) with  EXTRACT(EPOCH FROM (a::timestamp - b::timestamp)) / 86400
-- =====================================================================


-- C1. What share of customers buy once and what share come back?
-- Technique: two-level aggregation (orders per person, then people per order count).
WITH person_orders AS (
    SELECT c.customer_unique_id,
           COUNT(DISTINCT o.order_id) AS orders,
           SUM(i.price)               AS revenue
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY c.customer_unique_id
)
SELECT CASE WHEN orders = 1 THEN 'one-time' ELSE 'repeat (2+ orders)' END AS customer_type,
       COUNT(*)                                                 AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)       AS pct_of_customers,
       ROUND(SUM(revenue), 2)                                   AS revenue,
       ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 2) AS pct_of_revenue,
       ROUND(AVG(revenue), 2)                                   AS avg_revenue_per_customer
FROM person_orders
GROUP BY CASE WHEN orders = 1 THEN 'one-time' ELSE 'repeat (2+ orders)' END
ORDER BY customers DESC;


-- C2. How many orders do customers place? (distribution behind C1)
WITH person_orders AS (
    SELECT c.customer_unique_id, COUNT(DISTINCT o.order_id) AS orders
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY c.customer_unique_id
)
SELECT orders AS orders_per_customer,
       COUNT(*) AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_customers
FROM person_orders
GROUP BY orders
ORDER BY orders;


-- C3. Of the customers acquired each month, how many order again in later months?
-- Cohort = month of a person's first valid order. months_since_first = whole calendar
-- months between a later order's month and the cohort month.
-- Technique: CTEs, date arithmetic on YYYY-MM strings, conditional aggregation (pivot).
-- Cohorts limited to 2017-01 to 2018-08; activity counted up to 2018-08, so the latest
-- cohorts have no data for later months and show NULL instead of 0.
-- Output shows retention % at months 1, 2, 3, 6 and 12 after the first order.
WITH person_months AS (
    SELECT DISTINCT
           c.customer_unique_id,
           SUBSTR(o.order_purchase_timestamp, 1, 7) AS order_month
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
first_month AS (
    SELECT customer_unique_id, MIN(order_month) AS cohort_month
    FROM person_months
    GROUP BY customer_unique_id
),
activity AS (
    SELECT f.cohort_month,
           (CAST(SUBSTR(p.order_month, 1, 4) AS INTEGER) - CAST(SUBSTR(f.cohort_month, 1, 4) AS INTEGER)) * 12
         + (CAST(SUBSTR(p.order_month, 6, 2) AS INTEGER) - CAST(SUBSTR(f.cohort_month, 6, 2) AS INTEGER)) AS months_since_first,
           p.customer_unique_id
    FROM person_months p
    JOIN first_month   f ON f.customer_unique_id = p.customer_unique_id
    WHERE f.cohort_month BETWEEN '2017-01' AND '2018-08'
      AND p.order_month <= '2018-08'
),
cohort_counts AS (
    SELECT cohort_month,
           months_since_first,
           COUNT(DISTINCT customer_unique_id) AS active_customers
    FROM activity
    GROUP BY cohort_month, months_since_first
)
SELECT cohort_month,
       MAX(CASE WHEN months_since_first = 0 THEN active_customers END) AS cohort_size,
       ROUND(100.0 * MAX(CASE WHEN months_since_first = 1  THEN active_customers END)
             / MAX(CASE WHEN months_since_first = 0 THEN active_customers END), 2) AS m1_pct,
       ROUND(100.0 * MAX(CASE WHEN months_since_first = 2  THEN active_customers END)
             / MAX(CASE WHEN months_since_first = 0 THEN active_customers END), 2) AS m2_pct,
       ROUND(100.0 * MAX(CASE WHEN months_since_first = 3  THEN active_customers END)
             / MAX(CASE WHEN months_since_first = 0 THEN active_customers END), 2) AS m3_pct,
       ROUND(100.0 * MAX(CASE WHEN months_since_first = 6  THEN active_customers END)
             / MAX(CASE WHEN months_since_first = 0 THEN active_customers END), 2) AS m6_pct,
       ROUND(100.0 * MAX(CASE WHEN months_since_first = 12 THEN active_customers END)
             / MAX(CASE WHEN months_since_first = 0 THEN active_customers END), 2) AS m12_pct
FROM cohort_counts
GROUP BY cohort_month
ORDER BY cohort_month;


-- C4. What is the overall retention curve across all cohorts?
-- Pools every cohort that is old enough to be observed at each month offset
-- (a cohort contributes to month N only if cohort_month + N <= 2018-08).
WITH person_months AS (
    SELECT DISTINCT
           c.customer_unique_id,
           SUBSTR(o.order_purchase_timestamp, 1, 7) AS order_month
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
),
first_month AS (
    SELECT customer_unique_id, MIN(order_month) AS cohort_month
    FROM person_months
    GROUP BY customer_unique_id
),
offsets AS (
    SELECT 1 AS m UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4 UNION ALL SELECT 5
    UNION ALL SELECT 6 UNION ALL SELECT 9 UNION ALL SELECT 12
),
cohort_size AS (
    SELECT cohort_month, COUNT(*) AS n
    FROM first_month
    WHERE cohort_month BETWEEN '2017-01' AND '2018-08'
    GROUP BY cohort_month
),
active AS (
    SELECT f.cohort_month,
           (CAST(SUBSTR(p.order_month, 1, 4) AS INTEGER) - CAST(SUBSTR(f.cohort_month, 1, 4) AS INTEGER)) * 12
         + (CAST(SUBSTR(p.order_month, 6, 2) AS INTEGER) - CAST(SUBSTR(f.cohort_month, 6, 2) AS INTEGER)) AS m,
           COUNT(DISTINCT p.customer_unique_id) AS active_customers
    FROM person_months p
    JOIN first_month   f ON f.customer_unique_id = p.customer_unique_id
    WHERE f.cohort_month BETWEEN '2017-01' AND '2018-08' AND p.order_month <= '2018-08'
    GROUP BY f.cohort_month, m
)
SELECT oc.m AS months_since_first_order,
       SUM(cs.n) AS customers_observable,
       SUM(COALESCE(a.active_customers, 0)) AS customers_ordering_again,
       ROUND(100.0 * SUM(COALESCE(a.active_customers, 0)) / SUM(cs.n), 2) AS retention_pct
FROM offsets oc
JOIN cohort_size cs
  ON (CAST(SUBSTR(cs.cohort_month, 1, 4) AS INTEGER) * 12 + CAST(SUBSTR(cs.cohort_month, 6, 2) AS INTEGER) + oc.m)
     <= (2018 * 12 + 8)
LEFT JOIN active a ON a.cohort_month = cs.cohort_month AND a.m = oc.m
GROUP BY oc.m
ORDER BY oc.m;


-- C5. RFM scoring and customer segments (one row per segment, with the segment rules).
-- Snapshot date = latest purchase timestamp in the data. Population = people with a valid order.
--   Recency   = days from a person's latest valid order to the snapshot (lower = better).
--   Frequency = number of valid orders.
--   Monetary  = SUM(price) over valid orders.
-- Scoring (1 = worst, 5 = best):
--   R score: NTILE(5) over recency, most recent buyers get 5.
--   M score: NTILE(5) over monetary, biggest spenders get 5.
--   F score: FIXED BANDS, not NTILE. 97% of customers have exactly 1 order, so quintiles
--            would split identical values into different buckets arbitrarily.
--            1 order = 1, 2 orders = 3, 3 or more orders = 5.
-- Segment rules (first match wins):
--   Champions         R >= 4 and F >= 3     recent repeat buyers
--   Loyal             R  = 3 and F >= 3     repeat buyers, moderately recent
--   At Risk           R <= 2 and F >= 3     repeat buyers who went quiet
--   New High Value    R >= 4 and F  = 1 and M >= 4
--   Recent Buyers     R >= 4 and F  = 1 and M <= 3
--   Needs Attention   R  = 3 and F  = 1
--   Hibernating       R  = 2 and F  = 1
--   Lost              R  = 1 and F  = 1
-- Technique: NTILE, CASE WHEN segmentation, window shares.
WITH snapshot AS (
    SELECT MAX(order_purchase_timestamp) AS snapshot_ts FROM orders
),
rfm_base AS (
    SELECT c.customer_unique_id,
           JULIANDAY((SELECT snapshot_ts FROM snapshot)) - JULIANDAY(MAX(o.order_purchase_timestamp)) AS recency_days,
           COUNT(DISTINCT o.order_id)                                                                AS frequency,
           SUM(i.price)                                                                              AS monetary
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY c.customer_unique_id
),
rfm_scored AS (
    SELECT customer_unique_id, recency_days, frequency, monetary,
           NTILE(5) OVER (ORDER BY recency_days DESC, customer_unique_id) AS r_score,
           CASE WHEN frequency = 1 THEN 1 WHEN frequency = 2 THEN 3 ELSE 5 END AS f_score,
           NTILE(5) OVER (ORDER BY monetary, customer_unique_id)          AS m_score
    FROM rfm_base
),
rfm_segmented AS (
    SELECT *,
           CASE
               WHEN r_score >= 4 AND f_score >= 3                  THEN 'Champions'
               WHEN r_score  = 3 AND f_score >= 3                  THEN 'Loyal'
               WHEN r_score <= 2 AND f_score >= 3                  THEN 'At Risk'
               WHEN r_score >= 4 AND f_score  = 1 AND m_score >= 4 THEN 'New High Value'
               WHEN r_score >= 4 AND f_score  = 1                  THEN 'Recent Buyers'
               WHEN r_score  = 3 AND f_score  = 1                  THEN 'Needs Attention'
               WHEN r_score  = 2 AND f_score  = 1                  THEN 'Hibernating'
               ELSE                                                     'Lost'
           END AS segment
    FROM rfm_scored
)
SELECT segment,
       COUNT(*)                                                    AS customers,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)          AS pct_of_customers,
       ROUND(AVG(recency_days), 1)                                 AS avg_recency_days,
       ROUND(AVG(frequency), 2)                                    AS avg_orders,
       ROUND(AVG(monetary), 2)                                     AS avg_monetary
FROM rfm_segmented
GROUP BY segment
ORDER BY customers DESC;


-- C6. How much revenue does each RFM segment contribute?
-- Same scoring and rules as C5 (repeated here so each query runs on its own).
WITH snapshot AS (
    SELECT MAX(order_purchase_timestamp) AS snapshot_ts FROM orders
),
rfm_base AS (
    SELECT c.customer_unique_id,
           JULIANDAY((SELECT snapshot_ts FROM snapshot)) - JULIANDAY(MAX(o.order_purchase_timestamp)) AS recency_days,
           COUNT(DISTINCT o.order_id)                                                                AS frequency,
           SUM(i.price)                                                                              AS monetary
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY c.customer_unique_id
),
rfm_scored AS (
    SELECT customer_unique_id, recency_days, frequency, monetary,
           NTILE(5) OVER (ORDER BY recency_days DESC, customer_unique_id) AS r_score,
           CASE WHEN frequency = 1 THEN 1 WHEN frequency = 2 THEN 3 ELSE 5 END AS f_score,
           NTILE(5) OVER (ORDER BY monetary, customer_unique_id)          AS m_score
    FROM rfm_base
),
rfm_segmented AS (
    SELECT *,
           CASE
               WHEN r_score >= 4 AND f_score >= 3                  THEN 'Champions'
               WHEN r_score  = 3 AND f_score >= 3                  THEN 'Loyal'
               WHEN r_score <= 2 AND f_score >= 3                  THEN 'At Risk'
               WHEN r_score >= 4 AND f_score  = 1 AND m_score >= 4 THEN 'New High Value'
               WHEN r_score >= 4 AND f_score  = 1                  THEN 'Recent Buyers'
               WHEN r_score  = 3 AND f_score  = 1                  THEN 'Needs Attention'
               WHEN r_score  = 2 AND f_score  = 1                  THEN 'Hibernating'
               ELSE                                                     'Lost'
           END AS segment
    FROM rfm_scored
)
SELECT segment,
       COUNT(*)                                                         AS customers,
       ROUND(SUM(monetary), 2)                                          AS revenue,
       ROUND(100.0 * SUM(monetary) / SUM(SUM(monetary)) OVER (), 2)     AS pct_of_revenue,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)               AS pct_of_customers
FROM rfm_segmented
GROUP BY segment
ORDER BY revenue DESC;


-- C7. Do repeat customers have a better first-order delivery experience than one-time customers?
-- Looks at each person's FIRST valid order (delivered orders only) and compares those who later ordered
-- again with those who never did. Correlation only: it shows whether delivery on order 1 separates the groups.
-- Technique: ROW_NUMBER to isolate the first order, conditional aggregation.
WITH person_orders AS (
    SELECT c.customer_unique_id,
           o.order_id,
           o.order_status,
           o.order_purchase_timestamp,
           o.order_delivered_customer_date,
           o.order_estimated_delivery_date
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
      AND EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id)
),
ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (PARTITION BY customer_unique_id ORDER BY order_purchase_timestamp, order_id) AS order_no,
           COUNT(*)     OVER (PARTITION BY customer_unique_id)                                              AS total_orders
    FROM person_orders
),
order_review AS (
    SELECT order_id, AVG(review_score) AS review_score FROM order_reviews GROUP BY order_id
)
SELECT CASE WHEN r.total_orders > 1 THEN 'repeat customers' ELSE 'one-time customers' END AS customer_type,
       COUNT(*)                                                                             AS first_orders_delivered,
       ROUND(100.0 * SUM(CASE WHEN JULIANDAY(DATE(r.order_delivered_customer_date)) > JULIANDAY(DATE(r.order_estimated_delivery_date))
                              THEN 1 ELSE 0 END) / COUNT(*), 2)                             AS first_order_late_pct,
       ROUND(AVG(rv.review_score), 3)                                                       AS first_order_avg_review
FROM ranked r
LEFT JOIN order_review rv ON rv.order_id = r.order_id
WHERE r.order_no = 1
  AND r.order_status = 'delivered'
  AND r.order_delivered_customer_date IS NOT NULL
GROUP BY CASE WHEN r.total_orders > 1 THEN 'repeat customers' ELSE 'one-time customers' END
ORDER BY customer_type;
