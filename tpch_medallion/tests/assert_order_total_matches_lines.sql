{#
    business rule: the order total calculated by the source system must match the sum of
    its lines after discount and including tax. a tolerance of 1.00 absorbs rounding.
    returns the orders that break the rule.
#}
with

order_lines as (
    select *
    from {{ ref('slv_order_lines') }}
),

orders as (
    select *
    from {{ ref('slv_orders') }}
),

line_totals as (
    select
        order_id,
        sum(net_revenue + tax_amount) as lines_total_amount
    from order_lines
    group by order_id
)

select
    ord.order_id,
    ord.order_total_amount,
    ltt.lines_total_amount
from orders as ord
inner join line_totals as ltt
    on ord.order_id = ltt.order_id
where abs(ord.order_total_amount - ltt.lines_total_amount) > 1
