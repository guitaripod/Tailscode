import CAdw
import CGtkShim
import CodingAgentKit
import TailscodeCore

/// One run, drawn from its `DelegateRunReading`: the headline and its facts, the one thing that
/// matters now with exactly one primary action beside the rest, the patch's files, the ladder, what
/// the packet said, and one timeline. Every word is Core's; this composes widgets and hands presses
/// back.
enum DelegateRunView {
    static func make(
        reading: DelegateRunReading, board: DelegateBoard, facts: UnsafeMutablePointer<GtkWidget>,
        packetIsOpen: Bool, onPacket: @escaping @Sendable (Bool) -> Void,
        onAction: @escaping @Sendable (DelegateRunAction.Kind) -> Void,
        onFile: @escaping @Sendable (String) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 20)
        Gtk.margins(column, top: 4, bottom: 20, leading: 4, trailing: 4)
        gtk_box_append(ptr(column), header(reading, facts: facts))
        if let lead = reading.lead { gtk_box_append(ptr(column), leadCard(lead)) }
        if let actions = actions(reading, board: board, onAction: onAction) {
            gtk_box_append(ptr(column), actions)
        }
        if let title = reading.filesTitle, !reading.files.isEmpty {
            gtk_box_append(ptr(column), files(title: title, rows: reading.files, onFile: onFile))
        }
        if !reading.rail.isEmpty {
            let ladder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
            gtk_box_append(ptr(ladder), sectionLabel(DelegateComposerWords.ladderLabel))
            gtk_box_append(ptr(ladder), DelegateRailView.make(reading.rail))
            gtk_box_append(ptr(column), ladder)
        }
        if !reading.packet.isEmpty {
            gtk_box_append(ptr(column), packet(reading.packet, isOpen: packetIsOpen, onToggle: onPacket))
        }
        gtk_box_append(ptr(column), timeline(reading))
        return column
    }

    /// What was asked, folded to its title: the run is judged against it, and most looks at a run do
    /// not need it.
    private static func packet(
        _ facts: [DelegatePacketFact], isOpen: Bool, onToggle: @escaping @Sendable (Bool) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        Gtk.disclosure(
            header: sectionLabel(DelegateRunReading.packetTitle), expanded: isOpen, onToggle: { open, _ in onToggle(open) }
        ) {
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 12)
            Gtk.margins(column, top: 4, bottom: 4, leading: 18)
            for fact in facts {
                let pair = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
                gtk_box_append(ptr(pair), Gtk.label(fact.title, css: "dg-note", selectable: false))
                let text = Gtk.label(fact.text, css: fact.isCode ? "dg-packet-code" : "dg-lead-body", wrap: true, selectable: true)
                gtk_label_set_wrap_mode(op(text), PANGO_WRAP_WORD_CHAR)
                gtk_box_append(ptr(pair), text)
                gtk_box_append(ptr(column), pair)
            }
            return column
        }
    }

    private static func header(
        _ reading: DelegateRunReading, facts: UnsafeMutablePointer<GtkWidget>
    ) -> UnsafeMutablePointer<GtkWidget> {
        let block = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        let titleRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let title = Gtk.label(reading.headline, css: "dg-headline", wrap: true, selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(titleRow), title)
        if let badge = reading.badge {
            let pill = Gtk.label(badge, css: "pill", selectable: false)
            gtk_label_set_ellipsize(op(pill), PANGO_ELLIPSIZE_NONE)
            DelegateToneCSS.applyPill(pill, reading.tone)
            gtk_widget_set_valign(pill, GTK_ALIGN_START)
            gtk_box_append(ptr(titleRow), pill)
        }
        gtk_box_append(ptr(block), titleRow)
        gtk_box_append(ptr(block), facts)
        if let teaching = reading.teaching {
            gtk_box_append(ptr(block), Gtk.label(teaching, css: "row-title", wrap: true, selectable: false))
        }
        return block
    }

    static func leadCard(_ lead: DelegateRunReading.Lead) -> UnsafeMutablePointer<GtkWidget> {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        Gtk.addClass(card, "dg-lead")
        Gtk.addClass(card, leadClass(lead.tone))
        let top = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        let title = Gtk.label(lead.title, css: "dg-lead-title", selectable: false)
        gtk_widget_set_hexpand(title, 1)
        gtk_box_append(ptr(top), title)
        if let caption = lead.caption {
            let label = Gtk.label(caption, css: "dg-lead-caption", selectable: false)
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_END)
            gtk_box_append(ptr(top), label)
        }
        gtk_box_append(ptr(card), top)
        if let body = lead.body, !body.isEmpty {
            let label = Gtk.label(body, css: lead.bodyIsOutput ? "dg-lead-output" : "dg-lead-body", wrap: true, selectable: lead.bodyIsOutput)
            if lead.bodyIsOutput { gtk_label_set_wrap_mode(op(label), PANGO_WRAP_WORD_CHAR) }
            gtk_box_append(ptr(card), label)
        }
        return card
    }

    static func leadClass(_ tone: ActivityTone) -> String {
        switch tone {
        case .live: return "dg-lead-live"
        case .attention: return "dg-lead-attention"
        case .danger: return "dg-lead-danger"
        case .quiet: return "dg-lead-quiet"
        }
    }

    private static func actions(
        _ reading: DelegateRunReading, board: DelegateBoard,
        onAction: @escaping @Sendable (DelegateRunAction.Kind) -> Void
    ) -> UnsafeMutablePointer<GtkWidget>? {
        var buttons: [UnsafeMutablePointer<GtkWidget>] = []
        if let primary = reading.primary { buttons.append(button(primary, onAction: onAction)) }
        for action in reading.secondary { buttons.append(button(action, onAction: onAction)) }
        if !reading.replayTiers.isEmpty {
            let names = board.rail.reduce(into: [String: String]()) { $0[$1.tier] = $1.title }
            let tiers = reading.replayTiers
            buttons.append(
                Gtk.menuButton(DelegateRunReading.replayMenuTitle, css: ["flat", "dg-action"]) {
                    tiers.map { tier in
                        (names[tier] ?? tier, nil, { Gtk.onMain { onAction(.replay(tier: tier)) } } as @Sendable () -> Void)
                    }
                })
        }
        guard !buttons.isEmpty else { return nil }
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        for button in buttons { gtk_box_append(ptr(row), button) }
        return row
    }

    private static func button(
        _ action: DelegateRunAction, onAction: @escaping @Sendable (DelegateRunAction.Kind) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let css: [String]
        switch action.role {
        case .primary: css = ["suggested-action", "dg-action"]
        case .normal: css = ["dg-action"]
        case .destructive: css = ["flat", "dg-action", "dg-danger-text"]
        }
        let kind = action.kind
        let button = Gtk.button(action.title, css: css) { Gtk.onMain { onAction(kind) } }
        if let detail = action.detail { Tip.set(button, detail) }
        return button
    }

    private static func files(
        title: String, rows: [DelegateFileRow], onFile: @escaping @Sendable (String) -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_box_append(ptr(column), sectionLabel(title))
        for row in rows {
            let button = gtk_button_new()!
            Gtk.addClass(button, "flat")
            Gtk.addClass(button, "dg-file")
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            let names = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
            gtk_widget_set_hexpand(names, 1)
            gtk_box_append(ptr(names), Gtk.label(row.name, css: "dg-file-name", selectable: false))
            if !row.folder.isEmpty {
                let folder = Gtk.label(row.folder, css: "dg-file-folder", selectable: false)
                gtk_label_set_ellipsize(op(folder), PANGO_ELLIPSIZE_START)
                gtk_box_append(ptr(names), folder)
            }
            gtk_box_append(ptr(line), names)
            if let added = row.added, let removed = row.removed {
                if added > 0 { gtk_box_append(ptr(line), Gtk.label("+\(added)", css: "dg-added", selectable: false)) }
                if removed > 0 { gtk_box_append(ptr(line), Gtk.label("−\(removed)", css: "dg-removed", selectable: false)) }
            } else if let counts = row.counts {
                gtk_box_append(ptr(line), Gtk.label(counts, css: "dg-row-meta", selectable: false))
            }
            gtk_button_set_child(ptr(button), line)
            let path = row.path
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { Gtk.onMain { onFile(path) } }
            gtk_box_append(ptr(column), button)
        }
        return column
    }

    private static func timeline(_ reading: DelegateRunReading) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        gtk_box_append(ptr(column), sectionLabel(DelegateRunReading.timelineTitle))
        if reading.timeline.isEmpty {
            gtk_box_append(ptr(column), Gtk.label(Localized.text("Nothing yet."), css: "dg-note", selectable: false))
        }
        for line in reading.timeline {
            let label = Gtk.label(line.text, css: line.isProgress ? "dg-row-meta" : "dg-timeline-line", wrap: true, selectable: true)
            if line.isProgress {
                Gtk.margins(label, leading: 16)
            } else if line.tone != .quiet {
                DelegateToneCSS.apply(label, line.tone)
            }
            gtk_box_append(ptr(column), label)
            if let detail = line.detail, !detail.isEmpty {
                let tail = Gtk.label(detail, css: "dg-timeline-detail", wrap: true, selectable: true)
                gtk_label_set_wrap_mode(op(tail), PANGO_WRAP_WORD_CHAR)
                Gtk.margins(tail, top: 2, bottom: 4, leading: 16)
                gtk_box_append(ptr(column), tail)
            }
        }
        return column
    }

    static func sectionLabel(_ text: String) -> UnsafeMutablePointer<GtkWidget> {
        let label = Gtk.label(text.uppercased(), css: "dg-section", selectable: false)
        Gtk.margins(label, top: 2, bottom: 2)
        return label
    }
}

/// A run's ladder at the size of a row.
enum DelegatePips {
    /// The run's ladder at the size of a row: one pip per rung, lit where it passed or is working.
    static func make(_ states: [DelegateRungState]) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 3)
        gtk_widget_set_valign(row, GTK_ALIGN_CENTER)
        for state in states {
            let pip = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
            Gtk.addClass(pip, "dg-pip")
            switch state {
            case .current, .passed: Gtk.addClass(pip, "dg-pip-lit")
            case .failed: Gtk.addClass(pip, "dg-pip-failed")
            case .held: Gtk.addClass(pip, "dg-pip-held")
            case .belowStart, .beyondCeiling, .skipped: Gtk.addClass(pip, "dg-pip-off")
            case .pending: break
            }
            gtk_widget_set_valign(pip, GTK_ALIGN_CENTER)
            gtk_box_append(ptr(row), pip)
        }
        return row
    }
}
