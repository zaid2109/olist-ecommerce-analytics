# DAX measures and date table

Paste each block into Power BI Desktop: **Modeling > New table** for the date table, **New measure** for each measure.
Table names assume you import the CSVs from `data/exports/` and rename them as follows:

| CSV file | Table name in the model |
|---|---|
| `vw_orders_fact.csv` | `Orders` |
| `vw_order_items_fact.csv` | `OrderItems` |
| `vw_monthly_kpis.csv` | `MonthlyKPIs` |
| `vw_customer_rfm.csv` | `CustomerRFM` |
| `vw_cohort_retention.csv` | `CohortRetention` |
| `vw_seller_scorecard.csv` | `SellerScorecard` |
| `vw_delivery_by_state.csv` | `DeliveryByState` |

After import, set these column types in Power Query or the Data view: every `*_date`, `order_month`, `month_start`,
`cohort_month`, `first_order_date`, `last_order_date`, `first_sale_date`, `last_sale_date` column to **Date**;
`is_valid_revenue`, `is_late`, `item_count`, `frequency`, `months_since_first` to **Whole number**; money, score and
percentage columns to **Decimal number**.

## Definitions the measures follow

These match the SQL, so Power BI should reproduce the SQL results.

- **Valid order**: `is_valid_revenue = 1` (status is not `canceled` or `unavailable`).
- **Revenue**: sum of item price, freight excluded.
- **Order for revenue and AOV**: a valid order that has at least one item (`item_count > 0`).
- **Late**: `is_late = 1`; the column is blank for orders that are not delivered, so blank orders are left out of the rate.
- **Review score**: `Orders[review_score]` is already the average of the order's reviews.

## Date table

```dax
Calendar =
ADDCOLUMNS (
    CALENDAR ( DATE ( 2016, 9, 1 ), DATE ( 2018, 10, 31 ) ),
    "Year", YEAR ( [Date] ),
    "Quarter", "Q" & QUARTER ( [Date] ),
    "MonthNumber", MONTH ( [Date] ),
    "MonthName", FORMAT ( [Date], "MMM" ),
    "MonthStart", DATE ( YEAR ( [Date] ), MONTH ( [Date] ), 1 ),
    "YearMonth", FORMAT ( [Date], "yyyy-MM" ),
    "InAnalysisWindow", IF ( [Date] >= DATE ( 2017, 1, 1 ) && [Date] <= DATE ( 2018, 8, 31 ), 1, 0 )
)
```

Then:

1. **Table tools > Mark as date table**, using the `Date` column.
2. Select `MonthName` and choose **Sort by column > MonthNumber**. Select `YearMonth` and sort by `MonthStart`.
3. `InAnalysisWindow = 1` covers the only full months (2017-01 to 2018-08). Use it as a page-level filter on trend pages
   so partial months (2016 and September to October 2018) do not distort growth rates.

## Core measures

```dax
Total Revenue =
CALCULATE ( SUM ( OrderItems[price] ), OrderItems[is_valid_revenue] = 1 )
```

```dax
Order Count =
CALCULATE (
    DISTINCTCOUNT ( Orders[order_id] ),
    Orders[is_valid_revenue] = 1,
    Orders[item_count] > 0
)
```

```dax
AOV = DIVIDE ( [Total Revenue], [Order Count] )
```

```dax
Freight Value =
CALCULATE ( SUM ( OrderItems[freight_value] ), OrderItems[is_valid_revenue] = 1 )
```

```dax
Freight % of Price = DIVIDE ( [Freight Value], [Total Revenue] )
```

## Growth measures

These need the `Calendar` relationship (see `dashboard_spec.md`) and are meant to be shown by month.

```dax
Revenue Prior Month =
CALCULATE ( [Total Revenue], DATEADD ( 'Calendar'[Date], -1, MONTH ) )
```

```dax
Revenue MoM % =
VAR Prior = [Revenue Prior Month]
RETURN
    IF (
        NOT ISBLANK ( Prior ) && MIN ( 'Calendar'[Date] ) >= DATE ( 2017, 2, 1 ),
        DIVIDE ( [Total Revenue] - Prior, Prior )
    )
```

The date condition keeps the first window month blank, as in the SQL. Without it, January 2017 compares against a
partial December 2016 and shows a meaningless growth rate.

```dax
Revenue Prior Year =
CALCULATE ( [Total Revenue], SAMEPERIODLASTYEAR ( 'Calendar'[Date] ) )
```

```dax
Revenue YoY % =
VAR Prior = [Revenue Prior Year]
RETURN
    IF (
        NOT ISBLANK ( Prior ) && MIN ( 'Calendar'[Date] ) >= DATE ( 2018, 1, 1 ),
        DIVIDE ( [Total Revenue] - Prior, Prior )
    )
```

Year over year starts in 2018-01, the first month with a full comparison month a year earlier inside the window.

```dax
Revenue 3M Avg =
DIVIDE (
    CALCULATE (
        [Total Revenue],
        DATESINPERIOD ( 'Calendar'[Date], MAX ( 'Calendar'[Date] ), -3, MONTH )
    ),
    3
)
```

## Category share and Pareto

Use with `OrderItems[product_category]` on the axis, sorted by `Total Revenue` descending.

