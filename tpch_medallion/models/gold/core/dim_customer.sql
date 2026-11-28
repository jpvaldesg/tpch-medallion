{# customer dimension with geography denormalised. includes customers who never placed an order. #}
with

customers as (
    select *
    from {{ ref('slv_customers') }}
),

geography as (
    select *
    from {{ ref('slv_geography') }}
),

final as (
    select
        {{ dbt_utils.generate_surrogate_key(['cst.customer_id']) }} as customer_key,
        cst.customer_id,
        cst.customer_name,
        cst.customer_address,
        cst.customer_phone,
        cst.market_segment,
        geo.nation_name,
        geo.region_name
    from customers as cst
    left outer join geography as geo
        on cst.nation_id = geo.nation_id
)

select *
from final
