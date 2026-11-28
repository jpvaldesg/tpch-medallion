{#
    audit columns added to every bronze model.
    they record when each row was loaded, which source it came from
    and which dbt run produced it.
#}
{% macro audit_columns(source_name) -%}
    current_timestamp() as _loaded_at,
    '{{ source_name }}' as _source_name,
    '{{ invocation_id }}' as _dbt_invocation_id
{%- endmacro %}
