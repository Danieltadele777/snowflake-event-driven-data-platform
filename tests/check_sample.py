import csv
from pathlib import Path
from datetime import datetime
from decimal import Decimal

sample = Path(__file__).resolve().parents[1] / 'sample' / 'payments_001.csv'
with sample.open(newline='') as source:
    reader = csv.DictReader(source)
    assert reader.fieldnames == ['transaction_id','customer_id','amount','status','event_time']
    rows = list(reader)
assert len(rows) == 4
assert {r['transaction_id'] for r in rows} == {'TX001','TX002','TX003'}
for row in rows:
    assert Decimal(row['amount']) > 0
    datetime.fromisoformat(row['event_time'])
events = sorted((r['event_time'], r['status']) for r in rows if r['transaction_id']=='TX001')
assert [e[1] for e in events] == ['PENDING', 'APPROVED']
print('PASS: 4 events, 3 transactions, TX001 pending then approved')
