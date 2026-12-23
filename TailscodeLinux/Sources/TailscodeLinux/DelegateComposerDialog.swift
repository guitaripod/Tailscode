import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A packet, written rather than dictated — the same standard `ForgeSetupWindow` holds pointing at
/// a renderer: a modal transient over the board, held to as long as it is open and let go of on
/// `destroy`. It asks first for what only the person knows — the goal, the repository (picked from
/// where this machine's chats and runs work), the paths — and folds everything the class already
/// decides into one Plan line that opens on demand. `DelegateDraft` decides every word and every
/// rule; this only composes the widgets.
final class DelegateComposerDialog: @unchecked Sendable {
    nonisolated(unsafe) private static var open: DelegateComposerDialog?

    /// `isHandedOver` says that the goal was written in a chat's box, which has let go of it by now, so
    /// closing the window would lose it even as it came.
    static func present(
        parent: UnsafeMutablePointer<GtkWidget>?, board: DelegateBoard, draft seed: DelegateDraft? = nil,
        isHandedOver: Bool = false, repoChoices: [DelegateRepoChoice] = [],
        onSend: @escaping @Sendable (DelegateDraft) -> Void
    ) {
        if let open {
            gtk_window_present(ptr(open.window))
            return
        }
        open = DelegateComposerDialog(
            parent: parent, board: board, seed: seed, isHandedOver: isHandedOver, repoChoices: repoChoices, onSend: onSend)
    }

    private let window = gtk_window_new()!
    private let onSend: @Sendable (DelegateDraft) -> Void
    private var draft: DelegateDraft
    private let classes: [String]
    private let board: DelegateBoard
    private let repoChoices: [DelegateRepoChoice]
    private let planSummaryLabel = Gtk.label("", css: "dg-facts", selectable: false)
    private let reviewSwitch = gtk_switch_new()!
    private let legendLabel = Gtk.label("", css: "row-detail", wrap: true, selectable: false)
    private var noteLabels: [String: UnsafeMutablePointer<GtkWidget>] = [:]