```dax
Revenue % of Total =
DIVIDE (
    [Total Revenue],
    CALCULATE ( [Total Revenue], ALLSELECTED ( OrderItems[product_category] ) )
)
```

```dax
Cumulative Revenue % =
VAR CurrentRevenue = [Total Revenue]
VAR AllRevenue =
    CALCULATE ( [Total Revenue], ALLSELECTED ( OrderItems[product_category] ) )
VAR RunningRevenue =
    SUMX (
        FILTER ( ALLSELECTED ( OrderItems[product_category] ), [Total Revenue] >= CurrentRevenue ),
        [Total Revenue]
    )
RETURN DIVIDE ( RunningRevenue, AllRevenue )
```

## Customer measures

`CustomerRFM` is an all-time table (one row per person); the date slicer does not filter it.

```dax
Active Customers =
CALCULATE (
    DISTINCTCOUNT ( Orders[customer_unique_id] ),
    Orders[is_valid_revenue] = 1,
    Orders[item_count] > 0
)
```

```dax
Customers (RFM) = COUNTROWS ( CustomerRFM )
```

```dax
Repeat Customers =
CALCULATE ( COUNTROWS ( CustomerRFM ), CustomerRFM[frequency] > 1 )
```

```dax
Repeat Customer % = DIVIDE ( [Repeat Customers], [Customers (RFM)] )
```

```dax
New Customers =
CALCULATE (
    COUNTROWS ( CustomerRFM ),
    USERELATIONSHIP ( CustomerRFM[first_order_date], 'Calendar'[Date] )
)
```

```dax
Customer Revenue = SUM ( CustomerRFM[monetary] )
```

```dax
Segment Revenue % =
DIVIDE (
    [Customer Revenue],
    CALCULATE ( [Customer Revenue], ALLSELECTED ( CustomerRFM[segment] ) )
)
```

```dax
Segment Customers % =
DIVIDE (
    [Customers (RFM)],
    CALCULATE ( [Customers (RFM)], ALLSELECTED ( CustomerRFM[segment] ) )
)
```

Cohort matrix cell value. In the matrix visual, turn **row and column totals off**: `cohort_size` is repeated on
every row of a cohort, so totals would add it more than once.

```dax
Cohort Retention % =
DIVIDE ( SUM ( CohortRetention[active_customers] ), SUM ( CohortRetention[cohort_size] ) )
```

## Delivery and review measures

```dax
Late Delivery % =
DIVIDE (
    CALCULATE ( COUNTROWS ( Orders ), Orders[is_late] = 1 ),
    CALCULATE ( COUNTROWS ( Orders ), NOT ISBLANK ( Orders[is_late] ) )
)
```

```dax
Late Orders = CALCULATE ( COUNTROWS ( Orders ), Orders[is_late] = 1 )
```

```dax
Avg Review Score = AVERAGE ( Orders[review_score] )
```

```dax
Avg Review Score (Late) =
CALCULATE ( AVERAGE ( Orders[review_score] ), Orders[is_late] = 1 )
```

```dax
Avg Review Score (On Time) =
CALCULATE ( AVERAGE ( Orders[review_score] ), Orders[is_late] == 0 )
```

Use `==` here, not `=`. In DAX a blank equals 0 under `=`, so undelivered orders (blank `is_late`) would be
counted as on time and the score would read 4.21 instead of 4.29. `==` is a strict comparison that excludes blanks.

```dax
Avg Delivery Days = AVERAGE ( Orders[delivery_days] )
```

```dax
Avg Delay Days = AVERAGE ( Orders[delay_days] )
```

Negative `Avg Delay Days` means orders arrive earlier than estimated.

## Seller measures

```dax
Active Sellers =
CALCULATE (
    DISTINCTCOUNT ( OrderItems[seller_id] ),
    OrderItems[is_valid_revenue] = 1
)
```

```dax
Top 10% Sellers Revenue Share =
DIVIDE (
    CALCULATE ( [Total Revenue], SellerScorecard[revenue_decile] = 1 ),
    CALCULATE ( [Total Revenue], ALL ( SellerScorecard ) )
)
```

## Review-score buckets for the delay chart

Add as a calculated column on `Orders`, then use it as the axis with `Avg Review Score`.

```dax
Delay Bucket =
SWITCH (
    TRUE (),
    ISBLANK ( Orders[delay_days] ), BLANK (),
    Orders[delay_days] <= 0, "1) On time or early",
    Orders[delay_days] <= 3, "2) 1-3 days late",
    Orders[delay_days] <= 7, "3) 4-7 days late",
    "4) 8+ days late"
)
```

## Check totals

Use these to confirm the model matches the SQL (no date filter, no slicers).

| Measure | Expected value |
|---|---|
| Total Revenue | 13,494,400.74 |
| Order Count | 98,199 |
| AOV | 137.42 |
| Active Customers | 94,983 |
| Repeat Customer % | 3.04% (2,887 of 94,983) |
| Late Delivery % | 6.77% (6,534 of 96,470) |
| Avg Review Score | 4.087 |
| Avg Delivery Days | 12.56 |
| Active Sellers | 3,053 |
| Top 10% Sellers Revenue Share | 67.50% |

With the filter `Calendar[InAnalysisWindow] = 1`, Total Revenue is 13,449,529.68 over 97,905 orders, which matches
the sum of `MonthlyKPIs[revenue]`.
