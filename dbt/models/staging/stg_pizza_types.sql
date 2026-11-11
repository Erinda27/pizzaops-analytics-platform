-- stg_pizza_types
-- Grain: one row per pizza base type (the recipe before size differentiation).

WITH source AS (
    SELECT * FROM {{ source('raw', 'raw_pizza_types') }}
),

renamed AS (
    SELECT
        pizza_type_id                           AS pizza_type_id,
        TRIM(name)                              AS pizza_name,
        TRIM(category)                          AS category,
        TRIM(ingredients)                       AS ingredients,
        _loaded_at
    FROM source
)

SELECT * FROM renamed
WHERE pizza_type_id IS NOT NULL
