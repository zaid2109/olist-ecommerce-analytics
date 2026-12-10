-- =====================================================================
-- 06_views_for_powerbi.sql  |  Views exported to Power BI
-- Run: python src/run_queries.py sql/06_views_for_powerbi.sql
--      python src/export_views.py        (writes data/exports/<view>.csv)
--
-- Shared definitions (see docs/data_quality.md)
--   valid order      = order_status NOT IN ('canceled', 'unavailable')  -> is_valid_revenue = 1
--   revenue          = SUM(price), freight excluded
--   delay_days       = delivery date minus estimated date, at day level (positive = late)
--   is_late          = 1 if delay_days > 0, 0 if delivered on time or early, NULL if not delivered
--   trend window     = 2017-01 to 2018-08 (full months) in the monthly, cohort and delivery views
--   dates            = YYYY-MM-DD text
--
-- Portability: SQLite syntax. For PostgreSQL see the notes in files 02, 03 and 05
-- (SUBSTR -> TO_CHAR, JULIANDAY -> date subtraction / EXTRACT(EPOCH ...)).
-- =====================================================================

DROP VIEW IF EXISTS vw_orders_fact;
DROP VIEW IF EXISTS vw_order_items_fact;
DROP VIEW IF EXISTS vw_monthly_kpis;
DROP VIEW IF EXISTS vw_customer_rfm;
DROP VIEW IF EXISTS vw_cohort_retention;
DROP VIEW IF EXISTS vw_seller_scorecard;
DROP VIEW IF EXISTS vw_delivery_by_state;


-- ---------------------------------------------------------------------
-- vw_orders_fact
-- Grain: one row per order (99,441 rows).
-- Items, payments and reviews are pre-aggregated to order level before joining,
-- so no order is duplicated.
-- ---------------------------------------------------------------------
CREATE VIEW vw_orders_fact AS
WITH item_totals AS (
    SELECT order_id,
           COUNT(*)           AS item_count,
           SUM(price)         AS total_price,
           SUM(freight_value) AS total_freight
    FROM order_items
    GROUP BY order_id
),
payment_totals AS (
    SELECT order_id,
           SUM(payment_value) AS payment_total
    FROM order_payments
    GROUP BY order_id
),
review_totals AS (
    SELECT order_id,
           AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
)
SELECT o.order_id,
       o.customer_id,
       c.customer_unique_id,
       c.customer_state,
       c.customer_city,
       o.order_status,
       CASE WHEN o.order_status NOT IN ('canceled', 'unavailable') THEN 1 ELSE 0 END AS is_valid_revenue,
       DATE(o.order_purchase_timestamp)                 AS order_date,
       SUBSTR(o.order_purchase_timestamp, 1, 7) || '-01' AS order_month,
       DATE(o.order_approved_at)                        AS approved_date,
       DATE(o.order_delivered_carrier_date)             AS carrier_date,
       DATE(o.order_delivered_customer_date)            AS delivered_date,
       DATE(o.order_estimated_delivery_date)            AS estimated_delivery_date,
       COALESCE(it.item_count, 0)                       AS item_count,
       ROUND(COALESCE(it.total_price, 0), 2)            AS total_price,
       ROUND(COALESCE(it.total_freight, 0), 2)          AS total_freight,
       ROUND(pt.payment_total, 2)                       AS payment_total,
       CASE WHEN o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
            THEN ROUND(JULIANDAY(o.order_delivered_customer_date) - JULIANDAY(o.order_purchase_timestamp), 2) END AS delivery_days,
       CASE WHEN o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
            THEN CAST(JULIANDAY(DATE(o.order_delivered_customer_date)) - JULIANDAY(DATE(o.order_estimated_delivery_date)) AS INTEGER) END AS delay_days,
       CASE WHEN o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
            THEN CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date))
                      THEN 1 ELSE 0 END END             AS is_late,
       ROUND(rt.review_score, 2)                        AS review_score
