import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension ChatPane {
    /// Watches the transcript for a pointer resting on a message, through one motion controller on
    /// the overlay the scroller sits in — never one per row — and floats `messageBar` there.
    func installMessageHover(on overlay: UnsafeMutablePointer<GtkWidget>) {
        hoverOverlay = overlay
        gtk_overlay_add_overlay(op(overlay), messageBar.widget)
        rails.install(on: overlay)
        messageBar.copy = { [weak self] id in self?.copyMessage(id) }
        messageBar.copyPlain = { [weak self] id in self?.copyPlainMessage(id) }
        messageBar.undo = { [weak self] id in self?.confirmUndo(messageID: id) }
        messageBar.branch = { [weak self] id in self?.tryWithAnotherModel(answerID: id) }
        Gtk.onPointer(
            overlay,
            move: { [weak self] x, y in
                guard let self else { return }
                self.hoverPointer = (x, y)
                self.evaluateHover()
            },
            leave: { [weak self] in
                guard let self else { return }
                self.hoverPointer = nil
                self.rails.pointerLeft()
                self.messageBar.scheduleHide()
            })
    }

    /// A press on the transcript is a click or the start of a selection, and the plate has no
    /// business over either.
    func messageHoverPressed() {
        messageBar.dismiss()
    }

    /// A reader scrolling takes the plate down for as long as the wheel turns, and it comes back
    /// on whatever is then under the pointer once the page has been still for a moment.
    func messageHoverScrolled() {
        guard hoverPointer != nil else { return }
        messageBar.dismiss()
        rails.dismiss()
        quietHover()
    }

    /// Looks again at what is under the pointer once the page has been still for a moment: after a
    /// scroll, and after a press, which took the plate down over a pointer that may not move again.
    func quietHover() {
        guard hoverPointer != nil else { return }
        hoverHeldOff = true
        hoverQuietToken &+= 1
        let token = hoverQuietToken
        Gtk.after(Self.hoverQuiet) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, self.hoverQuietToken == token else { return }
                self.hoverHeldOff = false
                self.hoverDirty = true
                self.evaluateHover()
            }
        }
    }

    /// Rows arrived or moved under a pointer that may be standing still: look again, at most
    /// every `hoverRefreshEvery`, so a turn writing forty tokens a second costs one lookup an
    /// interval and nothing at all while the pointer is elsewhere.
    func scheduleHoverRefresh() {
        hoverDirty = true
        guard hoverPointer != nil, !hoverRefreshQueued else { return }
        hoverRefreshQueued = true
        Gtk.after(Self.hoverRefreshEvery) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.hoverRefreshQueued = false
                self.evaluateHover()
            }
        }
    }

    private static let hoverQuiet: UInt32 = 160
    private static let hoverRefreshEvery: UInt32 = 80

    private func evaluateHover() {
        guard let point = hoverPointer, let overlay = hoverOverlay, !hoverHeldOff else { return }
        guard !pointerHeld else { return }
        if rails.pointerMoved(x: point.x, y: point.y) {
            messageBar.scheduleHide()
            return
        }
        if messageBar.contains(x: point.x, y: point.y, in: overlay) {
            messageBar.cancelHide()
            return
        }
        guard let hit = messageHit(atOverlayX: point.x, y: point.y, in: overlay) else {
            messageBar.scheduleHide()
            return
        }
        let verbs: MessageHover.Verbs
        let branch: Bool
        if let held = hoverVerbs, held.id == hit.owner, !hoverDirty {
            verbs = held.verbs
            branch = held.branch
        } else {
            guard let message = lastState?.messages.last(where: { $0.id == hit.owner }) else {
                messageBar.scheduleHide()
                return
            }
            verbs = MessageHover.verbs(
                for: message, isPrompt: message.role == .user,
                canRevert: lastState?.canRevert == true)
            branch = offersBranch(message, in: lastState?.messages ?? [])
            hoverVerbs = (hit.owner, verbs, branch)
            hoverDirty = false
        }
        messageBar.present(
            messageID: hit.owner, verbs: verbs, branch: branch, right: hit.right, top: hit.top,
            ceiling: 2)
    }

    /// The message under a point on the overlay, with the corner its plate hangs from. Nothing
    /// when the pointer is over a button of the row's own (a code block's copy), in the room
    /// between messages, or over a row that is the agent working rather than a message.
    private func messageHit(
        atOverlayX x: Double, y: Double, in overlay: UnsafeMutablePointer<GtkWidget>
    ) -> (owner: String, right: Double, top: Double)? {
        guard !placeholderShown, !renderedRows.isEmpty, renderedRows.count == rowWidgets.count
        else { return nil }
        let bounds: (Int) -> (y: Double, height: Double, right: Double)? = { [rowWidgets] index in
            guard let raw = UnsafeMutableRawPointer(bitPattern: rowWidgets[index]),
                let box = Gtk.bounds(of: ptr(raw), in: overlay)
            else { return nil }
            return (box.y, box.height, box.x + box.width)
        }
        let rows = renderedRows
        let hit = PointerRows.message(
            atY: y, count: rows.count,
            span: { index in bounds(index).map { $0.y...($0.y + $0.height) } },
            owner: { hoverOwner(of: rows[$0]) })
        guard let hit, let first = bounds(hit.rows.lowerBound),
            !pointerIsOverButton(x: x, y: y, in: overlay)
        else { return nil }
        return (hit.owner, first.right - 6, first.y)
    }

    /// Which message a row draws the words of. An answer's rows are keyed by the message and the
    /// part they came from, so the message is the one whose id leads the key; the lookup is
    /// remembered by key because the same few rows are asked about on every move.
    private func hoverOwner(of row: TranscriptRow) -> String? {
        switch row.kind {
        case .userText(_, let messageID), .pastedText(_, let messageID): return messageID
        case .file(_, let mine): return mine ? messageID(leading: row.key) : nil
        case .agentProse, .codeBlock, .table, .tableDraft: return messageID(leading: row.key)
        default: return nil
        }
    }

    private func messageID(leading key: String) -> String? {
        if let known = hoverOwners[key] { return known }
        guard let id = lastState?.messages.last(where: { key.hasPrefix($0.id + ":") })?.id
        else { return nil }
        if hoverOwners.count > 512 { hoverOwners.removeAll(keepingCapacity: true) }
        hoverOwners[key] = id
        return id
    }

    /// A button inside a row — a code block's copy, a table's — keeps the pointer to itself.
    private func pointerIsOverButton(
        x: Double, y: Double, in overlay: UnsafeMutablePointer<GtkWidget>
    ) -> Bool {
        var current = gtk_widget_pick(overlay, x, y, GTK_PICK_DEFAULT)
        while let widget = current, widget != overlay {
            let instance = UnsafeMutableRawPointer(widget).assumingMemoryBound(
                to: GTypeInstance.self)
            if g_type_check_instance_is_a(instance, gtk_button_get_type()) != 0 { return true }
            current = gtk_widget_get_parent(widget)
        }
        return false
    }

    /// The messages in sight that answer no secondary click, for a hand on the keys: pressing one's
    /// letters opens what a pointer resting on it is offered.
    func answersInSight(on native: UnsafeMutablePointer<GtkWidget>) -> [KeyTarget] {
        guard !placeholderShown, renderedRows.count == rowWidgets.count else { return [] }
        var taken: Set<String> = []
        return zip(renderedRows, rowWidgets).compactMap { row, bits in
            guard let raw = UnsafeMutableRawPointer(bitPattern: bits), tailscode_key_has_menu(ptr(raw)) == 0,
                let frame = KeyTarget.shown(ptr(raw), on: native), let owner = hoverOwner(of: row),
                taken.insert(owner).inserted
            else { return nil }
            return KeyTarget(
                widget: Gtk.WeakWidget(ptr(raw)), deed: TAILSCODE_KEY_MENU, frame: frame,
                run: { [weak self] in self?.presentAnswerMenu(owner, over: ptr(raw)) })
        }
    }

    private func presentAnswerMenu(_ id: String, over row: UnsafeMutablePointer<GtkWidget>) {
        guard let message = lastState?.messages.last(where: { $0.id == id }) else { return }
        let verbs = MessageHover.verbs(
            for: message, isPrompt: message.role == .user, canRevert: lastState?.canRevert == true)
        var rows: [(title: String, detail: String?, action: @Sendable () -> Void)] = []
        if verbs.copy {
            rows.append((Localized.text("Copy"), nil, { [weak self] in Gtk.onMain { [weak self] in self?.copyMessage(id) } }))
        }
        if verbs.plain {
            rows.append((PlainReading.title, nil, { [weak self] in Gtk.onMain { [weak self] in self?.copyPlainMessage(id) } }))
        }
        if offersBranch(message, in: lastState?.messages ?? []) {
            rows.append(
                (Localized.text("Try with another model…"), nil,
                 { [weak self] in Gtk.onMain { [weak self] in self?.tryWithAnotherModel(answerID: id) } }))
        }
        Gtk.contextMenu(on: row, x: 12, y: 12, rows: rows)
    }

    private func copyPlainMessage(_ id: String) {
        guard let message = lastState?.messages.first(where: { $0.id == id }) else { return }
        Gtk.copyToClipboard(PlainReading.words(of: message))
        host?.toast(Localized.text("Copied"))
    }

    private func copyMessage(_ id: String) {
        guard let message = lastState?.messages.first(where: { $0.id == id }) else { return }
        let words = MessageHover.words(of: message)
        Gtk.copyToClipboard(
            message.role == .user ? PasteFold.plain(TranscriptRow.typedWords(words)) : words)
        host?.toast(Localized.text("Copied"))
    }
}
