-- =====================================================================
-- 04_sellers_products.sql  |  Sellers and products
-- Run: python src/run_queries.py sql/04_sellers_products.sql
--
-- Revenue = SUM(order_items.price) on valid orders
-- (order_status NOT IN ('canceled', 'unavailable')). Freight excluded.
-- Review score per order = average of that order's review scores (a few orders have
-- several reviews). Orders with no review are left out of review averages.
-- Seller review score = average of the per-order scores of orders containing that seller.
--
-- Portability: standard SQL (CTEs, NTILE, window sums). Runs on SQLite and PostgreSQL unchanged.
-- =====================================================================


-- S1. Who are the 10 top and 10 bottom sellers by revenue, with their order count and review score?
-- Technique: two ROW_NUMBER rankings (descending and ascending) in one pass.
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
),
seller_stats AS (
    SELECT i.seller_id,
           s.seller_state,
           SUM(i.price)                  AS revenue,
           COUNT(DISTINCT i.order_id)    AS orders,
           AVG(r.review_score)           AS avg_review_score
    FROM order_items i
    JOIN orders  o ON o.order_id  = i.order_id
    JOIN sellers s ON s.seller_id = i.seller_id
    LEFT JOIN order_review r ON r.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY i.seller_id, s.seller_state
),
ranked AS (
    SELECT *,
           ROW_NUMBER() OVER (ORDER BY revenue DESC, seller_id) AS rank_top,
           ROW_NUMBER() OVER (ORDER BY revenue ASC,  seller_id) AS rank_bottom
    FROM seller_stats
)
SELECT CASE WHEN rank_top <= 10 THEN 'top 10' ELSE 'bottom 10' END AS group_name,
       seller_id,
       seller_state,
       ROUND(revenue, 2)          AS revenue,
       orders,
       ROUND(avg_review_score, 2) AS avg_review_score
FROM ranked
WHERE rank_top <= 10 OR rank_bottom <= 10
ORDER BY revenue DESC;


-- S2. How concentrated is revenue among sellers? Revenue share by seller decile.
-- Decile 1 = the top 10% of sellers by revenue.
-- Technique: NTILE(10) over revenue, cumulative share with a running SUM.
WITH seller_revenue AS (
    SELECT i.seller_id, SUM(i.price) AS revenue
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY i.seller_id
),
deciles AS (
    SELECT seller_id, revenue,
           NTILE(10) OVER (ORDER BY revenue DESC, seller_id) AS revenue_decile
    FROM seller_revenue
)
SELECT revenue_decile,
       COUNT(*)                                                                 AS sellers,
       ROUND(SUM(revenue), 2)                                                   AS revenue,
       ROUND(100.0 * SUM(revenue) / SUM(SUM(revenue)) OVER (), 2)               AS revenue_share_pct,
       ROUND(100.0 * SUM(SUM(revenue)) OVER (ORDER BY revenue_decile)
                   / SUM(SUM(revenue)) OVER (), 2)                              AS cumulative_share_pct
FROM deciles
GROUP BY revenue_decile
ORDER BY revenue_decile;


-- S3. What share of revenue comes from the top 1%, top 10% and top 20% of sellers?
-- Technique: PERCENT_RANK on revenue, then conditional sums.
-- percent_rank = 0 for the biggest seller, so "top X%" is percent_rank < X.
WITH seller_revenue AS (
    SELECT i.seller_id, SUM(i.price) AS revenue
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY i.seller_id
),
ranked AS (
    SELECT seller_id, revenue,
           PERCENT_RANK() OVER (ORDER BY revenue DESC) AS pct_rank
    FROM seller_revenue
)
SELECT COUNT(*)                                                                                   AS sellers,
       SUM(CASE WHEN pct_rank < 0.01 THEN 1 ELSE 0 END)                                           AS top_1pct_sellers,
       ROUND(100.0 * SUM(CASE WHEN pct_rank < 0.01 THEN revenue ELSE 0 END) / SUM(revenue), 2)    AS top_1pct_revenue_share,
       SUM(CASE WHEN pct_rank < 0.10 THEN 1 ELSE 0 END)                                           AS top_10pct_sellers,
       ROUND(100.0 * SUM(CASE WHEN pct_rank < 0.10 THEN revenue ELSE 0 END) / SUM(revenue), 2)    AS top_10pct_revenue_share,
       SUM(CASE WHEN pct_rank < 0.20 THEN 1 ELSE 0 END)                                           AS top_20pct_sellers,
       ROUND(100.0 * SUM(CASE WHEN pct_rank < 0.20 THEN revenue ELSE 0 END) / SUM(revenue), 2)    AS top_20pct_revenue_share
