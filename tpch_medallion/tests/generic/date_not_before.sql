{#
    generic test: fails for every row where the tested date is earlier
    than a reference date column of the same row.
    usage: receipt_date must not be before ship_date.
#}
{% test date_not_before(model, column_name, reference_column) %}

select *
from {{ model }}
where {{ column_name }} < {{ reference_column }}

{% endtest %}
