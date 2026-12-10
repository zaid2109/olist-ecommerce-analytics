# Data quality summary

All figures come from `sql/01_data_quality.sql` (run with `python src/run_queries.py sql/01_data_quality.sql`).

## What the checks found

| Area | Result |
|---|---|
| Row counts | 99,441 orders, 112,650 order items, 103,886 payment rows, 99,224 reviews, 32,951 products, 3,095 sellers, 1,000,163 geolocation rows |
| Keys | `order_id` and `customer_id` are unique. 99,441 `customer_id` rows map to 96,096 real people (`customer_unique_id`), so 3,345 rows are repeat appearances of the same person |
| Orders with no items | 775 (603 `unavailable`, 164 `canceled`, 5 `created`, 2 `invoiced`, 1 `shipped`) |
| Items with no order | 0 |
| Delivered orders with no delivery date | 8 of 96,478 |
| Canceled orders that do have a delivery date | 6 |
| Delivery timestamp earlier than carrier pickup | 23 orders |
| Missing approval timestamp | 160 orders |
| Reviews | `review_id` repeats on 814 rows; 551 extra reviews sit on orders that have more than one review. 768 orders have no review |
| Payments | 2,961 orders have more than one payment row. 9 payment rows have value 0, 2 have 0 instalments, 3 have type `not_defined` |
| Items vs payments | For 98,665 orders with both, item price plus freight matches the amount paid within 1 cent on 98,285; 249 differ by more than 1 BRL |
| Products | 610 products have no category (set to `unknown`). 2 Portuguese categories have no English translation (`pc_gamer`, `portateis_cozinha_e_preparadores_de_alimentos`); the Portuguese name is kept |
| Calendar | Only 2017-01 to 2018-08 are full months. 2016 has 329 orders in total and 2018-09 / 2018-10 have 16 and 4 |

## Decisions

1. **Customer identity.** A person is `customer_unique_id`. `customer_id` is generated per order and is never used to count customers.
2. **Revenue.** Revenue is `SUM(order_items.price)` (freight excluded) over orders whose status is not `canceled` or `unavailable`. Orders still in progress (`shipped`, `invoiced`, `processing`, `approved`, `created`) are kept for revenue because they hold real items, but the 775 orders with no items contribute nothing either way.
3. **Delivery metrics.** Only `delivered` orders with a non-null `order_delivered_customer_date` are used for delivery time, delay and late rate. This drops 8 delivered orders.
4. **Time window.** Trend, growth and cohort analyses use 2017-01 to 2018-08. Months outside the window are too thin to compare.
5. **Reviews.** Orders with several reviews are collapsed to one value per order (the average score) before joining, so joins do not duplicate order rows.
6. **Payments.** Payment rows are aggregated to one row per order before joining, for the same reason.
7. **Column renames.** `product_name_lenght` and `product_description_lenght` are loaded as `product_name_length` and `product_description_length`.
