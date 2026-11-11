-- =============================================================
-- PizzaOps Analytics Platform
-- Script 07: Governance — Masking, Row Access, Object Tags
-- Run as: ACCOUNTADMIN (policy creation and application)
-- =============================================================
-- Three governance controls:
--   1. Dynamic Data Masking  — customer email is masked for all roles
--      except FR_PIZZAOPS_FINANCE_ANALYST.
--   2. Row Access Policy     — dim_store rows are filtered by region
--      so regional managers see only their own stores.
--   3. Object Tags           — PII columns tagged for discovery,
--      lineage and future automated governance.
-- Note: all customer data in this project is SYNTHETIC (Faker-generated).
--   The governance controls are implemented as they would be in production
--   to demonstrate the pattern — not because there is real PII here.
-- =============================================================

USE ROLE ACCOUNTADMIN;
USE DATABASE PIZZAOPS_DB;

-- ── 1. PII Object Tags ─────────────────────────────────────
CREATE TAG IF NOT EXISTS PIZZAOPS_DB.MARTS.TAG_PII
    ALLOWED_VALUES 'email', 'name', 'phone', 'address'
    COMMENT = 'Marks columns containing personally identifiable information';

CREATE TAG IF NOT EXISTS PIZZAOPS_DB.MARTS.TAG_SENSITIVITY
    ALLOWED_VALUES 'public', 'internal', 'confidential', 'restricted'
    COMMENT = 'Data sensitivity classification';

-- Apply tags to dim_customer columns (created later by dbt)
-- Run these AFTER dbt has built the mart tables:
-- ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER
--     MODIFY COLUMN customer_email_masked SET TAG PIZZAOPS_DB.MARTS.TAG_PII = 'email';
-- ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER
--     MODIFY COLUMN customer_email_masked SET TAG PIZZAOPS_DB.MARTS.TAG_SENSITIVITY = 'restricted';

-- ── 2. Dynamic Data Masking — customer email ───────────────
-- Policy: show real email to FR_PIZZAOPS_FINANCE_ANALYST only;
--         all other roles see a masked value.
CREATE OR REPLACE MASKING POLICY PIZZAOPS_DB.MARTS.MP_MASK_CUSTOMER_EMAIL
    AS (email_col VARCHAR) RETURNS VARCHAR ->
    CASE
        WHEN CURRENT_ROLE() IN ('FR_PIZZAOPS_FINANCE_ANALYST', 'SYSADMIN')
            THEN email_col                      -- real value
        ELSE
            -- Show domain only: someone@example.com → ****@example.com
            CONCAT('****@', SPLIT_PART(email_col, '@', 2))
    END
    COMMENT = 'Masks customer email for all roles except finance_analyst; shows domain only';

-- Apply the masking policy to dim_customer (run after dbt creates the table):
-- ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER
--     MODIFY COLUMN customer_email SET MASKING POLICY PIZZAOPS_DB.MARTS.MP_MASK_CUSTOMER_EMAIL;

-- ── 3. Row Access Policy — store data by region ────────────
-- A mapping table controls which regions each user can see.
-- In a real system this would be managed by an identity store;
-- here we use a simple lookup table as the row access map.
USE SCHEMA MARTS;

CREATE TABLE IF NOT EXISTS RAP_STORE_REGION_MAP (
    role_name    VARCHAR(100) NOT NULL,
    region       VARCHAR(50)  NOT NULL
)
COMMENT = 'Row access policy map — defines which regions each role may see in dim_store';

-- Demo data: FR_PIZZAOPS_ANALYST sees all regions; a hypothetical regional role sees one.
INSERT INTO RAP_STORE_REGION_MAP (role_name, region)
SELECT role_name, region
FROM VALUES
    ('FR_PIZZAOPS_ANALYST',         'NORTH'),
    ('FR_PIZZAOPS_ANALYST',         'SOUTH'),
    ('FR_PIZZAOPS_ANALYST',         'EAST'),
    ('FR_PIZZAOPS_ANALYST',         'WEST'),
    ('FR_PIZZAOPS_FINANCE_ANALYST',  'NORTH'),
    ('FR_PIZZAOPS_FINANCE_ANALYST',  'SOUTH'),
    ('FR_PIZZAOPS_FINANCE_ANALYST',  'EAST'),
    ('FR_PIZZAOPS_FINANCE_ANALYST',  'WEST')
AS t(role_name, region)
WHERE NOT EXISTS (SELECT 1 FROM RAP_STORE_REGION_MAP);  -- idempotent

CREATE OR REPLACE ROW ACCESS POLICY PIZZAOPS_DB.MARTS.RAP_DIM_STORE_BY_REGION
    AS (store_region VARCHAR) RETURNS BOOLEAN ->
    CASE
        WHEN CURRENT_ROLE() IN ('SYSADMIN', 'ACCOUNTADMIN') THEN TRUE  -- admins see all
        ELSE EXISTS (
            SELECT 1 FROM PIZZAOPS_DB.MARTS.RAP_STORE_REGION_MAP
            WHERE  role_name = CURRENT_ROLE()
              AND  region    = store_region
        )
    END
    COMMENT = 'Restricts dim_store rows to the regions a role is authorised to see';

-- Apply the row access policy to dim_store (run after dbt creates the table):
-- ALTER TABLE PIZZAOPS_DB.MARTS.DIM_STORE
--     ADD ROW ACCESS POLICY PIZZAOPS_DB.MARTS.RAP_DIM_STORE_BY_REGION ON (store_region);

-- ── 4. Governance audit query ──────────────────────────────
-- After applying policies, run this to verify coverage:
-- SELECT *
-- FROM   SNOWFLAKE.ACCOUNT_USAGE.POLICY_REFERENCES
-- WHERE  POLICY_DB = 'PIZZAOPS_DB'
-- ORDER  BY POLICY_NAME, REF_COLUMN_NAME;
