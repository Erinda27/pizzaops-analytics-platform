-- Override dbt's default schema name macro so models land in the
-- correct Snowflake schema (STAGING / INTERMEDIATE / MARTS) regardless
-- of what the profile's default schema is set to.

{% macro generate_schema_name(custom_schema_name, node) -%}
    {%- if custom_schema_name is none -%}
        {{ target.schema | upper }}
    {%- else -%}
        {{ custom_schema_name | upper }}
    {%- endif -%}
{%- endmacro %}
