import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// The chat list's row grammar, proved on real cells laid out at a sidebar's width: what makes
    /// an unread row findable, what a row says and when, and that nothing fights the title for
    /// its line.
    static func checkSidebarRows() throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: String) throws {
            guard holds else { throw SelfTestFailure("chat list case failed: \(words)") }
            checks += 1
        }
        for names in [
            ["Colosseum", "Journal", "Scheduled", "Masters"], ["Colosseum", "Dziennik", "Zaplanowane", "Mistrzowie"],
            ["Colosseum", "日誌", "予定", "マスター"],
        ] {
            for width in [240, 280, 400] as [CGFloat] {
                let tiles = names.map { SidebarPlaceTile(symbol: "clock", caption: $0) }
                let row = SidebarPlaceRow(tiles)
                row.frame = NSRect(x: 0, y: 0, width: (width - 16) * MacTheme.UIScale.factor, height: row.intrinsicContentSize.height)
                row.layoutSubtreeIfNeeded()
                try claim(
                    !tiles.contains { $0.isCut } && abs((tiles.last?.frame.maxX ?? 0) - row.bounds.width) < 0.5,
                    "the places' names stand whole in a sidebar of \(Int(width)): \(names)")
                try claim(
                    zip(tiles, tiles.dropFirst()).allSatisfy { $0.frame.maxX <= $1.frame.minX }, "no place lies over the next at \(Int(width))")
            }
        }
        let width: CGFloat = 320
        let said = "Uploaded 1.84 (222); App Store Connect reports it VALID, and the old review was left alone."

        func entry(
            _ id: String, title: String = "Quick Ask: fix input focus and visuals",
            active: Bool = false, said: String? = nil, worked: TimeInterval? = nil
        ) -> SessionEntry {
            SessionEntry(
                profileID: "probe", profileName: "macbook", host: "macbook",
                backendType: .claudeCode,
                session: AgentSession(
                    id: id, agentType: .claudeCode, title: title, directory: "/tmp/Tailscode",
                    createdAt: Date().addingTimeInterval(-900), updatedAt: Date().addingTimeInterval(-600),
                    isActive: active, model: "claude-opus-5", reasoningEffort: "ultracode",
                    lastWords: said, workedSeconds: worked))
        }
        func row(
            _ entry: SessionEntry, unread: Bool = false, pinned: Bool = false, saved: Bool = false,
            presence: SessionPresence = .unobserved
        ) -> SessionRowModel {
            SessionRowModel(
                entry: entry, unreachable: false, unread: unread, saved: saved, pinned: pinned,
                presence: presence)
        }
        func cell(
            _ model: SessionRowModel, under section: SessionSection? = .recent,
            wide width: CGFloat = width
        ) -> SidebarSessionCell {
            let cell = SidebarSessionCell()
            cell.frame = NSRect(x: 0, y: 0, width: width, height: 1)
            cell.configure(
                with: model, marked: false,
                dress: SidebarRowDress(
                    vocabulary: ChatListVocabulary(namesServer: true, namesBackend: false),
                    section: section, news: ChatRowNews.reading(for: model)))
            cell.frame.size.height = cell.neededHeight
            cell.layoutSubtreeIfNeeded()
            return cell
        }
        func weight(_ font: NSFont) -> Int { NSFontManager.shared.weight(of: font) }

        let read = cell(row(entry("read")))
        let unread = cell(row(entry("unread", said: said), unread: true))
        let mute = cell(row(entry("mute"), unread: true))
        let working = cell(row(entry("working", active: true), unread: true))
        let asking = cell(row(entry("asking"), presence: .awaitingApproval))
        let failed = cell(row(entry("failed"), unread: true, presence: .failed))

        try claim(
            weight(unread.reading.titleFont) > weight(read.reading.titleFont),
            "an unread title is set heavier than a read one")
        try claim(
            unread.reading.titleColor.alphaComponent == 1
                && read.reading.titleColor.alphaComponent < 1,
            "and a read title steps back while an unread one is at full strength")
        try claim(
            abs(read.reading.titleColor.alphaComponent - ChatRowInk.recededTitle) < 0.01,
            "by the one figure all three desks share")
        try claim(
            weight(asking.reading.titleFont) == weight(unread.reading.titleFont),
            "a row waiting on the person is pressed as hard as an unread one")
        try claim(
            weight(working.reading.titleFont) == weight(read.reading.titleFont)
                && working.reading.titleColor.alphaComponent == 1,
            "a row that is working is full strength without the weight")

        try claim(unread.reading.showsDot && !read.reading.showsDot, "the dot is on the unread row only")
        try claim(
            !read.reading.actsState && !read.reading.showsDot,
            "a read row at rest dozes and acts nothing out")
        try claim(
            unread.reading.dotFrame.maxX <= unread.reading.titleFrame.minX,
            "the dot stands in the state column, left of the title, not after it")
        try claim(
            working.reading.actsState && !working.reading.showsDot,
            "a state takes the column from the dot")
        try claim(failed.reading.actsState, "a failed row nobody has seen still acts its state out")

        let long = entry("long", title: "Nordic Languages on the Lock Screen for the version after 1.83")
        let underPinned = cell(row(long, pinned: true), under: .pinned)
        let underWorking = cell(row(entry("pinned-busy", active: true), pinned: true), under: .working)
        try claim(underPinned.reading.marks == 0, "a pinned row under PINNED does not say so again")
        try claim(underWorking.reading.marks == 1, "and wears its pin under any other heading")
        try claim(
            underPinned.reading.titleFrame.maxX >= width - 6,
            "a long title runs to the row's edge: nothing shares its line")
        let both = cell(row(long, pinned: true, saved: true), under: .working)
        try claim(
            both.reading.marks == 2 && both.reading.titleFrame.width > width * 0.6,
            "two marks cost the title a few points, never a third of its line")

        try claim(read.reading.news == nil, "a read row at rest has no news line")
        try claim(
            unread.reading.news?.string == said && unread.reading.newsLines == 2,
            "an unread finish quotes the answer, on up to two lines")
        try claim(
            mute.reading.news == nil && mute.reading.titleColor.alphaComponent == 1,
            "and says nothing where the server cannot quote it: the dot and the weight say unread")
        let failedInk = failed.reading.news.flatMap {
            $0.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        }
        try claim(failedInk == MacTheme.Color.danger, "a failure is said in the failure colour")
        try claim(
            unread.neededHeight > read.neededHeight + 12,
            "a row with news is taller, so height itself says there is something to read")
        try claim(
            abs(read.neededHeight - failed.neededHeight) > 8
                && unread.neededHeight >= failed.neededHeight,
            "one line of news adds one line, a quoted answer up to two")
        try claim(
            abs(read.neededHeight - mute.neededHeight) < 1,
            "an unread finish with nothing to quote stays two lines")

        let before = (unread.neededHeight, unread.reading.titleFrame)
        unread.setHovered(SidebarQuickState(pinned: false, saved: false, archived: false))
        unread.layoutSubtreeIfNeeded()
        try claim(
            abs(unread.neededHeight - before.0) < 0.5 && unread.reading.titleFrame == before.1,
            "a row never changes height under the pointer resting on it")
        unread.setHovered(nil)

        func chipInk(_ cell: SidebarSessionCell) -> CGFloat {
            let line = cell.reading.detail
            guard line.length > 0,
                let color = line.attribute(.foregroundColor, at: line.length - 1, effectiveRange: nil)
                    as? NSColor
            else { return 1 }
            return color.alphaComponent
        }
        try claim(
            chipInk(read) < chipInk(unread),
            "a read row's model chip steps back with it and an unread one keeps its hues")
        try claim(
            read.reading.detail.string.hasPrefix("Tailscode"),
            "the last line leads with the project, the model follows")

        let whole = read.reading.detail.string
        try claim(
            whole.hasSuffix("ultracode"),
            "with room to spare the last line says who, where and with what in full")
        try claim(
            read.reading.age == Localized.text("%@ ago", Elapsed.brief(600)),
            "a chat nobody counts says when it moved, as an age")
        let counted = cell(row(entry("counted", worked: 3_900)), wide: 480).reading
        try claim(
            counted.age == Elapsed.brief(3_900)
                && counted.detail.string.contains(Localized.text("%@ ago", Elapsed.brief(600))),
            "a counted one says how long its agent worked in the column, and when it moved beside where it is")
        func facts(_ line: String) -> [Substring] { line.split(whereSeparator: { " ·".contains($0) }) }
        var last = counted.detail.string
        for narrow in stride(from: CGFloat(300), through: 120, by: -20) {
            let said = cell(row(entry("fit-\(Int(narrow))", worked: 3_900)), wide: narrow).reading.detail.string
            try claim(
                said == last || (said.count < last.count && Set(facts(said)).isSubset(of: facts(last))),
                "a narrower row says a shorter line, never a different one (\(Int(narrow)) pt)")
            try claim(
                !said.hasSuffix("ultracod") && !said.contains("ultrac…"),
                "and gives up a whole fact rather than the end of a word")
            last = said
        }
        try claim(last == "Tailscode", "down to the project alone, which is what the chat is known by")

        read.isChosen = true
        try claim(
            read.reading.titleColor.alphaComponent == 1,
            "the row the selection is on is never the stepped-back ink")
        read.isChosen = false

        let heading = SidebarHeaderCell()
        heading.configure(heading: SectionHeading(section: .recent(.today), rows: 5, fresh: 2))
        try claim(
            heading.reading.count == nil && heading.reading.fresh == Localized.text("%@ new", "2"),
            "a heading says how many of its rows are new and not how many it has")
        heading.configure(heading: SectionHeading(section: .recent(.today), rows: 5, fresh: 0))
        try claim(
            heading.reading.count == nil && heading.reading.fresh == nil,
            "and says nothing when none are")
        heading.configure(heading: SectionHeading(section: .needsYou, rows: 2, fresh: 2))
        try claim(
            heading.reading.count == "2" && heading.reading.fresh == nil,
            "the fleet's two headings keep their totals")

        let first = row(entry("mark-1"))
        let second = row(entry("mark-2"))
        let list = SidebarViewController()
        list.rows = [
            .header(SectionHeading(section: .recent(.today), rows: 2, fresh: 0)),
            .session(first, marked: false, dress: .plain),
            .empty("between"),
            .session(second, marked: false, dress: .plain),
        ]
        list.visible = [.chat(first), .chat(second)]
        try claim(
            list.listedIndex(ofRow: 1) == 0 && list.listedIndex(ofRow: 3) == 1,
            "a press on a chat row marks that chat, not the one a heading's place away")
        try claim(
            list.listedIndex(ofRow: 0) == nil && list.listedIndex(ofRow: 2) == nil
                && list.listedIndex(ofRow: 9) == nil,
            "a heading, a sentence and a row past the end stand for no chat")

        let hours: [TimeInterval] = [0.1, 0.2, 0.3, 26, 27]
        let listed = hours.enumerated().map { index, age in
            SessionEntry(
                profileID: "probe", profileName: "macbook", host: "macbook",
                backendType: .claudeCode,
                session: AgentSession(
                    id: "press-\(index)", agentType: .claudeCode, title: "Press \(index)",
                    directory: "/tmp/Tailscode", createdAt: Date().addingTimeInterval(-age * 3600),
                    updatedAt: Date().addingTimeInterval(-age * 3600)))
        }
        let live = SidebarViewController()
        let stage = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 320, height: 900),
            styleMask: [.borderless], backing: .buffered, defer: false)
        stage.isReleasedWhenClosed = false
        stage.contentViewController = live
        stage.setFrame(NSRect(x: -30_000, y: -30_000, width: 320, height: 900), display: true)
        live.entries = listed
        live.render()
        live.tableView.layoutSubtreeIfNeeded()
        func press(_ id: String, _ modifiers: NSEvent.ModifierFlags) throws {
            guard let row = live.rowIndex(of: id) else {
                throw SelfTestFailure("chat list case failed: \(id) is not drawn")
            }
            let rect = live.tableView.rect(ofRow: row)
            let point = live.tableView.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseUp, .leftMouseDown] {
                guard
                    let event = NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: modifiers,
                        timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: stage.windowNumber, context: nil, eventNumber: 0,
                        clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0)
                else { continue }
                if type == .leftMouseUp {
                    NSApp.postEvent(event, atStart: true)
                } else {
                    live.tableView.mouseDown(with: event)
                }
            }
        }
        func held() -> [String] {
            live.markedModels.map(\.entry.session.id)
        }
        try claim(
            live.rows.contains { if case .header = $0 { return true } else { return false } },
            "the pressed list draws headings between its chats")
        live.open(listed[0], reveal: false)
        try press("press-3", .command)
        try claim(
            Set(held()) == ["press-0", "press-3"],
            "⌘-click holds the open chat and the one pressed, under a second heading: \(held())")
        try press("press-2", .command)
        try claim(
            Set(held()) == ["press-0", "press-2", "press-3"],
            "another ⌘-click adds exactly the row under the pointer: \(held())")
        try press("press-3", .command)
        try claim(
            Set(held()) == ["press-0", "press-2"], "⌘-click on a held row lets it go: \(held())")
        func plainPress(_ id: String) {
            guard let row = live.rowIndex(of: id) else { return }
            live.press(row: row, modifiers: [])
        }
        plainPress("press-1")
        try claim(held().isEmpty, "a plain click ends the marks: \(held())")
        try claim(
            live.selectedID == "press-1",
            "a plain click opens the row under the pointer: \(live.selectedID ?? "-")")
        try press("press-4", .shift)
        try claim(
            Set(held()) == ["press-1", "press-2", "press-3", "press-4"],
            "⇧-click holds the span from the open chat to the row pressed: \(held())")
        live.clearMarks()
        live.extendMarks(by: 1)
        live.extendMarks(by: 1)
        try claim(
            Set(held()) == ["press-1", "press-2", "press-3"],
            "⇧↓ twice grows the span two rows from the open chat: \(held())")
        live.extendMarks(by: -1)
        try claim(
            Set(held()) == ["press-1", "press-2"], "⇧↑ gives one back: \(held())")
        stage.orderOut(nil)

        let bar = SidebarBulkBar()
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: 300).isActive = true
        bar.render(
            count: 3,
            actions: [.resume, .status, .delete, .archive, .save, .markUnread])
        bar.layoutSubtreeIfNeeded()
        bar.frame.size = bar.fittingSize
        bar.layoutSubtreeIfNeeded()
        let verbs = Self.buttons(in: bar).filter { BulkChatAction(rawValue: $0.identifier?.rawValue ?? "") != nil }
        let frames = verbs.map { $0.convert($0.bounds, to: bar) }
        try claim(verbs.count == 6, "the bar offers every verb it was handed")
        try claim(
            verbs.last?.identifier?.rawValue == BulkChatAction.delete.rawValue,
            "delete stands last, away from the verbs a hand reaches for")
        try claim(
            zip(frames, frames.dropFirst()).allSatisfy { !$0.0.intersects($0.1) }
                && frames.allSatisfy { bar.bounds.contains($0) },
            "no verb covers another or leaves the bar")
        try claim(
            Set(frames.map { Int($0.width.rounded()) }).count == 1,
            "the verbs stand in even columns")
        if let out = ProcessInfo.processInfo.environment["TAILSCODE_SIDEBAR_OUT"] {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: bar.frame.size), styleMask: .borderless,
                backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: .darkAqua)
            window.contentView = bar
            bar.layoutSubtreeIfNeeded()
            bar.display()
            if let rep = bar.bitmapImageRepForCachingDisplay(in: bar.bounds) {
                bar.cacheDisplay(in: bar.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: out).appendingPathComponent("bulk-bar.png"))
            }
        }
        checks += try checkSpokenRow(cell: { cell(row(entry("spoken"), pinned: true), under: .pinned, wide: $0) })
        return checks
    }

    /// A row says the same sentence however narrow the list drew it, with the mark its heading
    /// already says, and hands a screen reader its verbs whether or not the pointer is offered them.
    private static func checkSpokenRow(cell: (CGFloat) -> SidebarSessionCell) throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: String) throws {
            guard holds else { throw SelfTestFailure("chat row spoken case failed: \(words)") }
            checks += 1
        }
        let wide = cell(420)
        let narrow = cell(150)
        let sentence = wide.accessibilityLabel() ?? ""
        try claim(sentence.hasPrefix("Quick Ask: fix input focus and visuals"), "the sentence leads with the title")
        try claim(
            sentence.contains(ChatRowInk.TitleMark.pinned.spoken),
            "a pinned chat under PINNED still says it is pinned")
        try claim(sentence.contains("Tailscode") && sentence.contains("macbook"), "it says the project and the machine")
        try claim(narrow.accessibilityLabel() == sentence, "a narrow row says what a wide one does")
        try claim(!sentence.contains(", 10m"), "the age is said in words, never the column's letters")
        var pressed: [SidebarQuickAction] = []
        narrow.onQuickAction = { action, _ in pressed.append(action) }
        narrow.verbState = { SidebarQuickState(pinned: true, saved: false, archived: false) }
        let actions = narrow.accessibilityCustomActions() ?? []
        try claim(
            actions.map(\.name) == [
                Localized.text("Unpin"), Localized.text("Save"), Localized.text("Archive"), Localized.text("More"),
            ],
            "the verbs are its actions, each named for the way it goes")
        _ = actions.first?.handler?()
        try claim(pressed == [.pin], "and an action runs the verb the pointer would")
        return checks
    }

    private static func buttons(in view: NSView) -> [NSButton] {
        view.subviews.flatMap { sub -> [NSButton] in
            (sub as? NSButton).map { [$0] } ?? buttons(in: sub)
        }
    }
}
