"""Daily figures out of Libra, by platform, without the days a report covers only in part."""
import json
import os
import subprocess
from datetime import date, timedelta

LIBRA = os.path.expanduser("~/.cargo/bin/libra")


def daily(metric, days, app="tailscode"):
    """{day: {platform: value}} for the latest `days` days that Apple has reported in full."""
    last = date.today() - timedelta(days=1)
    command = [LIBRA, "explore", app, "--metric", metric, "--by", "platform", "--grain", "day",
               "--from", str(last - timedelta(days=days + 3)), "--to", str(last), "--json"]
    data = json.loads(subprocess.run(command, check=True, capture_output=True, text=True, timeout=50).stdout)["data"]
    table = {}
    for index, bucket in enumerate(data["buckets"]):
        values = {line["key"]: line["values"][index] for line in data["series"]}
        if bucket.get("partial") or not any(value is not None for value in values.values()):
            continue
        table[bucket["start"]] = {key: value or 0 for key, value in values.items()}
    return dict(sorted(table.items())[-days:])


def total(row):
    return sum(row.values())