    private let classDropdown: UnsafeMutablePointer<GtkWidget>
    private let goalView = gtk_text_view_new()!
    private let repoEntry = gtk_entry_new()!
    private let pathsView = gtk_text_view_new()!
    private let verifyEntry = gtk_entry_new()!
    private let suggestionRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
    private let readEntry = gtk_entry_new()!
    private let notesView = gtk_text_view_new()!
    private let ladderStartRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let ladderCeilingRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let modeRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let effortRow = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 0)
    private let statusHeader = Gtk.label(DelegateComposerWords.cautionsTitle.uppercased(), css: "dg-section", selectable: false)
    private let problemsLabel = Gtk.label("", css: "row-detail", wrap: true, selectable: false)
    private let cautionsLabel = Gtk.label("", css: "row-detail", wrap: true, selectable: false)
    private let sendButton = gtk_button_new_with_label(DelegateComposerWords.sendTitle)!

    private init(
        parent: UnsafeMutablePointer<GtkWidget>?, board: DelegateBoard, seed: DelegateDraft?, isHandedOver: Bool,
        repoChoices: [DelegateRepoChoice], onSend: @escaping @Sendable (DelegateDraft) -> Void
    ) {
        self.onSend = onSend
        self.board = board
        self.repoChoices = repoChoices
        draft = seed ?? DelegateDraft(capabilities: board.capabilities, repo: "")
        classes = board.classes.isEmpty ? [draft.taskClass] : board.classes
        classDropdown = Self.dropdown(classes)
        DelegateToneCSS.apply(problemsLabel, .danger)
        DelegateToneCSS.apply(cautionsLabel, .attention)

        gtk_window_set_title(ptr(window), DelegateComposerWords.title)
        gtk_window_set_modal(ptr(window), 1)
        gtk_window_set_default_size(ptr(window), 600, 800)
        gtk_widget_set_size_request(window, 460, 480)
        if let parent, let root = gtk_widget_get_root(parent) {
            gtk_window_set_transient_for(ptr(window), ptr(UnsafeMutableRawPointer(root)))
        }

        let header = adw_header_bar_new()!
        adw_header_bar_set_title_widget(
            op(UnsafeMutableRawPointer(header)),
            adw_window_title_new(DelegateComposerWords.title, board.serverName))
        let cancel = Gtk.button(Localized.text("Cancel"), css: ["flat"]) { [weak self] in
            Gtk.onMain { [weak self] in self?.close() }
        }
        cancel.closesItsWindow()
        adw_header_bar_pack_start(op(UnsafeMutableRawPointer(header)), cancel)
        gtk_window_set_titlebar(ptr(window), header)

        if let index = classes.firstIndex(of: draft.taskClass) {
            gtk_drop_down_set_selected(op(UnsafeMutableRawPointer(classDropdown)), UInt32(index))
        }
        gtk_editable_set_text(op(repoEntry), draft.repo)
        gtk_entry_set_placeholder_text(ptr(repoEntry), DelegateComposerWords.repoPlaceholder)
        gtk_entry_set_placeholder_text(ptr(verifyEntry), DelegateComposerWords.verifyPlaceholder)
        gtk_entry_set_placeholder_text(ptr(readEntry), "README.md, docs/")
        gtk_editable_set_text(op(verifyEntry), draft.verify)
        gtk_editable_set_text(op(readEntry), draft.read)
        gtk_text_buffer_set_text(gtk_text_view_get_buffer(ptr(goalView)), draft.goal, -1)
        gtk_text_buffer_set_text(gtk_text_view_get_buffer(ptr(pathsView)), draft.paths, -1)
        gtk_text_buffer_set_text(gtk_text_view_get_buffer(ptr(notesView)), draft.notes, -1)

        buildTierToggles(
            into: ladderStartRow, tiers: board.tiers, selected: draft.tier,
            assign: { [weak self] tier in self?.draft.tier = tier })
        buildTierToggles(
            into: ladderCeilingRow, tiers: board.tiers, selected: draft.ceiling,
            assign: { [weak self] tier in self?.draft.ceiling = tier })
        buildModeToggles()
        buildEffortToggles()

        let scroller = gtk_scrolled_window_new()!
        gtk_scrolled_window_set_policy(op(scroller), GTK_POLICY_NEVER, GTK_POLICY_AUTOMATIC)
        gtk_scrolled_window_set_child(op(scroller), form())
        gtk_widget_set_vexpand(scroller, 1)

        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(column), scroller)
        gtk_box_append(ptr(column), footer())
        gtk_window_set_child(ptr(window), column)

        wireSignals()
        refreshVerifySuggestions()
        renderStatus()
        renderLegend()

        let opened = self.draft
        KeyLayer.shared.guards(window) { [weak self] in
            self.map { $0.draft != opened || isHandedOver && !$0.draft.goal.isEmpty } ?? false
        }
        Gtk.connect(UnsafeMutableRawPointer(window), "destroy") { [weak self] in
            guard let self else { return }
            if DelegateComposerDialog.open === self { DelegateComposerDialog.open = nil }
        }

        gtk_window_present(ptr(window))
        gtk_widget_grab_focus(goalView)
    }

    private func close() {
        gtk_window_destroy(ptr(window))
    }

    private func form() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 18)
        Gtk.margins(column, top: 14, bottom: 14, leading: 18, trailing: 18)

        gtk_box_append(
            ptr(column),
            fieldBlock(
                DelegateComposerWords.goalLabel,
                textArea(goalView, placeholder: DelegateComposerWords.goalPlaceholder, minHeight: 120),
                help: DelegateComposerWords.goalPlaceholder))

        gtk_widget_set_hexpand(repoEntry, 1)
        let repoColumn = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_box_append(ptr(repoColumn), repoEntry)
        if !repoChoices.isEmpty { gtk_box_append(ptr(repoColumn), repoChoiceRow()) }
        gtk_box_append(ptr(column), fieldBlock(DelegateComposerWords.repoLabel, repoColumn))

        gtk_box_append(
            ptr(column),
            fieldBlock(
                DelegateComposerWords.pathsLabel,
                textArea(pathsView, placeholder: DelegateComposerWords.pathsPlaceholder, minHeight: 64),
                help: DelegateComposerWords.pathsHelp + " " + DelegateComposerWords.pathsOptional))

        gtk_box_append(ptr(column), reviewRow())

        let planHeader = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_box_append(ptr(planHeader), Gtk.label(DelegateComposerWords.planLabel, css: "row-title", selectable: false))
        gtk_label_set_ellipsize(op(planSummaryLabel), PANGO_ELLIPSIZE_END)
        gtk_box_append(ptr(planHeader), planSummaryLabel)
        gtk_box_append(
            ptr(column),
            Gtk.disclosure(header: planHeader, expanded: false, onToggle: { _, _ in }) { [weak self] in
                self?.planBody() ?? Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            })
        return column
    }

    /// The repositories this machine's chats and runs work in, one press each.
    private func repoChoiceRow() -> UnsafeMutablePointer<GtkWidget> {
        let flow = gtk_flow_box_new()!
        gtk_flow_box_set_selection_mode(op(flow), GTK_SELECTION_NONE)
        gtk_flow_box_set_max_children_per_line(op(flow), 4)
        gtk_flow_box_set_column_spacing(op(flow), 6)
        gtk_flow_box_set_row_spacing(op(flow), 6)
        for choice in repoChoices {
            let button = gtk_button_new()!
            Gtk.addClass(button, "flat")
            Gtk.addClass(button, "dg-choice")
            let lines = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
            gtk_box_append(ptr(lines), Gtk.label(choice.name, css: "dg-choice-name", selectable: false))
            let detail = Gtk.label(choice.detail, css: "dg-choice-detail", selectable: false)
            gtk_label_set_ellipsize(op(detail), PANGO_ELLIPSIZE_END)
            gtk_label_set_max_width_chars(op(detail), 26)
            gtk_box_append(ptr(lines), detail)
            gtk_button_set_child(ptr(button), lines)
            Tip.set(button, choice.path)
            let path = choice.path
            Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    gtk_editable_set_text(op(self.repoEntry), path)
                }
            }
            gtk_flow_box_append(op(flow), button)
        }
        return flow
    }

    private func reviewRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 12)
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_widget_set_hexpand(words, 1)
        gtk_box_append(ptr(words), Gtk.label(DelegateComposerWords.reviewLabel, css: "row-title", selectable: false))
        let supported = board.supportsReview
        gtk_box_append(
            ptr(words),
            Gtk.label(
                supported ? DelegateComposerWords.reviewHelp : DelegateComposerWords.reviewUnsupported,
                css: "row-detail", wrap: true, selectable: false))
        gtk_box_append(ptr(row), words)
        gtk_switch_set_active(op(reviewSwitch), supported && draft.review ? 1 : 0)
        gtk_widget_set_sensitive(reviewSwitch, supported ? 1 : 0)
        gtk_widget_set_valign(reviewSwitch, GTK_ALIGN_CENTER)
        gtk_box_append(ptr(row), reviewSwitch)
        return row
    }

    /// Everything the class already decides, built the first time Plan is opened.
    private func planBody() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 16)
        Gtk.margins(column, top: 10, bottom: 4, leading: 18)
        gtk_box_append(ptr(column), fieldBlock(DelegateComposerWords.classLabel, classDropdown, help: DelegateComposerWords.classHelp))

        gtk_widget_set_hexpand(verifyEntry, 1)
        let verifyColumn = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_box_append(ptr(verifyColumn), verifyEntry)
        gtk_box_append(ptr(verifyColumn), suggestionRow)
        gtk_box_append(
            ptr(column),
            fieldBlock(DelegateComposerWords.verifyLabel, verifyColumn, help: DelegateComposerWords.verifyHelp))

        Gtk.addClass(ladderStartRow, "linked")
        Gtk.addClass(ladderCeilingRow, "linked")
        let ladder = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        gtk_box_append(ptr(ladder), notesRow())
        gtk_box_append(ptr(ladder), Gtk.label(Localized.text("Start"), css: "dg-rung-label", selectable: false))
        gtk_box_append(ptr(ladder), ladderStartRow)
        gtk_box_append(ptr(ladder), Gtk.label(Localized.text("Ceiling"), css: "dg-rung-label", selectable: false))
        gtk_box_append(ptr(ladder), ladderCeilingRow)
        Gtk.addClass(legendLabel, "delegate-tone-live")
        gtk_box_append(ptr(ladder), legendLabel)
        gtk_box_append(
            ptr(column), fieldBlock(DelegateComposerWords.ladderLabel, ladder, help: DelegateComposerWords.ladderHelp))

        Gtk.addClass(modeRow, "linked")
        gtk_box_append(ptr(column), fieldBlock(DelegateComposerWords.modeLabel, modeRow))
        Gtk.addClass(effortRow, "linked")
        gtk_box_append(ptr(column), fieldBlock(DelegateComposerWords.effortLabel, effortRow))

        gtk_widget_set_hexpand(readEntry, 1)
        gtk_box_append(ptr(column), fieldBlock(DelegateComposerWords.readLabel, readEntry))
        gtk_box_append(
            ptr(column),
            fieldBlock(DelegateComposerWords.notesLabel, textArea(notesView, placeholder: "", minHeight: 60)))
        renderLegend()
        return column
    }

    /// One card per rung: the tier, the model answering there, and what the numbers say about it
    /// for the class being written, so a start is chosen on evidence.
    private func notesRow() -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        for rung in board.composerRungs(taskClass: draft.taskClass) {
            let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 1)
            Gtk.addClass(card, "dg-rung")
            gtk_widget_set_hexpand(card, 1)
            gtk_box_append(ptr(card), Gtk.label(rung.label.isEmpty ? rung.tier : "\(rung.tier) · \(rung.label)", css: "dg-rung-label", selectable: false))
            if let model = rung.model, !model.isEmpty {
                let modelLabel = Gtk.label(DelegateWords.shortModel(model), css: "dg-rung-model", selectable: false)
                gtk_label_set_ellipsize(op(modelLabel), PANGO_ELLIPSIZE_END)
                Tip.set(modelLabel, model)
                gtk_box_append(ptr(card), modelLabel)
            }
            let note = Gtk.label(rung.note ?? "", css: "dg-rung-note", selectable: false)
            noteLabels[rung.tier] = note
            gtk_box_append(ptr(card), note)
            gtk_box_append(ptr(row), card)
        }
        return row
    }

    /// The one sentence that resolves the ladder the way the daemon will, and each rung's note for
    /// the class now chosen.
    private func renderLegend() {
        let plan = draft.plan(capabilities: board.capabilities, tierOrder: board.tierOrder)
        gtk_label_set_text(op(legendLabel), plan.legend)
        gtk_label_set_text(
            op(planSummaryLabel), draft.planSummary(capabilities: board.capabilities, tierOrder: board.tierOrder))
        for (tier, label) in noteLabels {
            gtk_label_set_text(op(label), board.rungNote(taskClass: draft.taskClass, tier: tier))
        }
    }

    private func fieldBlock(
        _ title: String, _ widget: UnsafeMutablePointer<GtkWidget>, help: String? = nil
    ) -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 6)
        gtk_box_append(ptr(column), Gtk.label(title, css: "row-title", selectable: false))
        gtk_box_append(ptr(column), widget)
        if let help {
            gtk_box_append(ptr(column), Gtk.label(help, css: "dg-note", wrap: true, selectable: false))
        }
        return column
    }

    private func textArea(
        _ view: UnsafeMutablePointer<GtkWidget>, placeholder: String, minHeight: Int32
    ) -> UnsafeMutablePointer<GtkWidget> {
        let frame = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(frame, "forge-prompt")
        gtk_text_view_set_wrap_mode(ptr(view), GTK_WRAP_WORD_CHAR)
        gtk_text_view_set_accepts_tab(ptr(view), 0)
        gtk_text_view_set_top_margin(ptr(view), 8)
        gtk_text_view_set_bottom_margin(ptr(view), 8)
        gtk_text_view_set_left_margin(ptr(view), 10)
        gtk_text_view_set_right_margin(ptr(view), 10)
        gtk_widget_set_size_request(view, -1, minHeight)
        if !placeholder.isEmpty { Tip.set(view, placeholder) }
        gtk_box_append(ptr(frame), view)
        return frame
    }

    private func footer() -> UnsafeMutablePointer<GtkWidget> {
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 3)
        Gtk.margins(column, top: 8, bottom: 12, leading: 18, trailing: 18)
        gtk_box_append(ptr(column), statusHeader)
        gtk_box_append(ptr(column), problemsLabel)
        gtk_box_append(ptr(column), cautionsLabel)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        gtk_widget_set_halign(row, GTK_ALIGN_END)
        Gtk.margins(row, top: 6)
        Gtk.addClass(sendButton, "suggested-action")
        Gtk.addClass(sendButton, "dg-primary")
        sendButton.goesAhead()
        gtk_box_append(ptr(row), sendButton)
        gtk_box_append(ptr(column), row)
        return column
    }

    private func wireSignals() {
        Gtk.onNotify(UnsafeMutableRawPointer(classDropdown), property: "selected") { [weak self] in
            Gtk.onMain { [weak self] in self?.updateFromForm() }
        }
        Gtk.connect(UnsafeMutableRawPointer(gtk_text_view_get_buffer(ptr(goalView))!), "changed") {
            [weak self] in
            Gtk.onMain { [weak self] in self?.updateFromForm() }
        }
        Gtk.connect(UnsafeMutableRawPointer(repoEntry), "changed") { [weak self] in
            Gtk.onMain { [weak self] in self?.updateFromForm() }
        }
        Gtk.connect(UnsafeMutableRawPointer(gtk_text_view_get_buffer(ptr(pathsView))!), "changed") {
            [weak self] in
            Gtk.onMain { [weak self] in self?.updateFromForm() }
        }
        Gtk.connect(UnsafeMutableRawPointer(verifyEntry), "changed") { [weak self] in
            Gtk.onMain { [weak self] in self?.updateFromForm() }
        }
        Gtk.connect(UnsafeMutableRawPointer(readEntry), "changed") { [weak self] in
            Gtk.onMain { [weak self] in self?.updateFromForm() }
        }
        Gtk.connect(UnsafeMutableRawPointer(gtk_text_view_get_buffer(ptr(notesView))!), "changed") {
            [weak self] in
            Gtk.onMain { [weak self] in self?.updateFromForm() }
        }
        Gtk.connect(UnsafeMutableRawPointer(sendButton), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.pressSend() }
        }
        Gtk.onNotify(UnsafeMutableRawPointer(reviewSwitch), property: "active") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.draft.review = gtk_switch_get_active(op(self.reviewSwitch)) != 0
            }
        }
    }

    private func updateFromForm() {
        let chosen = selectedClass()
        if chosen != draft.taskClass {
            draft.choose(taskClass: chosen, capabilities: board.capabilities)
            gtk_editable_set_text(op(verifyEntry), draft.verify)
        }
        draft.goal = Self.text(of: goalView)
        draft.repo = Dialogs.entryText(repoEntry)
        draft.paths = Self.text(of: pathsView)
        draft.verify = Dialogs.entryText(verifyEntry)
        draft.read = Dialogs.entryText(readEntry)
        draft.notes = Self.text(of: notesView)
        refreshVerifySuggestions()
        renderStatus()
        renderLegend()
    }

    private func selectedClass() -> String {
        let index = Int(gtk_drop_down_get_selected(op(UnsafeMutableRawPointer(classDropdown))))
        guard index >= 0, index < classes.count else { return draft.taskClass }
        return classes[index]
    }

    private func refreshVerifySuggestions() {
        Gtk.removeChildren(of: suggestionRow)
        let suggestions = DelegateDraft.verifySuggestions(paths: draft.pathList, repo: draft.repo)
        for suggestion in suggestions {
            gtk_box_append(
                ptr(suggestionRow),
                Gtk.button(suggestion, css: ["flat", "pill"]) { [weak self] in
                    Gtk.onMain { [weak self] in self?.pick(verify: suggestion) }
                })
        }
        gtk_widget_set_visible(suggestionRow, suggestions.isEmpty ? 0 : 1)
    }

    private func pick(verify: String) {
        gtk_editable_set_text(op(verifyEntry), verify)
        draft.verify = verify
        renderStatus()
    }

    private func renderStatus() {
        let problems = draft.problems
        let cautions = draft.cautions
        gtk_widget_set_visible(statusHeader, (problems.isEmpty && cautions.isEmpty) ? 0 : 1)
        gtk_label_set_text(op(problemsLabel), problems.joined(separator: "\n"))
        gtk_widget_set_visible(problemsLabel, problems.isEmpty ? 0 : 1)
        gtk_label_set_text(op(cautionsLabel), cautions.joined(separator: "\n"))
        gtk_widget_set_visible(cautionsLabel, cautions.isEmpty ? 0 : 1)
        gtk_widget_set_sensitive(sendButton, draft.canSend ? 1 : 0)
    }

    private func pressSend() {
        guard draft.canSend else { return }
        onSend(draft)
        close()
    }

    private func buildTierToggles(
        into row: UnsafeMutablePointer<GtkWidget>, tiers: [DelegateTier], selected: String?,
        assign: @escaping @Sendable (String?) -> Void
    ) {
        let options: [(id: String?, title: String)] =
            [(nil, Localized.text("Class decides"))]
            + tiers.map { ($0.tier, $0.label.isEmpty ? $0.tier : $0.label) }
        var lead: UnsafeMutablePointer<GtkWidget>?
        for option in options {
            let button = gtk_toggle_button_new_with_label(option.title)!
            if let lead {
                gtk_toggle_button_set_group(
                    ptr(button), ptr(lead))
            } else {
                lead = button
            }
            if option.id == selected {
                gtk_toggle_button_set_active(ptr(button), 1)
            }
            let id = option.id
            let buttonHold = Gtk.WeakWidget(button)
            Gtk.connect(UnsafeMutableRawPointer(button), "toggled") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let held = buttonHold.widget else { return }
                    let toggle: UnsafeMutablePointer<GtkToggleButton> = ptr(held)
                    guard gtk_toggle_button_get_active(toggle) != 0 else { return }
                    assign(id)
                    self?.renderStatus()
                    self?.renderLegend()
                }
            }
            gtk_box_append(ptr(row), button)
        }
    }

    private func buildModeToggles() {
        var lead: UnsafeMutablePointer<GtkWidget>?
        for mode in DelegateMode.allCases {
            let button = gtk_toggle_button_new_with_label(DelegateWords.mode(mode))!
            if let lead {
                gtk_toggle_button_set_group(
                    ptr(button), ptr(lead))
            } else {
                lead = button
            }
            if mode == draft.mode { gtk_toggle_button_set_active(ptr(button), 1) }
            let buttonHold = Gtk.WeakWidget(button)
            Gtk.connect(UnsafeMutableRawPointer(button), "toggled") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let held = buttonHold.widget else { return }
                    let toggle: UnsafeMutablePointer<GtkToggleButton> = ptr(held)
                    guard gtk_toggle_button_get_active(toggle) != 0 else { return }
                    self?.draft.mode = mode
                    self?.renderStatus()
                    self?.renderLegend()
                }
            }
            gtk_box_append(ptr(modeRow), button)
        }
    }

    private func buildEffortToggles() {
        let options: [(id: DelegateEffort?, title: String)] =
            [(nil, DelegateComposerWords.effortDefault)]
            + DelegateEffort.allCases.map { ($0, DelegateWords.effort($0)) }
        var lead: UnsafeMutablePointer<GtkWidget>?
        for option in options {
            let button = gtk_toggle_button_new_with_label(option.title)!
            if let lead {
                gtk_toggle_button_set_group(
                    ptr(button), ptr(lead))
            } else {
                lead = button
            }
            if option.id == draft.effort {
                gtk_toggle_button_set_active(ptr(button), 1)
            }
            let id = option.id
            let buttonHold = Gtk.WeakWidget(button)
            Gtk.connect(UnsafeMutableRawPointer(button), "toggled") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let held = buttonHold.widget else { return }
                    let toggle: UnsafeMutablePointer<GtkToggleButton> = ptr(held)
                    guard gtk_toggle_button_get_active(toggle) != 0 else { return }
                    self?.draft.effort = id
                    self?.renderStatus()
                }
            }
            gtk_box_append(ptr(effortRow), button)
        }
    }

    private static func text(of view: UnsafeMutablePointer<GtkWidget>) -> String {
        let buffer = gtk_text_view_get_buffer(ptr(view))
        var start = GtkTextIter()
        var end = GtkTextIter()
        gtk_text_buffer_get_bounds(buffer, &start, &end)
        guard let raw = gtk_text_buffer_get_text(buffer, &start, &end, 0) else { return "" }
        defer { g_free(raw) }
        return String(cString: raw)
    }

    private static func dropdown(_ items: [String]) -> UnsafeMutablePointer<GtkWidget> {
        var pointers: [UnsafePointer<CChar>?] = items.map { UnsafePointer(strdup($0)) }
        pointers.append(nil)
        let widget = pointers.withUnsafeBufferPointer { buffer in
            gtk_drop_down_new_from_strings(buffer.baseAddress)!
        }
        for pointer in pointers where pointer != nil {
            free(UnsafeMutableRawPointer(mutating: pointer))
        }
        return widget
    }
}