FROM orders o
JOIN customers c           ON c.customer_id = o.customer_id
LEFT JOIN item_totals it    ON it.order_id  = o.order_id
LEFT JOIN payment_totals pt ON pt.order_id  = o.order_id
LEFT JOIN review_totals rt  ON rt.order_id  = o.order_id;


-- ---------------------------------------------------------------------
-- vw_order_items_fact
-- Grain: one row per order item (112,650 rows). Carries order date, status,
-- customer state, product category and seller so Power BI can slice revenue
-- by category, seller and state from one table.
-- ---------------------------------------------------------------------
CREATE VIEW vw_order_items_fact AS
SELECT i.order_id,
       i.order_item_id,
       DATE(o.order_purchase_timestamp)                  AS order_date,
       SUBSTR(o.order_purchase_timestamp, 1, 7) || '-01' AS order_month,
       o.order_status,
       CASE WHEN o.order_status NOT IN ('canceled', 'unavailable') THEN 1 ELSE 0 END AS is_valid_revenue,
       c.customer_state,
       i.product_id,
       p.category_en                                     AS product_category,
       i.seller_id,
       s.seller_state,
       ROUND(i.price, 2)                                 AS price,
       ROUND(i.freight_value, 2)                         AS freight_value
FROM order_items i
JOIN orders    o ON o.order_id    = i.order_id
JOIN customers c ON c.customer_id = o.customer_id
JOIN products  p ON p.product_id  = i.product_id
JOIN sellers   s ON s.seller_id   = i.seller_id;


-- ---------------------------------------------------------------------
-- vw_monthly_kpis
-- Grain: one row per purchase month, 2017-01 to 2018-08 (20 rows).
-- Revenue, orders and AOV use valid orders. Growth uses LAG. Delivery and
-- review metrics use delivered orders. new_customers = people whose first
-- valid order is in the month; active_customers = people with a valid order.
-- ---------------------------------------------------------------------
CREATE VIEW vw_monthly_kpis AS
WITH valid_orders AS (
    SELECT o.order_id,
           c.customer_unique_id,
           SUBSTR(o.order_purchase_timestamp, 1, 7) AS ym,
           SUM(i.price)                             AS revenue,
           SUM(i.freight_value)                     AS freight
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY o.order_id, c.customer_unique_id, SUBSTR(o.order_purchase_timestamp, 1, 7)
),
first_month AS (
    SELECT customer_unique_id, MIN(ym) AS first_ym FROM valid_orders GROUP BY customer_unique_id
),
monthly AS (
    SELECT v.ym,
           COUNT(*)                          AS orders,
           SUM(v.revenue)                    AS revenue,
           SUM(v.freight)                    AS freight,
           COUNT(DISTINCT v.customer_unique_id) AS active_customers,
           COUNT(DISTINCT CASE WHEN f.first_ym = v.ym THEN v.customer_unique_id END) AS new_customers
    FROM valid_orders v
    JOIN first_month f ON f.customer_unique_id = v.customer_unique_id
    WHERE v.ym BETWEEN '2017-01' AND '2018-08'
    GROUP BY v.ym
),
delivery AS (
    SELECT SUBSTR(o.order_purchase_timestamp, 1, 7) AS ym,
           COUNT(*)                                  AS delivered_orders,
           AVG(JULIANDAY(o.order_delivered_customer_date) - JULIANDAY(o.order_purchase_timestamp)) AS avg_delivery_days,
           100.0 * SUM(CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date)) THEN 1 ELSE 0 END) / COUNT(*) AS late_pct
    FROM orders o
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
    GROUP BY SUBSTR(o.order_purchase_timestamp, 1, 7)
),
reviews AS (
    SELECT SUBSTR(o.order_purchase_timestamp, 1, 7) AS ym,
           AVG(r.review_score)                       AS avg_review_score
    FROM orders o
    JOIN order_reviews r ON r.order_id = o.order_id
    GROUP BY SUBSTR(o.order_purchase_timestamp, 1, 7)
)
SELECT m.ym || '-01'                                         AS month_start,
       m.orders,
       ROUND(m.revenue, 2)                                   AS revenue,
       ROUND(m.revenue / m.orders, 2)                        AS avg_order_value,
       ROUND(m.freight, 2)                                   AS freight,
       m.active_customers,
       m.new_customers,
       ROUND(100.0 * (m.revenue - LAG(m.revenue, 1)  OVER w) / NULLIF(LAG(m.revenue, 1)  OVER w, 0), 2) AS revenue_mom_pct,
       ROUND(100.0 * (m.revenue - LAG(m.revenue, 12) OVER w) / NULLIF(LAG(m.revenue, 12) OVER w, 0), 2) AS revenue_yoy_pct,
       ROUND(AVG(m.revenue) OVER (ORDER BY m.ym ROWS BETWEEN 2 PRECEDING AND CURRENT ROW), 2)         AS revenue_rolling_3m,
       d.delivered_orders,
       ROUND(d.avg_delivery_days, 2)                         AS avg_delivery_days,
       ROUND(d.late_pct, 2)                                  AS late_pct,
       ROUND(r.avg_review_score, 3)                          AS avg_review_score
