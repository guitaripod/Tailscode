import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension MainWindow {
    /// What shipped that says the words, asked beside the every-conversation search and shown
    /// above it. The ledgers are held on this device, so these rows are there before the first
    /// server has answered the search under them; the person's own model, when one may be asked,
    /// then puts the commit they mean first.
    func runShippedSearch(_ query: String) {
        shippedTask?.cancel()
        shippedBoard = nil
        shippedOffer = nil
        shippedReading = nil
        shippedTask = Task {
            let sources = await Self.shippedSources()
            guard !Task.isCancelled else { return }
            let board = await ShippedDesk.shared.board(query: query, sources: sources)
            guard !Task.isCancelled else { return }
            let writer = board.rows.count > 1 ? ShippedDesk.shared.writer : nil
            Gtk.onMain { [weak self] in
                self?.showShipped(board, reading: writer.map { $0.label ?? $0.model })
            }
            if writer != nil {
                let ranked = await ShippedDesk.shared.ranked(board)
                guard !Task.isCancelled else { return }
                Gtk.onMain { [weak self] in self?.showShipped(ranked ?? board, reading: nil) }
                return
            }
            guard board.rows.count > 1, YourModelStore.current() == nil else { return }
            let profiles = await ServerDirectory.shared.profiles()
            let offer = await ShippedDesk.shared.offer(
                places: YourModelSurvey.places(
                    profiles: profiles, painting: ImageGenDoor.current().endpoint, thisDevice: true))
            guard !Task.isCancelled, let offer else { return }
            Gtk.onMain { [weak self] in
                guard let self, self.shippedBoard?.query == query else { return }
                self.shippedOffer = offer
                self.lastSidebar = nil
                self.renderSidebar()
            }
        }
    }

    static func shippedSources() async -> [ShippedSearch.Source] {
        var sources: [ShippedSearch.Source] = []
        for profile in await ServerDirectory.shared.profiles() {
            guard let backend = await ServerDirectory.shared.backend(for: profile) else { continue }
            sources.append(
                ShippedSearch.Source(
                    profileID: profile.id,
                    name: ServerLabel.display(name: profile.name, backend: profile.backend),
                    backend: backend))
        }
        return sources
    }

    func showShipped(_ board: ShippedDesk.Board, reading: String?) {
        guard searchRunning || searchBoard != nil else { return }
        shippedBoard = board
        shippedReading = reading
        lastSidebar = nil
        renderSidebar()
    }

    /// The Shipped section, leading the results. Absent while nothing is known and where no
    /// server can say what shipped; present and empty-handed it says nothing either, because the
    /// search under it is the one that owes an answer about absence.
    func renderShipped() {
        guard let board = shippedBoard, board.answers, !board.rows.isEmpty else { return }
        let shown = Array(board.rows.prefix(ShippedSearch.rowLimit))
        gtk_box_append(
            ptr(sidebarList),
            SidebarRow.shippedHeader(
                ShippedWords.header(count: shown.count, total: board.total, closest: board.closest),
                note: shippedNote(board)))
        if let offer = shippedOffer {
            gtk_box_append(
                ptr(sidebarList),
                SidebarRow.shippedOffer(
                    offer,
                    onAccept: { [weak self] in Gtk.onMain { [weak self] in self?.acceptShippedOffer(offer) } },
                    onDecline: { [weak self] in Gtk.onMain { [weak self] in self?.declineShippedOffer() } }))
        }
        let namesServer = Set(entries.map(\.profileID)).count > 1
        for row in shown {
            let profileID = row.profileID
            let sessionID = row.sessionID
            gtk_box_append(
                ptr(sidebarList),
                SidebarRow.shipped(row, namesServer: namesServer) { [weak self] in
                    Gtk.onMain { [weak self] in
                        self?.openSearchResult(profileID: profileID, sessionID: sessionID)
                    }
                })
        }
        if let caveat = board.caveat {
            gtk_box_append(ptr(sidebarList), SidebarRow.shippedNote(caveat))
        }
    }

    private func shippedNote(_ board: ShippedDesk.Board) -> String? {
        if let shippedReading { return ShippedWords.reading(shippedReading) }
        if case .ranked(let writer, let place) = board.ranking {
            return ShippedWords.ranked(by: writer, place: place)
        }
        return nil
    }

    /// Files the offered model as the person's and has it read the results that are already up.
    func acceptShippedOffer(_ candidate: YourModelCandidate) {
        guard let board = shippedBoard else { return }
        ShippedDesk.shared.accept(candidate)
        shippedOffer = nil
        showShipped(board, reading: candidate.label)
        shippedTask = Task {
            let ranked = await ShippedDesk.shared.ranked(board)
            guard !Task.isCancelled else { return }
            Gtk.onMain { [weak self] in self?.showShipped(ranked ?? board, reading: nil) }
        }
    }

    func declineShippedOffer() {
        ShippedSetting.declineOffer()
        shippedOffer = nil
        lastSidebar = nil
        renderSidebar()
    }

    /// Types into the search box for a drive verb and runs `then` once the box has told the
    /// list: the entry reports a change a moment after it happens, and a fixture set before that
    /// report would be taken for stale results and cleared.
    func driveSearchBox(_ words: String, then: @escaping @Sendable (MainWindow) -> Void) {
        gtk_editable_set_text(op(searchEntry), words)
        Gtk.after(400) { [weak self] in
            guard let self else { return }
            self.filter = words
            then(self)
        }
    }

    func leaveShippedSearch() {
        shippedTask?.cancel()
        shippedTask = nil
        shippedBoard = nil
        shippedOffer = nil
        shippedReading = nil
    }
}

