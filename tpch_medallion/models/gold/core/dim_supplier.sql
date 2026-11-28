{# supplier dimension with geography denormalised. #}
with

suppliers as (
    select *
    from {{ ref('slv_suppliers') }}
),

geography as (
    select *
    from {{ ref('slv_geography') }}
),

final as (
    select
        {{ dbt_utils.generate_surrogate_key(['sup.supplier_id']) }} as supplier_key,
        sup.supplier_id,
        sup.supplier_name,
        geo.nation_name,
        geo.region_name
    from suppliers as sup
    left outer join geography as geo
        on sup.nation_id = geo.nation_id
)

select *
from final
