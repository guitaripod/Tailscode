#!/usr/bin/env python3
"""The number Tailscode's listing is judged by: first downloads a day over the last seven days Apple has reported in
full, iPhone, iPad and Mac together. The last line ends with it.

  scripts/aso/downloads.py
"""
from libra_read import daily, total

table = daily("first-time-downloads", 7)
if len(table) < 7:
    raise SystemExit(f"Apple has reported only {len(table)} of the last seven days")
for day, row in table.items():
    print(day, " ".join(f"{platform} {value:g}" for platform, value in row.items()), f"all {total(row):g}")
print(f"first downloads a day: {sum(map(total, table.values())) / len(table):.2f}")
