{# parts catalog with composite fields split into filterable attributes. #}
with

parts as (
    select *
    from {{ ref('brz_part') }}
),

final as (
    select
        p_partkey as part_id,
        trim(p_name) as part_name,
        trim(p_mfgr) as manufacturer,
        trim(p_brand) as brand,
        trim(p_type) as part_type,
        split_part(trim(p_type), ' ', 1) as part_type_class,
        split_part(trim(p_type), ' ', 2) as part_type_finish,
        split_part(trim(p_type), ' ', 3) as part_type_material,
        p_size as part_size,
        trim(p_container) as container,
        split_part(trim(p_container), ' ', 1) as container_size,
        split_part(trim(p_container), ' ', 2) as container_type,
        cast(p_retailprice as number(12, 2)) as retail_price
    from parts
)

select *
from final
