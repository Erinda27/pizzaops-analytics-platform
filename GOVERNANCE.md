# Governance Model — PizzaOps Analytics Platform

This document details the data governance controls implemented in the PizzaOps Analytics Platform. It is intended to demonstrate how a production Snowflake platform protects sensitive data while enabling analysts to work efficiently.

---

## 1. RBAC — Role-Based Access Control

### Design principle: two-layer pattern

Snowflake best practice uses two distinct role layers:

| Layer | Purpose | Example |
|-------|---------|---------|
| **Access roles** (`AR_*`) | Hold database object privileges (SELECT, INSERT, etc.) | `AR_PIZZAOPS_ANALYST_READ` |
| **Functional roles** (`FR_*`) | Granted to users; composed from access roles | `FR_PIZZAOPS_FINANCE_ANALYST` |

This separates *what objects a role can touch* from *who gets that role*. Adding a new user never requires changing object grants.

### Role hierarchy

```
ACCOUNTADMIN
└── SYSADMIN
    ├── FR_PIZZAOPS_LOADER            ← data loading service account
    │   └── AR_PIZZAOPS_RAW_LOADER    → USAGE on LOAD_WH + INSERT on RAW schema
    │
    ├── FR_PIZZAOPS_TRANSFORMER       ← dbt / CI service account
    │   └── AR_PIZZAOPS_TRANSFORMER   → SELECT on RAW, full DDL on STAGING/INTERMEDIATE/MARTS
    │
    ├── FR_PIZZAOPS_ANALYST           ← data analyst
    │   └── AR_PIZZAOPS_ANALYST_READ  → SELECT on MARTS (masked email, no raw access)
    │
    └── FR_PIZZAOPS_FINANCE_ANALYST   ← finance analyst (elevated access)
        ├── AR_PIZZAOPS_ANALYST_READ  → same as above
        └── AR_PIZZAOPS_FINANCE_READ  → SELECT on MARTS including unmasked customer email
```

### What each role can and cannot do

| Role | Can see | Cannot see |
|------|---------|-----------|
| `FR_PIZZAOPS_LOADER` | RAW schema tables (write-only via COPY INTO) | STAGING, INTERMEDIATE, MARTS |
| `FR_PIZZAOPS_TRANSFORMER` | All schemas (read RAW; write STAGING/INTERMEDIATE/MARTS) | Nothing — but has no warehouse for ad-hoc queries |
| `FR_PIZZAOPS_ANALYST` | MARTS only; customer email is masked | RAW, STAGING, INTERMEDIATE; real customer email |
| `FR_PIZZAOPS_FINANCE_ANALYST` | MARTS only; customer email is unmasked | RAW, STAGING, INTERMEDIATE |

---

## 2. Dynamic Data Masking

### Policy: `MP_MASK_CUSTOMER_EMAIL`

Applied to `PIZZAOPS_DB.MARTS.DIM_CUSTOMER.customer_email`.

**Logic:**

| Role querying | What they see |
|---------------|--------------|
| `FR_PIZZAOPS_FINANCE_ANALYST` | `alice.smith@example.com` (real value) |
| `SYSADMIN` | `alice.smith@example.com` (real value) |
| All other roles | `****@example.com` (domain preserved, local part masked) |

**Why domain-preserving masking?** Analysts can still filter by email domain (useful for identifying test accounts at `@example.com`) without exposing individual identities. This is a common production pattern.

**Script location:** `sql/setup/07_governance_policies.sql`

**Apply after first dbt run:**
```sql
ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER
    MODIFY COLUMN customer_email
    SET MASKING POLICY PIZZAOPS_DB.MARTS.MP_MASK_CUSTOMER_EMAIL;
```

Also apply to the SCD2 snapshot table:
```sql
ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER_SNAPSHOT
    MODIFY COLUMN customer_email
    SET MASKING POLICY PIZZAOPS_DB.MARTS.MP_MASK_CUSTOMER_EMAIL;
```

---

## 3. Row Access Policy

### Policy: `RAP_DIM_STORE_BY_REGION`

Applied to `PIZZAOPS_DB.MARTS.DIM_STORE.store_region`.

**Logic:** a lookup table `RAP_STORE_REGION_MAP` maps role names to the regions they may see. If a role is not in the map, it sees zero rows.

**Current mapping:**

| Role | Regions visible |
|------|----------------|
| `FR_PIZZAOPS_ANALYST` | NORTH, SOUTH, EAST, WEST (all) |
| `FR_PIZZAOPS_FINANCE_ANALYST` | NORTH, SOUTH, EAST, WEST (all) |
| `SYSADMIN`, `ACCOUNTADMIN` | All (bypasses the policy) |
| Any other role | No rows |

**Apply after first dbt run:**
```sql
ALTER TABLE PIZZAOPS_DB.MARTS.DIM_STORE
    ADD ROW ACCESS POLICY PIZZAOPS_DB.MARTS.RAP_DIM_STORE_BY_REGION ON (store_region);
```

**Why this matters in production:** a chain with regional franchise owners should not allow one region to see another region's sales data. The policy enforces this at the database layer, independent of any BI tool or application-level filtering.

---

## 4. Object Tags — PII Inventory

| Tag | Column | Table | Value |
|-----|--------|-------|-------|
| `TAG_PII` | `customer_email` | `DIM_CUSTOMER` | `'email'` |
| `TAG_PII` | `customer_email` | `DIM_CUSTOMER_SNAPSHOT` | `'email'` |
| `TAG_SENSITIVITY` | `customer_email` | `DIM_CUSTOMER` | `'restricted'` |

**Why tags matter:** tags survive ALTER TABLE renames, can be queried via `SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES`, and can trigger automated governance scans (e.g., Collibra, Alation integrations). Adding a tag once means you never need to audit "did we mask all PII columns?" manually.

**Verify tag coverage:**
```sql
SELECT *
FROM   SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES
WHERE  TAG_DATABASE = 'PIZZAOPS_DB'
ORDER  BY OBJECT_NAME, COLUMN_NAME;
```

---

## 5. Audit and Monitoring

| What is monitored | How |
|-------------------|-----|
| Credit consumption | `SNOWFLAKE.ACCOUNT_USAGE.WAREHOUSE_METERING_HISTORY` + resource monitor alerts |
| Task failures | `INFORMATION_SCHEMA.TASK_HISTORY()` — query or alert (see 06_streams_tasks.sql) |
| Policy coverage | `SNOWFLAKE.ACCOUNT_USAGE.POLICY_REFERENCES` |
| Data freshness | dbt source freshness checks in `_staging__sources.yml` |
| dbt test failures | GitHub Actions CI — blocks PR merges |

---

## 6. Data Privacy Statement

> This project uses **only public data** (Maven Analytics pizza dataset) and **self-generated synthetic data** (Python Faker library). At no point does it use, access, reverse-engineer, or simulate any real company's data, customer records, or internal systems.
>
> Synthetic customer emails use the `@example.com` domain reserved by RFC 2606 for documentation and testing — these are unambiguously not real people.
>
> The governance controls documented here (masking, row access, RBAC, tagging) are implemented as they would be in a production system to demonstrate the engineering pattern. Their presence does not imply that sensitive data exists — it demonstrates that the engineer knows how to protect it when it does.
