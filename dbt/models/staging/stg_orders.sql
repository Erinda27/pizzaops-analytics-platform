-- stg_orders
-- Grain: one row per order transaction.
-- Responsibilities: cast raw strings to proper types, rename to snake_case,
--                   apply data-quality filters.
-- No joins, no business logic — that belongs in intermediate or marts.

WITH source AS (
    SELECT *
    FROM {{ source('raw', 'raw_orders') }}
),

renamed AS (
    SELECT
        order_id::INTEGER                                     AS order_id,

        -- The raw CSV stores dates as "1/1/2015" and times as "11:38:36 AM"
        TRY_TO_DATE(order_date, 'MM/DD/YYYY')::DATE           AS order_date,
        TRY_TO_TIME(order_time, 'HH12:MI:SS AM')::TIME        AS order_time,

        -- Combine date and time into a single UTC timestamp for downstream use
        TRY_TO_TIMESTAMP_NTZ(
            order_date || ' ' || order_time,
            'MM/DD/YYYY HH12:MI:SS AM'
        )                                                     AS order_ts,

        _loaded_at
    FROM source
)

SELECT *
FROM renamed
WHERE order_id    IS NOT NULL
  AND order_date  IS NOT NULL   -- discard rows where date parsing failed
