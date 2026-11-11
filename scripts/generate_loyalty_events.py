"""
PizzaOps Analytics Platform — generate_loyalty_events.py

The Maven Analytics pizza dataset has one store and no customer data.
Rather than fabricate data that looks real, this script generates a
clearly-labelled synthetic layer: 10,000 loyalty app events using Faker,
customer emails using the @example.com RFC 2606 reserved domain,
and five fictional store locations.

This is a standard technique for adding realistic pipeline complexity to a
public dataset. It's documented as synthetic everywhere it appears — in this
file, in every dbt model description, and in the README. The distinction
matters: synthetic data you're honest about is a demonstration of good
engineering judgement, not a shortcut.

Outputs (written to ../data/):
  loyalty_events.json    10,000 events: signup | points_earned | points_redeemed
  store_enrichment.csv   5 stores with store_id, name, region

Usage:
  pip install faker
  python scripts/generate_loyalty_events.py
"""

import json
import csv
import random
import uuid
from datetime import datetime, timedelta, timezone
from pathlib import Path

from faker import Faker

# ── Configuration ──────────────────────────────────────────────────────────────
RANDOM_SEED       = 42          # reproducible output
NUM_CUSTOMERS     = 2_000       # synthetic loyalty programme members
NUM_EVENTS        = 10_000      # total events to generate
DATA_DIR          = Path(__file__).resolve().parent.parent / "data"
EVENTS_FILE       = DATA_DIR / "loyalty_events.json"
STORE_FILE        = DATA_DIR / "store_enrichment.csv"

# Date range matches the Maven Analytics dataset (2015)
DATE_START        = datetime(2015, 1, 1, tzinfo=timezone.utc)
DATE_END          = datetime(2015, 12, 31, 23, 59, 59, tzinfo=timezone.utc)

# Five simulated stores across four regions
STORES = [
    {"store_id": "STORE_001", "store_name": "PizzaOps - Central",    "region": "NORTH"},
    {"store_id": "STORE_002", "store_name": "PizzaOps - Riverside",  "region": "SOUTH"},
    {"store_id": "STORE_003", "store_name": "PizzaOps - Eastgate",   "region": "EAST"},
    {"store_id": "STORE_004", "store_name": "PizzaOps - Westfield",  "region": "WEST"},
    {"store_id": "STORE_005", "store_name": "PizzaOps - Northpark",  "region": "NORTH"},
]

STORE_IDS = [s["store_id"] for s in STORES]

# Point values for earned/redeemed events
POINTS_EARN_RANGE   = (10, 150)   # points per order
POINTS_REDEEM_RANGE = (50, 500)   # points per redemption

# ── Helpers ────────────────────────────────────────────────────────────────────

def random_ts(start: datetime, end: datetime) -> str:
    """Return a random UTC timestamp ISO string between start and end."""
    delta   = int((end - start).total_seconds())
    offset  = timedelta(seconds=random.randint(0, delta))
    return (start + offset).strftime("%Y-%m-%dT%H:%M:%SZ")


def generate_customers(fake: Faker, n: int) -> list[dict]:
    """
    Generate synthetic customer records.
    Email addresses use the Faker-generated @example.com domain,
    making it unambiguous that these are not real people.
    """
    customers = []
    for _ in range(n):
        first = fake.first_name()
        last  = fake.last_name()
        # Deliberately use @example.com — RFC 2606 reserved domain, never real
        email = f"{first.lower()}.{last.lower()}.{random.randint(100,999)}@example.com"
        customers.append({
            "customer_id": str(uuid.uuid4()),
            "first_name":  first,
            "last_name":   last,
            "email":       email,
            "signup_store": random.choice(STORE_IDS),
            "signup_ts":    random_ts(DATE_START, DATE_END),
        })
    return customers


def generate_events(customers: list[dict]) -> list[dict]:
    """Generate NUM_EVENTS loyalty app events across all customers."""
    events = []
    # 1. One signup event per customer
    for c in customers:
        events.append({
            "event_id":    str(uuid.uuid4()),
            "event_type":  "signup",
            "customer_id": c["customer_id"],
            "store_id":    c["signup_store"],
            "event_ts":    c["signup_ts"],
            "payload": {
                "first_name": c["first_name"],
                "last_name":  c["last_name"],
                "email":      c["email"],
            },
        })

    # 2. Points-earned events (the bulk)
    earned_count = int(NUM_EVENTS * 0.75)
    for _ in range(earned_count):
        c = random.choice(customers)
        events.append({
            "event_id":    str(uuid.uuid4()),
            "event_type":  "points_earned",
            "customer_id": c["customer_id"],
            "store_id":    random.choice(STORE_IDS),
            "event_ts":    random_ts(DATE_START, DATE_END),
            "payload": {
                "points": random.randint(*POINTS_EARN_RANGE),
                "order_total_usd": round(random.uniform(8.5, 65.0), 2),
            },
        })

    # 3. Points-redeemed events (remaining budget)
    redeem_count = NUM_EVENTS - len(events)
    for _ in range(max(0, redeem_count)):
        c = random.choice(customers)
        events.append({
            "event_id":    str(uuid.uuid4()),
            "event_type":  "points_redeemed",
            "customer_id": c["customer_id"],
            "store_id":    random.choice(STORE_IDS),
            "event_ts":    random_ts(DATE_START, DATE_END),
            "payload": {
                "points_redeemed": random.randint(*POINTS_REDEEM_RANGE),
                "discount_usd":    round(random.randint(*POINTS_REDEEM_RANGE) * 0.01, 2),
            },
        })

    # Sort chronologically so COPY INTO sees events in order
    events.sort(key=lambda e: e["event_ts"])
    return events


def write_store_enrichment() -> None:
    """Write store metadata to CSV for COPY INTO into a raw dim table."""
    DATA_DIR.mkdir(exist_ok=True)
    with open(STORE_FILE, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=["store_id", "store_name", "region"])
        writer.writeheader()
        writer.writerows(STORES)
    print(f"  Wrote {len(STORES)} stores → {STORE_FILE}")


def main() -> None:
    print("PizzaOps: generating synthetic loyalty data...")
    print("  NOTE: all data is 100% synthetic — no real customer records.\n")

    random.seed(RANDOM_SEED)
    fake = Faker()
    Faker.seed(RANDOM_SEED)

    customers = generate_customers(fake, NUM_CUSTOMERS)
    events    = generate_events(customers)

    DATA_DIR.mkdir(exist_ok=True)

    # Write events JSON
    with open(EVENTS_FILE, "w", encoding="utf-8") as f:
        json.dump(events, f, indent=2, ensure_ascii=False)
    print(f"  Wrote {len(events):,} events → {EVENTS_FILE}")

    # Write store enrichment CSV
    write_store_enrichment()

    # Summary
    type_counts = {}
    for e in events:
        type_counts[e["event_type"]] = type_counts.get(e["event_type"], 0) + 1
    print("\n  Event type breakdown:")
    for t, c in sorted(type_counts.items()):
        print(f"    {t:<20} {c:>6,}")
    print("\nDone. Upload data/ files to Snowflake before running 05_copy_into.sql.")


if __name__ == "__main__":
    main()
