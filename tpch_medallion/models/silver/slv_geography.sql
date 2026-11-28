{# conformed geography: one row per country with its region. shared by customers and suppliers. #}
with

nations as (
    select *
    from {{ ref('brz_nation') }}
),

regions as (
    select *
    from {{ ref('brz_region') }}
),

final as (
    select
        nat.n_nationkey as nation_id,
        initcap(trim(nat.n_name)) as nation_name,
        reg.r_regionkey as region_id,
        initcap(trim(reg.r_name)) as region_name
    from nations as nat
    inner join regions as reg
        on nat.n_regionkey = reg.r_regionkey
)

select *
from final
