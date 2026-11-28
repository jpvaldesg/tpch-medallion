{# part dimension with product type and packaging split into attributes. #}
with

parts as (
    select *
    from {{ ref('slv_parts') }}
),

final as (
    select
        {{ dbt_utils.generate_surrogate_key(['part_id']) }} as part_key,
        part_id,
        part_name,
        manufacturer,
        brand,
        part_type,
        part_type_class,
        part_type_finish,
        part_type_material,
        part_size,
        container,
        container_size,
        container_size_rank,
        container_type,
        retail_price
    from parts
)

select *
from final
