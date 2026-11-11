-- =============================================================
-- PizzaOps Analytics Platform — Script 01: Warehouses, Databases, Schemas
-- Run as SYSADMIN. Run 08_resource_monitor.sql as ACCOUNTADMIN first.
-- =============================================================
-- Three separate warehouses so I can monitor cost by function.
-- If loading spikes credits, I know it's the loader, not analysts running
-- expensive queries. All start suspended — Snowflake charges the moment
-- a warehouse exists and runs a query, not when it's created.
-- XSMALL is enough for this dataset. I'd only upsize if Query Profile
-- showed consistently full execution nodes, not just because a query felt slow.
-- =============================================================

USE ROLE SYSADMIN;

-- ── Warehouses ─────────────────────────────────────────────
CREATE WAREHOUSE IF NOT EXISTS PIZZAOPS_LOAD_WH
    WAREHOUSE_SIZE      = 'XSMALL'
    AUTO_SUSPEND        = 60
    AUTO_RESUME         = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'COPY INTO and stage operations only';

CREATE WAREHOUSE IF NOT EXISTS PIZZAOPS_TRANSFORM_WH
    WAREHOUSE_SIZE      = 'XSMALL'
    AUTO_SUSPEND        = 60
    AUTO_RESUME         = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'dbt builds and Stream/Task processing';

CREATE WAREHOUSE IF NOT EXISTS PIZZAOPS_ANALYST_WH
    WAREHOUSE_SIZE      = 'XSMALL'
    AUTO_SUSPEND        = 60
    AUTO_RESUME         = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Analyst and finance_analyst ad-hoc queries';

-- ── Database ───────────────────────────────────────────────
CREATE DATABASE IF NOT EXISTS PIZZAOPS_DB
    COMMENT = 'PizzaOps Analytics Platform — all pipeline layers live here';

-- ── Schemas ────────────────────────────────────────────────
-- RAW: untouched copies of every source file. Never transform here.
CREATE SCHEMA IF NOT EXISTS PIZZAOPS_DB.RAW
    COMMENT = 'Raw ingestion layer — source-faithful, never modified after load';

-- STAGING: renamed columns, casts, light cleaning, one-to-one with sources.
CREATE SCHEMA IF NOT EXISTS PIZZAOPS_DB.STAGING
    COMMENT = 'Staging layer — column-level casts and renames, no business logic';

-- INTERMEDIATE: joins and enrichments not yet aggregated to mart grain.
CREATE SCHEMA IF NOT EXISTS PIZZAOPS_DB.INTERMEDIATE
    COMMENT = 'Intermediate layer — multi-source joins and enrichments';

-- MARTS: Kimball star schema consumed by analysts and BI tools.
CREATE SCHEMA IF NOT EXISTS PIZZAOPS_DB.MARTS
    COMMENT = 'Data mart layer — star schema with fact and dimension tables';

-- ── Schema-level defaults ──────────────────────────────────
-- Keep data retention for cost control on dev (increase in production)
ALTER SCHEMA PIZZAOPS_DB.RAW         SET DATA_RETENTION_TIME_IN_DAYS = 7;
ALTER SCHEMA PIZZAOPS_DB.STAGING     SET DATA_RETENTION_TIME_IN_DAYS = 7;
ALTER SCHEMA PIZZAOPS_DB.INTERMEDIATE SET DATA_RETENTION_TIME_IN_DAYS = 1;
ALTER SCHEMA PIZZAOPS_DB.MARTS       SET DATA_RETENTION_TIME_IN_DAYS = 7;
