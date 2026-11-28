{#
    customer 360 for marketing / crm. grain: one row per customer, including customers
    who never placed an order. every time-based metric is calculated against a reference
    date: the last order date in the data, not today.
    business thresholds are declared here so they are visible where they are applied.
#}

{# churn thresholds, based on the days between consecutive orders (see docs/decisions.md):
   p75 ~ 196 days -> at risk, p95 ~ 458 days -> churned #}
{% set at_risk_days = 200 %}
{% set churned_days = 450 %}

{# value tiers by gross margin in the last 12 months, among customers who purchased in that period.
   the window is longer than the at-risk threshold so a valuable customer can also be at risk #}
{% set high_value_top_share = 0.20 %}
{% set medium_value_next_share = 0.30 %}

with

customers as (
    select *
    from {{ ref('dim_customer') }}
),

order_lines as (
    select *
    from {{ ref('fct_order_lines') }}
),

calendar as (
    select *
    from {{ ref('dim_date') }}
),

parts as (
    select *
    from {{ ref('dim_part') }}
),

lines_enriched as (
    select
        lin.customer_key,
        lin.order_id,
        cal.calendar_date as order_date,
        prt.part_type_class,
        prt.part_type_material,
        prt.brand,
        lin.quantity,
        lin.gross_amount,
        lin.discount_amount,
        lin.net_revenue,
        lin.gross_margin,
        lin.is_late_delivery,
        lin.is_returned,
        lin.return_status
    from order_lines as lin
    inner join calendar as cal
        on lin.order_date_key = cal.date_key
    inner join parts as prt
        on lin.part_key = prt.part_key
),

reference as (
    select max(order_date) as reference_date
    from lines_enriched
),

lines_windowed as (
    select
        lne.*,
        ref.reference_date,
        lne.order_date > dateadd('month', -12, ref.reference_date) as is_last_12m,
        lne.order_date > dateadd('month', -6, ref.reference_date) as is_last_6m
    from lines_enriched as lne
    cross join reference as ref
),

customer_activity as (
    select
        customer_key,

        -- whole history
        min(order_date) as first_order_date,
        max(order_date) as last_order_date,
        count(distinct order_id) as total_orders,
        sum(net_revenue) as total_net_revenue,
        sum(iff(is_returned = 1, net_revenue, 0)) as returned_net_revenue,
        sum(iff(is_returned = 0, gross_margin, 0)) as kept_gross_margin,
        sum(gross_margin) as total_gross_margin,
        sum(gross_amount) as total_gross_amount,
        sum(discount_amount) as total_discount_amount,
        count(*) as total_lines,
        sum(is_late_delivery) as late_lines,
        sum(is_returned) as returned_lines,
        count_if(return_status in ('Returned', 'Accepted')) as resolved_lines,

        -- last 12 months
        count(distinct iff(is_last_12m, order_id, null)) as orders_last_12m,
        sum(iff(is_last_12m, net_revenue, 0)) as net_revenue_last_12m,
        sum(iff(is_last_12m and is_returned = 0, gross_margin, 0)) as gross_margin_last_12m,

        -- last 6 months
        count(distinct iff(is_last_6m, order_id, null)) as orders_last_6m,
        sum(iff(is_last_6m, net_revenue, 0)) as net_revenue_last_6m,
        sum(iff(is_last_6m and is_returned = 0, gross_margin, 0)) as gross_margin_last_6m
    from lines_windowed
    group by customer_key
),

line_attributes as (
    select
        customer_key,
        'part_type_class' as attribute_name,
        part_type_class as attribute_value,
        quantity,
        net_revenue,
        is_last_12m,
        is_last_6m
    from lines_windowed

    union all

    select
        customer_key,
        'part_type_material' as attribute_name,
        part_type_material as attribute_value,
        quantity,
        net_revenue,
        is_last_12m,
        is_last_6m
    from lines_windowed

    union all

    select
        customer_key,
        'brand' as attribute_name,
        brand as attribute_value,
        quantity,
        net_revenue,
        is_last_12m,
        is_last_6m
    from lines_windowed
),

attribute_totals as (
    select
        customer_key,
        attribute_name,
        attribute_value,
        sum(quantity) as units_total,
        sum(net_revenue) as net_revenue_total,
        sum(iff(is_last_12m, quantity, 0)) as units_last_12m,
        sum(iff(is_last_12m, net_revenue, 0)) as net_revenue_last_12m,
        sum(iff(is_last_6m, quantity, 0)) as units_last_6m,
        sum(iff(is_last_6m, net_revenue, 0)) as net_revenue_last_6m
    from line_attributes
    group by customer_key, attribute_name, attribute_value
),

attribute_ranked as (
    {# favorite = most units bought; ties broken by revenue, then alphabetically #}
    select
        customer_key,
        attribute_name,
        attribute_value,
        units_last_12m,
        units_last_6m,
        row_number() over (
            partition by customer_key, attribute_name
            order by units_total desc, net_revenue_total desc, attribute_value asc
        ) as rank_total,
        row_number() over (
            partition by customer_key, attribute_name
            order by units_last_12m desc, net_revenue_last_12m desc, attribute_value asc
        ) as rank_last_12m,
        row_number() over (
            partition by customer_key, attribute_name
            order by units_last_6m desc, net_revenue_last_6m desc, attribute_value asc
        ) as rank_last_6m
    from attribute_totals
),

favorites as (
    select
        customer_key,

        -- whole history
        max(iff(attribute_name = 'part_type_class' and rank_total = 1, attribute_value, null)) as favorite_part_type_class,
        max(iff(attribute_name = 'part_type_material' and rank_total = 1, attribute_value, null)) as favorite_part_material,
        max(iff(attribute_name = 'brand' and rank_total = 1, attribute_value, null)) as favorite_brand,

        -- last 12 months
        max(
            iff(attribute_name = 'part_type_class' and rank_last_12m = 1 and units_last_12m > 0, attribute_value, null)
        ) as favorite_part_type_class_last_12m,
        max(
            iff(attribute_name = 'part_type_material' and rank_last_12m = 1 and units_last_12m > 0, attribute_value, null)
        ) as favorite_part_material_last_12m,
        max(
            iff(attribute_name = 'brand' and rank_last_12m = 1 and units_last_12m > 0, attribute_value, null)
        ) as favorite_brand_last_12m,

        -- last 6 months
        max(
            iff(attribute_name = 'part_type_class' and rank_last_6m = 1 and units_last_6m > 0, attribute_value, null)
        ) as favorite_part_type_class_last_6m,
        max(
            iff(attribute_name = 'part_type_material' and rank_last_6m = 1 and units_last_6m > 0, attribute_value, null)
        ) as favorite_part_material_last_6m,
        max(
            iff(attribute_name = 'brand' and rank_last_6m = 1 and units_last_6m > 0, attribute_value, null)
        ) as favorite_brand_last_6m
    from attribute_ranked
    group by customer_key
),

value_ranked as (
    select
        customer_key,
        percent_rank() over (order by gross_margin_last_12m desc) as margin_rank_last_12m
    from customer_activity
    where orders_last_12m > 0
),

final as (
    select
        -- profile
        cst.customer_key,
        cst.customer_id,
        cst.customer_name,
        cst.market_segment,
        cst.nation_name,
        cst.region_name,
        act.first_order_date,
        greatest(datediff('month', act.first_order_date, ref.reference_date), 1) as customer_tenure_months,

        -- segmentation
        case
            when act.customer_key is null then 'Never purchased'
            when datediff('day', act.last_order_date, ref.reference_date) > {{ churned_days }} then 'Churned'
            when datediff('day', act.last_order_date, ref.reference_date) > {{ at_risk_days }} then 'At risk'
            else 'Active'
        end as customer_status,
        case
            when vrk.customer_key is null then 'No recent purchases'
            when vrk.margin_rank_last_12m < {{ high_value_top_share }} then 'High'
            when vrk.margin_rank_last_12m < {{ high_value_top_share + medium_value_next_share }} then 'Medium'
            else 'Low'
        end as value_tier_last_12m,

        -- recency and frequency
        act.last_order_date,
        datediff('day', act.last_order_date, ref.reference_date) as days_since_last_order,
        round(
            datediff('day', act.first_order_date, act.last_order_date) /
            nullif(act.total_orders - 1, 0), 1
        ) as avg_days_between_orders,
        {#
            personalised churn signal: how many of the customer's own usual intervals have passed
            since the last order. 1 = the next purchase is due now; 3 = three usual intervals
            without purchasing. unlike the fixed thresholds of customer_status, it adapts to each
            customer's rhythm: 120 days without purchasing is worrying for a customer who buys
            monthly, but normal for one who buys twice a year.
            null for customers with fewer than two orders (no usual interval to compare with).
        #}
        round(
            datediff('day', act.last_order_date, ref.reference_date) /
            nullif(datediff('day', act.first_order_date, act.last_order_date) / nullif(act.total_orders - 1, 0), 0),
            2
        ) as recency_ratio,

        -- last 12 months
        coalesce(act.orders_last_12m, 0) as orders_last_12m,
        round(coalesce(act.net_revenue_last_12m, 0), 2) as net_revenue_last_12m,
        round(coalesce(act.gross_margin_last_12m, 0), 2) as gross_margin_last_12m,
        fav.favorite_part_type_class_last_12m,
        fav.favorite_part_material_last_12m,
        fav.favorite_brand_last_12m,

        -- last 6 months
        coalesce(act.orders_last_6m, 0) as orders_last_6m,
        round(coalesce(act.net_revenue_last_6m, 0), 2) as net_revenue_last_6m,
        round(coalesce(act.gross_margin_last_6m, 0), 2) as gross_margin_last_6m,
        fav.favorite_part_type_class_last_6m,
        fav.favorite_part_material_last_6m,
        fav.favorite_brand_last_6m,

        -- whole history: value
        coalesce(act.total_orders, 0) as total_orders,
        round(coalesce(act.total_net_revenue, 0), 2) as total_net_revenue,
        round(coalesce(act.returned_net_revenue, 0), 2) as returned_net_revenue,
        round(coalesce(act.kept_gross_margin, 0), 2) as historical_clv,
        round(act.total_gross_margin / nullif(act.total_net_revenue, 0), 4) as gross_margin_pct,
        round(act.total_net_revenue / nullif(act.total_orders, 0), 2) as avg_order_value,
        round(act.total_discount_amount / nullif(act.total_gross_amount, 0), 4) as avg_discount_rate,

        -- whole history: preferences
        fav.favorite_part_type_class,
        fav.favorite_part_material,
        fav.favorite_brand,

        -- whole history: service experience
        round(act.late_lines / nullif(act.total_lines, 0), 4) as late_delivery_rate,
        round(act.returned_lines / nullif(act.resolved_lines, 0), 4) as return_rate
    from customers as cst
    cross join reference as ref
    left outer join customer_activity as act
        on cst.customer_key = act.customer_key
    left outer join favorites as fav
        on cst.customer_key = fav.customer_key
    left outer join value_ranked as vrk
        on cst.customer_key = vrk.customer_key
)

select *
from final
