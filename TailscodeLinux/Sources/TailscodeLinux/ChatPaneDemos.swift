import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// A synthetic conversation around a compaction — the finished seam, the summarize still
    /// running, or the refusal — so every face of the card can be photographed headlessly without
    /// spending minutes compacting a real transcript.
    /// A conversation whose turn the machine was pulled out from under, so the card can be driven
    /// and photographed headlessly without stopping a real server mid-answer.
    func driverInterruptedDemo(_ mode: String) {
        let now = Date()
        let asked = ChatMessage(
            id: "demo-cut-prompt", role: .user, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "t", kind: .text("port the toggles to the mac and keep the tests green"))
            ],
            createdAt: now.addingTimeInterval(-900))
        var state = ConversationState(messages: [asked], status: .idle, hasLoadedTranscript: true)
        state.interruption = TurnInterruption(
            turnID: "demo-turn", prompt: "port the toggles to the mac and keep the tests green",
            startedAt: now.addingTimeInterval(-900), detectedAt: now.addingTimeInterval(-120),
            progress: mode == "clean"
                ? TurnInterruption.Progress()
                : TurnInterruption.Progress(
                    toolCount: 9, lastTool: "Edit",
                    filesTouched: [
                        "/home/m/Dev/Tailscode/TailscodeMac/Toggles.swift",
                        "/home/m/Dev/Tailscode/TailscodeMac/Theme.swift",
                    ],
                    commands: ["swift build", "swift test --filter Toggles"],
                    partialAnswer: "I have moved the first two toggles across and"),
            queued: mode == "queued" ? ["then do the same for the sidebar"] : [],
            resumedAt: mode == "resumed" ? now : nil)
        apply(state: state, rows: rowBuilder.rows(state: state))
    }

    /// The "Undo from here" confirmation and the banner that follows it, driven straight past the
    /// right-click popover a headless, software-rendered display never paints: this is the exact
    /// same `confirmUndo` the menu item calls, so everything past the press (the dialog's words,
    /// the revert, the banner, Restore) is the real path, not a stand-in for it, on a desktop that
    /// can actually show a modal window. `mode == "skip"` calls `performUndo` directly instead,
    /// for the same headless display, which cannot show that modal window either.
    func driverUndoDemo(_ mode: String) {
        guard isDemoConversation else { return }
        let messageID = "o1u1"
        if mode == "skip" {
            performUndo(messageID: messageID)
        } else {
            confirmUndo(messageID: messageID)
        }
    }

    /// The Restore press on a standing revert's banner, for the same headless display: a plain
    /// row button, so unlike the popover and the confirmation this one the display can actually
    /// show, but a driver verb still saves a click hunting for it across screenshots.
    func driverRestoreDemo() {
        guard isDemoConversation else { return }
        pressRestoreRevert()
    }

    /// Whether the open chat belongs to the demo world. The undo and restore drivers act on the
    /// server rather than drawing a synthetic state, so they refuse to touch a real machine's
    /// conversation even when a drive verb is typed against one by mistake.
    var isDemoConversation: Bool {
        entry?.profileID.hasPrefix(DemoWorld.profilePrefix) == true
    }

    /// A conversation that arrived with a brief and changed model part-way, and a composer holding
    /// a carry chip of its own, so the seam, the carried line and the chip can be photographed
    /// headlessly without moving a real chat between machines.
    func driverCarryDemo() {
        let now = Date()
        let brief = ConversationBrief(
            source: "Fix reconnect test",
            body: "User: why does the reconnect test flake?\nAssistant: It races the backoff timer.",
            kept: 6, total: 14, pictures: 0)
        func message(
            _ id: String, _ role: MessageRole, _ text: String, ago: TimeInterval,
            provider: String? = nil, model: String? = nil
        ) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .claudeCode,
                parts: [MessagePart(id: id + "-t", kind: .text(text))],
                createdAt: now.addingTimeInterval(-ago), providerID: provider, modelID: model)
        }
        models = [
            ModelInfo(id: "qwen-daily", name: "Qwen Daily", providerID: "llama"),
            ModelInfo(id: "deepseek-v4", name: "DeepSeek V4", providerID: "opencode"),
        ]
        let state = ConversationState(
            messages: [
                message(
                    "carry-u1", .user, brief.wrapped(with: "why does the reconnect test flake?"),
                    ago: 600),
                message(
                    "carry-a1", .assistant,
                    "It races the backoff timer: the test sleeps 200 ms, but the first retry lands at 180-260 ms with jitter on.",
                    ago: 580, provider: "opencode", model: "deepseek-v4"),
                message("carry-u2", .user, "try the fix with the fake clock", ago: 300),
                message(
                    "carry-a2", .assistant,
                    "Injected a test clock into the backoff and advanced it by exactly the first delay. The test now passes 50 of 50 runs.",
                    ago: 280, provider: "llama", model: "qwen-daily"),
            ], status: .idle, hasLoadedTranscript: true)
        carry = brief
        renderAttachments()
        reassert(state)
    }

    /// A conversation whose prompt carried a long log, folded under the words it was sent with, and
    /// a composer holding another paste as a chip beside half a sentence, so both faces of a fold can
    /// be photographed headlessly.
    func driverPasteDemo() {
        let now = Date()
        let log = (0..<46).map { index in
            "2026-11-11T12:04:\(String(format: "%02d", index)) worker-\(index % 4) ERROR bind 0.0.0.0:8080: address already in use"
        }.joined(separator: "\n")
        let trace = (["Traceback (most recent call last):"] + (0..<18).map {
            "  File \"/srv/app/server.py\", line \(120 + $0), in serve"
        }).joined(separator: "\n")
        func message(_ id: String, _ role: MessageRole, _ text: String, ago: TimeInterval) -> ChatMessage {
            ChatMessage(
                id: id, role: role, agentType: .claudeCode,
                parts: [MessagePart(id: id + "-t", kind: .text(text))],
                createdAt: now.addingTimeInterval(-ago))
        }
        let state = ConversationState(
            messages: [
                message(
                    "paste-u1", .user,
                    PasteFold.wrap(
                        "the workers keep dying on start, what is holding the port?",
                        pastes: [FoldedPaste(text: log)]), ago: 600),
                message(
                    "paste-a1", .assistant,
                    "Port 8080 is still held by the previous run: every worker fails the same bind within a second of starting. `ss -ltnp 'sport = :8080'` names the process, and stopping it lets the workers come up.",
                    ago: 580),
            ], status: .idle, hasLoadedTranscript: true)
        clearComposer()
        insertAtCaret("and this one after the restart?")
        addPaste(FoldedPaste(text: trace))
        reassert(state)
    }

    /// A turn stopped on a question, so the card can be driven and photographed headlessly. `several`
    /// asks for more than one answer; anything else is the plain pick-one.
    func driverQuestionDemo(_ mode: String) {
        if mode == "clean" { return driverCleanAskingDemo() }
        if mode == "grunt" { return driverGruntDemo() }
        if mode == "streamed" { return driverStreamedQuestionDemo() }
        let now = Date()
        let asked = ChatMessage(
            id: "demo-question-prompt", role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("Set up the pricing page A/B test."))],
            createdAt: now.addingTimeInterval(-40))
        let state = ConversationState(
            messages: [asked], status: .running, hasLoadedTranscript: true)
        let several = mode == "several"
        let questions = [
            QuestionRequest(
                id: "demo-question", sessionID: "demo-question",
                questions: [
                    QuestionRequest.Item(
                        question: several
                            ? "Which surfaces should the experiment run on? Pick every one that applies."
                            : "Which database should the notes live in?",
                        header: several ? "Target surfaces" : "Storage",
                        options: [
                            QuestionRequest.Option(
                                label: several ? "Web checkout" : "SQLite",
                                description: several
                                    ? "Highest traffic, fastest read on significance"
                                    : "One file, nothing to run"),
                            QuestionRequest.Option(
                                label: several ? "In-app paywall" : "Postgres",
                                description: several
                                    ? "Native sheet; needs an app release to change copy"
                                    : "A server to look after, and room to grow"),
                            QuestionRequest.Option(
                                label: several ? "Renewal reminder" : "Neither",
                                description: ""),
                        ], multiple: several, custom: true)
                ])
        ]
        reassert(state)
        Gtk.after(900) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                Gtk.removeChildren(of: self.pendingBox)
                for question in questions {
                    gtk_box_append(ptr(self.pendingBox), PendingCards.question(question, in: nil) { _ in })
                }
            }
        }
    }

    /// A reply written a few words at a time with a question landing just after its last words,
    /// the way an agent asks (the question as a tool call after the words): the card must wait for
    /// the writing to finish, or for words put down whole to settle, and then fall in.
    private func driverStreamedQuestionDemo() {
        let now = Date()
        let asked = ChatMessage(
            id: "demo-streamed-prompt", role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("Ship it."))],
            createdAt: now.addingTimeInterval(-20))
        let words =
            "All 214 tests green. The change is minimal and covered by a regression test. Before I open the pull request I want to check one thing with you, because the fix touches the retry policy that two other services read from the same config file, and changing its default would quietly change how they back off too. I can keep the new backoff local to this client or move the shared default."
        let ends = Array(stride(from: 40, to: words.count, by: 40)) + [words.count]
        let question = QuestionRequest(
            id: "demo-streamed-question", sessionID: "demo-streamed",
            questions: [
                QuestionRequest.Item(
                    question: "Where should the new backoff live?", header: "Backoff",
                    options: [
                        QuestionRequest.Option(label: "This client only", description: "Nothing else changes"),
                        QuestionRequest.Option(label: "Shared default", description: "Every service backs off the same way"),
                    ], multiple: false, custom: true)
            ])
        reassert(ConversationState(messages: [asked], status: .running, hasLoadedTranscript: true))
        for (index, end) in ends.enumerated() {
            let reply = ChatMessage(
                id: "demo-streamed-reply", role: .assistant, agentType: .claudeCode,
                parts: [MessagePart(id: "t", kind: .text(String(words.prefix(end))))], createdAt: now)
            let writing = ConversationState(
                messages: [asked, reply], status: .running, hasLoadedTranscript: true)
            let delay = UInt32(2600 + index * 70)
            Gtk.after(delay) { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.apply(state: writing, rows: self.rowBuilder.rows(state: writing))
                }
            }
            guard index == ends.count - 1 else { continue }
            let call = ToolCall(
                id: "demo-streamed-ask", name: "AskUserQuestion", status: .running,
                title: "Where should the new backoff live?")
            let askingReply = ChatMessage(
                id: "demo-streamed-reply", role: .assistant, agentType: .claudeCode,
                parts: reply.parts + [MessagePart(id: "ask", kind: .tool(call))], createdAt: now)
            var asking = ConversationState(
                messages: [asked, askingReply], status: .running, hasLoadedTranscript: true)
            asking.pendingQuestions = [question]
            let waiting = asking
            Gtk.after(delay + 60) { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    self.apply(state: waiting, rows: self.rowBuilder.rows(state: waiting))
                }
            }
        }
    }

    /// A finished reply that ends on questions, read at the Briefing stop, so the buttons Clean
    /// makes of them can be photographed headlessly: a yes or no, and a pick of long answers.
    private func driverCleanAskingDemo() {
        CleanSetting.update { $0.level = .briefing }
        let now = Date()
        let asked = ChatMessage(
            id: "demo-clean-prompt", role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("Why do my Steam games keep updating at night?"))],
            createdAt: now.addingTimeInterval(-60))
        let reply = ChatMessage(
            id: "demo-clean-answer", role: .assistant, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "a",
                    kind: .text(
                        "Steam schedules updates in the download window set under Downloads, which is 01:00 to 07:00 here, so every game with auto-update on wakes the disk at night.\n\nWant me to check which of your Steam games have auto-update disabled?\n\nShould the window move to the afternoon while the desktop is idle, or stay at night with bandwidth capped at 20 MB/s so the TV stream stays smooth?\n\nDisk: Did anything else change lately, like a new drive, a router or a Steam beta, or nothing at all?"
                    ))
            ],
            createdAt: now)
        reassert(ConversationState(messages: [asked, reply], status: .idle, hasLoadedTranscript: true))
    }

    /// Two replies read at Grunt, each ending on the mark that opens it, so the mark's target can be
    /// pressed and photographed.
    private func driverGruntDemo() {
        CleanSetting.update { $0.level = .grunt }
        rowBuilder.setCleanChat("demo-grunt")
        let now = Date()
        let replies = [
            "The notice is gone from the shared code, iPhone and iPad, Mac and Linux, and the change is committed but not pushed. The affected tests and all three app builds are running now. Once they pass, I'll push, install it on this machine and clean up.",
            "You're right, it was redundant: the notice is gone from iPhone, iPad, Mac and Linux, because the pill already shows the level.\n\n- **Behaviour:** a level picked mid-turn still reaches the running turn.\n- **Linux:** installed and restarted on this machine.\n- **Checks:** all the app builds and the affected tests passed.",
        ]
        let messages = replies.enumerated().flatMap { index, reply in
            [
                ChatMessage(
                    id: "demo-grunt-prompt-\(index)", role: .user, agentType: .claudeCode,
                    parts: [MessagePart(id: "t", kind: .text(index == 0 ? "Drop the notice." : "Is it done?"))],
                    createdAt: now.addingTimeInterval(Double(index * 20 - 60))),
                ChatMessage(
                    id: "demo-grunt-answer-\(index)", role: .assistant, agentType: .claudeCode,
                    parts: [MessagePart(id: "a", kind: .text(reply))],
                    createdAt: now.addingTimeInterval(Double(index * 20 - 50))),
            ]
        }
        let state = ConversationState(messages: messages, status: .idle, hasLoadedTranscript: true)
        lastState = state
        reassert(state)
    }

    /// A turn waiting on its provider between attempts, so the card and its countdown can be
    /// driven and photographed headlessly without an account that is actually rate-limited.
    /// `mode == "remedy"` adds the provider's own remedy and its link; anything else is the bare
    /// wait, which is the shape a client sees far more often.
    func driverRetryDemo(_ mode: String) {
        let now = Date()
        let asked = ChatMessage(
            id: "demo-retry-prompt", role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("Summarize the last ten commits."))],
            createdAt: now.addingTimeInterval(-40))
        var state = ConversationState(
            messages: [asked], status: .running, hasLoadedTranscript: true)
        let remedy: TurnRetry.Remedy? =
            mode == "remedy"
            ? TurnRetry.Remedy(
                title: "This plan is out of credit",
                message: "Add credit, or wait for the weekly reset.",
                label: "Open billing", link: "https://example.com/billing")
            : nil
        state.retry = TurnRetry(
            attempt: 3, reason: "The provider returned a 429 (rate limited).",
            nextAttemptAt: now.addingTimeInterval(75), remedy: remedy)
        reassert(state)
    }

    /// Applies a synthetic state again and again for a couple of seconds. The demo world's own
    /// sessions keep re-emitting their scripted state on a clock this pane is also subscribed to,
    /// which would overwrite the synthetic one within a frame or two, so a screenshot taken any
    /// time after the drive step would otherwise show something other than the card it drove.
    func reassert(_ state: ConversationState) {
        let rows = rowBuilder.rows(state: state)
        for delay: UInt32 in [0, 250, 500, 800, 1200, 1700, 2300] {
            Gtk.after(delay) { [weak self] in
                Gtk.onMain { [weak self] in self?.apply(state: state, rows: rows) }
            }
        }
    }

    static let tableDemoAnswer = """
            16 BSSIDs visible (5 distinct networks + a set of hidden-SSID radios), scanned on \
            `wlo1` (Intel AX200/210, `wlxac198e9d34d3`, currently **DOWN**, rfkill unblocked). \
            Sorted by signal.

            ## By network

            **Lord of the Pings** — Apple router (MAC `30:66:5E`), 3 bands + 4 hidden

            | Band | BSSID | Ch | Freq | Width | Rate | Sig | Security |
            |---|---|---|---|---|---|---|---|
            | 2.4 | `92:30:66:5E:BF:4D` | 6 | 2437 MHz | 20 | 130 Mb/s | 94 | WPA2+WPA3 (PSK+SAE) |
            | 6 | `96:30:66:5E:BF:4F` | 37 | 6135 MHz | 0 | 0 | 94 | WPA3 (SAE) |
            | 5 | `96:30:66:5E:BF:4E` | 128 | 5640 MHz | 80 | 1170 Mb/s | 92 | WPA2+WPA3 (PSK+SAE) |
            | 5 (hidden) | `8C:30:66:5E:BF:4E` | 128 | 5640 MHz | 80 | 1170 Mb/s | 94 | WPA2 (PSK) |
            | 5 (hidden) | `92:30:66:5E:BF:4E` | 128 | 5640 MHz | 80 | 1170 Mb/s | 94 | WPA2 (PSK) |
            | 6 (hidden) | `8C:30:66:5E:BF:4F` | 37 | 6135 MHz | 0 | 0 | 94 | WPA3 (SAE) |
            | 6 (hidden) | `92:30:66:5E:BF:4F` | 37 | 6135 MHz | 0 | 0 | 94 | WPA3 (SAE) |

            **DNA-WIFI-2E04** — DNA/Elisa router, 2 bands (BSSID pair `D8:33:B7:1E:2E:0x`)

            | Band | BSSID | Ch | Freq | Width | Rate | Sig | Sec |
            |---|---|---|---|---|---|---|---|
            | 2.4 | `D8:33:B7:1E:2E:08` | 11 | 2462 MHz | 20 | 540 Mb/s | 42 | WPA2+WPA3 |
            | 5 | `D8:33:B7:1E:2E:09` | 100 | 5500 MHz | 80 | 1170 Mb/s | 20 | WPA2+WPA3 |

            ## Radios

            | Interface | Driver | State |
            |---|---|---|
            | `wlo1` | iwlwifi | down |
            | `wlxac198e9d34d3` | rtl8xxxu | up |

            ## Notes

            - **Nearest / strongest**: "Lord of the Pings" (Apple, ~92–94/100) — almost certainly \
            your own network.
            - **6 GHz "0 Mbit/s / 0 MHz"**: normal — NM doesn't populate rate/width for 6 GHz in \
            this firmware path.
            """

    /// The answer that made the tables worth redesigning: eight sparse columns of readings, a
    /// column of addresses, a column of cipher suites long enough to fold, and a second table
    /// whose header is shorter than every cell under it.
    func driverTableDemo() {
        let now = Date()
        let asked = ChatMessage(
            id: "demo-table-prompt", role: .user, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "t",
                    kind: .text("List all wifi networks you can see. all the details about them as well."))
            ],
            createdAt: now.addingTimeInterval(-120))
        let answer = Self.tableDemoAnswer
        let reply = ChatMessage(
            id: "demo-table-answer", role: .assistant, agentType: .claudeCode,
            parts: [MessagePart(id: "a", kind: .text(answer))],
            createdAt: now)
        let state = ConversationState(
            messages: [asked, reply], status: .idle, hasLoadedTranscript: true)
        apply(state: state, rows: rowBuilder.rows(state: state))
    }

    /// A turn that drew the same two pictures again and again, for the feed and the viewer. The
    /// argument is a folder of files named as `PictureWorkDemo` reads them, with `open:` before it
    /// for a turn still at work.
    func driverPicturesDemo(_ argument: String) {
        let isOpen = argument.hasPrefix("open:")
        let folder = isOpen ? String(argument.dropFirst(5)) : argument
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
        let demo = PictureWorkDemo.conversation(
            names: names.filter { $0.hasSuffix(".png") }, in: folder, isOpen: isOpen)
        for staged in demo.staged {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: staged.source)) else { continue }
            ImageCache.save(data, for: staged.file)
            ImageCache.save(data, for: PictureSmall.copy(of: staged.file))
            ImageCache.save(data, for: PictureSmall.leadCopy(of: staged.file))
        }
        let state = ConversationState(
            messages: demo.messages, status: isOpen ? .running : .idle, hasLoadedTranscript: true)
        apply(state: state, rows: rowBuilder.rows(state: state))
    }

    /// A conversation of code blocks for the harness: a two-line command, a one-liner, a block
    /// long enough to fold, and a line wide enough to scroll sideways.
    /// A conversation made mostly of furniture — two tool calls, two pictures the agent made, a
    /// compaction seam, three more tool calls, a code block and three addresses — for the
    /// compact-chat measure: the demo chats are mostly words, and a density that only ever shows
    /// on words has not been tried. The argument is a comma-separated list of image files the two
    /// pictures are read from. `landing` swaps the story for the one the landing page tells: two
    /// pictures painted on the person's own machine, then the reconnect fix.
    func driverFurnitureDemo(_ argument: String, landing: Bool = false) {
        let now = Date()
        let asked = ChatMessage(
            id: "demo-furn-prompt", role: .user, agentType: .claudeCode,
            parts: [
                MessagePart(
                    id: "t",
                    kind: .text(
                        landing
                            ? "Paint two pictures for the release page on arch, then pin the jitter in the flaky reconnect test."
                            : "Render the Studio mocks so I can compare the painting and done states, then pin the jitter in the reconnect test."
                    ))
            ], createdAt: now.addingTimeInterval(-300))
        func tool(_ id: String, _ name: String, _ input: [String: JSONValue], _ title: String)
            -> MessagePart
        {
            MessagePart(
                id: id,
                kind: .tool(
                    ToolCall(
                        id: "call-\(id)", name: name, status: .completed, input: .object(input),
                        title: title)))
        }
        let paths = argument.split(separator: ",").map(String.init)
        var parts: [MessagePart] =
            landing
            ? [
                tool("b1", "Bash", ["command": .string("comfy-queue lighthouse.json aurora-cabin.json")], "Queue both renders on arch"),
                tool("b0", "Bash", ["command": .string("comfy-wait --collect")], "Wait for the renders and collect them"),
            ]
            : [
                tool("b1", "Bash", ["command": .string("python3 scripts/mock-comfyui.py")], "Start the mock"),
                tool("w1", "Write", ["file_path": .string("docs/studio-mocks/b-painting.png")], "Write b-painting.png"),
            ]
        for (index, path) in paths.prefix(30).enumerated() {
            let name = URL(fileURLWithPath: path).lastPathComponent
            let part = MessagePart(
                id: "pic\(index)",
                kind: .file(FileReference(path: path, mime: "image/png", filename: name)))
            parts.append(part)
            let key = "demo-furn-answer:pic\(index)"
            guard !context.pictures.has(key),
                let data = try? Data(contentsOf: URL(fileURLWithPath: path))
            else { continue }
            context.storePreview(of: data, original: FileReference(path: path), forKey: key)
        }
        let shown = paths.prefix(30).map { URL(fileURLWithPath: $0).lastPathComponent }
        if !shown.isEmpty {
            parts.append(
                MessagePart(
                    id: "shown", kind: .text("Here they are: \(shown.joined(separator: ", ")).")))
        }
        parts.append(
            MessagePart(
                id: "seam",
                kind: .compaction(
                    Compaction(
                        trigger: .manual, tokensBefore: 311_600, tokensAfter: 16_400, duration: 114,
                        preservedMessageCount: 9, summary: "The Studio mocks are written; the jitter test is next."
                    ))))
        parts += [
            tool("r1", "Read", ["file_path": .string("Sources/Pulse/ReconnectScheduler.swift")], "Read ReconnectScheduler.swift"),
            tool("e1", "Edit", ["file_path": .string("Tests/PulseTests/ReconnectTests.swift"), "old_string": .string("a"), "new_string": .string("b")], "Edit ReconnectTests.swift"),
            tool("b2", "Bash", ["command": .string("swift test --filter ReconnectTests")], "swift test --filter ReconnectTests"),
            MessagePart(
                id: "answer",
                kind: .text(
                    """
                    Found it. `ReconnectScheduler` applies ±40% jitter to the 400 ms base delay, so the worst case is 560 ms — past the test's 500 ms ceiling. Pin it in tests:

                    ```swift
                    protocol JitterSource: Sendable {
                        func factor(in range: ClosedRange<Double>) -> Double
                    }

                    struct FixedJitter: JitterSource {
                        let value: Double
                        func factor(in _: ClosedRange<Double>) -> Double { value }
                    }
                    ```

                    The suite now pins the factor to 1.0. The upstream discussion is at https://github.com/swiftlang/swift, the CI side in https://docs.github.com/en/actions/using-jobs/using-concurrency and the backoff rule in https://datatracker.ietf.org/doc/html/rfc6298.
                    """)),
        ]
        let reply = ChatMessage(
            id: "demo-furn-answer", role: .assistant, agentType: .claudeCode, parts: parts,
            createdAt: now)
        let state = ConversationState(
            messages: [asked, reply] + (landing ? landingFollowUp(after: now) : []),
            status: .idle, connection: landing ? .live : .connecting, hasLoadedTranscript: true)
        apply(state: state, rows: rowBuilder.rows(for: state.messages, turnOpen: false))
    }

    /// The second turn of the landing story: a question, a run of tools and a short answer, so the
    /// compact transcript is seen over more than one turn.
    func landingFollowUp(after now: Date) -> [ChatMessage] {
        func tool(_ id: String, _ name: String, _ input: [String: JSONValue], _ title: String)
            -> MessagePart
        {
            MessagePart(
                id: id,
                kind: .tool(
                    ToolCall(
                        id: "call-\(id)", name: name, status: .completed, input: .object(input),
                        title: title)))
        }
        let asked = ChatMessage(
            id: "demo-furn-prompt-2", role: .user, agentType: .claudeCode,
            parts: [MessagePart(id: "t", kind: .text("Run the whole suite once more, then tell me if the pictures need anything."))],
            createdAt: now.addingTimeInterval(60))
        let reply = ChatMessage(
            id: "demo-furn-answer-2", role: .assistant, agentType: .claudeCode,
            parts: [
                tool("b3", "Bash", ["command": .string("swift test")], "swift test"),
                tool("b4", "Bash", ["command": .string("swift test --filter ReconnectTests")], "swift test --filter ReconnectTests"),
                MessagePart(
                    id: "answer",
                    kind: .text(
                        "The suite is green and the reconnect test passed again with the jitter pinned. The two pictures stay on arch, so they are there to reuse for the release page.")),
            ], createdAt: now.addingTimeInterval(90))
        return [asked, reply]
    }
}
