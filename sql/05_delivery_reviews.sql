-- =====================================================================
-- 05_delivery_reviews.sql  |  Delivery performance and reviews
-- Run: python src/run_queries.py sql/05_delivery_reviews.sql
--
-- Population: orders with order_status = 'delivered' AND a non-null
-- order_delivered_customer_date (8 delivered orders have none and are dropped).
-- Definitions
--   delivery_days = days from purchase to delivery to the customer.
--   delay_days    = delivery date minus estimated delivery date, compared at DAY level
--                   (the estimate is a date with no time). Positive = late, negative = early.
--   is_late       = delay_days > 0.
--   review score per order = average of that order's reviews (a few orders have several);
--                   orders with no review are left out of review averages.
--
-- Portability: SQLite syntax. For PostgreSQL replace
--   JULIANDAY(DATE(a)) - JULIANDAY(DATE(b))  with  (a::date - b::date)
--   JULIANDAY(a) - JULIANDAY(b)              with  EXTRACT(EPOCH FROM (a::timestamp - b::timestamp)) / 86400
--   SUBSTR(ts, 1, 7)                         with  TO_CHAR(ts::timestamp, 'YYYY-MM')
-- =====================================================================


-- D1. How long does delivery take, and how far off the estimate is it, by customer state?
-- Technique: date arithmetic, GROUP BY with conditional aggregation.
-- Delay is shown for all delivered orders (negative average = delivered earlier than estimated).
WITH delivered AS (
    SELECT o.order_id,
           c.customer_state,
           JULIANDAY(o.order_delivered_customer_date) - JULIANDAY(o.order_purchase_timestamp)  AS delivery_days,
           JULIANDAY(DATE(o.order_delivered_customer_date)) - JULIANDAY(DATE(o.order_estimated_delivery_date)) AS delay_days
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
)
SELECT customer_state,
       COUNT(*)                                              AS orders,
       ROUND(AVG(delivery_days), 1)                          AS avg_delivery_days,
       ROUND(AVG(delay_days), 1)                             AS avg_delay_days,
       ROUND(100.0 * SUM(CASE WHEN delay_days > 0 THEN 1 ELSE 0 END) / COUNT(*), 2) AS late_pct
FROM delivered
GROUP BY customer_state
ORDER BY late_pct DESC;


-- D2. What percent of orders are delivered late, month by month (by purchase month)?
-- Window 2017-01 to 2018-08 (full months only).
-- Technique: conditional aggregation over a month key.
WITH delivered AS (
    SELECT SUBSTR(o.order_purchase_timestamp, 1, 7) AS purchase_month,
           JULIANDAY(DATE(o.order_delivered_customer_date)) - JULIANDAY(DATE(o.order_estimated_delivery_date)) AS delay_days
    FROM orders o
    WHERE o.order_status = 'delivered'
      AND o.order_delivered_customer_date IS NOT NULL
      AND SUBSTR(o.order_purchase_timestamp, 1, 7) BETWEEN '2017-01' AND '2018-08'
)
SELECT purchase_month,
       COUNT(*)                                                                      AS delivered_orders,
       SUM(CASE WHEN delay_days > 0 THEN 1 ELSE 0 END)                               AS late_orders,
       ROUND(100.0 * SUM(CASE WHEN delay_days > 0 THEN 1 ELSE 0 END) / COUNT(*), 2)  AS late_pct
FROM delivered
GROUP BY purchase_month
ORDER BY purchase_month;


-- D3. How are review scores distributed (all reviews)?
-- Technique: GROUP BY with share of total via window.
SELECT review_score,
       COUNT(*)                                           AS reviews,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS pct_of_reviews
FROM order_reviews
GROUP BY review_score
ORDER BY review_score DESC;


