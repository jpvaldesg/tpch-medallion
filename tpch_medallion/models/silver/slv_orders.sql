{# sales order headers with decoded status, split priority and business names. #}
with

orders as (
    select *
    from {{ ref('brz_orders') }}
),

order_statuses as (
    select *
    from {{ ref('seed_order_status') }}
),

final as (
    select
        ord.o_orderkey as order_id,
        ord.o_custkey as customer_id,
        cast(ord.o_orderdate as date) as order_date,
        ord.o_orderstatus as order_status_code,
        ost.order_status,
        cast(split_part(ord.o_orderpriority, '-', 1) as integer) as order_priority_rank,
        {{ sentence_case("split_part(ord.o_orderpriority, '-', 2)") }} as order_priority,
        try_to_number(split_part(ord.o_clerk, '#', 2)) as clerk_id,
        ord.o_shippriority as ship_priority,
        cast(ord.o_totalprice as number(12, 2)) as order_total_amount
    from orders as ord
    left outer join order_statuses as ost
        on ord.o_orderstatus = ost.order_status_code
)

select *
from final
