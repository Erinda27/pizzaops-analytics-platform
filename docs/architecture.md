# Architecture Notes

Design decisions worth explaining — not what the pipeline does, but why it's built the way it is.

---

## Why ELT and why raw is read-only

The raw layer is a source-faithful copy of every file that enters the warehouse. Nothing in raw is ever transformed, joined, or cleaned. This is the whole point of ELT over ETL, and the detail that matters most in practice: when a transformation bug surfaces in production, you rebuild staging and marts in-place without touching the source system again. That replay capability only exists if raw is genuinely untouched.

The temptation is to cast `order_date` from VARCHAR to DATE right in the COPY INTO statement. It's faster to set up. But the first time `TRY_TO_DATE` returns NULL for a row that slipped through QA — and it will — you want that row sitting in raw so you can inspect it, fix the cast logic, and replay. If you've already transformed raw, that row is gone.

---

## Staging: views, not tables

Staging models are dbt `views`. The standard argument against this is performance — views recompute every time you query them. That argument is correct at scale and irrelevant here. For a 48,000-row dataset, the view overhead is unmeasurable.

The right time to switch staging models to incremental tables is when Query Profile shows that re-running the staging view logic is consuming a material fraction of a downstream query's execution time. Not before.

---

## Streams + Tasks vs Dynamic Tables — why I used both

Both are Snowflake-native incremental processing. I used them for different things deliberately.

**Stream + Task on `raw_order_details`:** I needed to control the merge logic — specifically, the parsing of the `pizza_id` composite string into `pizza_type_id` and `pizza_size`, and the `quantity > 0` data quality filter. That logic belongs in SQL I write and own. A Task with a hand-written MERGE gives me that control.

**Dynamic Table for `fct_daily_sales_snapshot`:** this is a straight `GROUP BY` with no special-case logic. There's nothing to control. Declaring the query and setting `target_lag = 1 hour` is less infrastructure than scheduling a dbt job, and Snowflake handles the refresh and dependency tracking automatically. When a model is just an aggregation, a Dynamic Table is the right tool.

The mistake I see teams make is picking one or the other as a standard and applying it everywhere. They solve different problems.

---

## Surrogate key strategy

All dimension keys are deterministic hash keys from `dbt_utils.generate_surrogate_key`. The same natural key always produces the same surrogate key, which means dimension keys are stable across full refreshes — a dbt `dbt build --full-refresh` doesn't invalidate existing fact table foreign keys.

The alternative — Snowflake sequences — produces keys that increment across runs. If you drop and recreate `dim_product`, product_key 47 in the old table is not the same pizza as product_key 47 in the new table. Any fact rows that haven't been refreshed yet now have broken foreign keys. Hash keys don't have this problem.

---

## SCD Type 2 — when it matters and when it doesn't

The SCD2 snapshot on `dim_customer` tracks changes to customer attributes over time. In practice this matters when you need to answer questions like "what was this customer's email address on the date they placed this order?" — not just "what is their email address now?"

For a loyalty programme analysis, that distinction is real. A customer who updated their email after a campaign went out shows up differently in point-in-time analysis than a current-state lookup would suggest.

The snapshot uses dbt's `check` strategy on a defined list of columns. Any change to those columns creates a new record and closes the old one with a `dbt_valid_to` timestamp. `dbt_valid_to IS NULL` selects the current active record.

---

## Cluster key decision

`fct_order_lines` has `cluster_by = ['order_date']` in the dbt config. I want to be direct about this: on a 48,000-row fact table, clustering adds Snowflake credits for reclustering with zero query performance benefit. At this scale, Snowflake's micro-partition pruning already handles date-range queries efficiently without it.

I've left it in because it's the correct configuration decision for a production fact table at meaningful scale — the kind of table that gets tens of millions of rows appended per day. The right habit is to put the cluster key in from the start rather than retrofit it later when recluster costs are higher. But in an interview I'd expect to be asked about this, and the honest answer is: "it's correct at scale; on this dataset it costs slightly more than it saves."

---

## CI schema isolation

Every CI run builds into `STAGING_CI_<github_run_id>` — an ephemeral schema that's dropped at the end of the run regardless of success or failure. This means:

- CI never touches production marts
- Parallel CI runs don't interfere with each other
- Failed runs don't leave half-built tables that confuse the next run

The cleanup step runs in the `always:` block so it fires even when the build fails. Without `always:`, a failed build leaves the CI schema alive indefinitely and you eventually hit Snowflake's object limits or notice an unexpected credit charge.
