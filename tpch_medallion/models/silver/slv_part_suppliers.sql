{# supplier offers: cost and available stock per part and supplier. #}
with

part_suppliers as (
    select *
    from {{ ref('brz_partsupp') }}
),

final as (
    select
        ps_partkey as part_id,
        ps_suppkey as supplier_id,
        ps_availqty as available_quantity,
        cast(ps_supplycost as number(12, 2)) as unit_supply_cost
    from part_suppliers
)

select *
from final
