-- stg_pizzas
-- Grain: one row per pizza SKU (type + size combination).
-- Price is cast from FLOAT to a fixed-precision NUMBER to avoid rounding surprises
-- in downstream revenue calculations.

WITH source AS (
    SELECT * FROM {{ source('raw', 'raw_pizzas') }}
),

renamed AS (
    SELECT
        pizza_id                                AS pizza_id,
        pizza_type_id                           AS pizza_type_id,
        UPPER(TRIM(size))                       AS pizza_size,    -- normalise to uppercase
        price::NUMBER(10, 2)                    AS unit_price_usd,
        _loaded_at
    FROM source
)

SELECT * FROM renamed
WHERE pizza_id    IS NOT NULL
  AND unit_price_usd > 0
