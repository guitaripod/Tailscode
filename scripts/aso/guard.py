#!/usr/bin/env python3
"""Refuses a store listing that could cost Tailscode its place in the store, before anybody sends it.

Apple's notice of 23 December 2026 threatens the whole developer account over other companies' names in Tailscode's own
name and words, so no maker's or agent's name stands in a name, subtitle, keyword list or promotional text, in any
language. Descriptions may say which agents Tailscode works with, in words only. (Tailscode is not sold in mainland
China, where a listing names no model maker at all; should it be one day, zh-Hans needs that rule.) It also counts what Apple counts: lengths, and keywords that repeat the name or each other.

  scripts/aso/guard.py                 every listing of the newest version of each train
  scripts/aso/guard.py ios/2.4.2 …     those versions
"""
import json
import pathlib
import re
import sys

METADATA = pathlib.Path(__file__).resolve().parents[2] / "store" / "metadata"
NAMES = ["claude", "anthropic", "codex", "openai", "chatgpt", "gpt", "gemini", "google", "copilot", "github", "cursor",
         "opencode", "open code", "oh my pi", "omp", "deepseek", "grok", "xai", "mistral", "ollama", "llama", "qwen",
         "antigravity", "windsurf", "replit", "devin", "aider", "warp", "termius", "tailscale", "vibe coding", "opus",
         "sonnet", "haiku", "fable", "クロード", "클로드", "克劳德", "克勞德", "клод", "コーデックス", "코덱스"]
LIMITS = {"name": 30, "subtitle": 30, "keywords": 100, "promotionalText": 170, "description": 4000}
OWN = ["name", "subtitle", "keywords", "promotionalText"]


def named(text, names):
    """The names `text` holds as words of their own, or anywhere for a script that writes without spaces."""
    low = text.lower()
    return [name for name in names
            if (re.search(rf"(?<![a-z0-9]){re.escape(name)}(?![a-z0-9])", low) if name.isascii() else name in low)]


def problems(listing):
    for field in OWN:
        for name in named(listing.get(field) or "", NAMES):
            yield f"{field} holds {name!r}"
    for field, limit in LIMITS.items():
        length = len(listing.get(field) or "")
        if length > limit:
            yield f"{field} has {length} characters, {limit} are allowed"
    words = [word.strip().lower() for word in re.split("[,،、，]", listing.get("keywords") or "") if word.strip()]
    for word in sorted({word for word in words if words.count(word) > 1}):
        yield f"keywords hold {word!r} twice"
    titled = set(re.findall(r"\w+", f"{listing.get('name', '')} {listing.get('subtitle', '')}".lower()))
    for word in words:
        if word in titled:
            yield f"keyword {word!r} is in the name or subtitle already"


def versions(train):
    folder = METADATA / train / "version"
    return sorted((each.name for each in folder.iterdir() if each.is_dir()),
                  key=lambda name: [int(part) for part in name.split(".")])


def read(path):
    return json.loads(path.read_text()) if path.exists() else {}


def main():
    wanted = sys.argv[1:] or [f"{train}/{versions(train)[-1]}" for train in ("ios", "macos")]
    found = checked = 0
    for each in wanted:
        train, version = each.split("/")
        infos, texts = METADATA / train / "app-info", METADATA / train / "version" / version
        languages = {path.stem for folder in (infos, texts) for path in folder.glob("*.json")}
        if not languages:
            raise SystemExit(f"{each}: no listing there")
        for language in sorted(languages):
            listing = read(infos / f"{language}.json") | read(texts / f"{language}.json")
            checked += 1
            for problem in problems(listing):
                found += 1
                print(f"{each} {language}: {problem}")
    print(f"{checked} listings read, {found} problem{'' if found == 1 else 's'}")
    raise SystemExit(1 if found else 0)


if __name__ == "__main__":
    main()
