{#
    business rule: the order status must reflect the status of its lines.
    F (fulfilled) = all lines closed, O (open) = all lines open, P = mixed.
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

line_summary as (
    select
        order_id,
        count(*) as n_lines,
        count_if(line_status_code = 'F') as n_closed_lines
    from order_lines
    group by order_id
),

expected_status as (
    select
        order_id,
        case
            when n_closed_lines = n_lines then 'F'
            when n_closed_lines = 0 then 'O'
            else 'P'
        end as expected_status_code
    from line_summary
)

select
    ord.order_id,
    ord.order_status_code,
    exs.expected_status_code
from orders as ord
inner join expected_status as exs
    on ord.order_id = exs.order_id
where ord.order_status_code != exs.expected_status_code
