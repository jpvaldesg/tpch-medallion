{#
    resolves the schema name of each model.
    - no custom schema: use the target schema.
    - prod target: use the layer name as is (BRONZE, SILVER, GOLD).
    - any other target (dev, ci): prefix with the target schema
      (e.g. DEV_JP_BRONZE) so each developer and each ci run works
      in isolation without touching production.
#}
{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema | trim | upper }}
    {%- elif target.name == 'prod' -%}
        {{ custom_schema_name | trim | upper }}
    {%- else -%}
        {{ target.schema | trim | upper }}_{{ custom_schema_name | trim | upper }}
    {%- endif -%}
{%- endmacro %}
