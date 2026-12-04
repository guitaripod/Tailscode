# Model news — what the catalogs said lately

Asked for: notify the user when a server's model catalog changes. A raw diff would be noise (a router gains models daily), so the app only says two things: **a newer model on a line you use appeared**, and **a model you hold left**.

## 1. Reading

- **Lines.** `ModelLineage.of(id)` splits an id into a family (its words, sorted) and a version (its numbers). Dates of four or more digits and words like *preview*, *latest*, *exp* are dropped, so `gemini-3.5-pro-preview-0731` and `gemini-3.5-pro` are one line and `glm-5-air` is newer than `glm-4.6-air`.
- **Arrival.** A model in the new catalog that is the newest of its line on that server, and newer than the newest model of that line the person uses anywhere (the usage ledger, the party, stars, pins, recents). One per line per server.
- **Departure.** A model the person holds (party, star, pin) that the server no longer lists. If an arrival's older sibling left in the same catalog, the two are one line: *Replaces Kimi K2.5 on arch*.
- **Baseline.** A server's first catalog says nothing. Arrivals last 7 days or until the model is used; departures 30 days or until the model returns. A dismissed line is remembered (`tailscode.modelNews.told`) and never said again.
- Everything above is Core (`ModelNews`, `ModelNewsReading`), fed by `ModelCatalogStore.record`, so the three clients agree on what is news.

## 2. Where it shows

- **The party.** A card at the head of the party (sheet on iPhone, popover on iPad, Mac and Linux): a spark, *New on your servers* or *n changes on your servers*, then up to three lines. A line is the model on its house's colour, one sentence, its presses and a close. Presses: *Try it* (or *Try it on arch*) and *Add to party*, or *Swap into slot n* when it is newer than a model a slot runs (the slot keeps its level and name); a departure held by a slot offers *Pick another*, which opens the chooser to refill that slot.
- **The pill.** A small accent spark on the model pill while news is unseen; opening the party marks it seen.
- **The chooser.** A *New* section on top (only while the search is empty) and a *NEW* tag on those rows.
- **Notifications** (Mac and Linux only, `modelNewsAlert`): one per line, raised only when the window is not in front; clicking opens the party. iOS has no background catalog reads, so it shows the card and the spark on its next foreground.

## 3. When catalogs are read

Desks sweep every server's catalog 20 s after launch and then every 6 h (`ModelNewsWatch`, last sweep in `tailscode.modelNews.swept`). iOS sweeps when a scene becomes active, under the same 6 h gate (`ModelNewsSweep`). Any ordinary catalog read (opening the chooser) also feeds it.

## 4. Testing

Self-tests and benches set `ModelNews.isMuted`, so a fixture catalog never becomes news on a real device. `ModelNewsDemo.plant(on:)` puts three lines in place (GLM-5 Air newer than GLM-4.6 Air, Kimi K3 replacing K2.5, Gemini 3.5 Pro gone) and `restore()` puts the device's own news back.

- Core: `swift test --filter "ModelNews|ModelLineage"`.
- Linux: `TAILSCODE_SELFTEST_ONLY=modelnews` and the `partynews` / `modelsnews` drive verbs.
- Mac: the `party` self-test stage draws `party-news.png`.
- iOS: `TAILSCODE_DIAL=partynews` with `--demo` opens the party with the demo lines.
