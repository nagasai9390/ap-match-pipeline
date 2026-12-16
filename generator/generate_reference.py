import random
import pandas as pd
import csv
from pathlib import Path
from faker import Faker

fake = Faker("en_US")
Faker.seed(42)
random.seed(42)

vendors = []
for vendor_id in range(1, 26):
    vendor = {
        "vendor_id": vendor_id,
        "vendor_name": fake.company(),
        "payment_terms_days": random.choices([15, 30, 45, 60], weights=[10,75,10,5])[0],
        "drop_ship_fee": random.choice([0, 0, 0, 10, 15, 25]),
    }
    vendors.append(vendor)

out_dir = Path("data/raw/ref")
out_dir.mkdir(parents=True, exist_ok=True)

df = pd.DataFrame(vendors)
df.to_csv(out_dir / "vendors.csv", index=False)

print(f"Wrote {len(vendors)} vendors")