{#
    order line fact. grain: one row per sales order line.
    order header attributes are carried down to each line (no separate order fact):
    the number of orders is count(distinct order_id).
    dimension keys are derived from natural keys with the same surrogate key function
    used in the dimensions, so no join to the dimensions is needed here.
    flags are stored as 0/1 so they can be summed; ratios are calculated at query time.
#}
with

order_lines as (
    select *
    from {{ ref('slv_order_lines') }}
),

orders as (
    select *
    from {{ ref('slv_orders') }}
),

final as (
    select
        lin.order_id,
        lin.line_number,
        {{ dbt_utils.generate_surrogate_key(['ord.customer_id']) }} as customer_key,
        {{ dbt_utils.generate_surrogate_key(['lin.part_id']) }} as part_key,
        {{ dbt_utils.generate_surrogate_key(['lin.supplier_id']) }} as supplier_key,
        cast(to_char(ord.order_date, 'YYYYMMDD') as integer) as order_date_key,
        cast(to_char(lin.ship_date, 'YYYYMMDD') as integer) as ship_date_key,
        cast(to_char(lin.commit_date, 'YYYYMMDD') as integer) as commit_date_key,
        cast(to_char(lin.receipt_date, 'YYYYMMDD') as integer) as receipt_date_key,
        ord.order_status,
        ord.order_priority_rank,
        ord.order_priority,
        lin.line_status,
        lin.return_status,
        lin.ship_mode,
        lin.ship_instructions,
        lin.quantity,
        lin.gross_amount,
        lin.discount_amount,
        lin.net_revenue,
        lin.tax_amount,
        lin.supply_cost,
        lin.gross_margin,
        lin.transit_days,
        lin.delivery_delay_days,
        iff(lin.is_late_delivery, 1, 0) as is_late_delivery,
        iff(lin.is_returned, 1, 0) as is_returned
    from order_lines as lin
    inner join orders as ord
        on lin.order_id = ord.order_id
)

select *
from final
