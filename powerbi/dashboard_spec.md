# Dashboard specification

How to build the five-page Power BI report from the CSVs in `data/exports/`. Build the model first, then add
the measures from `dax_measures.md`, then build each page below. Save the report as `powerbi/olist_dashboard.pbix`
and put screenshots of each page in `powerbi/screenshots/` (suggested names: `01_executive_summary.png` to
`05_delivery_reviews.png`).

## Build status

`olist_dashboard.pbix` implements the model (section 1) and a first version of all five pages. Not yet built or
different from this spec: the state map (map visuals are disabled in the Power BI security settings, so a bar chart is
used), slicers other than year on page 1, the cohort-matrix colour scale, the seller scatter plot, the freight-versus-revenue
table, alt text and the custom theme. Insight titles are the page names. Screenshots of each page are in `screenshots/`.

## 1. Load and model

1. **Get data > Text/CSV**, import the seven CSVs, and rename the tables as listed in `dax_measures.md`.
2. Fix column types as described there.
3. Create the `Calendar` table from `dax_measures.md` and mark it as a date table.
4. Create the relationships below in **Model view**.

| From (many side) | To (one side) | Cardinality | Cross-filter | Active |
|---|---|---|---|---|
| `Orders[order_date]` | `Calendar[Date]` | many to one | single | yes |
| `OrderItems[order_id]` | `Orders[order_id]` | many to one | **both** | yes |
| `Orders[customer_unique_id]` | `CustomerRFM[customer_unique_id]` | many to one | single | yes |
| `Orders[customer_state]` | `DeliveryByState[customer_state]` | many to one | single | yes |
| `OrderItems[seller_id]` | `SellerScorecard[seller_id]` | many to one | single | yes |
| `CustomerRFM[first_order_date]` | `Calendar[Date]` | many to one | single | **no** (used by `New Customers` via `USERELATIONSHIP`) |

Why the model looks like this:

- `OrderItems` is deliberately **not** related to `Calendar` or `DeliveryByState`. Date and state filters reach it
  through `Orders`, which avoids two competing paths.
- The `Both` filter between `OrderItems` and `Orders` lets a category or seller selection filter orders, so
  `Avg Review Score` and `Late Delivery %` work by category and by seller (an order counts once for each category or
  seller it contains).
- `MonthlyKPIs` and `CohortRetention` stay unrelated. `MonthlyKPIs` is a pre-computed check table and a source for
  quick cards; `CohortRetention` is shown as its own matrix.
- Orders from customers that have no `CustomerRFM` row (orders with no items or invalid status) simply show as blank
  on RFM visuals.
- The date slicer does not filter `CustomerRFM`, `SellerScorecard` or `DeliveryByState` because those tables hold all-time
  aggregates.

For the map: in `DeliveryByState` add a calculated column `Location = [customer_state] & ", Brazil"` and set its
**Data category** to *State or Province*.

## 2. Colour palette and accessibility

Colour-blind-safe palette (Okabe-Ito). Apply through **View > Themes > Customize current theme** or a JSON theme file.

| Role | Hex | Use |
|---|---|---|
| Primary | `#0072B2` | Main bars and lines, revenue, positive default |
| Secondary | `#E69F00` | Second series, rolling averages, highlights |
| Alert | `#D55E00` | Late deliveries, low scores, negative growth |
| Support | `#009E73` | Positive change, on-time |
| Neutral text | `#1A1A1A` | Titles and labels |
| Muted | `#6B6B6B` | Axis text, notes |
| Page background | `#F4F6F8` | Canvas; cards in `#FFFFFF` |

Accessibility rules:

- **Contrast.** `#0072B2` on white is about 5.2:1, which passes for normal text. `#D55E00` on white is about 3.9:1, so
  use it only for large text (18 pt or 14 pt bold and up) or for fills with dark text on top; use `#E69F00` fills with
  `#1A1A1A` text, not white.
