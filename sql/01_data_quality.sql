-- =====================================================================
-- 01_data_quality.sql  |  Data quality checks
-- Run: python src/run_queries.py sql/01_data_quality.sql
-- Portable SQL (SQLite / PostgreSQL) unless noted.
-- =====================================================================

-- DQ1. Business question: how big is each table?
SELECT 'customers' AS table_name, COUNT(*) AS row_count FROM customers
UNION ALL SELECT 'orders',          COUNT(*) FROM orders
UNION ALL SELECT 'order_items',     COUNT(*) FROM order_items
UNION ALL SELECT 'order_payments',  COUNT(*) FROM order_payments
UNION ALL SELECT 'order_reviews',   COUNT(*) FROM order_reviews
UNION ALL SELECT 'products',        COUNT(*) FROM products
UNION ALL SELECT 'sellers',         COUNT(*) FROM sellers
UNION ALL SELECT 'geolocation',     COUNT(*) FROM geolocation
UNION ALL SELECT 'product_category_name_translation', COUNT(*) FROM product_category_name_translation;

-- DQ2. Business question: are key fields populated?
-- (null counts for identifiers and the fields every metric depends on)
SELECT 'orders.customer_id'                  AS field, SUM(CASE WHEN customer_id IS NULL THEN 1 ELSE 0 END) AS null_rows FROM orders
UNION ALL SELECT 'orders.order_purchase_timestamp',    SUM(CASE WHEN order_purchase_timestamp IS NULL THEN 1 ELSE 0 END) FROM orders
UNION ALL SELECT 'orders.order_approved_at',           SUM(CASE WHEN order_approved_at IS NULL THEN 1 ELSE 0 END) FROM orders
UNION ALL SELECT 'orders.order_delivered_customer_date', SUM(CASE WHEN order_delivered_customer_date IS NULL THEN 1 ELSE 0 END) FROM orders
UNION ALL SELECT 'orders.order_estimated_delivery_date', SUM(CASE WHEN order_estimated_delivery_date IS NULL THEN 1 ELSE 0 END) FROM orders
UNION ALL SELECT 'customers.customer_unique_id',       SUM(CASE WHEN customer_unique_id IS NULL THEN 1 ELSE 0 END) FROM customers
UNION ALL SELECT 'order_items.price',                  SUM(CASE WHEN price IS NULL THEN 1 ELSE 0 END) FROM order_items
UNION ALL SELECT 'products.product_category_name',     SUM(CASE WHEN product_category_name IS NULL THEN 1 ELSE 0 END) FROM products
UNION ALL SELECT 'order_reviews.review_score',         SUM(CASE WHEN review_score IS NULL THEN 1 ELSE 0 END) FROM order_reviews;

-- DQ3. Business question: are identifiers duplicated where they should be unique?
-- customer_id is per order (should be unique); customer_unique_id is a person (may repeat).
SELECT 'customers: customer_id duplicates'        AS check_name,
       COUNT(*) - COUNT(DISTINCT customer_id)     AS duplicate_rows
FROM customers
UNION ALL
SELECT 'customers: customer_unique_id repeats (expected, same person)',
       COUNT(*) - COUNT(DISTINCT customer_unique_id)
FROM customers
UNION ALL
SELECT 'orders: order_id duplicates', COUNT(*) - COUNT(DISTINCT order_id) FROM orders
UNION ALL
SELECT 'order_reviews: review_id duplicates', COUNT(*) - COUNT(DISTINCT review_id) FROM order_reviews
UNION ALL
SELECT 'order_reviews: extra reviews on orders with more than one',
       COALESCE(SUM(n - 1), 0)
FROM (SELECT order_id, COUNT(*) AS n FROM order_reviews GROUP BY order_id) t
WHERE n > 1
UNION ALL
SELECT 'order_payments: orders with more than one payment row',
       COUNT(*)
FROM (SELECT order_id FROM order_payments GROUP BY order_id HAVING COUNT(*) > 1) t;

-- DQ4. Business question: orphans in either direction between orders and items
SELECT 'orders with no items' AS check_name, COUNT(*) AS n
FROM orders o
WHERE NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id)
UNION ALL
SELECT 'items with no order', COUNT(*)
FROM order_items i
WHERE NOT EXISTS (SELECT 1 FROM orders o WHERE o.order_id = i.order_id)
UNION ALL
SELECT 'orders with no payment row', COUNT(*)
FROM orders o
WHERE NOT EXISTS (SELECT 1 FROM order_payments p WHERE p.order_id = o.order_id)
UNION ALL
SELECT 'orders with no review', COUNT(*)
FROM orders o
WHERE NOT EXISTS (SELECT 1 FROM order_reviews r WHERE r.order_id = o.order_id);

