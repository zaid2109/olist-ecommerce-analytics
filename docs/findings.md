# Findings

Every figure below comes from a query in `sql/` or a chart in `docs/charts/`, run against `olist.db`.
Revenue is item price excluding freight on valid orders (not `canceled` or `unavailable`). Delivery and
review figures use delivered orders. The data is observational, so statements about "effect" are correlations
unless stated otherwise. Currency is Brazilian real (R$). Query IDs refer to the numbered queries in each SQL file.

---

## 1. Late deliveries go with much lower reviews

**Finding.** Late orders average a review score of 2.27, against 4.29 for on-time or early orders. The score falls
step by step as the delay grows: 4.29 (on time or early), 3.29 (1-3 days late), 2.11 (4-7 days late), 1.70 (8+ days late).
Late orders are 6.66% of reviewed delivered orders (6,381 of 95,824) but account for 32.52% of all 1 and 2 star
reviews (3,979 of 12,236).

**Evidence.** `sql/05_delivery_reviews.sql` D4, D5 and D8; chart `docs/charts/05_delay_vs_review.png`.

**Recommendation.** Treat delivery lateness as the first lever for review scores. Set a service target for the share
of orders arriving after the estimate, report it weekly by state and by seller, and prioritise carrier or seller
fixes where late orders are most numerous (see Finding 2).

**Expected impact or what to test next.** This is correlation only: late orders may also differ in product, seller
or region. As an upper bound, if the late orders had scored like on-time ones, the average score of delivered orders
would rise from 4.16 to 4.29, about 0.14 points. To test causation, change the delivery estimate or the carrier on a
sample of lanes and compare review scores against a control group.

---

## 2. Late-delivery risk is concentrated: the north-east in rate, Rio de Janeiro and Sao Paulo in volume

**Finding.** The all-state late rate is 6.77%. Alagoas (AL) is the worst at 21.41%, then MA 17.43%, SE 15.22%,
PI 13.87% and CE 13.76%. Sao Paulo (SP) is at 4.49%. In absolute numbers, SP has the most late orders (1,820, 27.85% of
all late orders) and Rio de Janeiro (RJ) is second with 1,495 (22.88%) at a late rate of 12.11%, about 2.7 times SP's rate.
Together SP and RJ hold 50.73% of all late orders.

**Evidence.** `sql/05_delivery_reviews.sql` D1 (rate by state) and D7 (volume by state); chart
`docs/charts/06_late_rate_by_state.png`.

**Recommendation.** Split the delivery programme in two. For RJ, where volume is high and the rate is 12.11%,
open a carrier performance review first because it offers the largest reduction in late orders. For the
north-east states, where rates are highest but volumes are small, test longer delivery estimates so promises match
reality, and evaluate a regional carrier or hub.

**Expected impact or what to test next.** Bringing RJ's late rate down to SP's 4.49% would remove roughly 940
late orders on its 12,350 delivered orders (12,350 x (12.11% - 4.49%)), assuming RJ can reach SP's rate, which the data
cannot confirm. Test a pilot in RJ with one alternative carrier and compare late rate and review score.
Late rates also swing by month (D2): 12.40% for November 2017 purchases, 14.13% for February 2018 and 18.96% for
March 2018, against 1.16% for June 2018, so capacity during peaks deserves attention.

---

## 3. Almost nobody orders twice, and delivery does not explain it

**Finding.** 96.96% of customers (92,096 of 94,983) placed one order. The 3.04% who came back (2,887 people) contribute
5.56% of revenue. Pooled across cohorts, only 0.48% of customers order again in the month after their first order, and
0.18% in month 12. First-order delivery barely separates the groups: first orders of repeat customers were late
5.70% of the time against 6.84% for one-time customers, with average review scores of 4.20 and 4.15.