- **No colour-only meaning.** Whenever colour carries meaning (late versus on time, growth up versus down), add a second
  cue: data labels, a symbol or arrow in conditional formatting icons, a text label such as "Late", or a different
  line style or pattern. Never rely on red versus green alone.
- **Fonts.** At least 12 pt for labels and 20 pt or more for KPI values; use Segoe UI.
- **Alt text and order.** Give every visual alt text (Format > General > Alt text) and set the tab order (View >
  Selection pane) so a screen reader reads title, KPIs, then charts.
- **Titles state the insight** (given per page below) while a visual's own subtitle names the measure and filters.
- The heatmap and cohort matrix use a single-hue sequential scale (white to `#0072B2`) and show the number in each cell,
  so values do not depend on colour alone.

## 3. Pages

Canvas: 16:9 (1280 x 720). Put slicers in a strip at the top or left, KPI cards on the first row, then visuals.
On pages 2, 3 and 5 set a **page-level filter** `Calendar[InAnalysisWindow] = 1` for trend visuals (not for all-time
RFM and seller visuals).

### Page 1: Executive summary

Insight title: **Revenue grew through 2017 and has been flat since spring 2018, while 94.4% of revenue comes from one-time buyers**

| Visual | Fields |
|---|---|
| KPI cards (6) | `Total Revenue`, `Order Count`, `AOV`, `Avg Review Score`, `Late Delivery %`, `Repeat Customer %` |
| Line and clustered column chart | X: `Calendar[YearMonth]`; columns: `Total Revenue`; line: `Revenue 3M Avg` |
| Bar chart: top 10 categories | Axis: `OrderItems[product_category]` (Top N 10 by `Total Revenue`); Value: `Total Revenue` |
| Filled map or bubble map | Location: `DeliveryByState[Location]`; Size or colour saturation: `Total Revenue` |

Slicers: `Calendar[Year]` (buttons), `DeliveryByState[customer_state]` (dropdown).
Map note: add data labels or a table tooltip with the state code and revenue so state values do not rely on colour.

### Page 2: Revenue and growth

Insight title: **Year-over-year growth slowed from 687% in January 2018 to 49% in August 2018; 18 of 74 categories deliver 80% of revenue**

| Visual | Fields |
|---|---|
| KPI cards (3) | `Total Revenue`, `Revenue MoM %`, `Revenue YoY %` (use a month filter or show the latest month with a Top N on `Calendar[MonthStart]`) |
| Column chart with line | X: `Calendar[YearMonth]`; columns: `Total Revenue`; line: `Revenue 3M Avg` |
| Table or line chart | `Calendar[YearMonth]`, `Revenue MoM %`, `Revenue YoY %` (use data labels and an up/down icon from conditional formatting) |
| Pareto chart (column and line) | Axis: `OrderItems[product_category]` sorted by revenue descending; columns: `Total Revenue`; line: `Cumulative Revenue %`; constant line at 80% |
| Bar chart | Axis: `DeliveryByState[customer_state]`; Value: `Total Revenue`, top 10 |
| Scatter or table | `OrderItems[product_category]`, `Freight % of Price`, `Total Revenue` |

Slicers: `Calendar[Year]`, `OrderItems[product_category]` (search-enabled list).
The dataset has no payment-type table in the exports, so payment mix is shown in the notebook (`docs/charts/08_payment_mix.png`) only.

### Page 3: Customers and retention

Insight title: **97% of customers buy once; only 0.48% order again in the month after their first purchase**