FROM monthly m
LEFT JOIN delivery d ON d.ym = m.ym
LEFT JOIN reviews  r ON r.ym = m.ym
WINDOW w AS (ORDER BY m.ym)
ORDER BY m.ym;


-- ---------------------------------------------------------------------
-- vw_customer_rfm
-- Grain: one row per unique customer (customer_unique_id) with at least one
-- valid order that has items (about 95k rows).
-- Scoring and segment rules are documented in 03_customers_cohorts_rfm.sql (C5).
-- R and M are NTILE(5) quintiles; F uses fixed bands (1 order = 1, 2 = 3, 3+ = 5)
-- because 97% of customers have exactly one order.
-- ---------------------------------------------------------------------
CREATE VIEW vw_customer_rfm AS
WITH person_orders AS (
    SELECT c.customer_unique_id,
           c.customer_state,
           o.order_id,
           o.order_purchase_timestamp AS purchase_ts,
           SUM(i.price)               AS order_revenue
    FROM orders o
    JOIN customers   c ON c.customer_id = o.customer_id
    JOIN order_items i ON i.order_id    = o.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY c.customer_unique_id, c.customer_state, o.order_id, o.order_purchase_timestamp
),
latest_state AS (
    SELECT customer_unique_id, customer_state,
           ROW_NUMBER() OVER (PARTITION BY customer_unique_id ORDER BY purchase_ts DESC, order_id) AS rn
    FROM person_orders
),
snapshot AS (
    SELECT MAX(order_purchase_timestamp) AS snapshot_ts FROM orders
),
rfm_base AS (
    SELECT p.customer_unique_id,
           MIN(p.purchase_ts)                                                           AS first_ts,
           MAX(p.purchase_ts)                                                           AS last_ts,
           JULIANDAY((SELECT snapshot_ts FROM snapshot)) - JULIANDAY(MAX(p.purchase_ts)) AS recency_days,
           COUNT(DISTINCT p.order_id)                                                   AS frequency,
           SUM(p.order_revenue)                                                         AS monetary
    FROM person_orders p
    GROUP BY p.customer_unique_id
),
rfm_scored AS (
    SELECT *,
           NTILE(5) OVER (ORDER BY recency_days DESC, customer_unique_id) AS r_score,
           CASE WHEN frequency = 1 THEN 1 WHEN frequency = 2 THEN 3 ELSE 5 END AS f_score,
           NTILE(5) OVER (ORDER BY monetary, customer_unique_id)          AS m_score
    FROM rfm_base
)
SELECT s.customer_unique_id,
       ls.customer_state,
       DATE(s.first_ts)                 AS first_order_date,
       DATE(s.last_ts)                  AS last_order_date,
       ROUND(s.recency_days, 1)         AS recency_days,
       s.frequency,
       ROUND(s.monetary, 2)             AS monetary,
       s.r_score,
       s.f_score,
       s.m_score,
       CASE
           WHEN s.r_score >= 4 AND s.f_score >= 3                    THEN 'Champions'
           WHEN s.r_score  = 3 AND s.f_score >= 3                    THEN 'Loyal'
           WHEN s.r_score <= 2 AND s.f_score >= 3                    THEN 'At Risk'
           WHEN s.r_score >= 4 AND s.f_score  = 1 AND s.m_score >= 4 THEN 'New High Value'
           WHEN s.r_score >= 4 AND s.f_score  = 1                    THEN 'Recent Buyers'
           WHEN s.r_score  = 3 AND s.f_score  = 1                    THEN 'Needs Attention'
           WHEN s.r_score  = 2 AND s.f_score  = 1                    THEN 'Hibernating'
           ELSE                                                           'Lost'
       END AS segment
