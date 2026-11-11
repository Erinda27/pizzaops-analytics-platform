-- =============================================================
-- PizzaOps Analytics Platform — Script 08: Resource Monitor
-- Run as ACCOUNTADMIN. Run this BEFORE anything else.
-- =============================================================
-- Set CREDIT_QUOTA to your actual trial allowance. I use 90%
-- as the hard suspend threshold rather than 100% because Snowflake
-- charges for cloud services even when no warehouse is running —
-- leaving a 10% buffer means the account never actually hits zero
-- mid-session. The 50% and 80% email alerts give you time to react.
-- =============================================================

USE ROLE ACCOUNTADMIN;

-- ── Resource Monitor ───────────────────────────────────────
-- Triggers notifications at 50% and 80% of monthly credit budget.
-- Suspends ALL warehouses (hard stop) at 90% to protect the trial.
-- Adjust CREDIT_QUOTA to match your actual trial allocation.
CREATE OR REPLACE RESOURCE MONITOR RM_PIZZAOPS_TRIAL_GUARD
    WITH
        CREDIT_QUOTA   = 10          -- set to your trial credit allowance (e.g. 10 credits)
        FREQUENCY      = MONTHLY
        START_TIMESTAMP = IMMEDIATELY
        TRIGGERS
            ON 50  PERCENT DO NOTIFY       -- email notification at 50%
            ON 80  PERCENT DO NOTIFY       -- email notification at 80%
            ON 90  PERCENT DO SUSPEND      -- suspend all warehouses at 90%
            ON 100 PERCENT DO SUSPEND_IMMEDIATE  -- hard stop at 100%
;

-- Apply the monitor to all three warehouses
ALTER WAREHOUSE PIZZAOPS_LOAD_WH      SET RESOURCE_MONITOR = RM_PIZZAOPS_TRIAL_GUARD;
ALTER WAREHOUSE PIZZAOPS_TRANSFORM_WH SET RESOURCE_MONITOR = RM_PIZZAOPS_TRIAL_GUARD;
ALTER WAREHOUSE PIZZAOPS_ANALYST_WH   SET RESOURCE_MONITOR = RM_PIZZAOPS_TRIAL_GUARD;

-- ── Weekly cost visibility query ────────────────────────────
-- Run this weekly to track credit consumption:
-- SELECT
--     warehouse_name,
--     SUM(credits_used)        AS total_credits,
--     SUM(credits_used_compute) AS compute_credits,
--     SUM(credits_used_cloud_services) AS cloud_service_credits
-- FROM  SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY
-- WHERE start_time >= DATEADD('day', -7, CURRENT_TIMESTAMP())
-- GROUP BY warehouse_name
-- ORDER BY total_credits DESC;
