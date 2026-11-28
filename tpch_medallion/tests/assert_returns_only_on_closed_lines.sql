{#
    business rule: a line can only be returned (R) or accepted (A) once it is closed (shipped).
    returns the lines that break the rule.
#}
select
    order_id,
    line_number,
    return_flag_code,
    line_status_code
from {{ ref('slv_order_lines') }}
where
    return_flag_code in ('R', 'A')
    and line_status_code = 'O'
