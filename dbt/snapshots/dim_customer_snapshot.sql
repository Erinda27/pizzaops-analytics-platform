{% snapshot dim_customer_snapshot %}

{{
    config(
        target_schema  = 'MARTS',
        unique_key     = 'customer_id',
        strategy       = 'check',
        check_cols     = ['customer_email', 'customer_first_name', 'customer_last_name',
                          'signup_store_id'],
        invalidate_hard_deletes = True,
        tags           = ['marts', 'scd2']
    )
}}

-- dim_customer_snapshot
-- SCD Type 2 history table for the customer dimension.
-- Tracks changes to customer attributes over time using dbt snapshots.
-- dbt adds: dbt_scd_id, dbt_updated_at, dbt_valid_from, dbt_valid_to.
-- A NULL dbt_valid_to indicates the current active record.
--
-- DATA PRIVACY NOTE: All customer data is SYNTHETIC (Faker @example.com).
-- The masking policy MP_MASK_CUSTOMER_EMAIL should be applied to
-- customer_email in this snapshot table after first creation.

SELECT
    customer_key,
    customer_id,
    customer_first_name,
    customer_last_name,
    customer_full_name,
    customer_email,       -- masking policy applied separately; see 07_governance_policies.sql
    signup_store_id,
    signup_date,
    _dbt_loaded_at
FROM {{ ref('dim_customer') }}

{% endsnapshot %}