FROM ranked;


-- S4. How many items does an average order contain?
-- Technique: two-level aggregation, then distribution.
WITH order_sizes AS (
    SELECT i.order_id, COUNT(*) AS items
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY i.order_id
)
SELECT CASE WHEN items >= 4 THEN '4+' ELSE CAST(items AS TEXT) END AS items_in_order,
       COUNT(*)                                                    AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)          AS pct_of_orders,
       ROUND((SELECT AVG(items) FROM order_sizes), 3)              AS avg_items_per_order_overall
FROM order_sizes
GROUP BY CASE WHEN items >= 4 THEN '4+' ELSE CAST(items AS TEXT) END
ORDER BY items_in_order;


-- S5. Per category: items per order and freight as a share of price.
-- A high freight share means shipping is a large part of what the customer pays on top of the product.
-- Only categories with at least 200 orders are shown.
-- Technique: GROUP BY with ratio of sums.
SELECT p.category_en                                              AS category,
       COUNT(DISTINCT i.order_id)                                 AS orders,
       ROUND(1.0 * COUNT(*) / COUNT(DISTINCT i.order_id), 3)      AS items_per_order,
       ROUND(AVG(i.price), 2)                                     AS avg_item_price,
       ROUND(AVG(i.freight_value), 2)                             AS avg_freight,
       ROUND(100.0 * SUM(i.freight_value) / SUM(i.price), 1)      AS freight_pct_of_price
FROM order_items i
JOIN orders   o ON o.order_id   = i.order_id
JOIN products p ON p.product_id = i.product_id
WHERE o.order_status NOT IN ('canceled', 'unavailable')
GROUP BY p.category_en
HAVING COUNT(DISTINCT i.order_id) >= 200
ORDER BY freight_pct_of_price DESC;


-- S6. Which high-revenue categories have below-average review scores?
-- High revenue = top quartile of categories by revenue (NTILE(4) = 1).
-- Review grain = one value per (category, order), so multi-item orders are not over-weighted.
-- score_gap = category average minus the overall average (negative = worse than average).
-- Technique: NTILE, CTEs, window average for the benchmark.
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score
    FROM order_reviews
    GROUP BY order_id
),
category_orders AS (
    SELECT p.category_en AS category,
           i.order_id,
           SUM(i.price)  AS revenue
    FROM order_items i
    JOIN orders   o ON o.order_id   = i.order_id
    JOIN products p ON p.product_id = i.product_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY p.category_en, i.order_id
),
category_stats AS (
    SELECT co.category,
           SUM(co.revenue)       AS revenue,
           COUNT(*)              AS orders,
           AVG(r.review_score)   AS avg_review_score
    FROM category_orders co
    LEFT JOIN order_review r ON r.order_id = co.order_id
    GROUP BY co.category
),
benchmarked AS (
    SELECT *,
           NTILE(4) OVER (ORDER BY revenue DESC)                          AS revenue_quartile,
           (SELECT AVG(review_score) FROM order_review)                   AS overall_avg_score
    FROM category_stats
)
SELECT category,
       ROUND(revenue, 2)                          AS revenue,
       orders,
       ROUND(avg_review_score, 2)                 AS avg_review_score,
       ROUND(avg_review_score - overall_avg_score, 2) AS score_gap_vs_overall
