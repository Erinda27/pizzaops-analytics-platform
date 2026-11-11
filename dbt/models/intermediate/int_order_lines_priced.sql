-- int_order_lines_priced
-- Grain: one row per pizza line within an order (same as stg_order_details).
-- This model enriches order lines with:
--   • order-level metadata (date, time, timestamp)
--   • the unit price from the pizza SKU lookup
--   • the pizza name and category from pizza_types
--   • a synthetic store_id (since the Maven dataset has only one store)
-- The synthetic store assignment is deterministic: order_id MOD 5 → STORE_001..005.
-- This is documented as synthetic enrichment, not real multi-site data.

WITH orders AS (
    SELECT
        order_id,
        order_date,
        order_time,
        order_ts
    FROM {{ ref('stg_orders') }}
),

order_details AS (
    SELECT
        order_details_id,
        order_id,
        pizza_type_id,
        pizza_size,
        quantity
    FROM {{ ref('stg_order_details') }}
),

pizzas AS (
    SELECT
        pizza_type_id,
        pizza_size,
        unit_price_usd
    FROM {{ ref('stg_pizzas') }}
),

pizza_types AS (
    SELECT
        pizza_type_id,
        pizza_name,
        category,
        ingredients
    FROM {{ ref('stg_pizza_types') }}
),

joined AS (
    SELECT
        od.order_details_id,
        od.order_id,
        o.order_date,
        o.order_time,
        o.order_ts,
        od.pizza_type_id,
        od.pizza_size,
        od.quantity,

        p.unit_price_usd,
        (od.quantity * p.unit_price_usd)::NUMBER(12, 2)      AS line_total_usd,

        pt.pizza_name,
        pt.category                                           AS pizza_category,
        pt.ingredients,

        -- Synthetic store assignment: deterministic, clearly not real multi-site data.
        'STORE_' || LPAD(((od.order_id % 5) + 1)::VARCHAR, 3, '0') AS store_id

    FROM order_details    AS od
    INNER JOIN orders     AS o  ON od.order_id     = o.order_id
    INNER JOIN pizzas     AS p  ON od.pizza_type_id = p.pizza_type_id
                               AND od.pizza_size    = p.pizza_size
    INNER JOIN pizza_types AS pt ON od.pizza_type_id = pt.pizza_type_id
)

SELECT * FROM joined
