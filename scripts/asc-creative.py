#!/usr/bin/env python3
"""Puts the iOS 27 product page creative, the 21:9 header and the 3:2 search result, on every localization of an
editable iOS version.

    scripts/asc-creative.py VERSION [--pictures] [--plan]

`marketing/appstore/creative/<locale>/` holds a header-* and a search-* for each language. Where a film lies next to the
picture, the store gets the film, with the poster on its first frame, which is that very picture; --pictures leaves the
films out. Each file goes to the app's asset library once, films several at a time, for Apple takes ten to fifteen
minutes over each. Then it is assigned to its localization. A new version copies the placements of the one before it: a
placement that holds the same kind of media is swapped, and one that holds the other kind is taken away first, because
Apple swaps a picture only for a picture. British and Australian readers get the English files and Mexican readers the
Spanish ones, as with the screenshots. Every placement is read back, and must be the only one in its place, active and
of the kind that was sent. --plan only says which file each localization would get.
"""

import argparse
import concurrent.futures
import json
import pathlib
import subprocess
import sys

CREATIVE = pathlib.Path(__file__).resolve().parents[1] / "marketing/appstore/creative"
APP = "6791660932"
BORROWED = {"en-GB": "en-US", "en-AU": "en-US", "es-MX": "es-ES"}
PLACES = {"header": "PRODUCT_PAGE_HEADER_ASSET", "search": "APP_STORE_SEARCH_RESULTS_ASSET"}
FILMS, PICTURES = (".mp4",), (".jpg", ".png")
AT_ONCE = 5


def asc(*words: str) -> dict:
    """What the App Store Connect tool answers. A refusal ends the run with its own words."""
    done = subprocess.run(["asc", *words, "--output", "json"], capture_output=True, text=True)
    if done.returncode:
        raise SystemExit(f"asc {' '.join(words)} failed:\n{done.stdout[-1500:]}\n{done.stderr[-1500:]}")
    body = done.stdout[max(0, done.stdout.find("{")):]
    return json.loads(body) if body.startswith("{") else {}


def version_id(marketing: str) -> str:
    """The iOS version of this number."""
    for row in asc("versions", "list", "--app", APP, "--platform", "IOS").get("data", []):
        if row["attributes"]["versionString"] == marketing:
            return row["id"]
    raise SystemExit(f"no iOS version {marketing}")


def source(locale: str, kind: str, films: bool) -> pathlib.Path | None:
    """The file a localization gets: a film before a picture."""
    there = sorted((CREATIVE / BORROWED.get(locale, locale)).glob(f"{kind}-*"))
    for endings in (FILMS, PICTURES) if films else (PICTURES,):
        for path in there:
            if path.suffix in endings:
                return path
    return None


def uploaded(path: pathlib.Path) -> tuple[str, str]:
    """Sends a file to the asset library: how the tool calls it from then on, and by what name."""
    shelf = ["--library-id", APP, "--file", str(path), "--category", "CREATIVE_ASSETS"]
    if path.suffix not in FILMS:
        return "--image-id", asc("asset-library", "images", "upload", *shelf)["imageId"]
    video = asc("asset-library", "videos", "upload", *shelf, "--reference-name", f"{path.stem} {path.parent.name}")["videoId"]
    asc("asset-library", "videos", "set-poster-frame", "--id", video, "--time-code", "00:00:00:00")
    return "--video-id", video


def placements(localization: str, place: str) -> list[dict]:
    """What a localization shows in one place."""
    rows = asc("localizations", "placements", "list", "--localization-id", localization).get("data", [])
    return [row for row in rows if row["attributes"]["placementType"] == place]


def assign(localization: str, place: str, flag: str, asset: str) -> str:
    """Puts an uploaded file in its place, and says how."""
    media = "VIDEO" if flag == "--video-id" else "IMAGE"
    before = placements(localization, place)
    given = ["--localization-id", localization, flag, asset, "--placement-type", place]
    if before and before[0]["attributes"]["mediaType"] == media:
        asc("localizations", "placements", "swap", *given, "--placement-id", before[0]["id"], "--confirm")
        how = "swapped"
    else:
        for old in before:
            asc("localizations", "placements", "delete", "--id", old["id"], "--confirm")
        asc("localizations", "placements", "create", *given, "--placement-group", "DEFAULT_PROFILE")
        how = "replaced" if before else "created"
    now = [row["attributes"] for row in placements(localization, place)]
    if len(now) != 1 or now[0]["state"] != "ACTIVE" or now[0]["mediaType"] != media:
        return f"!! {how}, but it holds {[(one['mediaType'], one['state']) for one in now]}"
    return how


def main():
    """Uploads what the version's localizations need, then assigns it."""
    ask = argparse.ArgumentParser(description=(__doc__ or "").split("\n\n")[0])
    ask.add_argument("version")
    ask.add_argument("--pictures", action="store_true", help="leave the films out")
    ask.add_argument("--plan", action="store_true", help="only say which file each localization would get")
    told = ask.parse_args()
    rows = asc("localizations", "list", "--version", version_id(told.version)).get("data", [])
    localizations = {row["attributes"]["locale"]: row["id"] for row in rows}
    plan = [(locale, kind, source(locale, kind, not told.pictures)) for locale in sorted(localizations) for kind in PLACES]
    if told.plan:
        for locale, kind, path in plan:
            print(f"  {locale} {kind}: {path.relative_to(CREATIVE) if path else 'no file, shows the primary locale’s'}")
        return
    files = sorted({path for *_, path in plan if path})
    with concurrent.futures.ThreadPoolExecutor(AT_ONCE) as hands:
        library = dict(zip(files, hands.map(uploaded, files)))
    failed = False
    for locale, kind, path in plan:
        how = assign(localizations[locale], PLACES[kind], *library[path]) if path else "no file, shows the primary locale's"
        failed |= how.startswith("!!")
        print(f"  {locale} {kind}: {how}", flush=True)
    if failed:
        sys.exit("!! not every place holds what was sent")
    print("every place holds what was sent", flush=True)


if __name__ == "__main__":
    main()
