-- =============================================================
-- PizzaOps Analytics Platform
-- Script 03: Internal Stages and File Formats
-- Run as: AR_PIZZAOPS_RAW_LOADER (or SYSADMIN during setup)
-- =============================================================

USE ROLE SYSADMIN;
USE DATABASE PIZZAOPS_DB;
USE SCHEMA RAW;
USE WAREHOUSE PIZZAOPS_LOAD_WH;

-- ── File Formats ───────────────────────────────────────────
-- CSV format for the Maven Analytics pizza sales files
CREATE OR REPLACE FILE FORMAT FF_CSV_PIZZA
    TYPE             = 'CSV'
    SKIP_HEADER      = 1
    FIELD_OPTIONALLY_ENCLOSED_BY = '"'
    NULL_IF          = ('NULL', 'null', '')
    EMPTY_FIELD_AS_NULL = TRUE
    DATE_FORMAT      = 'AUTO'
    TIMESTAMP_FORMAT = 'AUTO'
    COMMENT = 'Standard CSV format for Maven Analytics pizza sales CSVs';

-- JSON format for the synthetic loyalty events file
CREATE OR REPLACE FILE FORMAT FF_JSON_LOYALTY
    TYPE        = 'JSON'
    STRIP_OUTER_ARRAY = TRUE
    COMMENT = 'JSON format for the synthetic loyalty events file';

-- ── Internal Stage — landing zone for all raw files ────────
-- Files are PUT here from the local machine via SnowSQL or the Python loader.
CREATE OR REPLACE STAGE STG_PIZZAOPS_LANDING
    FILE_FORMAT = FF_CSV_PIZZA
    COMMENT = 'Internal named stage — landing zone for all source files before COPY INTO';

-- ── Verify stage is reachable ──────────────────────────────
-- After running PUT commands, uncomment the line below to confirm files arrived:
-- LIST @STG_PIZZAOPS_LANDING;
