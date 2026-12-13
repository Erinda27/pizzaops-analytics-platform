# PizzaOps Analytics Platform

[![dbt compile](https://github.com/Erinda27/pizzaops-analytics-platform/actions/workflows/dbt_compile.yml/badge.svg)](https://github.com/Erinda27/pizzaops-analytics-platform/actions/workflows/dbt_compile.yml)
[![dbt build + test](https://github.com/Erinda27/pizzaops-analytics-platform/actions/workflows/dbt_ci.yml/badge.svg)](https://github.com/Erinda27/pizzaops-analytics-platform/actions/workflows/dbt_ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)

A production-pattern Snowflake ELT pipeline built on a public pizza restaurant dataset. It models multi-site order transactions and a synthetic loyalty programme into a governed Kimball star schema — with dbt, Streams and Tasks, a Dynamic Table, two-layer RBAC, data masking, and a GitHub Actions CI pipeline that blocks bad merges.

The domain is deliberate. Generic retail or flight datasets show that you can use Snowflake. A restaurant operations platform — covering the same finance, ops, and loyalty questions a quick-service chain actually asks — shows that you can think about the business too.

---

## Repository layout

```
pizzaops-analytics-platform/
├── sql/setup/          Snowflake setup: warehouses, RBAC, stages, raw tables,
│                       COPY INTO, Streams/Tasks, governance policies, resource monitor
├── scripts/            Python: synthetic data generation (Faker) + Snowflake loader
├── dbt/
│   ├── models/staging/        5 views — rename, cast, nothing else
│   ├── models/intermediate/   1 view — price the order lines, assign stores
│   ├── models/marts/          5 tables + 1 Dynamic Table — the star schema
│   └── snapshots/             SCD Type 2 on dim_customer
└── .github/workflows/  GitHub Actions CI — dbt build + test on every PR
```

---

## Architecture

```
  CSV / JSON                                                     BI / Analyst
  (PUT to stage)                                                 queries MARTS
      │                                                               ↑
      ▼                                                               │
  ┌──────┐   COPY INTO   ┌─────────┐   dbt views   ┌──────────────┐  │
  │ LAND │──────────────▶│   RAW   │──────────────▶│   STAGING    │  │
  │ stage│               │ tables  │               │  stg_orders  │  │
  └──────┘               │         │               │  stg_details │  │
                         │         │               │  stg_pizzas  │  │
  Faker JSON ────────────▶ raw_    │               │  stg_types   │  │
  (loyalty events)        loyalty_ │               │  stg_loyalty │  │
                          events   │               └──────┬───────┘  │
                         └─────────┘                      │           │
                              │                           ▼           │
                         Stream on                ┌──────────────┐    │
                         raw_order_               │ INTERMEDIATE │    │
                         details                  │ int_order_   │    │
                              │                   │ lines_priced │    │
                              ▼ (every 10 min)    └──────┬───────┘    │
                         Task: MERGE                     │            │
                         into staging                    ▼            │
                                                  ┌──────────────┐    │
                                                  │    MARTS     │────┘
                                                  │  dim_date    │
                                                  │  dim_product │
                                                  │  dim_store   │
                                                  │  dim_customer│ ← SCD2 snapshot
                                                  │  fct_order_  │
                                                  │    lines     │
                                                  │  fct_daily_  │ ← Dynamic Table
                                                  │    sales     │   (1 hr lag)
                                                  └──────────────┘
```

**Why RAW stays read-only:** when a transformation bug surfaces at 10 AM, you rebuild from raw in-place without touching the source system again. That's the entire value of ELT over ETL — and it only holds if raw is genuinely read-only.

**Why staging models are views:** no storage cost, always reflects what's in raw. The moment a dataset reaches a size where staging views become a query bottleneck, you switch to incremental tables. For this dataset that's not a decision worth making.

**Why a Dynamic Table for `fct_daily_sales_snapshot`:** it's a straight GROUP BY with no special-case logic. Declaring the result and setting `target_lag = 1 hour` is less code to maintain than scheduling a dbt job to do the same thing. Tasks handle exact merge logic; Dynamic Tables handle aggregations that just need to stay current.

---

## Star schema

```
                    ┌─────────────┐
                    │  dim_date   │
                    └──────┬──────┘
                           │
  ┌──────────────┐  ┌──────┴──────────┐  ┌────────────┐
  │  dim_product │──│ fct_order_lines  │──│  dim_store │
  └──────────────┘  │  (line grain)   │  └────────────┘
                    └──────┬──────────┘
                           │
                    ┌──────┴──────────────────────┐
                    │  fct_daily_sales_snapshot    │
                    │  grain: store × date × cat  │
                    └─────────────────────────────┘

  dim_customer  — loyalty members, SCD2 history via dbt snapshot
```

`fct_order_lines` is one row per pizza SKU per order — the most granular fact in the schema. Order-level aggregates are kept out of it entirely; `fct_daily_sales_snapshot` exists specifically so analysts don't need to group the line-level fact themselves every time they build a revenue dashboard.

---

## Governance

Three controls, all wired up exactly as they would be in production — masking policies are only useful if they're applied before analysts get access, not retrofitted later.

**Two-layer RBAC.** Access roles hold object privileges; functional roles are granted to users. This seems like extra setup until you have 40 analysts and need to onboard 10 more — then it's the difference between one GRANT and forty.

**Dynamic data masking on `customer_email`.** All roles except `FR_PIZZAOPS_FINANCE_ANALYST` see `****@domain.com`. Domain is preserved deliberately — analysts can still filter on `@example.com` test accounts without seeing individual identities.

**Row access policy on `dim_store`.** Rows filtered by region based on a lookup table. The pattern scales cleanly: add a row to the mapping table when you create a new regional role, and the policy picks it up automatically.

Full detail — role hierarchy, policy DDL, apply-after-build instructions, audit queries — in [GOVERNANCE.md](GOVERNANCE.md).

---

## Data sources

**Primary:** Maven Analytics "Pizza Place Sales" dataset — a real, public CSV covering one year of orders for a pizzeria (search "Maven Analytics Pizza Place Sales" to download the four CSVs). Real transactional data, public licence, no personal information.

**Secondary (synthetic):** `scripts/generate_loyalty_events.py` generates 10,000 loyalty app events using Python's Faker library. Customer emails use `@example.com` — the RFC 2606 reserved domain — so it's unambiguous these are not real people. The script also assigns each order a synthetic `store_id` from five fictional locations to simulate a multi-site chain. Both layers are documented as synthetic in every file header, model description, and this README.

No real company data, no real customer data, at any point.

---

## How to run it

**Prerequisites:** Snowflake account, Python 3.11+, `git`, `pip`.

```bash
# 1. Clone
git clone https://github.com/Erinda27/pizzaops-analytics-platform.git
cd pizzaops-analytics-platform

# 2. Install dependencies
pip install -r requirements.txt

# 3. Credentials
cp .env.example .env   # fill in your Snowflake account details — never commit this

# 4. Snowflake setup (run in this order — ACCOUNTADMIN first)
#    sql/setup/08_resource_monitor.sql   ← do this before anything else
#    sql/setup/01_warehouses_databases.sql
#    sql/setup/02_roles_grants.sql
#    sql/setup/03_stages_fileformats.sql
#    sql/setup/04_raw_tables.sql

# 5. Generate synthetic data
python scripts/generate_loyalty_events.py
# → writes data/loyalty_events.json + data/store_enrichment.csv

# 6. Download Maven CSVs → place in data/ alongside the generated files

# 7. Load everything to Snowflake
python scripts/load_to_snowflake.py

# 8. Enable incremental staging
#    sql/setup/06_streams_tasks.sql

# 9. Apply governance
#    sql/setup/07_governance_policies.sql

# 10. Run dbt
cd dbt
cp profiles.yml.example ~/.dbt/profiles.yml   # fill in credentials
dbt deps
dbt build
dbt snapshot
dbt docs generate && dbt docs serve
```

Runs in roughly 8 minutes on an XSMALL warehouse.

---

## CI

Every pull request to `main` runs `dbt compile` (syntax, free) then `dbt build` in an isolated `STAGING_CI_<run_id>` schema. The CI schema is dropped at the end of every run regardless of outcome. The pipeline blocks the merge if any test fails.

**To activate the CI badge on your fork:** add three repository secrets in GitHub → Settings → Secrets → Actions:

| Secret | Value |
|---|---|
| `SNOWFLAKE_ACCOUNT` | Your Snowflake account identifier (e.g. `xy12345.eu-west-1`) |
| `SNOWFLAKE_USER` | A Snowflake user with `AR_PIZZAOPS_RAW_LOADER` role |
| `SNOWFLAKE_PASSWORD` | That user's password |

The CI role creates and drops its own `STAGING_CI_<run_id>` schema; it never touches the production marts.

Adding `--select state:modified+` to the CI build command (once the dbt state artefact is wired up) would limit it to changed models and their downstream dependencies — worth doing once the model count grows past 20 or so.

---

## Extensions

**A BI layer.** `fct_daily_sales_snapshot` exists specifically to feed a dashboard. Connecting Power BI or a Streamlit app to it would close the loop from raw data to business question in a demo.

**Snowpark Python model.** A market basket analysis — which pizza combinations appear in the same order — is a natural fit for Snowpark. It stays inside the platform, no data movement, and it's a pattern that comes up in every loyalty programme conversation.

**dbt Cloud or Airflow for orchestration.** Snowflake Tasks are fine at two jobs. At ten, with dependencies and retry logic, you want a proper DAG tool. The interesting question isn't which one — it's how you handle the transition without breaking the existing pipeline.

**Clustering keys — when the data earns it.** `fct_order_lines` has a `cluster_by` on `order_date` in the dbt config. At 48,000 rows it costs credits for no benefit. Add it back when Query Profile shows micro-partition pruning actually matters.

---

## Licence

MIT. The Maven Analytics dataset is used under its original public licence for educational and portfolio purposes.
