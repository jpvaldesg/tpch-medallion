{# supplier master data with business names and explicit types. comments are excluded. #}
with

suppliers as (
    select *
    from {{ ref('brz_supplier') }}
),

final as (
    select
        s_suppkey as supplier_id,
        trim(s_name) as supplier_name,
        trim(s_address) as supplier_address,
        trim(s_phone) as supplier_phone,
        s_nationkey as nation_id,
        cast(s_acctbal as number(12, 2)) as account_balance
    from suppliers
)

select *
from final
