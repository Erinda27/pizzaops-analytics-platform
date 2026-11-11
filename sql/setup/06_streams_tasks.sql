-- =============================================================
-- PizzaOps Analytics Platform — Script 06: Stream + Task
-- Run as AR_PIZZAOPS_TRANSFORMER.
-- =============================================================
-- The stream captures changes on raw_order_details; the task fires
-- every 10 minutes and MERGEs them into staging.
--
-- MERGE, not INSERT. This is the difference between a pipeline that
-- survives a retry and one that creates duplicates at the worst moment.
-- If the Task fails and Snowflake retries it, processing the same rows
-- twice produces the same result — the MERGE key ensures that.
--
-- SYSTEM$STREAM_HAS_DATA guard in the WHEN clause means the warehouse
-- only starts if there's actually something to process. Without this,
-- you're billing for a warehouse waking up every 10 minutes to find
-- an empty stream. It adds up.
--
-- The source data here is a one-off CSV load, not a live POS feed.
-- The Stream + Task pattern is here because it's what a production
-- restaurant pipeline would use — and demonstrating the pattern on
-- real data is more useful than leaving it out.
-- =============================================================

USE ROLE AR_PIZZAOPS_TRANSFORMER;
USE DATABASE PIZZAOPS_DB;
USE SCHEMA RAW;
USE WAREHOUSE PIZZAOPS_TRANSFORM_WH;

-- ── Stream on RAW_ORDER_DETAILS ────────────────────────────
CREATE OR REPLACE STREAM STR_ORDER_DETAILS_CHANGES
    ON TABLE PIZZAOPS_DB.RAW.RAW_ORDER_DETAILS
    APPEND_ONLY = TRUE   -- only captures INSERTs (no deletes from raw)
    COMMENT = 'Captures new rows inserted into raw order details for incremental staging';

-- ── Target table in STAGING (pre-create for the Task MERGE) ─
-- (dbt creates this table on first run, but we pre-create it
--  so the Task can reference it before dbt has run.)
USE SCHEMA STAGING;

CREATE TABLE IF NOT EXISTS PIZZAOPS_DB.STAGING.STG_ORDER_DETAILS_INCREMENTAL (
    order_details_id  INTEGER        NOT NULL,
    order_id          INTEGER        NOT NULL,
    pizza_type_id     VARCHAR(50),
    pizza_size        VARCHAR(5),
    quantity          INTEGER,
    _source_loaded_at TIMESTAMP_NTZ,
    _staged_at        TIMESTAMP_NTZ  DEFAULT CURRENT_TIMESTAMP(),
    CONSTRAINT pk_stg_order_details PRIMARY KEY (order_details_id)
)
COMMENT = 'Incrementally staged order details — MERGEd from stream every 10 minutes';

-- ── Task: merge stream rows into staging ───────────────────
USE SCHEMA RAW;

CREATE OR REPLACE TASK TSK_STAGE_ORDER_DETAILS
    WAREHOUSE    = PIZZAOPS_TRANSFORM_WH
    SCHEDULE     = '10 MINUTE'
    COMMENT      = 'Runs every 10 minutes; merges new order detail rows from stream into staging'
WHEN
    -- Only consume the stream if it has data — avoids empty warehouse starts
    SYSTEM$STREAM_HAS_DATA('PIZZAOPS_DB.RAW.STR_ORDER_DETAILS_CHANGES')
AS
MERGE INTO PIZZAOPS_DB.STAGING.STG_ORDER_DETAILS_INCREMENTAL AS tgt
USING (
    SELECT
        s.order_details_id,
        s.order_id,
        -- Derive pizza_type_id and size by splitting the pizza_id string
        -- e.g. "bbq_ckn_l" → type_id = "bbq_ckn", size = "l"
        SPLIT_PART(s.pizza_id, '_', 1) || '_' ||
            SPLIT_PART(s.pizza_id, '_', 2)          AS pizza_type_id,
        UPPER(SPLIT_PART(s.pizza_id, '_', -1))       AS pizza_size,
        s.quantity,
        s._loaded_at
    FROM PIZZAOPS_DB.RAW.STR_ORDER_DETAILS_CHANGES AS s
    WHERE s.METADATA$ACTION = 'INSERT'
      AND s.quantity > 0    -- data quality guard: reject zero/negative quantities
) AS src
ON tgt.order_details_id = src.order_details_id
WHEN MATCHED THEN
    UPDATE SET
        tgt.order_id          = src.order_id,
        tgt.pizza_type_id     = src.pizza_type_id,
        tgt.pizza_size        = src.pizza_size,
        tgt.quantity          = src.quantity,
        tgt._source_loaded_at = src._loaded_at,
        tgt._staged_at        = CURRENT_TIMESTAMP()
WHEN NOT MATCHED THEN
    INSERT (order_details_id, order_id, pizza_type_id, pizza_size,
            quantity, _source_loaded_at, _staged_at)
    VALUES (src.order_details_id, src.order_id, src.pizza_type_id, src.pizza_size,
            src.quantity, src._loaded_at, CURRENT_TIMESTAMP());

-- ── Alert on task failure ──────────────────────────────────
-- Uncomment once you have an email integration set up.
-- CREATE OR REPLACE ALERT ALT_TASK_FAILURE
--     WAREHOUSE  = PIZZAOPS_ANALYST_WH
--     SCHEDULE   = '15 MINUTE'
--     IF (EXISTS (
--         SELECT 1
--         FROM   TABLE(INFORMATION_SCHEMA.TASK_HISTORY(TASK_NAME=>'TSK_STAGE_ORDER_DETAILS'))
--         WHERE  STATE = 'FAILED'
--           AND  SCHEDULED_TIME >= DATEADD('minute', -15, CURRENT_TIMESTAMP())
--     ))
--     THEN CALL SYSTEM$SEND_EMAIL(...);

-- ── Start the task (Tasks start in SUSPENDED state by default) ─
ALTER TASK TSK_STAGE_ORDER_DETAILS RESUME;

-- ── To suspend the task (saves credits when not demonstrating) ─
-- ALTER TASK TSK_STAGE_ORDER_DETAILS SUSPEND;

-- ── Monitor stream and task state ──────────────────────────
-- SELECT SYSTEM$STREAM_HAS_DATA('PIZZAOPS_DB.RAW.STR_ORDER_DETAILS_CHANGES');
-- SELECT * FROM TABLE(INFORMATION_SCHEMA.TASK_HISTORY()) ORDER BY SCHEDULED_TIME DESC LIMIT 10;
