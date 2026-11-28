{#
    sales order lines with business names, decoded statuses and line-level metrics.
    metrics are defined here once so every gold model uses the same definition.
    monetary metrics keep full precision (no rounding) to avoid drift when aggregated.
#}
with

order_lines as (
    select *
    from {{ ref('brz_lineitem') }}
),

part_suppliers as (
    select *
    from {{ ref('slv_part_suppliers') }}
),

return_flags as (
    select *
    from {{ ref('seed_return_flag') }}
),

line_statuses as (
    select *
    from {{ ref('seed_line_status') }}
),

renamed as (
    select
        lin.l_orderkey as order_id,
        lin.l_linenumber as line_number,
        lin.l_partkey as part_id,
        lin.l_suppkey as supplier_id,
        cast(lin.l_quantity as number(12, 2)) as quantity,
        cast(lin.l_extendedprice as number(12, 2)) as gross_amount,
        cast(lin.l_discount as number(4, 2)) as discount_rate,
        cast(lin.l_tax as number(4, 2)) as tax_rate,
        lin.l_returnflag as return_flag_code,
        rtf.return_status,
        lin.l_linestatus as line_status_code,
        lst.line_status,
        cast(lin.l_shipdate as date) as ship_date,
        cast(lin.l_commitdate as date) as commit_date,
        cast(lin.l_receiptdate as date) as receipt_date,
        {{ sentence_case('lin.l_shipinstruct') }} as ship_instructions,
        {{ sentence_case('lin.l_shipmode') }} as ship_mode,
        pss.unit_supply_cost
    from order_lines as lin
    left outer join return_flags as rtf
        on lin.l_returnflag = rtf.return_flag_code
    left outer join line_statuses as lst
        on lin.l_linestatus = lst.line_status_code
    left outer join part_suppliers as pss
        on
            lin.l_partkey = pss.part_id
            and lin.l_suppkey = pss.supplier_id
),

final as (
    select
        order_id,
        line_number,
        part_id,
        supplier_id,
        quantity,
        gross_amount,
        discount_rate,
        tax_rate,
        return_flag_code,
        return_status,
        line_status_code,
        line_status,
        ship_date,
        commit_date,
        receipt_date,
        ship_instructions,
        ship_mode,
        gross_amount * discount_rate as discount_amount,
        gross_amount * (1 - discount_rate) as net_revenue,
        gross_amount * (1 - discount_rate) * tax_rate as tax_amount,
        unit_supply_cost * quantity as supply_cost,
        gross_amount * (1 - discount_rate) - unit_supply_cost * quantity as gross_margin,
        datediff('day', ship_date, receipt_date) as transit_days,
        datediff('day', commit_date, receipt_date) as delivery_delay_days,
        receipt_date > commit_date as is_late_delivery,
        return_flag_code = 'R' as is_returned
    from renamed
)

select *
from final
