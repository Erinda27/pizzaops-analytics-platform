-- fct_daily_sales_snapshot
-- Grain: one row per store per calendar date.
-- This is a DYNAMIC TABLE — Snowflake automatically refreshes it when the
-- upstream fact table changes, with a maximum lag of 1 hour.
--
-- Why a Dynamic Table here and not for fct_order_lines?
--   fct_order_lines requires explicit deduplication logic (MERGE in the Task)
--   that is better controlled by hand. This aggregation has no such logic —
--   it's a pure GROUP BY, so a Dynamic Table is the right tool: declare the
--   result, set the lag, and let Snowflake manage the refresh.

{{
    config(
        materialized = 'dynamic_table',
        snowflake_warehouse = 'PIZZAOPS_TRANSFORM_WH',
        target_lag   = '1 hour',
        tags         = ['marts', 'fact', 'dynamic_table']
    )
}}

WITH base AS (
    SELECT
        f.date_key,
        f.store_key,
        d.year_number,
        d.quarter_label,
        d.month_name,
        d.month_number,
        d.day_name,
        d.is_weekend,
        s.store_name,
        s.store_region,
        p.category                                           AS pizza_category,
        f.quantity,
        f.line_total_usd
    FROM {{ ref('fct_order_lines') }}   AS f
    JOIN {{ ref('dim_date') }}          AS d ON f.date_key    = d.date_id
    JOIN {{ ref('dim_store') }}         AS s ON f.store_key   = s.store_key
    JOIN {{ ref('dim_product') }}       AS p ON f.product_key = p.product_key
)

SELECT
    -- Dimension keys
    date_key,
    store_key,

    -- Dimension attributes for BI convenience (avoid joins in dashboards)
    year_number,
    quarter_label,
    month_number,
    month_name,
    day_name,
    is_weekend,
    store_name,
    store_region,
    pizza_category,

    -- Measures
    COUNT(*)                            AS total_order_lines,
    SUM(quantity)                       AS total_quantity,
    SUM(line_total_usd)                 AS total_revenue_usd,
    AVG(line_total_usd)                 AS avg_line_value_usd,
    SUM(line_total_usd) / NULLIF(SUM(quantity), 0)
                                        AS avg_revenue_per_pizza_usd

FROM base
GROUP BY
    date_key, store_key, year_number, quarter_label, month_number, month_name,
    day_name, is_weekend, store_name, store_region, pizza_category
