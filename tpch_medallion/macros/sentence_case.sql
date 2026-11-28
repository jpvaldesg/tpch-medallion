{#
    formats a categorical text value in sentence case: first letter upper case, rest lower case.
    e.g. 'NOT SPECIFIED' -> 'Not specified'. used to present categories and statuses consistently.
    proper names (countries, regions) use initcap instead: 'MIDDLE EAST' -> 'Middle East'.
#}
{% macro sentence_case(column_name) -%}
    upper(left(trim({{ column_name }}), 1)) || lower(substr(trim({{ column_name }}), 2))
{%- endmacro %}
