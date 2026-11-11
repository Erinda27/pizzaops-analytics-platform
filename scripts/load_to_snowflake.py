"""
PizzaOps Analytics Platform — load_to_snowflake.py

PUTs all source files from data/ to the Snowflake internal stage,
then runs COPY INTO for each raw table.

The script is intentionally idempotent. Run it twice against the same files
and you get the same row counts — Snowflake's load history tracks which
files are already loaded. ON_ERROR = ABORT_STATEMENT means a bad file
fails loudly here rather than silently dropping rows into the warehouse.

Configuration: copy .env.example to .env, fill in credentials.
Never commit .env to git — it's in .gitignore.

Usage:
  pip install snowflake-connector-python python-dotenv
  python scripts/load_to_snowflake.py
"""

import os
import sys
from pathlib import Path

try:
    import snowflake.connector
except ImportError:
    sys.exit(
        "ERROR: snowflake-connector-python not found.\n"
        "       Run: pip install snowflake-connector-python python-dotenv"
    )

try:
    from dotenv import load_dotenv
    load_dotenv()
except ImportError:
    pass   # .env loading is optional; fall through to env vars

# ── Configuration from environment variables ───────────────────────────────────
SNOWFLAKE_ACCOUNT   = os.environ["SNOWFLAKE_ACCOUNT"]    # e.g. xy12345.us-east-1
SNOWFLAKE_USER      = os.environ["SNOWFLAKE_USER"]
SNOWFLAKE_PASSWORD  = os.environ["SNOWFLAKE_PASSWORD"]   # or use key-pair auth
SNOWFLAKE_DATABASE  = os.getenv("SNOWFLAKE_DATABASE", "PIZZAOPS_DB")
SNOWFLAKE_SCHEMA    = os.getenv("SNOWFLAKE_SCHEMA",   "RAW")
SNOWFLAKE_WAREHOUSE = os.getenv("SNOWFLAKE_WAREHOUSE", "PIZZAOPS_LOAD_WH")
SNOWFLAKE_ROLE      = os.getenv("SNOWFLAKE_ROLE",     "AR_PIZZAOPS_RAW_LOADER")

DATA_DIR  = Path(__file__).resolve().parent.parent / "data"
STAGE     = "@PIZZAOPS_DB.RAW.STG_PIZZAOPS_LANDING"

# Map each local filename to its raw table and file format
FILE_CONFIG = [
    {
        "file":        "orders.csv",
        "table":       "PIZZAOPS_DB.RAW.RAW_ORDERS",
        "file_format": "PIZZAOPS_DB.RAW.FF_CSV_PIZZA",
        "columns":     "(order_id, order_date, order_time)",
        "select":      "SELECT $1, $2, $3",
    },
    {
        "file":        "order_details.csv",
        "table":       "PIZZAOPS_DB.RAW.RAW_ORDER_DETAILS",
        "file_format": "PIZZAOPS_DB.RAW.FF_CSV_PIZZA",
        "columns":     "(order_details_id, order_id, pizza_id, quantity)",
        "select":      "SELECT $1, $2, $3, $4",
    },
    {
        "file":        "pizzas.csv",
        "table":       "PIZZAOPS_DB.RAW.RAW_PIZZAS",
        "file_format": "PIZZAOPS_DB.RAW.FF_CSV_PIZZA",
        "columns":     "(pizza_id, pizza_type_id, size, price)",
        "select":      "SELECT $1, $2, $3, $4",
    },
    {
        "file":        "pizza_types.csv",
        "table":       "PIZZAOPS_DB.RAW.RAW_PIZZA_TYPES",
        "file_format": "PIZZAOPS_DB.RAW.FF_CSV_PIZZA",
        "columns":     "(pizza_type_id, name, category, ingredients)",
        "select":      "SELECT $1, $2, $3, $4",
    },
    {
        "file":        "loyalty_events.json",
        "table":       "PIZZAOPS_DB.RAW.RAW_LOYALTY_EVENTS",
        "file_format": "PIZZAOPS_DB.RAW.FF_JSON_LOYALTY",
        "columns":     "(event_id, event_type, customer_id, store_id, event_ts, payload)",
        "select": (
            "SELECT $1:event_id::VARCHAR(50), $1:event_type::VARCHAR(30), "
            "$1:customer_id::VARCHAR(50), $1:store_id::VARCHAR(20), "
            "$1:event_ts::TIMESTAMP_NTZ, $1"
        ),
    },
]


