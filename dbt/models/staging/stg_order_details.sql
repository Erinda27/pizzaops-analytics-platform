-- stg_order_details
-- Grain: one row per pizza SKU per order (a single order can have multiple lines).
-- Key transformation: split the composite pizza_id string into type_id and size.
--   e.g. "bbq_ckn_l"  → pizza_type_id = "bbq_ckn", pizza_size = "L"
--        "pepperoni_m" → pizza_type_id = "pepperoni", pizza_size = "M"
-- A regex pattern is used because pizza type names can contain underscores
-- (e.g. "bbq_ckn"), so a simple SPLIT_PART(-1) is the safest approach.

WITH source AS (
    SELECT *
    FROM {{ source('raw', 'raw_order_details') }}
),

parsed AS (
    SELECT
        order_details_id::INTEGER                                   AS order_details_id,
        order_id::INTEGER                                           AS order_id,
        pizza_id                                                    AS pizza_id_raw,

        -- Remove the trailing _<size> to get the type id
        REGEXP_REPLACE(pizza_id, '_[smlx]+l?$', '')                AS pizza_type_id,

        -- Extract the trailing size code and standardise to uppercase
        UPPER(REGEXP_SUBSTR(pizza_id, '_(s|m|l|xl|xxl)$', 1, 1, 'e')) AS pizza_size,

        quantity::INTEGER                                           AS quantity,
        _loaded_at
    FROM source
),

cleaned AS (
    SELECT *
    FROM parsed
    WHERE order_details_id IS NOT NULL
      AND order_id         IS NOT NULL
      AND pizza_type_id    IS NOT NULL
      AND quantity > 0     -- data quality: reject zero/negative quantities
)

SELECT * FROM cleaned
