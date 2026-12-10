-- =====================================================================
-- 00_schema.sql  |  Olist E-Commerce Analytics
-- Schema of olist.db (SQLite). This file is executed by src/load_data.py
-- BEFORE the CSVs are inserted, so it is both documentation and the
-- source of truth for column types, keys and indexes.
--
-- Relationships (arrow = foreign key reference)
--   orders.customer_id          -> customers.customer_id
--   order_items.order_id        -> orders.order_id
--   order_items.product_id      -> products.product_id
--   order_items.seller_id       -> sellers.seller_id
--   order_payments.order_id     -> orders.order_id
--   order_reviews.order_id      -> orders.order_id
--   products.category_en        <- product_category_name_translation
--
-- Grain notes (important for avoiding double counting)
--   customers       one row per customer_id. customer_id is generated PER ORDER;
--                   customer_unique_id identifies the real person and can
--                   appear on several customer_id rows.
--   orders          one row per order.
--   order_items     one row per item in an order (order_id + order_item_id).
--   order_payments  one row per payment instrument used (an order can have
--                   several: voucher + card, instalment rows, ...).
--   order_reviews   usually one row per order, but a few orders have more than
--                   one review and review_id is NOT unique; no primary key.
--
-- Dates are stored as TEXT 'YYYY-MM-DD HH:MM:SS' so SQLite date functions work.
-- =====================================================================

CREATE TABLE customers (
    customer_id              TEXT PRIMARY KEY,
    customer_unique_id       TEXT NOT NULL,
    customer_zip_code_prefix TEXT,
    customer_city            TEXT,
    customer_state           TEXT
);

CREATE TABLE orders (
    order_id                      TEXT PRIMARY KEY,
    customer_id                   TEXT NOT NULL REFERENCES customers (customer_id),
    order_status                  TEXT NOT NULL,
    order_purchase_timestamp      TEXT,
    order_approved_at             TEXT,
    order_delivered_carrier_date  TEXT,
    order_delivered_customer_date TEXT,
    order_estimated_delivery_date TEXT
);

CREATE TABLE sellers (
    seller_id              TEXT PRIMARY KEY,
    seller_zip_code_prefix TEXT,
    seller_city            TEXT,
    seller_state           TEXT
);

-- category_en = English translation; falls back to the Portuguese name when no
-- translation exists, and to 'unknown' when the product has no category.
-- The source columns product_name_lenght / product_description_lenght are
-- misspelled in the CSV; they are renamed to *_length here.
CREATE TABLE products (
    product_id                 TEXT PRIMARY KEY,
    product_category_name      TEXT,
    category_en                TEXT NOT NULL,
    product_name_length        INTEGER,
    product_description_length INTEGER,
    product_photos_qty         INTEGER,
    product_weight_g           REAL,
    product_length_cm          REAL,
    product_height_cm          REAL,
    product_width_cm           REAL
);

CREATE TABLE product_category_name_translation (
    product_category_name         TEXT PRIMARY KEY,
    product_category_name_english TEXT NOT NULL
);

CREATE TABLE order_items (
    order_id            TEXT    NOT NULL REFERENCES orders (order_id),
    order_item_id       INTEGER NOT NULL,
    product_id          TEXT    NOT NULL REFERENCES products (product_id),
    seller_id           TEXT    NOT NULL REFERENCES sellers (seller_id),
    shipping_limit_date TEXT,
    price               REAL    NOT NULL,
    freight_value       REAL    NOT NULL,
    PRIMARY KEY (order_id, order_item_id)
);

CREATE TABLE order_payments (
    order_id             TEXT    NOT NULL REFERENCES orders (order_id),
    payment_sequential   INTEGER NOT NULL,
    payment_type         TEXT,
    payment_installments INTEGER,
    payment_value        REAL,
    PRIMARY KEY (order_id, payment_sequential)
);

CREATE TABLE order_reviews (
    review_id               TEXT NOT NULL,
    order_id                TEXT NOT NULL REFERENCES orders (order_id),
    review_score            INTEGER,
    review_comment_title    TEXT,
    review_comment_message  TEXT,
    review_creation_date    TEXT,
    review_answer_timestamp TEXT
);

-- Geolocation has many rows per zip prefix (no key). Not used in the analysis
-- queries; loaded for completeness.
CREATE TABLE geolocation (
    geolocation_zip_code_prefix TEXT,
    geolocation_lat             REAL,
    geolocation_lng             REAL,
    geolocation_city            TEXT,
    geolocation_state           TEXT
);

-- Indexes on join keys
CREATE INDEX idx_customers_unique   ON customers (customer_unique_id);
CREATE INDEX idx_customers_state    ON customers (customer_state);
CREATE INDEX idx_orders_customer    ON orders (customer_id);
CREATE INDEX idx_orders_status      ON orders (order_status);
CREATE INDEX idx_orders_purchase    ON orders (order_purchase_timestamp);
CREATE INDEX idx_items_order        ON order_items (order_id);
CREATE INDEX idx_items_product      ON order_items (product_id);
CREATE INDEX idx_items_seller       ON order_items (seller_id);
CREATE INDEX idx_payments_order     ON order_payments (order_id);
CREATE INDEX idx_reviews_order      ON order_reviews (order_id);
CREATE INDEX idx_products_category  ON products (category_en);
CREATE INDEX idx_geo_zip            ON geolocation (geolocation_zip_code_prefix);
