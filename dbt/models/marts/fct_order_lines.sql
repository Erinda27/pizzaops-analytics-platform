-- fct_order_lines
-- Grain: one row per pizza SKU per order (the most granular fact in the star schema).
-- Do NOT mix with order-level aggregates here — that belongs in fct_daily_sales_snapshot.
-- Foreign keys: date_id → dim_date, product_key → dim_product, store_key → dim_store.

{# cluster_by=['order_date'] improves pruning on date-range queries #}
{{
    config(
        materialized  = 'table',
        tags          = ['marts', 'fact'],
        cluster_by    = ['order_date']
    )
}}

WITH order_lines AS (
    SELECT * FROM {{ ref('int_order_lines_priced') }}
),

dim_product AS (
    SELECT product_key, pizza_type_id, pizza_size
    FROM {{ ref('dim_product') }}
),

dim_store AS (
    SELECT store_key, store_id
    FROM {{ ref('dim_store') }}
),

dim_date AS (
    SELECT date_id
    FROM {{ ref('dim_date') }}
),

joined AS (
    SELECT
        -- Surrogate key for this fact row
        {{ dbt_utils.generate_surrogate_key([
            'ol.order_details_id'
        ]) }}                                                       AS order_line_key,

        -- Degenerate dimension (order header on the fact — no separate dim_order needed)
        ol.order_id,
        ol.order_details_id,

        -- Foreign keys to dimensions
        d.date_id                                                   AS date_key,
        dp.product_key,
        ds.store_key,

        -- Date and time attributes (convenience copies — avoids joins in simple queries)
        ol.order_date,
        ol.order_ts,

        -- Measures
        ol.quantity,
        ol.unit_price_usd,
        ol.line_total_usd,

        -- Derived measure: revenue per unit (redundant but common BI shortcut)
        ol.unit_price_usd                                           AS revenue_per_unit_usd

    FROM order_lines       AS ol
    INNER JOIN dim_product AS dp ON ol.pizza_type_id = dp.pizza_type_id
                                AND ol.pizza_size    = dp.pizza_size
    INNER JOIN dim_store   AS ds ON ol.store_id      = ds.store_id
    INNER JOIN dim_date    AS d  ON ol.order_date    = d.date_id
)

SELECT * FROM joined