def connect() -> snowflake.connector.SnowflakeConnection:
    print(f"Connecting to Snowflake ({SNOWFLAKE_ACCOUNT}) as {SNOWFLAKE_USER}...")
    conn = snowflake.connector.connect(
        account   = SNOWFLAKE_ACCOUNT,
        user      = SNOWFLAKE_USER,
        password  = SNOWFLAKE_PASSWORD,
        database  = SNOWFLAKE_DATABASE,
        schema    = SNOWFLAKE_SCHEMA,
        warehouse = SNOWFLAKE_WAREHOUSE,
        role      = SNOWFLAKE_ROLE,
        session_parameters={"QUERY_TAG": "pizzaops_loader"},
    )
    print("  Connected.\n")
    return conn


def put_file(cursor, local_path: Path, stage: str) -> None:
    """PUT a local file to the Snowflake internal stage."""
    sql = f"PUT 'file://{local_path}' {stage} AUTO_COMPRESS=TRUE OVERWRITE=FALSE"
    print(f"  PUT  {local_path.name} → {stage}")
    cursor.execute(sql)
    result = cursor.fetchone()
    print(f"       status: {result[6] if result else 'unknown'}")


def copy_into(cursor, cfg: dict) -> None:
    """COPY INTO a raw table from the stage file."""
    sql = f"""
        COPY INTO {cfg['table']} {cfg['columns']}
        FROM (
            {cfg['select']}
            FROM {STAGE}/{cfg['file']}
        )
        FILE_FORMAT   = (FORMAT_NAME = '{cfg['file_format']}')
        ON_ERROR      = ABORT_STATEMENT
        PURGE         = FALSE
    """
    print(f"  COPY {cfg['file']} → {cfg['table']}")
    cursor.execute(sql)
    result = cursor.fetchone()
    rows_loaded = result[3] if result else "?"
    print(f"       rows loaded: {rows_loaded}")


def verify_counts(cursor) -> None:
    """Print row counts for all raw tables as a quick sanity check."""
    tables = [c["table"] for c in FILE_CONFIG]
    print("\nRow count verification:")
    for table in tables:
        cursor.execute(f"SELECT COUNT(*) FROM {table}")
        count = cursor.fetchone()[0]
        print(f"  {table.split('.')[-1]:<30} {count:>8,} rows")


def main() -> None:
    # Verify all source files exist before connecting
    missing = [c["file"] for c in FILE_CONFIG if not (DATA_DIR / c["file"]).exists()]
    if missing:
        sys.exit(
            f"ERROR: Missing source files in data/:\n"
            + "\n".join(f"  {f}" for f in missing)
            + "\n\nRun generate_loyalty_events.py and download the Maven CSVs first."
        )

    conn = connect()
    cur  = conn.cursor()

    try:
        # Step 1: PUT all files to the stage
        print("Step 1: Uploading files to stage...")
        for cfg in FILE_CONFIG:
            put_file(cur, DATA_DIR / cfg["file"], STAGE)

        # Step 2: COPY INTO each raw table
        print("\nStep 2: Loading raw tables...")
        for cfg in FILE_CONFIG:
            copy_into(cur, cfg)

        # Step 3: Verify row counts
        verify_counts(cur)

    finally:
        cur.close()
        conn.close()
        print("\nConnection closed. Next step: run dbt build.")


if __name__ == "__main__":
    main()
