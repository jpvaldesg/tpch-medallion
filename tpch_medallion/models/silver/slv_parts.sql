{# parts catalog with composite fields split into filterable attributes and consistent text formatting. #}
with

parts as (
    select *
    from {{ ref('brz_part') }}
),

container_sizes as (
    select *
    from {{ ref('seed_container_size') }}
),

final as (
    select
        prt.p_partkey as part_id,
        initcap(trim(prt.p_name)) as part_name,
        trim(prt.p_mfgr) as manufacturer,
        trim(prt.p_brand) as brand,
        {{ sentence_case('prt.p_type') }} as part_type,
        {{ sentence_case("split_part(trim(prt.p_type), ' ', 1)") }} as part_type_class,
        {{ sentence_case("split_part(trim(prt.p_type), ' ', 2)") }} as part_type_finish,
        {{ sentence_case("split_part(trim(prt.p_type), ' ', 3)") }} as part_type_material,
        prt.p_size as part_size,
        {{ sentence_case('prt.p_container') }} as container,
        csz.container_size,
        csz.container_size_rank,
        {{ sentence_case("split_part(trim(prt.p_container), ' ', 2)") }} as container_type,
        cast(prt.p_retailprice as number(12, 2)) as retail_price
    from parts as prt
    left outer join container_sizes as csz
        on split_part(trim(prt.p_container), ' ', 1) = csz.container_size_code
)

select *
from final
