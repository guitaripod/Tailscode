# Tailscode 2.0

Asked for (2026-11-20): should we start preparing Tailscode 2.0? Yes — the next release is a 2.0, and preparing it now costs little because the work is already built: 132 commits sit on master since the 1.83 builds that went live on iPhone, iPad and Mac on 14 November, and Masters lands on top of them. What is missing is a release, not features.

## Where it stands (Libra and App Store Connect, 2026-11-20)

- Live: 1.83 on iOS and macOS (14 Nov). In TestFlight only: 1.84 (iPhone and iPad 266, Mac 243). Linux runs master.
- Last 28 days: 117 first-time downloads (−28%), iPhone 60%, Mac 36%, iPad 4%; 74 installs opened it last week; ≈€45 from 3 sales; 4.2★ from 4 ratings.
- The iPad is 4% of downloads after a month of iPad work that has not shipped yet: the store has never seen the iPad workspace, two-thumb reach or the mini layouts.

## Why it is a 2.0

1. **Masters** — standing roles on your machine whose every task starts fresh with a brief and ends with a debrief you approve (`docs/experts.md`). Nobody else ships approved memory, guards and a proven device bench; it is the headline.
2. **The iPad is a workspace** — columns from what each needs, held-sideways thumb reach, the mini's own layouts, resize that redraws at once, Home and the chat list beside the conversation.
3. **One send moment on every client** — a courier that never loses a message sent offline; the answer stays closed until the prompt lands.
4. **Quiet at your desk** — the phone stays silent while you are at your computer, a read chat's notification comes down everywhere, the app icon counts news.
5. **Pictures the agent shows** — only the pictures named in the reply, in one strip, opening from where they are.
6. **Always ready on the desktop** — the quick ask chord answers with no window open on the Mac and Linux.
7. Smaller: Outer Rim, Megatron's head, page keys, folded long prompts, a Live Activity that keeps up past the first turn.

## Not in 2.0 (2.x)

From the November plan, still open and not started: pairing without Tailscale and an end-to-end relay (needs a decision on the tailnet-only principle), a web client served by the bridge, diffs/rewind/PR review on the phone, approvals 2.0, Siri App Schemas and Shortcuts automations. None of them blocks 2.0; each is a 2.x headline of its own.

## The release, end to end

1. **Masters done on all three clients**, reviewed, parity green, translated into all 16 languages; tailscode-server 1.37.0 released (every machine's updater installs it at a quiet moment); CodingAgentKit tagged and both `Kit.version` lines and `Package.resolved` files on that tag.
2. **One version line**: iPhone, iPad, Mac and Linux all say 2.0.0; the bridges keep their own versions and the app says which it needs.
3. **The funnel first** (`asc analytics`, Discovery & Engagement and Downloads by device and source): baseline and targets into `docs/marketing-2.0.md`.
4. **A current store set** for every device class — iPhone 6.9", iPad 13" (the workspace and Masters sideways), iPhone Duo (ten per locale), Mac — reshot from the demo world (which now holds three masters), framed with `frames`, captions in all 16 languages, a preview whose first frame is the product, the iOS 27 Header and Search Results creative, every claim fact-checked against the build.
5. **What's New** for each store from `git log` since that store's last release (iOS and Mac since 1.83), in every locale; GitHub release notes; the landing page (`midgarcorp.cc/tailscode`) leading with Masters.
6. **The plans exist in the store before the build that sells them** (D58, 2026-12-11): done. The subscription group, the yearly plan ($39.99) and the one payment ($79.99, twice the year) were made from `store/products.json` on 2026-12-11 and both are Ready to Submit. Apple's equalized prices stand everywhere except 18 lower-income countries, where both are set by hand at half or 60% of the equalized price (`store/country-prices.csv`); `midgar products` reads only the US price, so a change of the US price means those 18 are set again from that table's shares. The ledger and signals workers already list both products (`registry/apps/tailscode.toml`). The landing page's price block (`web/midgarcorp/src/data/landing/tailscode.json`: "$14.99 once", "No subscription") is rewritten the day 2.0 goes live, not before.
7. **In App Review with the new story; release date 2026-12-15.** The release candidate `ce7addda` went up on 2026-12-13, was pulled the same day and went up again with a new store story: the listing now leads with sending a sentence and coming back to finished work, never the approval flow, which I don't use. The iPhone and Duo panels were renumbered so the sentence, finished work and steering come first and the approval panels last, and the promo text and description were rewritten in all 18 languages. Submissions `fe5f60c9` (iPhone and iPad) and `2abc5631` (Mac) carry builds 311 (iPhone and iPad) and 268 (Mac), with the yearly plan, its group and the one payment riding the iPhone submission (`store/shots/review/pro-plans.png`). The What's New on both trains was brought up to the candidate in all 18 languages (Clean, game mode, In review, the bars stepping aside, the paste-free Claude sign-in and the rest) and read back from the store. Both versions go live on 2026-12-15 at 08:00 Finnish time (06:00 UTC); `midgar ship` stages release after approval, so the date was set again before submitting (`asc versions update --release-type SCHEDULED --earliest-release-date 2026-12-15T06:00:00+00:00`), and a resubmission needs it set again. Linux is out at 2.0.1 (from the candidate), since it sells nothing; Linux 2.0 came first: the `v2.0` release on GitHub and the AUR package, from `84f04b5c` plus the one fix the Ubuntu 24.04 build needed (libadwaita 1.5 has no `adw_preferences_page_insert`). Left for the day it is live: merge `wt/tailscode-2.0-landing` in the Midgar monorepo with the live facts refreshed (the price block of step 6), the announcement thread (`marketing/announce-2.0/thread.md`) posts itself from an arch timer at 16:00 UTC once the store shows 2.0, and read the notes back from the live store.

## Decisions that are yours

- The name: 2.0 for this release (recommended), or 1.85 and keep 2.0 for the relay.
- Whether Masters is part of Pro on the iPhone and Mac store builds (Linux and the direct Mac build gate nothing either way).
- When to submit.
