# Olist E-Commerce Analytics: SQL and Power BI case study

This project analyses about 100,000 orders placed on the Olist marketplace in Brazil between 2016 and 2018.
It uses SQL (SQLite, written in a portable style) and Python to answer questions about revenue growth, customer
retention, seller performance and delivery experience, and ends with five recommendations framed as business decisions.
It also produces clean datasets, DAX measures and a build specification for a five-page Power BI dashboard.

**Business questions**

1. How fast is revenue growing, and which categories and states drive it?
2. Do customers come back, and which customer segments hold the value?
3. How concentrated is the seller base, and do the biggest sellers perform better?
4. How reliable is delivery, where does it fail, and how much does it cost in review scores?

## Dataset

[Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) on Kaggle
(licence CC BY-NC-SA 4.0). It contains nine CSV files: customers, orders, order items, payments, reviews, products,
sellers, geolocation and a category-name translation. Only these public files are used.

The raw data is **not committed** to this repository. Download it from Kaggle and place the nine CSVs in `data/raw/`
(see [How to reproduce](#how-to-reproduce)). The cleaned Power BI exports in `data/exports/` are committed.

## Approach

**Tools.** SQLite for the analysis, Python 3.11+ with pandas and matplotlib for loading, exporting and charts, Jupyter
for the notebook, Power BI Desktop for the dashboard (built by hand from the exports and specification).

**Data-quality findings** (full list in [docs/data_quality.md](docs/data_quality.md), queries in `sql/01_data_quality.sql`):

- `customer_id` is generated per order; `customer_unique_id` identifies a real person. 99,441 `customer_id` rows map to
  96,096 people, so customers are always counted on `customer_unique_id`.
- 775 orders have no items (mostly `unavailable` and `canceled`), and 8 delivered orders have no delivery date.
- 814 `review_id` values repeat, and 551 extra reviews sit on orders with more than one review, so reviews and payments
  are aggregated to one row per order before joining, to avoid duplicated rows.
- 610 products have no category, and two Portuguese categories have no English translation; the Portuguese name is kept.
- Items and payments reconcile for 98,285 of 98,665 orders within 1 cent.
- Only 2017-01 to 2018-08 are full calendar months; 2016 and September to October 2018 are too thin for trends.

**Definitions used everywhere**

| Term | Definition |
|---|---|
| Valid order (revenue) | `order_status` is not `canceled` or `unavailable` |
| Revenue | Sum of item `price` on valid orders, freight excluded |
| Delivery metrics population | `order_status = 'delivered'` with a non-null customer delivery date |
| Delivery days | Days from purchase to delivery to the customer |
| Delay days | Delivery date minus estimated delivery date, compared at day level; positive means late |
| Late order | Delay days greater than 0 |
| Trend window | Purchases from 2017-01 to 2018-08 |
| Customer | One `customer_unique_id` |
| Review score per order | Average of the order's reviews (a few orders have several) |

**RFM rules** (query C5 in `sql/03_customers_cohorts_rfm.sql`). The snapshot date is the latest purchase in the data.
Recency and monetary value are scored 1 to 5 with `NTILE(5)`. Frequency uses fixed bands (1 order = 1, 2 orders = 3,
3 or more = 5) because 97% of customers have exactly one order, so quintiles would split identical values arbitrarily.
Segments, first match wins: Champions (R 4-5, F 3+), Loyal (R 3, F 3+), At Risk (R 1-2, F 3+), New High Value
(R 4-5, one order, M 4-5), Recent Buyers (R 4-5, one order, M 1-3), Needs Attention (R 3, one order),
Hibernating (R 2, one order), Lost (R 1, one order).

## Key findings

Full write-ups with evidence, recommendations and what to test next are in [docs/findings.md](docs/findings.md).
All figures are computed from the database. They describe correlations, not proven causes.

**1. Late deliveries go with much lower reviews.** Late orders average a review score of 2.27 against 4.29 for on-time
orders, and the score falls to 1.70 for orders 8 or more days late. Late orders are 6.66% of reviewed delivered orders
but 32.52% of the 1 and 2 star reviews.

![Review score by delivery delay](docs/charts/05_delay_vs_review.png)

**2. Late-delivery risk is concentrated.** The all-state late rate is 6.77%. Alagoas is the worst at 21.41%, against 4.49%
in Sao Paulo. Rio de Janeiro has a 12.11% late rate and 22.88% of all late orders, second only to Sao Paulo in volume.

![Late-delivery rate by state](docs/charts/06_late_rate_by_state.png)

**3. Almost nobody orders twice.** 96.96% of customers bought once, and repeat customers (3.04%) bring 5.56% of revenue.
Only 0.48% of customers order again in the month after their first order. First-order delivery barely differs between
repeat and one-time customers (5.70% versus 6.84% late), so delivery alone does not explain it.

![Retention heatmap](docs/charts/03_retention_heatmap.png)

**4. Revenue growth has flattened since spring 2018.** Monthly revenue peaked at R$ 1,003,862 in November 2017 and fell
14.6% between April and August 2018 (R$ 993,593 to R$ 848,860). Year-over-year growth slowed from 687.2% in January 2018
to 49.4% in August 2018, though the 2017 base was small.

![Monthly revenue trend](docs/charts/01_monthly_revenue_trend.png)

**5. Seller revenue is highly concentrated.** The top 10% of sellers generate 67.50% of revenue, and they are not faster
or better rated than the rest (late rate 6.92% versus 6.34%, review score 4.114 versus 4.175). Eighteen of 74 categories
deliver 80% of revenue, and office furniture stands out for low reviews even on on-time orders (3.76 against 4.29).

![Seller concentration](docs/charts/07_seller_concentration.png)

More charts are in `docs/charts/`: category Pareto, RFM segments and payment mix.

## Dashboard

The report is [powerbi/olist_dashboard.pbix](powerbi/olist_dashboard.pbix). It loads the CSVs in `data/exports/`, uses a
date table, six relationships and 31 DAX measures ([powerbi/dax_measures.md](powerbi/dax_measures.md)), and follows
[powerbi/dashboard_spec.md](powerbi/dashboard_spec.md) with the differences listed below. Measure results were checked
against the SQL (for example total revenue 13,494,400.74 and 6.77% late deliveries). Each page name states its insight.

| Page | Screenshot |
|---|---|
| 1. Executive summary | ![Executive summary](powerbi/screenshots/01_executive_summary.jpg) |
| 2. Revenue and growth | ![Revenue and growth](powerbi/screenshots/02_revenue_growth.jpg) |
| 3. Customers and retention | ![Customers and retention](powerbi/screenshots/03_customers_retention.jpg) |
| 4. Sellers and products | ![Sellers and products](powerbi/screenshots/04_sellers_products.jpg) |
| 5. Delivery and reviews | ![Delivery and reviews](powerbi/screenshots/05_delivery_reviews.jpg) |

**Differences from the spec.** The state map is a bar chart, because map visuals are disabled in this Power BI
installation's security settings. Only page 1 has a slicer (year). The cohort matrix shows numbers without a colour scale,
the seller scatter plot and the freight-versus-revenue chart are not built, and no alt text or custom theme has been
applied. Pages 1, 2 and 5 are limited to the full months 2017-01 to 2018-08 (page 1 revenue therefore reads 13.45M against
13,494,400.74 for all dates); pages 3 and 4 show all-time values.

## How to reproduce

Requires Python 3.11 or newer.

1. Install the dependencies:

   ```
   pip install -r requirements.txt
   ```

2. Download the dataset from Kaggle and place the nine CSV files in `data/raw/`.

3. Build the database (types, primary keys, join-key indexes and the category translation):

   ```
   python src/load_data.py
   ```

4. Run any SQL file and print its results:

   ```
   python src/run_queries.py sql/01_data_quality.sql
   python src/run_queries.py sql/02_revenue_growth.sql
   python src/run_queries.py sql/03_customers_cohorts_rfm.sql
   python src/run_queries.py sql/04_sellers_products.sql
   python src/run_queries.py sql/05_delivery_reviews.sql
   python src/run_queries.py sql/06_views_for_powerbi.sql
   ```

5. Write the Power BI datasets to `data/exports/` (recreate the views first if you changed `06_views_for_powerbi.sql`):

   ```
   python src/export_views.py
   ```

6. Open `notebooks/analysis.ipynb` in Jupyter and run all cells. It reads `olist.db` and regenerates the charts in `docs/charts/`.

### Notes on PostgreSQL

The SQL is written for SQLite but is mostly standard. The files that need small changes for PostgreSQL:

| Change | Where | Replacement |
|---|---|---|
| Month key from a timestamp | `SUBSTR(ts, 1, 7)` in files 02, 03, 05, 06 | `TO_CHAR(ts::timestamp, 'YYYY-MM')` |
| Date from a timestamp | `DATE(ts)` in files 05, 06 | `ts::date` |
| Day differences | `JULIANDAY(DATE(a)) - JULIANDAY(DATE(b))` in files 05, 06 | `(a::date - b::date)` |
| Fractional day differences | `JULIANDAY(a) - JULIANDAY(b)` in files 03, 05, 06 | `EXTRACT(EPOCH FROM (a::timestamp - b::timestamp)) / 86400` |
| `ROUND` on a decimal result | where the argument is a `double precision` value | cast to `::numeric` first |
| Text timestamps | all files | load the timestamp columns as `TIMESTAMP` |

Files `00` (the schema uses standard types, so only `TEXT` dates need changing), `01` and `04` need little or
no change. CTEs, `LAG`, `NTILE`, `PERCENT_RANK`, window frames and the named `WINDOW` clause run unchanged.

## SQL skills demonstrated

- Common table expressions (CTEs) for multi-step logic, including pre-aggregating one-to-many tables to avoid join fan-out
- Window functions: `LAG` for month-over-month and year-over-year growth, `SUM() OVER` for share of total and running totals
- Window frames: 3-month rolling average with `ROWS BETWEEN 2 PRECEDING AND CURRENT ROW`
- Pareto analysis with cumulative share
- Cohort retention matrix with date arithmetic on month keys
- RFM scoring with `NTILE`, plus a documented rule-based segmentation
- `PERCENT_RANK` and `NTILE` for seller concentration
- Conditional aggregation (`CASE WHEN` inside `SUM` and `AVG`) and bucketing
- Data-quality checks: orphan rows, duplicates, null keys, impossible timestamps, reconciliation between tables
- Building reusable views at a stated grain for a BI tool, with reconciled totals

## Repository structure

```
sql/        00_schema, 01_data_quality, 02_revenue_growth, 03_customers_cohorts_rfm,
            04_sellers_products, 05_delivery_reviews, 06_views_for_powerbi
src/        load_data.py, run_queries.py, export_views.py
notebooks/  analysis.ipynb
data/       raw/ (not committed), exports/ (Power BI CSVs)
powerbi/    dax_measures.md, dashboard_spec.md, screenshots/
docs/       findings.md, data_quality.md, charts/
```

The analysis has 30 commented queries across files 02 to 05, 12 data-quality checks in file 01 and 7 Power BI views in file 06.

## Author

Mohd Zaid, data analyst. [LinkedIn](https://www.linkedin.com/in/mohdzaid-analyst/)
