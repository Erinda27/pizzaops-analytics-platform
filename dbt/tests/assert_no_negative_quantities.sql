-- Custom singular test: assert no order line has a quantity ≤ 0.
-- A non-empty result set means the test FAILS.
-- This catches rows that slipped past the quantity > 0 filter in staging.

SELECT
    order_details_id,
    order_id,
    quantity
FROM {{ ref('fct_order_lines') }}
WHERE quantity <= 0
