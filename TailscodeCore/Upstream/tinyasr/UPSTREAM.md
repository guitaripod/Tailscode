# tinyasr

The speech engine dictation listens with, by Dmytro Karaush, GPL-3.0-or-later.

- Source: https://github.com/dkaraush/tinyasr at `39021c5372df3d311c9968583c60331e03ab097b`
- Taken: `src/`, `include/`, `LICENSE`, and `Cargo.toml` without its `readme` and `include` lines. The
  repository's own archive carries every model and weighs 1.4 GB, which is why the source is kept here.
- Models: fetched by the apps from https://huggingface.co/TelegramMessenger/TinyASR, pinned in
  `TailscodeCore/Sources/TailscodeCore/Dictation/SpeechPack.swift`.

To move to a newer commit: replace these files, update the commit here, run `scripts/tinyasr.sh` on a Mac and
on Linux, and commit what it writes to `TailscodeCore/Binaries`.
