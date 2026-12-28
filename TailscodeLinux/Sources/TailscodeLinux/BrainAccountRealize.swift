import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension BrainAccount {
    /// The range of entries within `overscan` points of the viewport on either side.
    func span(overscan: Double) -> Range<Int> {
        guard !entries.isEmpty, offsets.count == entries.count else { return 0..<0 }
        let top = scroll - overscan
        let bottom = scroll + viewHeight + overscan
        var low = 0
        var high = entries.count
        while low < high {
            let mid = (low + high) / 2
            let end = offsets[mid] + (heights[entries[mid].id] ?? estimate(entries[mid]))
            if end < top { low = mid + 1 } else { high = mid }
        }
        var upper = low
        while upper < entries.count, offsets[upper] <= bottom { upper += 1 }
        return low..<max(low, upper)
    }

    private var overscan: Double { max(480, viewHeight * 0.8) }

    /// The range of entries within a screen of the viewport on either side: the items that are
    /// made.
    func wanted() -> Range<Int> { span(overscan: overscan) }

    /// The items that are kept once they are made: the wanted ones and a screen and a half past
    /// them. A story is read back and forth, and an item let go at the edge of what is wanted was
    /// made again a moment later, a few milliseconds of the main loop and a pass of the window's
    /// layout each time it came back.
    func kept() -> Range<Int> { span(overscan: overscan + max(720, viewHeight * 1.5)) }

    func needsRealizeNow() -> Bool {
        guard viewHeight > 0 else { return false }
        for index in wanted() where cells[entries[index].id] == nil { return true }
        let keep = kept()
        for id in cells.keys {
            guard let at = entryIndex[id], keep.contains(at) else { return true }
        }
        return false
    }

    /// The next few items of a story that is being made a few at a time.
    func continueRealize() {
        guard pendingRealize else { return }
        pendingRealize = false
        realize()
    }

    /// Every item the story still wants, when the move that was making them a few at a time ends.
    func finishRealize() {
        makeCap = nil
        guard pendingRealize else { return }
        pendingRealize = false
        realize()
    }

    func scheduleRealize() {
        guard !realizeScheduled, !disposed else { return }
        realizeScheduled = true
        Gtk.onMain { [weak self] in
            guard let self, !self.disposed else { return }
            self.realizeScheduled = false
            self.realize()
        }
    }

    /// Makes the items near the viewport and lets go of the rest, then lays out once more.
    func realize() {
        guard !disposed, viewHeight > 0, boxWidth > 0 else { return }
        let begun = DispatchTime.now().uptimeNanoseconds
        defer { realizeNanoseconds += DispatchTime.now().uptimeNanoseconds - begun }
        realizeCount += 1
        if offsets.count != entries.count { recomputeOffsets() }
        let range = wanted()
        let keep = kept()
        for id in Array(cells.keys) {
            guard let at = entryIndex[id], keep.contains(at) else {
                drop(id)
                continue
            }
        }
        var made = 0
        var capped = false
        for index in range {
            let entry = entries[index]
            let key = cellKey(entry)
            if let held = cells[entry.id] {
                if held.key == key, !held.stale { continue }
                if !held.stale { handOver(held) }
                drop(entry.id)
            }
            if let cap = makeCap, made >= cap {
                capped = true
                letGoOfHanded()
                break
            }
            make(entry, key: key)
            letGoOfHanded()
            made += 1
        }
        pendingRealize = capped
        syncHeights()
        clampScroll()
        if !capped, needsRealizeNow() { scheduleRealize() }
        tailscode_brain_row_invalidate(story)
        tailscode_brain_row_invalidate(root)
    }

    /// Takes the open cards off an item that is about to be made again, so a card is not made anew
    /// because the one beside it was pressed.
    private func handOver(_ cell: AccountCell) {
        for held in cell.pages {
            guard let parent = gtk_widget_get_parent(held.page.root) else { continue }
            releaseFocus(in: held.page.root)
            g_object_ref(UnsafeMutableRawPointer(held.page.root))
            gtk_box_remove(ptr(parent), held.page.root)
            handed.append(held)
        }
    }

    /// Lets go of the cards the new item had no use for.
    private func letGoOfHanded() {
        for held in handed { g_object_unref(UnsafeMutableRawPointer(held.page.root)) }
        handed = []
    }

    func make(_ entry: AccountEntry, key: String) {
        buildCount += 1
        let cell = buildCell(entry, key: key)
        cells[entry.id] = cell
        tailscode_brain_row_add(story, cell.widget)
    }

    /// Takes an item off the story. The keyboard is moved to the story itself first, so no widget
    /// that has focus is ever unparented.
    func drop(_ id: String) {
        guard let cell = cells.removeValue(forKey: id) else { return }
        releaseFocus(in: cell.widget)
        cell.teardown()
        tailscode_brain_row_remove(story, cell.widget)
    }

    func releaseFocus(in widget: UnsafeMutablePointer<GtkWidget>) {
        guard let window = gtk_widget_get_root(story),
            let focused = gtk_root_get_focus(OpaquePointer(UnsafeMutableRawPointer(window)))
        else { return }
        guard focused == widget || gtk_widget_is_ancestor(focused, widget) != 0 else { return }
        gtk_widget_grab_focus(story)
    }

    func teardown() {
        disposed = true
        if let gistObserver { NotificationCenter.default.removeObserver(gistObserver) }
        gistObserver = nil
        for id in Array(cells.keys) {
            cells[id]?.teardown()
            cells[id] = nil
        }
    }

    /// The model changed: a step arrived, a status moved, a filter was set, the cursor or the hover
    /// went elsewhere. The account is read again, and what is on screen is brought to it.
    func refresh(immediate: Bool = false) {
        guard !disposed else { return }
        let begun = DispatchTime.now().uptimeNanoseconds
        defer {
            refreshNanoseconds += DispatchTime.now().uptimeNanoseconds - begun
            refreshes += 1
        }
        let now = BrainClock.now
        if !immediate, now - lastRefresh < 0.06 {
            guard !refreshPending else { return }
            refreshPending = true
            Gtk.after(60) { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, !self.disposed else { return }
                    self.refreshPending = false
                    self.refresh(immediate: true)
                }
            }
            return
        }
        lastRefresh = now
        let model = owner.model
        let list = model.browseState.list
        let whole = model.account(
            answer: owner.row.answer.isEmpty ? nil : owner.row.answer, prompt: owner.row.prompt)
        fullAccount = whole
        gistWant()
        let next = gistScope.map { whole.scoped(to: $0) } ?? whole
        let stamp = ReadStamp(
            reads: model.accountReads, filter: list.filter, total: list.total, visible: list.visibleCount,
            following: list.isFollowing, outcome: model.turn.outcome, answer: owner.row.answer.utf8.count,
            scope: gistScope)
        guard stamp != readStamp || entries.isEmpty else {
            followCursor()
            clampScroll()
            scheduleRealize()
            owner.listAnimationChanged()
            return
        }
        readStamp = stamp
        account = next
        let made = AccountEntries.make(model: model, account: next, list: list)
        let live = model.turn.outcome == .running
        let fresh = made.filter { !knownIDs.contains($0.id) }
        if seeded, live, list.isFollowing, !BrainBudget.reduceMotion {
            for entry in fresh {
                arrivals[entry.id] = now
                if entry.isSaid { justNow[entry.id] = now }
            }
        }
        knownIDs.formUnion(made.map(\.id))
        seeded = true
        entries = made
        entryIndex = Dictionary(uniqueKeysWithValues: made.enumerated().map { ($1.id, $0) })
        heights = heights.filter { entryIndex[$0.key] != nil }
        workStamps = [:]
        for entry in made {
            guard case .work(let work) = entry.kind else { continue }
            var hasher = Hasher()
            for id in work.stepIDs {
                guard let step = model.step(id: id) else { continue }
                hasher.combine(id)
                hasher.combine(step.status)
                hasher.combine(step.outputLines.count)
                hasher.combine(step.call?.call.output?.utf8.count ?? 0)
            }
            workStamps[entry.id] = hasher.finalize()
        }
        recomputeOffsets()
        refreshChrome()
        followCursor()
        followNewest()
        clampScroll()
        scheduleRealize()
        tailscode_brain_row_invalidate(root)
        tailscode_brain_row_invalidate(story)
        gtk_widget_queue_draw(scrollbar)
        owner.listAnimationChanged()
    }

    /// While a turn runs and the reader has not scrolled away, the account sits at its newest item.
    func followNewest() {
        let model = owner.model
        guard model.turn.outcome == .running, model.stepList.isFollowing else { return }
        pendingReveal = nil
        target = maxScroll
        if BrainBudget.reduceMotion || (scroll == 0 && target > viewHeight * 3) { scroll = target }
    }

    /// A cursor that moved from somewhere else (a row, a node, a key) brings its item into view:
    /// aligned to the note that came before the work, so what it said is read with what it did.
    /// The work line it is in opens for it, and stays open when it moves on.
    func followCursor() {
        let cursor = owner.model.pinnedStep
        defer { lastCursor = cursor }
        guard cursor != lastCursor else { return }
        if let cursor, suppressReveal == cursor {
            suppressReveal = nil
            return
        }
        let item = cursor.flatMap { account.item(containing: $0) }
        let line = item.flatMap { found in entryIndex[found.id].flatMap { entries[$0].isWork ? found.id : nil } }
        folds.visit(step: cursor, line: line)
        if let cursor { revealStep(cursor) }
    }

    func revealStep(_ stepID: String) {
        guard let item = account.item(containing: stepID), var at = entryIndex[item.id] else {
            return
        }
        if entries[at].isWork, at > 0, entries[at - 1].isSaid { at -= 1 }
        pendingReveal = (entries[at].id, 8)
        target = min(max(offsets[at] - 8, 0), maxScroll)
        if BrainBudget.reduceMotion { scroll = target }
        owner.listAnimationChanged()
    }
}
