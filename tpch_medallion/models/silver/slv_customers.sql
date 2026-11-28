{# customer master data with business names and explicit types. comments are excluded. #}
with

customers as (
    select *
    from {{ ref('brz_customer') }}
),

final as (
    select
        c_custkey as customer_id,
        trim(c_name) as customer_name,
        trim(c_address) as customer_address,
        trim(c_phone) as customer_phone,
        c_nationkey as nation_id,
        {{ sentence_case('c_mktsegment') }} as market_segment,
        cast(c_acctbal as number(12, 2)) as account_balance
    from customers
)

select *
from final
