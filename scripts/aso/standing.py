#!/usr/bin/env python3
"""Where Tailscode stands in the App Store, in one read of about a minute: what each period of the listing brought, the
live name and ratings by country, the versions and their review states, and where the phrases that matter place it on
the iPhone's and the Mac's first page of search.

  scripts/aso/standing.py              everything
  scripts/aso/standing.py --no-search  without the search pages

The phrases are in `phrases.txt` beside this script (`device cc:phrase`). Every search reading is kept in
`~/.local/share/tailscode-aso/places.csv`, one a day for each phrase, so a round can see what moved.
"""
import csv
import json
import pathlib
import re
import subprocess
import sys
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import date

from libra_read import daily, total

HERE = pathlib.Path(__file__).resolve().parent
APP = "6791660932"
PLACES = pathlib.Path.home() / ".local/share/tailscode-aso/places.csv"
AGENT = ("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 "
         "Safari/605.1.15")
COUNTRIES = ["us", "gb", "de", "fr", "jp", "kr", "au", "ca", "in", "se", "mx", "br"]
PATIENCE = 55
began = time.monotonic()


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": AGENT})
    return urllib.request.urlopen(request, timeout=12).read().decode()


def periods():
    """Downloads a day in each period of the listing, from `periods.json`: what the store said, and from which day."""
    table = daily("first-time-downloads", 75)
    marks = json.loads((HERE / "periods.json").read_text())
    lines = ["## First downloads a day by listing"]
    for index, mark in enumerate(marks):
        until = marks[index + 1]["from"] if index + 1 < len(marks) else "9999"
        days = [row for day, row in table.items() if mark["from"] <= day < until]
        if not days:
            lines.append(f"{mark['from']}  (no full day yet)  {mark['listing']}")
            continue
        mac = sum(row.get("mac", 0) for row in days) / len(days)
        every = sum(map(total, days)) / len(days)
        lines.append(f"{mark['from']}  {len(days):3} days  {every:5.1f} a day (Mac {mac:.1f})  {mark['listing']}")
    lines.append("Last ten days: " + ", ".join(f"{day[5:]} {total(row):g}" for day, row in list(table.items())[-10:]))
    return "\n".join(lines)


def live():
    """The name and ratings the store shows today, each country asked once."""
    lines = ["## Live listing and ratings"]
    for country in COUNTRIES:
        try:
            found = json.loads(fetch(f"https://itunes.apple.com/lookup?id={APP}&country={country}"))["results"][0]
            stars = f"{found.get('averageUserRating', 0):.1f} of {found.get('userRatingCount', 0)} ratings"
            lines.append(f"{country}  {found['version']}  {stars}  {found['trackName']}")
        except Exception as error:
            lines.append(f"{country}  not read: {str(error)[:60]}")
        time.sleep(0.6)
    return "\n".join(lines)


def versions():
    said = subprocess.run(["asc", "versions", "list", "--app", APP, "--limit", "8", "--output", "json"],
                          capture_output=True, text=True, timeout=45)
    if said.returncode:
        return "## Versions\nnot read: " + said.stderr.strip()[-200:]
    lines = ["## Versions"]
    for each in json.loads(said.stdout)["data"]:
        facts = each["attributes"]
        lines.append(f"{facts['platform']:7} {facts['versionString']:7} {facts.get('appVersionState') or facts.get('appStoreState')}"
                     f"  {each['id']}")
    return "\n".join(lines)


def page(device, country, phrase):
    """The first page for a phrase, as the store orders it: (place of Tailscode or None, results, ratings of the top five)."""
    html = fetch(f"https://apps.apple.com/{country}/{device}/search?term={urllib.parse.quote(phrase)}")
    data = json.loads(re.search(r'id="serialized-server-data">(.*?)</script>', html, re.S).group(1))
    ids = []

    def walk(node):
        if isinstance(node, dict):
            if node.get("$kind") in ("AppSearchResult", "AppEventSearchResult") and isinstance(node.get("lockup"), dict):
                ids.append(str(node["lockup"].get("adamId")))
                return
            for child in node.values():
                walk(child)
        elif isinstance(node, list):
            for child in node:
                walk(child)

    walk(data)
    return (ids.index(APP) + 1 if APP in ids else None), len(ids)


def places():
    """Where each phrase places Tailscode today beside the reading before. Stops asking when its minute is up."""
    wanted = [line.split(maxsplit=1) for line in (HERE / "phrases.txt").read_text().splitlines()
              if line.strip() and not line.startswith("#")]
    past = list(csv.DictReader(PLACES.open())) if PLACES.exists() else []
    today, fresh, skipped = str(date.today()), [], 0
    lines = ["## Place on the first page of search (- is not on it)"]
    for device, term in wanted:
        country, phrase = term.split(":", 1)
        before = [row for row in past if (row["device"], row["country"], row["phrase"]) == (device, country, phrase)
                  and row["day"] != today]
        if time.monotonic() - began > PATIENCE:
            skipped += 1
            continue
        try:
            place, results = page(device, country, phrase)
        except Exception as error:
            lines.append(f"{device:6} {country} {phrase}: not read, {str(error)[:60]}")
            continue
        fresh.append({"day": today, "device": device, "country": country, "phrase": phrase, "place": place or "", "of": results})
        was = f"  (was {before[-1]['place'] or '-'} on {before[-1]['day']})" if before else ""
        lines.append(f"{device:6} {country} {phrase}: {place or '-'} of {results}{was}")
        time.sleep(1.2)
    keep(past, fresh)
    if skipped:
        lines.append(f"{skipped} phrases were left out to end within a minute")
    return "\n".join(lines)


def keep(past, fresh):
    """Writes today's readings in place of any earlier ones of today, and lets go of those older than 400 days."""
    if not fresh:
        return
    taken = {(row["day"], row["device"], row["country"], row["phrase"]) for row in fresh}
    floor = str(date.fromordinal(date.today().toordinal() - 400))
    rows = [row for row in past if row["day"] >= floor
            and (row["day"], row["device"], row["country"], row["phrase"]) not in taken] + fresh
    PLACES.parent.mkdir(parents=True, exist_ok=True)
    with PLACES.open("w", newline="") as file:
        writer = csv.DictWriter(file, ["day", "device", "country", "phrase", "place", "of"])
        writer.writeheader()
        writer.writerows(rows)


def main():
    parts = [periods, live, versions] + ([] if "--no-search" in sys.argv else [places])
    with ThreadPoolExecutor(len(parts)) as pool:
        for task, part in [(pool.submit(part), part) for part in parts]:
            try:
                print(task.result() + "\n", flush=True)
            except Exception as error:
                print(f"## {part.__name__}\nnot read: {error}\n", flush=True)


if __name__ == "__main__":
    main()