FROM rfm_scored s
JOIN latest_state ls ON ls.customer_unique_id = s.customer_unique_id AND ls.rn = 1;


-- ---------------------------------------------------------------------
-- vw_cohort_retention
-- Grain: one row per (acquisition cohort month, months since first order).
-- Cohorts 2017-01 to 2018-08; activity counted up to 2018-08. Months that have not
-- happened yet are absent (no row); observable months with no returning customers
-- are explicit zeros.
-- retention_pct = customers ordering in that month / cohort size at month 0.
-- ---------------------------------------------------------------------
CREATE VIEW vw_cohort_retention AS
WITH person_months AS (
    SELECT DISTINCT c.customer_unique_id,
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
counts AS (
    SELECT cohort_month, months_since_first, COUNT(DISTINCT customer_unique_id) AS active_customers
    FROM activity
    GROUP BY cohort_month, months_since_first
),
cohorts AS (
    SELECT cohort_month,
           CAST(SUBSTR(cohort_month, 1, 4) AS INTEGER) * 12 + CAST(SUBSTR(cohort_month, 6, 2) AS INTEGER) AS cohort_idx,
           COUNT(*) AS cohort_size
    FROM first_month
    WHERE cohort_month BETWEEN '2017-01' AND '2018-08'
    GROUP BY cohort_month
),
offsets AS (
    SELECT 0 AS m UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
    UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9
    UNION ALL SELECT 10 UNION ALL SELECT 11 UNION ALL SELECT 12 UNION ALL SELECT 13 UNION ALL SELECT 14
    UNION ALL SELECT 15 UNION ALL SELECT 16 UNION ALL SELECT 17 UNION ALL SELECT 18 UNION ALL SELECT 19
)
SELECT c.cohort_month || '-01'                                  AS cohort_month,
       o.m                                                      AS months_since_first,
       c.cohort_size,
       COALESCE(n.active_customers, 0)                          AS active_customers,
       ROUND(100.0 * COALESCE(n.active_customers, 0) / c.cohort_size, 3) AS retention_pct
FROM cohorts c
JOIN offsets o ON c.cohort_idx + o.m <= 2018 * 12 + 8
LEFT JOIN counts n ON n.cohort_month = c.cohort_month AND n.months_since_first = o.m
ORDER BY c.cohort_month, o.m;


-- ---------------------------------------------------------------------
-- vw_seller_scorecard
-- Grain: one row per seller with at least one valid order (about 3,050 rows).
-- Revenue, orders and review score use valid orders. Late metrics use the
-- seller's delivered orders (NULL when the seller has none).
-- revenue_decile 1 = top 10% of sellers by revenue.
-- ---------------------------------------------------------------------
CREATE VIEW vw_seller_scorecard AS
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
),
seller_sales AS (
    SELECT i.seller_id,
           SUM(i.price)               AS revenue,
           SUM(i.freight_value)       AS freight,
           COUNT(*)                   AS items_sold,
           COUNT(DISTINCT i.order_id) AS orders,
           MIN(DATE(o.order_purchase_timestamp)) AS first_sale_date,
           MAX(DATE(o.order_purchase_timestamp)) AS last_sale_date
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY i.seller_id
),
seller_reviews AS (
    SELECT i.seller_id, AVG(r.review_score) AS avg_review_score, COUNT(*) AS reviewed_orders
    FROM (SELECT DISTINCT i2.seller_id, i2.order_id
          FROM order_items i2
          JOIN orders o2 ON o2.order_id = i2.order_id
          WHERE o2.order_status NOT IN ('canceled', 'unavailable')) i
    JOIN order_review r ON r.order_id = i.order_id
    GROUP BY i.seller_id
),
seller_delivery AS (
    SELECT x.seller_id,
           COUNT(*)                                   AS delivered_orders,
           100.0 * SUM(x.is_late) / COUNT(*)          AS late_delivery_pct,
           100.0 * SUM(x.late_handover) / COUNT(*)    AS late_handover_pct
    FROM (SELECT i.seller_id, i.order_id,
                 MAX(CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date)) THEN 1 ELSE 0 END) AS is_late,
                 MAX(CASE WHEN o.order_delivered_carrier_date > i.shipping_limit_date THEN 1 ELSE 0 END) AS late_handover
          FROM order_items i
          JOIN orders o ON o.order_id = i.order_id
          WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
          GROUP BY i.seller_id, i.order_id) x
    GROUP BY x.seller_id
)
SELECT ss.seller_id,
       s.seller_state,
       s.seller_city,
       ROUND(ss.revenue, 2)                                   AS revenue,
       ss.orders,
       ss.items_sold,
       ROUND(ss.revenue / ss.items_sold, 2)                   AS avg_item_price,
       ROUND(100.0 * ss.freight / ss.revenue, 2)              AS freight_pct_of_price,
       ROUND(sr.avg_review_score, 3)                          AS avg_review_score,
       sr.reviewed_orders,
       sd.delivered_orders,
       ROUND(sd.late_delivery_pct, 2)                         AS late_delivery_pct,
       ROUND(sd.late_handover_pct, 2)                         AS late_handover_pct,
       ss.first_sale_date,
       ss.last_sale_date,
       RANK() OVER (ORDER BY ss.revenue DESC)                 AS revenue_rank,
       NTILE(10) OVER (ORDER BY ss.revenue DESC, ss.seller_id) AS revenue_decile,
       ROUND(100.0 * ss.revenue / SUM(ss.revenue) OVER (), 4) AS revenue_share_pct