**Evidence.** `sql/03_customers_cohorts_rfm.sql` C1, C2, C4 and C7; chart `docs/charts/03_retention_heatmap.png`.
RFM segments (C5, C6, chart `docs/charts/04_rfm_segments.png`) show where the value sits: New High Value customers
(first-time buyers with a recent, large order) are 15.50% of customers and 29.24% of revenue, while Champions (recent
repeat buyers) are 1.30% of customers.

**Recommendation.** Run a retention programme aimed at second purchases, targeting the New High Value and Recent Buyers
segments within 30 to 60 days of their first order, for example a follow-up offer in the product category they bought.
Do not expect delivery fixes alone to raise repeat rates; this data shows no meaningful difference in first-order
delivery between customers who returned and those who did not.

**Expected impact or what to test next.** Run a holdout test: offer the follow-up to half of a segment and compare
second-order rate after 60 days. The baseline to beat is the 0.48% month-1 rate. Note that the dataset cannot
show whether customers bought elsewhere or returned under a different account, so true loyalty may be understated.

---

## 4. Revenue growth has flattened since spring 2018

**Finding.** Monthly revenue peaked at R$ 1,003,862 in November 2017 and has stayed between R$ 848,860 and R$ 993,593
from March to August 2018. Between April and August 2018 revenue fell 14.6% (R$ 993,593 to R$ 848,860), made up of
7.2% fewer orders (6,919 to 6,421) and a 7.9% lower average order value (R$ 143.60 to R$ 132.20). New customers per month
dropped from 6,698 in April to 6,209 in August 2018. Year-over-year growth slowed from 687.2% in January 2018
to 49.4% in August 2018, though the 2017 base was small, so the early figures are inflated.

**Evidence.** `sql/02_revenue_growth.sql` Q1, Q2, Q3; `vw_monthly_kpis`; chart `docs/charts/01_monthly_revenue_trend.png`.

**Recommendation.** Stop assuming growth will continue on its own. Review acquisition spend and conversion for the
months since April 2018, and pair it with the retention programme in Finding 3, since 94.44% of revenue comes from
customers who bought only once, so growth depends on winning new customers rather than bringing back existing ones.

**Expected impact or what to test next.** The data has only one year-on-year comparison and one November, so seasonality
and genuine slowdown cannot be separated: November 2017 may be a seasonal high rather than a trend. Check whether
the 2018 decline continues in September to November before changing targets, and compare against marketing spend
data, which is not in this dataset.

---

## 5. Seller revenue is highly concentrated, with no quality advantage for the biggest sellers

**Finding.** The top 10% of sellers (306 of 3,053) generate 67.50% of revenue and the top 1% (31 sellers) generate
26.18%. The biggest sellers are not better on delivery or reviews: their late-delivery rate is 6.92% against 6.34% for the
other 90% of sellers, and their average review score is 4.114 against 4.175.

**Evidence.** `sql/04_sellers_products.sql` S2, S3 and S8; chart `docs/charts/07_seller_concentration.png`.

**Recommendation.** Manage the top decile as key accounts: agree delivery and review targets with them, monitor them
weekly, and keep backup supply in the categories they dominate. Losing a few large sellers would cost a large part of
revenue. Pair this with category work: 18 of 74 categories deliver 80% of revenue (Q4), and office furniture is the
clearest quality gap among high-revenue categories. Its average review score is 3.62 against 4.09 overall (S6), and even
its on-time orders score 3.76 against 4.29 for all on-time orders (S7), so delivery does not explain the gap and the
product or listing quality is the first place to look.

**Expected impact or what to test next.** Run a seller-level audit of the office furniture sellers and listings with the
lowest scores and test fixes such as better product descriptions or packaging requirements. Also test shipping offers
in categories where freight is a large share of price (S5): furniture_decor 23.7%, housewares 23.2% and
office_furniture 25.0%, against 14.5% for health_beauty. The data cannot show how freight affects conversion, so test
free-shipping thresholds on a sample before rolling out.
