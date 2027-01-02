import AppKit
import CodingAgentKit
import TailscodeCore

extension SelfTest {
    /// Every chat row in a live list is exactly as tall as what it says, however the list got
    /// there: news that comes and goes, rows that trade places, cells recycled by a scroll, a
    /// sidebar dragged narrower and back. A row that keeps a height it was given for other words
    /// is the crushed title or the hollow row a person sees while going through their chats.
    /// The four looks of the list, each on the chats the picker shows it with: no look cuts a word at
    /// any width a sidebar has, each is taller than the one before it, and the picker says so.
    static func checkChatLooks() throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: @autoclosure () -> String) throws {
            guard holds else { throw SelfTestFailure("chat list looks failed: \(words())") }
            checks += 1
        }
        for width: CGFloat in [200, 258, 340, 480] {
            var last: CGFloat = 0
            for preset in ChatRowPreset.allCases {
                var whole: CGFloat = 0
                for row in ChatLookPreview.rows() {
                    let cell = SidebarSessionCell()
                    cell.frame = NSRect(x: 0, y: 0, width: width, height: 1)
                    cell.configure(
                        with: row.model, marked: false,
                        dress: SidebarRowDress(
                            vocabulary: .full, section: row.section, news: row.news, preset: preset))
                    cell.frame.size.height = cell.neededHeight
                    cell.layoutSubtreeIfNeeded()
                    whole += cell.neededHeight
                    try claim(
                        cell.clippedWords.isEmpty,
                        "\(preset) at \(width) cuts \(cell.clippedWords) on “\(row.model.title)”")
                    try claim(
                        cell.reading.dotFrame.minY >= 0 && cell.reading.dotFrame.maxY <= cell.bounds.height + 1,
                        "\(preset) at \(width): the face \(cell.reading.dotFrame) stands inside \(cell.bounds)")
                }
                try claim(whole > last * 1.15, "\(preset) at \(width) is plainly taller than the look before it")
                last = whole
            }
        }
        let picker = ChatLookPicker()
        picker.frame = NSRect(x: 0, y: 0, width: 780, height: 280)
        picker.layoutSubtreeIfNeeded()
        let counts = picker.counts
        try claim(
            counts.count == 4 && zip(counts, counts.dropFirst()).allSatisfy { $0 > $1 } && counts[3] > 2,
            "the picker shows fewer chats at a time with each look: \(counts)")
        return checks
    }

    static func checkSidebarHeights() async throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: @autoclosure () -> String) throws {
            guard holds else { throw SelfTestFailure("chat list heights failed: \(words())") }
            checks += 1
        }
        let quotes = [
            "Done.",
            "Uploaded 1.84 (222); App Store Connect reports it VALID, and the old review was left alone.",
            "Fixed the crash on launch.",
            "The sidebar rows now measure themselves from what they say, so nothing is crushed or hollow when the list moves under them.",
        ]
        func probe(_ index: Int) -> SessionEntry {
            let agent: AgentType = index % 3 == 0 ? .openCode : .claudeCode
            let title = index % 4 == 0 ? "New conversation" : "Height probe \(index) with a longer title"
            let updated = Date().addingTimeInterval(-Double(index) * 1800)
            let model: String? = index % 2 == 0 ? "claude-opus-5" : nil
            let effort: String? = index % 2 == 0 ? "high" : nil
            let said: String? = index % 5 == 4 ? nil : quotes[index % quotes.count]
            let session = AgentSession(
                id: "height-\(index)", agentType: agent, title: title, directory: "/tmp/Tailscode",
                createdAt: updated.addingTimeInterval(-60), updatedAt: updated,
                model: model, reasoningEffort: effort, lastWords: said)
            return SessionEntry(
                profileID: "probe", profileName: "macbook", host: "macbook",
                backendType: agent, session: session)
        }
        let listed = (0..<36).map(probe)
        var presence: [String: SessionPresence] = [:]
        var asks: [String: ApprovalAsk] = [:]
        let live = SidebarViewController()
        live.presenceSource = { presence }
        live.askSource = { asks }
        let stage = NSWindow(
            contentRect: NSRect(x: -30_000, y: -30_000, width: 300, height: 520),
            styleMask: [.borderless], backing: .buffered, defer: false)
        stage.isReleasedWhenClosed = false
        stage.contentViewController = live
        stage.setFrame(NSRect(x: -30_000, y: -30_000, width: 300, height: 520), display: true)
        defer { stage.orderOut(nil) }
        live.entries = listed
        live.render()
        let table = live.tableView
        table.layoutSubtreeIfNeeded()
        let firstCell = (0..<live.rows.count).lazy.compactMap {
            table.view(atColumn: 0, row: $0, makeIfNecessary: false) as? SidebarSessionCell
        }.first
        try claim(
            firstCell.map { abs($0.frame.width - live.rowHeights.cellWidth(in: table)) < 0.5 } ?? false,
            "the list knows how far the table sets its cells in before the first one is laid out")

        func needed(_ model: SessionRowModel, marked: Bool, dress: SidebarRowDress, width: CGFloat) -> CGFloat {
            let probe = SidebarSessionCell()
            probe.frame = NSRect(x: 0, y: 0, width: width, height: 200)
            probe.configure(with: model, marked: marked, dress: dress)
            probe.layoutSubtreeIfNeeded()
            let words = [probe.reading.titleFrame, probe.reading.detailFrame]
            return (words.map(\.maxY).max() ?? 0) + SidebarRowMetrics.inset(dress.preset)
        }
        func audit(_ step: String) throws {
            table.layoutSubtreeIfNeeded()
            table.enclosingScrollView?.layoutSubtreeIfNeeded()
            let seen = table.rows(in: table.visibleRect)
            var audited = 0
            for index in seen.location..<(seen.location + seen.length) where index < live.rows.count {
                guard case .session(let model, let marked, let dress) = live.rows[index],
                    let cell = table.view(atColumn: 0, row: index, makeIfNecessary: false)
                        as? SidebarSessionCell
                else { continue }
                cell.layoutSubtreeIfNeeded()
                let height = cell.frame.height
                let want = needed(model, marked: marked, dress: dress, width: cell.frame.width)
                try claim(
                    abs(height - want) < 0.5,
                    "\(step): row \(index) “\(model.title)” is \(height)pt tall for \(want)pt of words")
                if let rowView = cell.superview as? NSTableRowView {
                    try claim(
                        abs(rowView.bounds.height - table.intercellSpacing.height - height) < 0.5,
                        "\(step): row \(index)’s cell \(cell.frame) fills its row \(rowView.bounds)")
                }
                let reading = cell.reading
                try claim(
                    cell.clippedWords.isEmpty,
                    "\(step): row \(index) “\(model.title)” cuts \(cell.clippedWords) at \(cell.bounds)")
                let title = reading.titleFrame
                try claim(
                    title.minY >= -0.5 && title.maxY <= cell.bounds.height + 0.5 && title.height > 8,
                    "\(step): row \(index)’s title stands inside its row: \(title) in \(cell.bounds)")
                try claim(
                    abs(reading.detailFrame.midY - reading.ageFrame.midY) < 3
                        && reading.detailFrame.minY >= -0.5
                        && reading.detailFrame.maxY <= cell.bounds.height + 0.5,
                    "\(step): row \(index)’s last line \(reading.detailFrame) and age \(reading.ageFrame) share a line inside \(cell.bounds)")
                audited += 1
            }
            try claim(audited > 3, "\(step): the list drew chat rows to audit (\(audited))")
        }
        func scroll(to row: Int) {
            table.scrollRowToVisible(min(row, live.rows.count - 1))
            table.layoutSubtreeIfNeeded()
        }

        try audit("first draw")
        scroll(to: live.rows.count - 1)
        try audit("scrolled to the end")
        scroll(to: 0)
        try audit("scrolled back")

        for (offset, entry) in listed.enumerated() where offset % 3 == 1 {
            presence[ChatSelection.key(entry)] = .running("Reading SidebarViewController+Render.swift")
        }
        live.render()
        try audit("turns started")

        for (offset, entry) in listed.enumerated() where offset % 3 == 1 {
            presence[ChatSelection.key(entry)] = .awaitingApproval
            asks[ChatSelection.key(entry)] = ApprovalAsk(
                lead: Localized.text("Wants to run"),
                object: offset % 2 == 0
                    ? "ls"
                    : "xcodebuild -project Tailscode.xcodeproj -scheme TailscodeMac -configuration Debug build")
        }
        live.render()
        try audit("turns asking")
        SelfTest.picture(MacShot.png(of: live.view, over: .windowBackgroundColor), named: "sidebar-asking")
        scroll(to: live.rows.count / 2)
        try audit("asking, scrolled")

        for (offset, entry) in listed.enumerated() where offset % 3 == 1 {
            asks[ChatSelection.key(entry)] = ApprovalAsk(
                lead: Localized.text("Wants to run"),
                object: offset % 2 == 1
                    ? "ls"
                    : "swift build -c release --product TailscodeLinux && scripts/install-linuxapp.sh --no-restart")
        }
        live.render()
        try audit("asks reworded in place")

        presence = [:]
        asks = [:]
        live.render()
        try audit("turns ended")
        scroll(to: 0)
        try audit("ended, back at the top")

        var narrow = stage.frame
        narrow.size.width = 230
        stage.setFrame(narrow, display: true)
        live.view.layoutSubtreeIfNeeded()
        try audit("sidebar narrowed")
        narrow.size.width = 420
        stage.setFrame(narrow, display: true)
        live.view.layoutSubtreeIfNeeded()
        try audit("sidebar widened")

        for step in 0..<6 {
            for (offset, entry) in listed.enumerated() where (offset + step) % 4 == 0 {
                presence[ChatSelection.key(entry)] = step % 2 == 0 ? .running(nil) : .failed
            }
            for (offset, entry) in listed.enumerated() where (offset + step) % 4 == 2 {
                presence[ChatSelection.key(entry)] = nil
            }
            live.render()
            scroll(to: (step * 7) % live.rows.count)
            try audit("churn \(step)")
        }

        presence = [:]
        var unread = Set(listed.map(\.session.id))
        func readings() -> SidebarViewController.StoreReadings {
            let held = unread
            return SidebarViewController.StoreReadings(
                savedChats: [], saved: [], pins: [], archived: [],
                unread: { id, _ in held.contains(id) })
        }
        func settle() async {
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(15))
                if !live.listingRenderArmed { break }
            }
            try? await Task.sleep(for: .milliseconds(60))
        }
        live.storeReadings = readings()
        live.render()
        scroll(to: 0)
        try audit("all unread")
        let walk = live.rows.compactMap { row -> String? in
            if case .session(let model, _, _) = row { return model.entry.session.id }
            return nil
        }
        for (step, id) in walk.prefix(14).enumerated() {
            live.selectedID = id
            unread.remove(id)
            live.storeReadings = readings()
            if step % 2 == 0 {
                live.render()
            } else {
                live.renderAway()
                await settle()
            }
            if let next = live.rowIndex(of: walk[min(step + 1, walk.count - 1)]) {
                live.hoveredRow = next
                (table.view(atColumn: 0, row: next, makeIfNecessary: false) as? SidebarSessionCell)?
                    .setHovered(SidebarQuickState(pinned: false, saved: false, archived: false))
            }
            if let row = live.rowIndex(of: id) { table.scrollRowToVisible(row) }
            try audit("went through chat \(step) (\(id))")
            if step == 5 {
                SelfTest.picture(MacShot.png(of: live.view, scale: stage.backingScaleFactor, over: .windowBackgroundColor), named: "sidebar-walk")
            }
        }
        for (step, id) in walk.prefix(10).enumerated() where step % 3 == 0 {
            unread.insert(id)
        }
        live.storeReadings = readings()
        live.noteListingMoved()
        await settle()
        try audit("answers landed in chats already read")
        return checks
    }
}
