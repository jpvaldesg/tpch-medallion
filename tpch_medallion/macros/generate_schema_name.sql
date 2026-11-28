{#
    resolves the schema name of each model. each environment has its own database
    (TPCH_DEV, TPCH_TST, TPCH_PRD, set in the profile), so schema names only need
    to isolate developers inside the development database.
    - no custom schema: use the target schema.
    - prod and ci targets: use the layer name as is (BRONZE, SILVER, GOLD).
    - any other target (local development): prefix with the developer's target schema
      (e.g. JUANVALDES_BRONZE) so several developers can work in TPCH_DEV without
      overwriting each other.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema | trim | upper }}
    {%- elif target.name in ['prod', 'ci'] -%}
        {{ custom_schema_name | trim | upper }}
    {%- else -%}
        {{ target.schema | trim | upper }}_{{ custom_schema_name | trim | upper }}
    {%- endif -%}
{%- endmacro %}