| Visual | Fields |
|---|---|
| KPI cards (4) | `Active Customers`, `New Customers`, `Repeat Customer %`, `Customers (RFM)` |
| Matrix: cohort retention | Rows: `CohortRetention[cohort_month]`; Columns: `CohortRetention[months_since_first]` (filter to 1 to 12 with a visual-level filter); Values: `Cohort Retention %`; conditional formatting background, white to `#0072B2`; row and column totals off; cell values shown |
| Clustered bar chart: RFM segments | Axis: `CustomerRFM[segment]`; Values: `Segment Customers %` and `Segment Revenue %` (two series, with data labels) |
| Table: segment summary | `CustomerRFM[segment]`, `Customers (RFM)`, `Customer Revenue`, `AVERAGE(CustomerRFM[recency_days])`, `AVERAGE(CustomerRFM[monetary])` |
| Column chart | X: `Calendar[YearMonth]`; Values: `New Customers` |

Slicers: `CustomerRFM[segment]`, `CustomerRFM[customer_state]`.
Note on the page: segment rules are in `sql/03_customers_cohorts_rfm.sql` (query C5); frequency uses fixed bands because 97% of
customers have a single order.

### Page 4: Sellers and products

Insight title: **The top 10% of sellers generate 67.5% of revenue, and they are not faster or better rated than the rest**

| Visual | Fields |
|---|---|
| KPI cards (4) | `Active Sellers`, `Top 10% Sellers Revenue Share`, `Late Delivery %`, `Avg Review Score` |
| Column chart: revenue by seller decile | Axis: `SellerScorecard[revenue_decile]`; Value: `Total Revenue` as % of grand total (Show value as > Percent of grand total) |
| Table: seller scorecard | `SellerScorecard[seller_id]`, `seller_state`, `revenue`, `orders`, `avg_review_score`, `late_delivery_pct`, `late_handover_pct`; Top N 20 by revenue; conditional icons for late rate (arrow plus number) |
| Scatter | X: `SellerScorecard[late_delivery_pct]`; Y: `SellerScorecard[avg_review_score]`; Size: `SellerScorecard[revenue]`; filter to `delivered_orders >= 30` |
| Matrix: categories | Rows: `OrderItems[product_category]`; Values: `Total Revenue`, `Avg Review Score`, `Freight % of Price`, `Late Delivery %`; sort by revenue; conditional formatting on `Avg Review Score` (diverging orange to blue with the number visible) |

Slicers: `SellerScorecard[seller_state]`, `SellerScorecard[revenue_decile]`, `Calendar[Year]`.

### Page 5: Delivery and reviews

Insight title: **Late orders score 2.27 versus 4.29 on time, and 12.1% of Rio de Janeiro orders arrive late versus 4.5% in Sao Paulo**

| Visual | Fields |
|---|---|
| KPI cards (4) | `Late Delivery %`, `Avg Delivery Days`, `Avg Review Score (On Time)`, `Avg Review Score (Late)` |
| Column chart | Axis: `Orders[Delay Bucket]`; Value: `Avg Review Score`; data labels on |
| Bar chart | Axis: `DeliveryByState[customer_state]`; Value: `Late Delivery %`; sorted descending; constant line at the all-state rate (6.77%) |
| Line chart | X: `Calendar[YearMonth]`; Y: `Late Delivery %` |
| Table | `DeliveryByState[customer_state]`, `Late Orders`, `Late Delivery %`, `Avg Delivery Days`, `Avg Review Score` |
| Review distribution column chart | Axis: rounded `Orders[review_score]`; Value: `Order Count` |

Slicers: `DeliveryByState[customer_state]`, `Calendar[Year]`, `Orders[order_status]` (leave on delivered for delivery metrics).
Add a text box: "Late = delivered after the estimated date. Review scores are correlated with lateness; this page does not prove cause."

## 4. Quality checks before publishing

1. Compare the cards on each page with the check totals table in `dax_measures.md`.
2. Confirm no card shows a different total when the same filters are applied on different pages.
3. Test each slicer with one value selected and check the cohort matrix and RFM visuals still render.
4. Run **Accessibility checker** style review manually: contrast, alt text, tab order, and a second cue next to every colour.
5. Add the page screenshots to `powerbi/screenshots/` and link them from the README.
