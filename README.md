# Tailscode

![A lake at night under northern lights. Across the water a red cabin has its window lit. On this side an iPhone shows a chat in Tailscode: the agent found why a test fails one time in five, fixed it and ran it 200 times, 41 failures before and none after. The words read: Your agents stay at the desk. You don’t have to.](marketing/social/desk.webp)

**Your coding agents, from your phone.** A native remote for [Claude Code](https://docs.anthropic.com/en/docs/claude-code), [OpenCode](https://opencode.ai), [Oh My Pi](https://github.com/can1357/oh-my-pi), [Codex](https://github.com/openai/codex), [Hermes](https://hermes-agent.nousresearch.com) and any [ACP](https://agentclientprotocol.com) agent running on your own machines: a universal iPhone and iPad app with the turn on your Lock Screen, and open-source desktop clients for Linux and the Mac. Point-to-point over your own [Tailscale](https://tailscale.com) tailnet: no relay, no sign-in, no SSH session or tmux to keep alive. The transport's security is Tailscale's WireGuard, not something Tailscode implements. Screenshots, the full feature tour and pricing live at [midgarcorp.cc/tailscode](https://midgarcorp.cc/tailscode), and [a page about the agents](https://midgarcorp.cc/tailscode/agents/) says what each is like from a phone and how to set it up.

<p align="center">
  <a href="https://apps.apple.com/app/tailscode/id6791660932"><b>iPhone, iPad &amp; Mac — App Store</b></a> ·
  <a href="https://aur.archlinux.org/packages/tailscode"><b>Linux — AUR</b></a> ·
  <a href="https://github.com/guitaripod/Tailscode/releases"><b>Linux — tarball</b></a> ·
  <a href="https://midgarcorp.cc/tailscode">midgarcorp.cc/tailscode</a> ·
  <a href="LICENSE">GPL-3.0</a>
</p>

Free watches, live: every session on one server, and on a Mac or a Linux desktop the Claude Code chats already on that computer with no server at all. It comes with seven days of everything to try, counted only on the days you use them. **Pro** steers: sending, approving and answering, unlimited servers, concurrent Live Activities and the delegate board. Pro is paid by the month or the year, and three yearly payments make it yours for good, or it is bought once. The direct Mac build and Linux sell nothing and are whole.

## Quick start

**On the Mac or Linux desktop where you use Claude Code**, open Tailscode: the chats already on that computer are one press away, live, with nothing to install, and they stay there. Answer one and the app gives you a line to paste, which installs the server there; your answer then goes out by itself. For your phone, or another computer:

1. **On the machine where you code**, install [tailscode-server](https://github.com/guitaripod/tailscode-server), the one server that runs every agent there. One command, no Swift or git needed; it ends with a QR code:

   ```bash
   curl -fsSL https://midgarcorp.cc/ts.sh | bash
   ```

   (`brew install guitaripod/tap/tailscode-server` works too.)
2. **Install Tailscale** on that machine and on your phone or computer, signed in to the same account.
3. **Open Tailscode** and press Connect my computer: the machine shows up on your phone by itself. Scanning the QR code, opening the link or picking the machine it discovers works too. It checks each step and tells you what is left; "Try the demo" shows every screen with no server at all.

## What it does

- **Every agent on the machine** — Claude Code, OpenCode and Oh My Pi with the chats they already hold, and Hermes, Google Antigravity, Gemini CLI, Codex, goose, Kimi, Qwen Code, Copilot and the rest of the [ACP registry](https://agentclientprotocol.com/get-started/registry) run through the one server on your machine: it finds them, proves each with a real session, gives one with no model a brain from the model server the machine already runs (llama-swap, ollama, LM Studio, vLLM) in one tap, signs one in from your phone (Antigravity with your Google account: the machine hands you the link and takes the code back), keeps keys on the machine, and puts them in one model pill. Setup and the usual questions, agent by agent: [Claude Code](https://midgarcorp.cc/tailscode/claude-code/), [Codex](https://midgarcorp.cc/tailscode/codex/), [OpenCode](https://midgarcorp.cc/tailscode/opencode/), [Oh My Pi](https://midgarcorp.cc/tailscode/oh-my-pi/), [Hermes](https://midgarcorp.cc/tailscode/hermes/), [Antigravity and Gemini CLI](https://midgarcorp.cc/tailscode/antigravity/).
- **The machine keeps the clock** — ask later or every morning (`weekdays 7:30`, `every 2 hours`); the server asks with every app closed, keeps one conversation that remembers, stays quiet when nothing changed, and says what it missed while the machine was off.
- **Every turn, live** — thinking, tool calls, subagents in place, diffs in the code's own colours, pictures the agent looked at. Prose is written out at an even pace, never re-wrapping under you.
- **A long chat keeps its history** — the server opens a chapter where the topic moved and writes one sentence on what each closed chapter came to; a heading sits above the message a chapter began at, a panel lists them all to jump from, and a chat from before chapters is split once the first time it is opened.
- **Speak instead of typing** — dictation in every composer on iPhone, iPad, Mac and Linux, in about seventy languages: tap the mic to go hands-free or hold to talk, slide to cancel or onto Send, and the engine runs on your own device — or, if you choose one, a transcription server on your own tailnet — so nothing you say leaves your machines.
- **Steer without leaving the chat** — allow once / always / deny cards, the agent's questions as a real form, follow-ups queued on the server while it works, stop server-side.
- **Every machine, one list** — sessions across all your servers grouped by machine with live status, search inside transcripts, a tailnet radar, and the Colosseum, a living world where every agent is a fighter and every blow is the work it is doing, made to be left up on a screen, with a raid behind the same portal in which they fight one boss after another together, the more sub-agents the larger the army, to a score of its own, and a hunt that it opens on, where a tiger cub is after your agents on a moonlit steppe and they fight back; restart one server or all of them from their cards.
- **Give each model its own avatar** — sixty-four sculpted avatars stand for the agents, model makers and services from the start. They think with a hand raised, type, wave when they need you, dance when a turn ends and nod off when it is quiet, in every list, chat and picker and as the fighters of the Colosseum and the raid. Give a model one of its own in Settings › Avatars whenever you like, one today and another next week; the page keeps the ones you chose at the top, the newest first, and they stay on the model through everything else. A pack dresses every model at once (Chess Masters: six pieces in four stones, the piece for how strong a model is and the stone for who made it; Starmetal Chess: a real set forged from star metal, whose light climbs from the foot to the crown with the level of power; Origami Lanterns: six animals folded from printed paper with a lamp inside that spreads as the level rises), what you gave a model by hand always stands over it. The welcome shows every set alive to choose from, the demo wears a bit of everything, and your other devices wear what you chose too.
- **Models and money** — one chooser over every provider, a party of six models one tap away, carry a conversation to another model, per-prompt effort, session spend, the month's analytics across machines, per-provider quotas.
- **Compaction is a seam you can read**; `/design` opens a mock-up board; slash commands complete from the server's own catalog; the repo is read (branch, drift, diffs), never operated.
- **Delegate** — hand a packet down a ladder of cheaper models on the server (from the board or straight from a chat with `/delegate`) and get a verified patch back, held for you to read and apply.
- **3D models** — a model your agent makes in Blender stands in the chat, on Blender's own picture of it: turn it, touch a part to put its name in your message, stand it in your room, or keep it open beside the chat while the agent changes it. The server's computer needs Blender.
- **Image and video** — paint a picture or render a clip, from words or from a picture of your own, on a tailnet machine running ComfyUI. iPhone, iPad, Mac and Linux all do both.
- **iPhone** — Lock Screen and Dynamic Island Live Activities pushed by tailscode-server, a turn that ends while the app is closed still says so (the phone holds a wait on the server over the tailnet, no relay), each device choosing what it hears (finished work once it settles, every turn, failures only or never, with a minimum length and muted chats), quota widgets and Control Center tiles, a home board, quick ask from the icon, haptics with meaning, on-device prompt enhance, and a sidebar from the leading edge of Home that resumes the chat last touched and lists every place, server, pin and master the iPad's sidebar does.
- **iPad** — a sidebar of places, servers and pinned chats beside the chat list and the conversation, folding into the phone's single stack whenever the window narrows and back without closing anything; drag a chat out for a window of its own.
- **Desktops** — tiling splits with vim-grade verbs, a terminal, file tree, browser and video panes, a global chord that summons quick ask from any program over whatever is in front (the app stays in the menu bar on the Mac and in the background on Linux, so the chord answers with no window open), vim in the composer. Quick ask runs your own actions (templates with `{clipboard}`, `{link}`, `{session}`, `{screen}`, `{file}`, `{latest:~/Downloads}` tokens, each on its own machine and model, kept in `quick-actions.json`), knows a copied link by its site, grabs a region of the screen, sends files on the same machine by path, and asks the whole party at once side by side.
- **Ten themes with two faces each**, two of them places as well as palettes (Far Reach: stars behind the transcript by night, a sun and a thin moon on the horizon by day; Cloud Nine: glitter, a crescent moon and moonlit clouds by night, candy floss under a rainbow by day), one typography ramp, sixteen languages, Liquid Glass where the platform draws it.

## Requirements

- **iPhone and iPad** iOS 18+ (Liquid Glass and prompt enhance need iOS 26). **macOS** 26+. **Linux** GTK 4.12+ and libadwaita 1.4+ (Ubuntu 24.04, Debian 13, Fedora 40, Arch; not Ubuntu 22.04 or Debian 12); mpv, WebKitGTK and libpulse add the video and browser panes and the voice call's audio; the terminal's engine (libghostty-vt) is built in by `scripts/ghostty-vt.sh`; SDL3, found when the app starts, lets a controller work the app.
- **Tailscale** on this device and on the machine the agent runs on.
- A machine on that tailnet with at least one agent installed (Claude Code, OpenCode or Oh My Pi) and [tailscode-server](https://github.com/guitaripod/tailscode-server) on port 4098, installed by the command in [Quick start](#quick-start). It keeps schedules and is what makes Live Activity pushes possible.
- A machine still set up the older way is moved, not left behind: where the app has a server saved for `opencode serve` or omp-bridge, it moves that machine onto tailscode-server with its chats, pins and drafts, in one press or none. Once a machine has moved, its old server is turned off there (stopped and kept from starting, nothing deleted), so one server is left running; another device of yours moves the same way when it updates.
- Optional: **ComfyUI** (port 8188) on the tailnet for image and video generation.

## Install

**iPhone and Mac** — [App Store](https://apps.apple.com/app/tailscode/id6791660932); one purchase covers both. The Mac can also be built ad-hoc, unsandboxed: `scripts/install-macapp.sh` replaces `/Applications/Tailscode.app`.

**Arch** — [tailscode](https://aur.archlinux.org/packages/tailscode) builds the latest release tag; [tailscode-git](https://aur.archlinux.org/packages/tailscode-git) tracks master.

```bash
paru -S tailscode
```

**Other Linux** — the [release tarball](https://github.com/guitaripod/Tailscode/releases): one static-stdlib x86_64 binary plus desktop entry, icons, man page and completions, built in CI on `ubuntu-24.04` (needs nothing newer than `GLIBC_2.39`).

```bash
tar xf tailscode-*-linux-x86_64.tar.gz -C ~/.local --strip-components=2
```

The app watches the release feed and lights an update mark in its own chrome, then hands you the command for the way it was installed. A Flatpak manifest lives in `packaging/flatpak/` but is not on Flathub. On a Steam Deck use Desktop Mode with a keyboard; install Tailscale with the [deck script](https://github.com/tailscale-dev/deck-tailscale) first.

First run is a checklist the app verifies: Tailscale on this device, your machine (it calls your phone when it is ready; or scan its QR code, open its link, or pick one it found on the tailnet), connected. Nothing to type.

## Build

**iOS** — `xcodegen generate`, then the `Tailscode` scheme in Xcode with your own `DEVELOPMENT_TEAM`. `--demo` (or "Try the demo" on first run) populates scripted servers with no tailnet; DEBUG builds auto-connect from `TAILSCODE_HOST` / `TAILSCODE_PASSWORD`.

**macOS** — `scripts/install-macapp.sh`. Design contract in `TailscodeMac/AGENTS.md`.

**Linux** — Swift 6.4, then:

```bash
sudo pacman -S --needed gtk4 libadwaita glib2 gdk-pixbuf2 libepoxy mpv webkitgtk-6.0 libpulse curl   # Arch
sudo pacman -S --needed sdl3                                                                        # Arch, for a controller
sudo apt install libgtk-4-dev libadwaita-1-dev libgdk-pixbuf-2.0-dev libepoxy-dev \
    libmpv-dev libwebkitgtk-6.0-dev libpulse-dev                                               # Debian, Ubuntu

TAILSCODE_KIT_REMOTE=1 scripts/package-linux.sh build      # static-stdlib binary
TAILSCODE_KIT_REMOTE=1 scripts/package-linux.sh tarball    # release artifact
tailscode --selftest                                        # headless end-to-end check
```

The manifests use CodingAgentKit from a sibling checkout when there is one and from its published tag otherwise. `scripts/parity.sh --check` is the gate; `scripts/release.sh` and `scripts/release-mac.sh` archive App Store builds through a stable-macOS build VM; `scripts/asc-*.py` drive App Store Connect.

## Architecture

```
TailscodeCore/       Shared, toolkit-free: parity registry, themes + typography, cascade
                     streaming, activity + presence, spend + analytics + trophies, git,
                     model fleet + quotas, splits + pane targets, slash + shortcuts,
                     quick ask + summon, image + video generation, design board, update
                     ledger, stores, demo world, and the tests for all of it
Tailscode/           iPhone and iPad UIKit client — connection, chat, home board, usage,
                     settings, Live Activity + widgets, push
TailscodeMac/        AppKit client — tiling, Liquid Glass, Metal presence orb, SelfTest
TailscodeLinux/      GTK4 client — a SwiftPM package (C shims for adw, mpv, WebKit, PulseAudio)
TailscodeWidget/     ActivityKit widget, quota widgets, controls
TailscodeMacWidget/  Mac quota widget
TailscodeNSE/        Notification service extension (push-driven widget reloads)
packaging/           Flatpak manifest, Arch PKGBUILDs, desktop entry, icons, metainfo
scripts/             Parity gate, packaging, dev loops, release, App Store Connect
```

Programmatic UIKit and AppKit, GTK4 through C shims, Swift 6 strict concurrency, no SwiftUI outside the widgets. All networking, streaming and state live in [CodingAgentKit](https://github.com/guitaripod/CodingAgentKit); the clients render `ConversationState` and forward intent.

## Parity is a build gate

`TailscodeCore/Sources/TailscodeCore/Parity.swift` declares `AppCapability` — one case per user-facing capability, each with a toolkit-free spec — and every client answers every case in its own `Parity.swift` with an exhaustive switch and no `default`. Adding a capability is a compile error in all three clients until each says what it does about it: `.implemented(anchor)`, `.partial`, `.gap(reason)`, `.notApplicable(reason)`, or on the Mac `.varies(direct:appStore:)`, because the ad-hoc build and the sandboxed App Store build are allowed different answers.

`scripts/parity.sh` prints the matrix and checks every claimed anchor in that client's own tree (reading `#if TAILSCODE_MAS` as the compiler does); it runs as a Stop hook and under both desktops' `--selftest`.

Exhaustiveness forces disclosure, not implementation — `.gap("later")` compiles. What it guarantees is that nothing can exist on one platform while the others say nothing.

## Related projects

| Repo | What |
|---|---|
| [CodingAgentKit](https://github.com/guitaripod/CodingAgentKit) | The engine: Swift 6 package, Linux + Apple, one client for tailscode-server and the agents it hosts, SSE streaming, `MessageReducer`, mockable backends, a CLI |
| [tailscode-server](https://github.com/guitaripod/tailscode-server) | The server on each machine: Claude Code, OpenCode, Oh My Pi and any ACP agent as HTTP sessions with SSE, subagents, compaction, spend, analytics, git, schedules and APNs pushes |
| [voice-bridge](https://github.com/guitaripod/voice-bridge) | The voice gateway: Nemotron VoiceChat on your own NVIDIA GPU, used as an ear that transcribes live and dispatches to the agent |
| [delegate](https://github.com/guitaripod/delegate) | The daemon that runs packets down a ladder of cheaper models |

## License

[GPL-3.0](LICENSE)

The characters that stand beside makers, agents and services are my own drawings (`scripts/cast`), and none is a company's logo. The names beside them say whose model, agent or service a row is and stay their owners' trademarks; Tailscode is made by none of them.
