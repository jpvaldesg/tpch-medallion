# Source profiling — order management system

Source: `SNOWFLAKE_SAMPLE_DATA.TPCH_SF1` (read-only share).
Queries: [`tpch_medallion/analyses/profiling_tpch.sql`](../tpch_medallion/analyses/profiling_tpch.sql).
Run on 2026-11-28 with the `transformer` role on the `transforming_wh` warehouse.

## Findings

### Volume

| Table | Rows |
|---|---:|
| region | 5 |
| nation | 25 |
| customer | 150,000 |
| supplier | 10,000 |
| part | 200,000 |
| partsupp | 800,000 |
| orders | 1,500,000 |
| lineitem | 6,001,215 |

### Quality

- **Primary keys**: no duplicates in `orders`, `customer`, `lineitem` (`l_orderkey` + `l_linenumber`) or `partsupp` (`ps_partkey` + `ps_suppkey`).
- **Text fields**: no leading or trailing spaces in the fields checked.
- **Customers without orders**: 50,004 out of 150,000 (about one third) have never placed an order.

### Dates

| Field | Min | Max |
|---|---|---|
| `o_orderdate` | 1992-01-01 | 1998-08-02 |
| `l_shipdate` | 1992-01-02 | 1998-12-01 |
| `l_receiptdate` | 1992-01-04 | 1998-12-31 |

### Codes

| Field | Values | Distribution |
|---|---|---|
| `o_orderstatus` | F, O, P | F 729,413 · O 732,044 · P 38,543 |
| `o_orderpriority` | 1-URGENT, 2-HIGH, 3-MEDIUM, 4-NOT SPECIFIED, 5-LOW | ~300,000 each |
| `l_returnflag` × `l_linestatus` | A-F, N-F, N-O, R-F | A-F 1,478,493 · N-F 38,854 · N-O 3,004,998 · R-F 1,478,870 |
| `l_shipmode` | AIR, FOB, MAIL, RAIL, REG AIR, SHIP, TRUCK | ~857,000 each |
| `c_mktsegment` | AUTOMOBILE, BUILDING, FURNITURE, HOUSEHOLD, MACHINERY | ~30,000 each |

### Composite fields

- `p_type`: three words (e.g. `ECONOMY ANODIZED STEEL`, `SMALL POLISHED NICKEL`) → class, finish and material.
- `p_container`: two words (e.g. `JUMBO CAN`, `MED DRUM`) → size and container type.
- `o_orderpriority`: number + label (`1-URGENT`) → priority rank and description.


### Customer purchasing behaviour

Days between consecutive orders of the same customer:

| p50 | p75 | p90 | p95 |
|---:|---:|---:|---:|
| 96 | 196 | 340 | 458 |

Customer tenure (first order to the last order date in the data) and active lifetime (first to last order), in months:

| Metric | p10 | p50 | p90 |
|---|---:|---:|---:|
| Tenure | 65 | 76 | 79 |
| Active lifetime | 55 | 70 | 76 |

## Design implications

1. **The source is clean**: no duplicates, no untrimmed text. Silver does not fix data quality issues; it solves **usability and semantics**: cryptic column names (`c_`, `o_`, `l_`), one-letter codes, composite fields and metrics that are not calculated. No quality issues are invented.
2. **Uniqueness tests are kept** even though there are no duplicates today: they document the grain and protect against future changes in the source.
3. **Decoding through seeds**: `o_orderstatus`, `l_returnflag` and `l_linestatus` have few, stable values → versioned mapping tables instead of `case` statements repeated across models.
4. **Splitting in Silver**: `p_type`, `p_container` and `o_orderpriority` are split into attributes so they can be filtered and grouped in BI.
5. **`dim_date`**: from 1992-01-01 to 1998-12-31, covering order, ship, commit and receipt dates.
6. **Customers without orders**: `dim_customer` is built from the customer master data, not from orders, so one third of the customer base is not lost (relevant for activation and inactive-customer analysis).
7. **Churn thresholds** are derived from the days between consecutive orders: at risk after 200 days (~p75), churned after 450 days (~p95).
8. **Tenure is very homogeneous**: almost every customer started purchasing in the first year and is still active close to the end of the data. as a consequence, a margin-per-month-of-tenure metric would rank customers almost exactly like `historical_clv` and is not included.
9. **Line status combinations**: `R` (returned) and `A` (accepted) only appear with `l_linestatus = F` (closed) → candidate for a business rule test.

## Pending checks

- `p_type` always has 3 words and `p_container` always has 2 (word count queries).
- Values of `l_shipinstruct`.
- Business rules: `o_totalprice` equals the sum of its lines with discount and tax; `o_orderstatus` is consistent with the `l_linestatus` of its lines.