-- DQ5. Business question: what is the status mix, and which statuses have no items?
SELECT o.order_status,
       COUNT(*)                                                    AS orders,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)          AS pct_of_orders,
       SUM(CASE WHEN NOT EXISTS (SELECT 1 FROM order_items i WHERE i.order_id = o.order_id)
                THEN 1 ELSE 0 END)                                 AS orders_without_items
FROM orders o
GROUP BY o.order_status
ORDER BY orders DESC;

-- DQ6. Business question: do delivered orders have a delivery date? Do non-delivered ones have one?
SELECT order_status,
       SUM(CASE WHEN order_delivered_customer_date IS NULL THEN 1 ELSE 0 END)     AS missing_delivery_date,
       SUM(CASE WHEN order_delivered_customer_date IS NOT NULL THEN 1 ELSE 0 END) AS has_delivery_date
FROM orders
GROUP BY order_status
ORDER BY missing_delivery_date DESC;

-- DQ7. Business question: are there impossible timestamps?
-- (delivered before purchase, delivered before carrier pickup, approved before purchase)
SELECT 'delivered before purchase' AS check_name, COUNT(*) AS n
FROM orders WHERE order_delivered_customer_date < order_purchase_timestamp
UNION ALL
SELECT 'delivered to customer before carrier pickup', COUNT(*)
FROM orders WHERE order_delivered_customer_date < order_delivered_carrier_date
UNION ALL
SELECT 'approved before purchase', COUNT(*)
FROM orders WHERE order_approved_at < order_purchase_timestamp;

-- DQ8. Business question: what period does the data cover, and is every month complete?
-- Month counts expose thin edge months (very early 2016 and late 2018).
SELECT SUBSTR(order_purchase_timestamp, 1, 7) AS order_month,
       COUNT(*)                               AS orders
FROM orders
GROUP BY SUBSTR(order_purchase_timestamp, 1, 7)
ORDER BY order_month;

-- DQ9. Business question: do order totals reconcile between items and payments?
-- Compares SUM(price + freight) to SUM(payment_value) per order, for orders that have both.
WITH item_totals AS (
    SELECT order_id, SUM(price + freight_value) AS items_total FROM order_items GROUP BY order_id
), pay_totals AS (
    SELECT order_id, SUM(payment_value) AS paid_total FROM order_payments GROUP BY order_id
)
SELECT COUNT(*)                                                                    AS orders_compared,
       SUM(CASE WHEN ABS(i.items_total - p.paid_total) <= 0.01 THEN 1 ELSE 0 END)  AS matching_within_1_cent,
       SUM(CASE WHEN ABS(i.items_total - p.paid_total) >  1.00 THEN 1 ELSE 0 END)  AS differing_by_over_1,
       ROUND(SUM(i.items_total), 2)                                                AS items_total,
       ROUND(SUM(p.paid_total), 2)                                                 AS paid_total
FROM item_totals i
JOIN pay_totals p ON p.order_id = i.order_id;

-- DQ10. Business question: which product categories lack a translation or a category at all?
SELECT CASE WHEN product_category_name IS NULL THEN '(no category)' ELSE product_category_name END AS product_category_name,
       category_en,
       COUNT(*) AS products
FROM products
WHERE product_category_name IS NULL
   OR product_category_name NOT IN (SELECT product_category_name FROM product_category_name_translation)
GROUP BY product_category_name, category_en;

-- DQ11. Business question: do any price / freight / score values look implausible?
SELECT 'items with price <= 0'            AS check_name, COUNT(*) AS n FROM order_items WHERE price <= 0
UNION ALL SELECT 'items with negative freight',       COUNT(*) FROM order_items WHERE freight_value < 0
UNION ALL SELECT 'payments with value <= 0',          COUNT(*) FROM order_payments WHERE payment_value <= 0
UNION ALL SELECT 'payments with installments = 0',    COUNT(*) FROM order_payments WHERE payment_installments = 0
UNION ALL SELECT 'review scores outside 1-5',         COUNT(*) FROM order_reviews WHERE review_score NOT BETWEEN 1 AND 5
UNION ALL SELECT 'payment_type = not_defined',        COUNT(*) FROM order_payments WHERE payment_type = 'not_defined';

-- DQ12. Business question: how are the two customer keys related?
SELECT COUNT(*)                                     AS customer_id_rows,
       COUNT(DISTINCT customer_unique_id)           AS unique_people,
       ROUND(1.0 * COUNT(*) / COUNT(DISTINCT customer_unique_id), 4) AS rows_per_person
FROM customers;