FROM seller_sales ss
JOIN sellers s            ON s.seller_id  = ss.seller_id
LEFT JOIN seller_reviews sr  ON sr.seller_id = ss.seller_id
LEFT JOIN seller_delivery sd ON sd.seller_id = ss.seller_id;


-- ---------------------------------------------------------------------
-- vw_delivery_by_state
-- Grain: one row per customer state (27 rows), delivered orders only.
-- avg_delay_days is negative when orders arrive earlier than estimated.
-- Review averages are split by on-time and late so the gap is visible per state.
-- ---------------------------------------------------------------------
CREATE VIEW vw_delivery_by_state AS
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
),
delivered AS (
    SELECT c.customer_state,
           JULIANDAY(o.order_delivered_customer_date) - JULIANDAY(o.order_purchase_timestamp) AS delivery_days,
           JULIANDAY(DATE(o.order_delivered_customer_date)) - JULIANDAY(DATE(o.order_estimated_delivery_date)) AS delay_days,
           r.review_score
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    LEFT JOIN order_review r ON r.order_id = o.order_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
)
SELECT customer_state,
       COUNT(*)                                                                  AS delivered_orders,
       ROUND(AVG(delivery_days), 2)                                              AS avg_delivery_days,
       ROUND(AVG(delay_days), 2)                                                 AS avg_delay_days,
       ROUND(100.0 * SUM(CASE WHEN delay_days > 0 THEN 1 ELSE 0 END) / COUNT(*), 2) AS late_pct,
       ROUND(AVG(review_score), 3)                                               AS avg_review_score,
       ROUND(AVG(CASE WHEN delay_days >  0 THEN review_score END), 3)            AS avg_review_when_late,
       ROUND(AVG(CASE WHEN delay_days <= 0 THEN review_score END), 3)            AS avg_review_when_on_time
FROM delivered
GROUP BY customer_state
ORDER BY late_pct DESC;
