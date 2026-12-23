"""Replay the CSV fixtures and compare with the exported Snowflake summary."""
import csv
from datetime import datetime
from decimal import Decimal
from pathlib import Path

root = Path(__file__).resolve().parents[1]
latest = {}
events = 0
for number in range(1, 5):
    with (root / f"data/payments_{number:03}.csv").open(newline="") as src:
        for row in csv.DictReader(src):
            events += 1
            key = row["transaction_id"]
            stamp = datetime.fromisoformat(row["event_time"])
            if key not in latest or stamp > latest[key][0]:
                latest[key] = (stamp, row)
    assert len(latest) == [3, 5, 6, 7][number - 1]
    if number == 3:
        assert latest["TX001"][1]["status"] == "REFUNDED"

assert events == 15
assert sorted(k for k, (_, r) in latest.items() if r["customer_id"] in {"C101", "C102"}) == ["TX001", "TX002", "TX004"]
metrics = {"TOTAL_TRANSACTIONS": len(latest)}
for status in ("APPROVED", "DECLINED", "REFUNDED"):
    amounts = [Decimal(r["amount"]) for _, r in latest.values() if r["status"] == status]
    metrics[status + "_TRANSACTIONS"] = len(amounts)
    metrics[status + "_AMOUNT"] = sum(amounts)
metrics["CURRENT_APPROVED_PCT"] = round(Decimal(100) * metrics["APPROVED_TRANSACTIONS"] / len(latest), 2)
with (root / "docs/results/gold-summary.csv").open(newline="") as export:
    result, = csv.DictReader(export)
assert metrics == {k: Decimal(v) for k, v in result.items()}
print("PASS: 15 events, 7 transactions, 8 Gold metrics, 3 support-eligible rows")
