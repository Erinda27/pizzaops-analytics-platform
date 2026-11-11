-- =============================================================
-- PizzaOps Analytics Platform
-- Script 01: Warehouses, Databases, Schemas
-- Run as: SYSADMIN (after ACCOUNTADMIN creates the resource monitor)
-- =============================================================

USE ROLE SYSADMIN;

-- ── Warehouses ─────────────────────────────────────────────
CREATE WAREHOUSE IF NOT EXISTS PIZZAOPS_LOAD_WH
    WAREHOUSE_SIZE   = 'XSMALL'
    AUTO_SUSPEND     = 60          -- suspend after 60 s idle
    AUTO_RESUME      = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Warehouse used by the loader role to COPY INTO raw tables';

CREATE WAREHOUSE IF NOT EXISTS PIZZAOPS_TRANSFORM_WH
    WAREHOUSE_SIZE   = 'XSMALL'
    AUTO_SUSPEND     = 60
    AUTO_RESUME      = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Warehouse used by dbt / transformer role for all ELT transformations';

CREATE WAREHOUSE IF NOT EXISTS PIZZAOPS_ANALYST_WH
    WAREHOUSE_SIZE   = 'XSMALL'
    AUTO_SUSPEND     = 60
    AUTO_RESUME      = TRUE
    INITIALLY_SUSPENDED = TRUE
    COMMENT = 'Warehouse used by analyst and finance_analyst roles for ad-hoc queries';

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
