# Governance Model

The controls here are implemented on synthetic data, but wired up exactly as they'd be in a production platform. Governance retrofitted after analysts already have access is governance that probably has gaps. The habit of building it in from the start is what this demonstrates.

---

## RBAC — Two-layer pattern

I always use two layers. It feels like overhead until you're onboarding ten new analysts at once.

**Access roles (`AR_*`)** hold the actual database privileges — SELECT on MARTS, INSERT on RAW, that sort of thing. They never get assigned to a human.

**Functional roles (`FR_*`)** are what users receive. They inherit their privileges from one or more access roles. Want to give someone finance-analyst access? One GRANT. Want to revoke it? One REVOKE. The underlying object permissions don't change.

```
ACCOUNTADMIN
└── SYSADMIN
    ├── FR_PIZZAOPS_LOADER
    │   └── AR_PIZZAOPS_RAW_LOADER       USAGE on LOAD_WH + INSERT on RAW
    │
    ├── FR_PIZZAOPS_TRANSFORMER
    │   └── AR_PIZZAOPS_TRANSFORMER      SELECT on RAW, full DDL on STAGING/INTERMEDIATE/MARTS
    │
    ├── FR_PIZZAOPS_ANALYST
    │   └── AR_PIZZAOPS_ANALYST_READ     SELECT on MARTS (masked email)
    │
    └── FR_PIZZAOPS_FINANCE_ANALYST
        ├── AR_PIZZAOPS_ANALYST_READ
        └── AR_PIZZAOPS_FINANCE_READ     SELECT on MARTS (unmasked email)
```

The loader and transformer roles are for service accounts — a CI runner, a Python script. No human logs in as `SYSADMIN` for day-to-day work. That's not a minor point: `SYSADMIN` can drop tables. Analysts should not be one typo away from that.

**Future grants** are set on every schema so new tables are automatically covered without a manual GRANT after each dbt model is added. This is the thing that bites teams who skip it — a new model lands in MARTS, and analysts can't see it until someone remembers to run a GRANT.

---

## Dynamic data masking — customer email

Policy: `MP_MASK_CUSTOMER_EMAIL` on `PIZZAOPS_DB.MARTS.DIM_CUSTOMER.customer_email`.

```
FR_PIZZAOPS_FINANCE_ANALYST  →  alice.smith@example.com        (real value)
SYSADMIN                     →  alice.smith@example.com        (real value)
everything else              →  ****@example.com               (domain preserved)
```

I preserve the domain rather than replacing the whole thing with `XXXX` because it's genuinely useful — analysts can filter on `@example.com` to separate test accounts from real signups without seeing individual identities. Full masking is blunter than it needs to be.

Apply after first `dbt build`:

```sql
ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER
    MODIFY COLUMN customer_email
    SET MASKING POLICY PIZZAOPS_DB.MARTS.MP_MASK_CUSTOMER_EMAIL;

-- Apply to the SCD2 snapshot too — same column, same exposure risk
ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER_SNAPSHOT
    MODIFY COLUMN customer_email
    SET MASKING POLICY PIZZAOPS_DB.MARTS.MP_MASK_CUSTOMER_EMAIL;
```

Verify it's working:

```sql
USE ROLE FR_PIZZAOPS_ANALYST;
SELECT customer_email FROM PIZZAOPS_DB.MARTS.DIM_CUSTOMER LIMIT 5;
-- Should see ****@example.com

USE ROLE FR_PIZZAOPS_FINANCE_ANALYST;
SELECT customer_email FROM PIZZAOPS_DB.MARTS.DIM_CUSTOMER LIMIT 5;
-- Should see the real (synthetic) value
```

---

## Row access policy — store data by region

Policy: `RAP_DIM_STORE_BY_REGION` on `PIZZAOPS_DB.MARTS.DIM_STORE.store_region`.

The access control map is a table (`RAP_STORE_REGION_MAP`) rather than hard-coded role names in the policy logic. That's intentional: adding a new regional role means inserting one row into the mapping table, not editing and redeploying a policy.

```sql
-- Adding a new regional role takes seconds, not a schema change:
INSERT INTO PIZZAOPS_DB.MARTS.RAP_STORE_REGION_MAP (role_name, region)
VALUES ('FR_PIZZAOPS_NORTH_MANAGER', 'NORTH');
```

Apply after first `dbt build`:

```sql
ALTER TABLE PIZZAOPS_DB.MARTS.DIM_STORE
    ADD ROW ACCESS POLICY PIZZAOPS_DB.MARTS.RAP_DIM_STORE_BY_REGION ON (store_region);
```

---

## Object tags — PII inventory

| Column | Table | TAG_PII | TAG_SENSITIVITY |
|--------|-------|---------|----------------|
| `customer_email` | `DIM_CUSTOMER` | `'email'` | `'restricted'` |
| `customer_email` | `DIM_CUSTOMER_SNAPSHOT` | `'email'` | `'restricted'` |

Tags survive column renames and show up in `SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES`. When a data catalogue or governance tool (Collibra, Alation, Atlan) hooks into Snowflake, it picks these up automatically. You build the inventory once; you don't re-audit it manually every quarter.

Apply after first `dbt build`:

```sql
ALTER TABLE PIZZAOPS_DB.MARTS.DIM_CUSTOMER
    MODIFY COLUMN customer_email
    SET TAG PIZZAOPS_DB.MARTS.TAG_PII = 'email',
            PIZZAOPS_DB.MARTS.TAG_SENSITIVITY = 'restricted';
```

Audit query:

```sql
SELECT object_name, column_name, tag_name, tag_value
FROM   SNOWFLAKE.ACCOUNT_USAGE.TAG_REFERENCES
WHERE  tag_database = 'PIZZAOPS_DB'
ORDER  BY object_name, column_name;
```

---

## Resource monitor

Set before loading any data, not after. The resource monitor is `RM_PIZZAOPS_TRIAL_GUARD`, applied to all three warehouses:

| Threshold | Action |
|-----------|--------|
| 50% of monthly budget | Email notification |
| 80% of monthly budget | Email notification |
| 90% | Suspend all warehouses |
| 100% | Hard suspend (SUSPEND_IMMEDIATE) |

Snowflake charges for cloud services even when no warehouse is running. It's small — typically 10% of compute — but on a trial it can quietly drain credits if you're not watching. Check `WAREHOUSE_METERING_HISTORY` weekly, not at the end of the month.

---

## Data privacy

This project uses the Maven Analytics "Pizza Place Sales" public dataset and synthetic data generated by Python's Faker library. Synthetic customer emails use `@example.com` (RFC 2606 reserved — not real people). No real company data, no real customer records, at any stage of the pipeline. That boundary is explicit in every model description, file header, and this document.