FROM benchmarked
WHERE revenue_quartile = 1
  AND avg_review_score < overall_avg_score
ORDER BY score_gap_vs_overall;


-- S7. For the high-revenue categories, is a low review score explained by late delivery?
-- High revenue = top quartile of categories by revenue. Grain: one row per (category, delivered order with a review).
-- If the on-time score is also low, delivery does not explain the category's rating.
-- Technique: NTILE, conditional AVG, correlated benchmark.
WITH order_review AS (
    SELECT order_id, AVG(review_score) AS review_score FROM order_reviews GROUP BY order_id
),
category_orders AS (
    SELECT p.category_en AS category,
           i.order_id,
           SUM(i.price)  AS revenue
    FROM order_items i
    JOIN orders   o ON o.order_id   = i.order_id
    JOIN products p ON p.product_id = i.product_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY p.category_en, i.order_id
),
top_categories AS (
    SELECT category
    FROM (SELECT category, NTILE(4) OVER (ORDER BY SUM(revenue) DESC) AS quartile
          FROM category_orders GROUP BY category) t
    WHERE quartile = 1
),
delivered AS (
    SELECT co.category,
           co.order_id,
           r.review_score,
           CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date))
                THEN 1 ELSE 0 END AS is_late
    FROM category_orders co
    JOIN orders o        ON o.order_id = co.order_id
    JOIN order_review r  ON r.order_id = co.order_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
      AND co.category IN (SELECT category FROM top_categories)
)
SELECT category,
       COUNT(*)                                                         AS delivered_reviewed_orders,
       ROUND(100.0 * SUM(is_late) / COUNT(*), 2)                        AS late_pct,
       ROUND(AVG(CASE WHEN is_late = 0 THEN review_score END), 3)       AS avg_score_on_time,
       ROUND(AVG(CASE WHEN is_late = 1 THEN review_score END), 3)       AS avg_score_late,
       ROUND(AVG(review_score), 3)                                      AS avg_score_all
FROM delivered
GROUP BY category
ORDER BY avg_score_on_time;


-- S8. Do the top 10% of sellers (by revenue) deliver better than the rest?
-- Rates are weighted by order (each seller-order counts once), so big sellers count in proportion to volume.
-- Technique: NTILE(10), conditional aggregation by group.
WITH seller_revenue AS (
    SELECT i.seller_id, SUM(i.price) AS revenue
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status NOT IN ('canceled', 'unavailable')
    GROUP BY i.seller_id
),
seller_group AS (
    SELECT seller_id,
           CASE WHEN NTILE(10) OVER (ORDER BY revenue DESC, seller_id) = 1
                THEN 'top 10% of sellers' ELSE 'other 90% of sellers' END AS seller_group
    FROM seller_revenue
),
order_review AS (
    SELECT order_id, AVG(review_score) AS review_score FROM order_reviews GROUP BY order_id
),
seller_orders AS (
    SELECT DISTINCT i.seller_id, i.order_id
    FROM order_items i
    JOIN orders o ON o.order_id = i.order_id
    WHERE o.order_status = 'delivered' AND o.order_delivered_customer_date IS NOT NULL
)
SELECT g.seller_group,
       COUNT(DISTINCT g.seller_id)                                      AS sellers,
       COUNT(*)                                                         AS delivered_seller_orders,
       ROUND(100.0 * SUM(CASE WHEN JULIANDAY(DATE(o.order_delivered_customer_date)) > JULIANDAY(DATE(o.order_estimated_delivery_date))
                              THEN 1 ELSE 0 END) / COUNT(*), 2)         AS late_delivery_pct,
       ROUND(AVG(r.review_score), 3)                                    AS avg_review_score
FROM seller_orders so
JOIN seller_group g       ON g.seller_id = so.seller_id
JOIN orders o             ON o.order_id  = so.order_id
LEFT JOIN order_review r  ON r.order_id  = so.order_id
GROUP BY g.seller_group
ORDER BY g.seller_group DESC;
