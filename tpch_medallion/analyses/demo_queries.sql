/*
Demo queries for the technical presentation.
Paste into a Snowsight worksheet and run one statement at a time (Ctrl + Enter runs the statement under the cursor).
All queries read production (tpch_prd).
*/


/* ---------------------------------------------------------------------------------------------------
0. Session as a business consumer: reporter role, without secondary roles, so only its own grants apply
--------------------------------------------------------------------------------------------------- */
use role reporter;
use secondary roles none;
use warehouse transforming_wh;
use database tpch_prd;


/* ---------------------------------------------------------------------------------------------------
1. Governed access: the consumer reads gold, but not the intermediate layers
--------------------------------------------------------------------------------------------------- */
show tables in schema tpch_prd.gold;

-- expected: "Object does not exist or not authorized"
select * from tpch_prd.silver.slv_customers limit 10;


/* ---------------------------------------------------------------------------------------------------
2. Prioritization matrix: customer status x value tier (number of customers)
--------------------------------------------------------------------------------------------------- */
select
    customer_status,
    count_if(value_tier_last_12m = 'High') as high,
    count_if(value_tier_last_12m = 'Medium') as medium,
    count_if(value_tier_last_12m = 'Low') as low,
    count_if(value_tier_last_12m = 'No recent purchases') as no_recent_purchases,
    count(*) as total_customers
from tpch_prd.gold.marketing__customer_360
group by customer_status
order by
    case customer_status
        when 'Active' then 1
        when 'At risk' then 2
        when 'Churned' then 3
        else 4
    end;


/* ---------------------------------------------------------------------------------------------------
3. Priority 1: high value customers at risk, ranked by margin of the last 12 months
--------------------------------------------------------------------------------------------------- */
select
    customer_id,
    customer_name,
    market_segment,
    nation_name,
    last_order_date,
    days_since_last_order,
    recency_ratio,
    gross_margin_last_12m,
    historical_clv,
    favorite_brand_last_12m
from tpch_prd.gold.marketing__customer_360
where customer_status = 'At risk'
    and value_tier_last_12m = 'High'
order by gross_margin_last_12m desc
limit 20;


/* ---------------------------------------------------------------------------------------------------
4. Early warning: active customers already overdue compared with their own purchase rhythm
--------------------------------------------------------------------------------------------------- */
select
    customer_id,
    customer_name,
    value_tier_last_12m,
    days_since_last_order,
    avg_days_between_orders,
    recency_ratio,
    historical_clv
from tpch_prd.gold.marketing__customer_360
where customer_status = 'Active'
    and recency_ratio > 2
order by historical_clv desc
limit 20;


/* ---------------------------------------------------------------------------------------------------
5. Activation: customers who never purchased, by region and segment
--------------------------------------------------------------------------------------------------- */
select
    region_name,
    market_segment,
    count(*) as n_customers
from tpch_prd.gold.marketing__customer_360
where customer_status = 'Never purchased'
group by region_name, market_segment
order by region_name, n_customers desc;


/* ---------------------------------------------------------------------------------------------------
6. Reusable star schema: revenue, margin and delivery performance by region and year
   (another area, e.g. finance or operations, can answer its own questions without new models)
--------------------------------------------------------------------------------------------------- */
select
    cst.region_name,
    dte.calendar_year,
    count(distinct fct.order_id) as n_orders,
    round(sum(fct.net_revenue), 0) as net_revenue,
    round(sum(fct.gross_margin) / nullif(sum(fct.net_revenue), 0), 4) as margin_pct,
    round(sum(fct.is_late_delivery) / count(*), 4) as late_delivery_rate
from tpch_prd.gold.fct_order_lines as fct
inner join tpch_prd.gold.dim_customer as cst
    on fct.customer_key = cst.customer_key
inner join tpch_prd.gold.dim_date as dte
    on fct.order_date_key = dte.date_key
group by cst.region_name, dte.calendar_year
order by cst.region_name, dte.calendar_year;


/* ---------------------------------------------------------------------------------------------------
7. Traceability (engineering role): every bronze row records its source and the dbt run that loaded it
--------------------------------------------------------------------------------------------------- */
use role transformer;

select
    _source_name,
    _dbt_invocation_id,
    min(_loaded_at) as loaded_at,
    count(*) as n_rows
from tpch_prd.bronze.brz_customer
group by _source_name, _dbt_invocation_id;