extension SidebarRow {
    /// The heading over what shipped, with who read the rows when the person's model did.
    static func shippedHeader(_ title: String, note: String?) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let label = Gtk.label(title.uppercased(), css: "section-header", selectable: false)
        gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_NONE)
        gtk_box_append(ptr(row), label)
        if let note {
            let said = Gtk.label(note, css: "shipped-why", selectable: false)
            gtk_label_set_ellipsize(op(said), PANGO_ELLIPSIZE_END)
            gtk_label_set_xalign(op(said), 1)
            gtk_widget_set_hexpand(said, 1)
            gtk_widget_set_valign(said, GTK_ALIGN_CENTER)
            Gtk.margins(said, trailing: 8)
            Tip.set(said, note)
            gtk_box_append(ptr(row), said)
        }
        return row
    }

    /// One commit and the conversation that made it: what changed, how far it got, and under it
    /// where it happened. The model's sentence, when it wrote one, is the last line.
    static func shipped(
        _ result: ShippedSearch.Row, namesServer: Bool, onOpen: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        Gtk.addClass(button, "session-row")

        let title = Gtk.label(
            ShippedWords.label(result.commit.subject), css: "row-title", wrap: true,
            selectable: false)
        gtk_label_set_lines(op(title), 2)
        gtk_label_set_ellipsize(op(title), PANGO_ELLIPSIZE_END)
        gtk_widget_set_hexpand(title, 1)

        let facts = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        let reach = ShippedReach(result.commit)
        let pill = Gtk.label(reach.words, css: "pill", selectable: false)
        Gtk.addClass(pill, shippedPillClass(reach))
        gtk_label_set_ellipsize(op(pill), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_valign(pill, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(facts), pill)
        let detail = Gtk.label(
            ShippedWords.detail(result, namesServer: namesServer), css: "row-detail",
            selectable: false)
        gtk_widget_set_hexpand(detail, 1)
        gtk_box_append(ptr(facts), detail)

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 3)
        gtk_box_append(ptr(column), title)
        gtk_box_append(ptr(column), facts)
        if let why = result.why {
            gtk_box_append(ptr(column), Gtk.label(why, css: "shipped-why", wrap: true, selectable: false))
        }
        gtk_widget_set_hexpand(column, 1)

        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.margins(row, top: 6, bottom: 6, leading: 4, trailing: 4)
        gtk_box_append(ptr(row), column)
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_hexpand(button, 1)
        tailscode_set_accessible_label(button, ShippedWords.spoken(result, namesServer: namesServer))
        Tip.set(button, result.commit.short + "  " + result.commit.subject)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked", onOpen)
        return button
    }

    static func shippedPillClass(_ reach: ShippedReach) -> String {
        switch reach {
        case .released: return "pill-pinned"
        case .pushed, .kept: return "pill-offline"
        case .local: return "pill-needs"
        }
    }

    /// A model that is already running, offered once, above the rows it would read: the line says
    /// which and where, the two presses are yes and not now, and what would be sent is one hover
    /// away rather than a paragraph in the list.
    static func shippedOffer(
        _ candidate: YourModelCandidate, onAccept: @escaping @Sendable () -> Void,
        onDecline: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(column, "shipped-offer")
        Gtk.margins(column, top: 6, bottom: 8, leading: 8, trailing: 8)
        gtk_box_append(
            ptr(column),
            Gtk.label(ShippedWords.offer(candidate), css: "row-title", wrap: true, selectable: false))
        let buttons = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.margins(buttons, top: 2)
        let accept = Gtk.button(ShippedWords.offerAction, css: ["suggested-action"], onClick: onAccept)
        Tip.set(accept, ShippedWords.offerHint)
        gtk_box_append(ptr(buttons), accept)
        gtk_box_append(
            ptr(buttons), Gtk.button(ShippedWords.offerDismiss, css: ["flat", "dim"], onClick: onDecline))
        gtk_box_append(ptr(column), buttons)
        return column
    }

    static func shippedNote(_ text: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(text, css: "dim", wrap: true, selectable: false)
        Gtk.margins(label, top: 2, bottom: 6, leading: 12, trailing: 12)
        return label
    }
}