-- D4. Do late orders get worse reviews than on-time orders?
-- Technique: CASE WHEN classification, join to a per-order review CTE (avoids duplicate rows).
-- This is a correlation: late orders may also differ in product, seller or region.
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
),
delivered AS (
    SELECT o.order_id,
           CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date))
                THEN 'late' ELSE 'on time or early' END AS delivery_status
    FROM orders o
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
)
SELECT d.delivery_status,
       COUNT(*)                                                           AS orders_with_review,
       ROUND(AVG(r.review_score), 3)                                      AS avg_review_score,
       ROUND(100.0 * SUM(CASE WHEN r.review_score <= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS pct_scores_1_or_2,
       ROUND(100.0 * SUM(CASE WHEN r.review_score >= 4.5 THEN 1 ELSE 0 END) / COUNT(*), 2) AS pct_scores_5
FROM delivered d
JOIN order_review r ON r.order_id = d.order_id
GROUP BY d.delivery_status
ORDER BY avg_review_score DESC;


-- D5. How does review score change as delays get longer?
-- Buckets: on time or early (delay <= 0), 1-3, 4-7 and 8+ days late.
-- Technique: CASE WHEN bucketing, join, GROUP BY.
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
),
delivered AS (
    SELECT o.order_id,
           JULIANDAY(DATE(o.order_delivered_customer_date)) - JULIANDAY(DATE(o.order_estimated_delivery_date)) AS delay_days
    FROM orders o
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
),
bucketed AS (
    SELECT order_id,
           CASE WHEN delay_days <= 0 THEN '1) on time or early'
                WHEN delay_days <= 3 THEN '2) 1-3 days late'
                WHEN delay_days <= 7 THEN '3) 4-7 days late'
                ELSE                      '4) 8+ days late' END AS delay_bucket
    FROM delivered
)
SELECT b.delay_bucket,
       COUNT(*)                                                                          AS orders_with_review,
       ROUND(AVG(r.review_score), 3)                                                     AS avg_review_score,
       ROUND(100.0 * SUM(CASE WHEN r.review_score <= 2 THEN 1 ELSE 0 END) / COUNT(*), 2) AS pct_scores_1_or_2
FROM bucketed b
JOIN order_review r ON r.order_id = b.order_id
GROUP BY b.delay_bucket
ORDER BY b.delay_bucket;


-- D6. Which sellers have the highest late-delivery rate (minimum 30 delivered orders)?
-- An order is attributed to every seller who ships an item in it.
-- late_delivery_pct = share of the seller's delivered orders that reached the customer after the estimate.
-- late_handover_pct = share of the seller's delivered items handed to the carrier after the shipping limit date
--                     (the part of the delay the seller controls directly).
-- Technique: HAVING with a minimum-volume threshold, conditional aggregation.
WITH seller_orders AS (
    SELECT i.seller_id,
           i.order_id,
           MAX(CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date))
                    THEN 1 ELSE 0 END) AS is_late,
           MAX(CASE WHEN o.order_delivered_carrier_date > i.shipping_limit_date THEN 1 ELSE 0 END) AS late_handover
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
    GROUP BY i.seller_id, i.order_id
)
SELECT so.seller_id,
       s.seller_state,
       COUNT(*)                                               AS delivered_orders,
       ROUND(100.0 * SUM(so.is_late) / COUNT(*), 2)           AS late_delivery_pct,
       ROUND(100.0 * SUM(so.late_handover) / COUNT(*), 2)     AS late_handover_pct
FROM seller_orders so
JOIN sellers s ON s.seller_id = so.seller_id
GROUP BY so.seller_id, s.seller_state
HAVING COUNT(*) >= 30
ORDER BY late_delivery_pct DESC, delivered_orders DESC
LIMIT 15;


-- D7. Where are the late orders in absolute numbers (volume), not just as a rate?
-- A small state with a high late rate can matter less than a big state with a moderate one.
-- Technique: GROUP BY with share of total via window, ordered by volume.
WITH delivered AS (
    SELECT c.customer_state,
           CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date))
                THEN 1 ELSE 0 END AS is_late
    FROM orders o
    JOIN customers c ON c.customer_id = o.customer_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
)
SELECT customer_state,
       COUNT(*)                                                          AS delivered_orders,
       SUM(is_late)                                                      AS late_orders,
       ROUND(100.0 * SUM(is_late) / COUNT(*), 2)                         AS late_pct,
       ROUND(100.0 * SUM(is_late) / SUM(SUM(is_late)) OVER (), 2)        AS share_of_all_late_orders_pct
FROM delivered
GROUP BY customer_state
ORDER BY late_orders DESC
LIMIT 8;


-- D8. How much of the lowest-score feedback comes from late orders?
-- Share of delivered orders that are late versus the share of 1 and 2 star reviews that come from them.
-- Technique: conditional aggregation over a joined per-order review.
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score FROM order_reviews GROUP BY order_id
),
delivered AS (
    SELECT o.order_id,
           r.review_score,
           CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date))
                THEN 1 ELSE 0 END AS is_late
    FROM orders o
    JOIN order_review r ON r.order_id = o.order_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
)
SELECT COUNT(*)                                                                         AS reviewed_delivered_orders,
       SUM(is_late)                                                                     AS late_orders,
       ROUND(100.0 * SUM(is_late) / COUNT(*), 2)                                        AS late_pct_of_orders,
       SUM(CASE WHEN review_score <= 2 THEN 1 ELSE 0 END)                               AS low_score_orders,
       SUM(CASE WHEN review_score <= 2 AND is_late = 1 THEN 1 ELSE 0 END)               AS low_score_and_late,
       ROUND(100.0 * SUM(CASE WHEN review_score <= 2 AND is_late = 1 THEN 1 ELSE 0 END)
             / SUM(CASE WHEN review_score <= 2 THEN 1 ELSE 0 END), 2)                   AS late_share_of_low_scores_pct,
       ROUND(AVG(review_score), 3)                                                      AS avg_score_all_delivered
FROM delivered;
