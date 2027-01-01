import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension FirstRunDialog {
    func syncOffer(_ offer: FirstRunPlan.Offer?) {
        gtk_widget_set_visible(offerBox, offer == nil ? 0 : 1)
        guard let offer else { return }
        gtk_button_set_label(ptr(offerButton), offer.title)
        gtk_label_set_text(op(offerDetail), offer.detail)
    }

    func refill(_ box: UnsafeMutablePointer<GtkWidget>, with blocks: [FirstRunPlan.Block]) {
        let slot = UInt(bitPattern: box)
        guard slotContents[slot] != blocks else { return }
        slotContents[slot] = blocks
        Gtk.removeChildren(of: box)
        gtk_widget_set_visible(box, blocks.isEmpty ? 0 : 1)
        for block in blocks { append(block, to: box) }
    }

    func append(_ block: FirstRunPlan.Block, to box: UnsafeMutablePointer<GtkWidget>) {
        switch block {
        case .ways(let ways):
            for way in ways { gtk_box_append(ptr(box), wayButton(way)) }
        case .agents(let rows):
            appendAgents(rows, to: box)
        case .command(let card):
            appendCommand(card, to: box)
        case .waiting(let text):
            gtk_box_append(ptr(box), FirstRunDialog.wrapped(text, css: "fr-prose"))
        case .link(let card):
            appendLink(card, to: box)
        case .diagnosis(let diagnosis):
            appendDiagnosis(diagnosis, to: box)
        case .note(let text):
            gtk_box_append(ptr(box), FirstRunDialog.wrapped(text, css: "fr-prose"))
        case .paste, .password, .signIn, .remedy, .listening, .arrival, .shortcuts, .reminder, .ahead:
            break
        }
    }

    func wayButton(_ way: FirstRunPlan.Way) -> UnsafeMutablePointer<GtkWidget> {
        let kind = way.kind
        return choiceButton(mark: Self.mark(for: kind), tone: nil, title: way.title, detail: way.detail) {
            [self] in chose(kind)
        }
    }

    /// The agents one server runs, side by side as marks in their own colours, so a person sees
    /// theirs named beside the one command and is never asked which.
    static func agentMarks(_ marks: [FirstRunPlan.AgentMark]) -> UnsafeMutablePointer<GtkWidget> {
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        for mark in marks {
            let chip = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
            Gtk.addClass(chip, "fr-agent-chip")
            let glyph = Gtk.label(Self.mark(for: mark.agent), css: "fr-agent-mark", selectable: false)
            Gtk.addClass(glyph, Self.brandClass(for: mark.agent))
            gtk_label_set_ellipsize(op(glyph), PANGO_ELLIPSIZE_NONE)
            tailscode_set_accessible_hidden(glyph, 1)
            gtk_box_append(ptr(chip), glyph)
            gtk_box_append(ptr(chip), Gtk.label(mark.name, css: "fr-agent-name", selectable: false))
            gtk_box_append(ptr(row), chip)
        }
        return row
    }

    /// The agents a connected machine runs beside Claude Code, each as its own Agents section
    /// words it, with nothing to press.
    func appendAgents(_ rows: [AgentRowReading], to box: UnsafeMutablePointer<GtkWidget>) {
        let frame = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 8)
        Gtk.addClass(frame, "card")
        for row in rows {
            let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
            let initial = Gtk.label(
                row.kind.map { Self.mark(for: $0) } ?? row.initial, css: "fr-choice-mark", selectable: false)
            if let kind = row.kind { Gtk.addClass(initial, Self.brandClass(for: kind)) }
            gtk_label_set_xalign(op(initial), 0.5)
            gtk_widget_set_valign(initial, GTK_ALIGN_CENTER)
            tailscode_set_accessible_hidden(initial, 1)
            let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
            gtk_box_append(ptr(column), Gtk.label(row.title, css: "row-title", selectable: false))
            let state = FirstRunDialog.wrapped(row.subtitle, css: "fr-prose")
            if let tone = MachineRows.tone(row.tone) { Gtk.addClass(state, tone) }
            gtk_box_append(ptr(column), state)
            gtk_widget_set_hexpand(column, 1)
            gtk_box_append(ptr(line), initial)
            gtk_box_append(ptr(line), column)
            if row.tone == .working, let spinner = gtk_spinner_new() {
                gtk_spinner_start(op(spinner))
                gtk_widget_set_valign(spinner, GTK_ALIGN_CENTER)
                gtk_box_append(ptr(line), spinner)
            }
            gtk_box_append(ptr(frame), line)
        }
        gtk_box_append(ptr(box), frame)
    }

    /// The marks the other clients draw as symbols, in glyphs every desktop font carries: the
    /// spark, the angle brackets and the function sign an agent wears wherever it is named.
    static func mark(for agent: AgentType) -> String {
        switch agent {
        case .claudeCode: return "✳"
        case .openCode: return "</>"
        case .omp: return "ƒ(x)"
        }
    }

    static func brandClass(for agent: AgentType) -> String {
        switch agent {
        case .claudeCode: return "brand-claude"
        case .openCode: return "brand-opencode"
        case .omp: return "brand-omp"
        }
    }

    static func mark(for kind: FirstRunPlan.Way.Kind) -> String {
        switch kind {
        case .scan: return "▣"
        case .link: return "↗"
        case .install: return ">_"
        case .tailnet: return "◎"
        case .known: return "✓"
        }
    }

    /// One way in, as a row the whole of which is the press: a mark, the name, the
    /// sentence that says what it means and a chevron that says it goes somewhere. Flat text on
    /// the window's own ground read as a paragraph, and nothing about it said it could be pressed.
    func choiceButton(
        mark: String, tone: String?, title: String, detail: String,
        onPress: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = gtk_button_new()!
        Gtk.addClass(button, "fr-choice")
        let glyph = Gtk.label(mark, css: "fr-choice-mark", selectable: false)
        gtk_label_set_xalign(op(glyph), 0.5)
        gtk_label_set_ellipsize(op(glyph), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_valign(glyph, GTK_ALIGN_CENTER)
        tailscode_set_accessible_hidden(glyph, 1)
        if let tone { Gtk.addClass(glyph, tone) }
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 2)
        gtk_box_append(ptr(column), Gtk.label(title, css: "row-title", selectable: false))
        gtk_box_append(ptr(column), FirstRunDialog.wrapped(detail, css: "fr-prose"))
        gtk_widget_set_hexpand(column, 1)
        let chevron = Gtk.label("›", css: "fr-chevron", selectable: false)
        gtk_label_set_ellipsize(op(chevron), PANGO_ELLIPSIZE_NONE)
        gtk_widget_set_valign(chevron, GTK_ALIGN_CENTER)
        tailscode_set_accessible_hidden(chevron, 1)
        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 10)
        for part in [glyph, column, chevron] { gtk_box_append(ptr(row), part) }
        gtk_button_set_child(ptr(button), row)
        gtk_widget_set_halign(button, GTK_ALIGN_FILL)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") {
            Gtk.onMain { onPress() }
        }
        return button
    }

    func chose(_ kind: FirstRunPlan.Way.Kind) {
        switch kind {
        case .scan:
            break
        case .link:
            send { await $0.choose(.link) }
            gtk_widget_grab_focus(pasteEntry)
        case .install, .known:
            send { await $0.choose(kind) }
        case .tailnet:
            discoveryRequested = true
            gtk_widget_set_visible(discoveryBox, 1)
            discovery?.scan()
        }
    }

    func appendCommand(
        _ card: FirstRunPlan.CommandCard, to box: UnsafeMutablePointer<GtkWidget>
    ) {
        gtk_box_append(ptr(box), Gtk.label(card.title, css: "row-title", selectable: false))
        gtk_box_append(ptr(box), FirstRunDialog.wrapped(card.detail, css: "fr-prose"))
        gtk_box_append(ptr(box), Self.agentMarks(card.agents))
        let line = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 8)
        Gtk.addClass(line, "fr-command")
        let text = Gtk.label(card.command, css: "tool-line", selectable: true)
        gtk_label_set_ellipsize(op(text), PANGO_ELLIPSIZE_NONE)
        gtk_label_set_wrap(op(text), 1)
        gtk_label_set_wrap_mode(op(text), PANGO_WRAP_WORD_CHAR)
        gtk_label_set_xalign(op(text), 0)
        gtk_widget_set_hexpand(text, 1)
        gtk_box_append(ptr(line), text)
        let command = card.command
        gtk_box_append(
            ptr(line),
            Gtk.button(card.copyTitle, css: ["flat"]) { Gtk.copyToClipboard(command) })
        gtk_box_append(ptr(box), line)
        if let note = card.note {
            gtk_box_append(ptr(box), FirstRunDialog.wrapped(note, css: "fr-prose"))
        }
    }

    func appendLink(_ card: FirstRunPlan.LinkCard, to box: UnsafeMutablePointer<GtkWidget>) {
        let frame = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(frame, "card")
        gtk_box_append(ptr(frame), Gtk.label(card.headline, css: "row-title", selectable: false))
        for line in card.lines {
            gtk_box_append(ptr(frame), FirstRunDialog.wrapped(line, css: "fr-prose"))
        }
        if let title = card.connectAnywayTitle {
            let button = Gtk.button(title) { [self] in send { await $0.confirmOffTailnet() } }
            gtk_widget_set_halign(button, GTK_ALIGN_START)
            gtk_box_append(ptr(frame), button)
        }
        gtk_box_append(ptr(box), frame)
    }

    func appendDiagnosis(
        _ diagnosis: ConnectDiagnosis, to box: UnsafeMutablePointer<GtkWidget>
    ) {
        let card = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        Gtk.addClass(card, "card")
        Gtk.addClass(card, "fr-diagnosis")
        gtk_box_append(ptr(card), Gtk.label(diagnosis.title, css: "row-title", wrap: true, selectable: true))
        gtk_box_append(ptr(card), FirstRunDialog.wrapped(diagnosis.detail, css: "fr-prose"))
        gtk_box_append(ptr(box), card)
        let box = card
        guard let title = diagnosis.actionTitle else { return }
        let button: UnsafeMutablePointer<GtkWidget>?
        switch diagnosis.fix {
        case .retryOtherPort(let url), .usePlainHTTP(let url):
            let address = url.absoluteString
            button = Gtk.button(title) { [self] in
                send { await $0.typeAddress(address) }
                send { await $0.retry() }
            }
        case .retry:
            button = Gtk.button(title) { [self] in send { await $0.retry() } }
        case .openTailscale:
            button = Gtk.button(title) { [self] in Gtk.onMain { [self] in performRemedy() } }
        case .revealPassword:
            button = Gtk.button(title) { [self] in send { await $0.revealPassword() } }
        case .copyCommand(let command):
            button = Gtk.button(title) { Gtk.copyToClipboard(command) }
        case .none, .openAppSettings, .seePro:
            button = nil
        }
        if let button {
            gtk_widget_set_halign(button, GTK_ALIGN_START)
            gtk_box_append(ptr(box), button)
        }
    }

    func appendSignIn(_ card: FirstRunPlan.SignInCard, to box: UnsafeMutablePointer<GtkWidget>) {
        gtk_box_append(ptr(box), Gtk.label(card.title, css: "row-title", selectable: false))
    }

    func presentSignIn() {
        let flow = flow
        Task {
            guard let saved = await flow.saved,
                let backend = await ServerDirectory.shared.backend(for: saved.profile)
                    as? any AuthenticatingBackend
            else {
                await flow.skipSignIn()
                return
            }
            let name = saved.profile.name
            Gtk.onMain {
                SignInDialog.present(parent: nil, serverName: name, backend: backend) {
                    Task {
                        let auth = try? await backend.authStatus()
                        await flow.signInFinished(account: auth?.accountLabel)
                    }
                }
            }
        }
    }

    func syncPaste(_ paste: FirstRunPlan.Paste?) {
        gtk_widget_set_visible(pasteBox, paste == nil ? 0 : 1)
        guard let paste else { return }
        gtk_entry_set_placeholder_text(ptr(pasteEntry), paste.placeholder)
        if Dialogs.entryText(pasteEntry) != paste.text {
            syncing = true
            gtk_editable_set_text(op(pasteEntry), paste.text)
            gtk_editable_set_position(op(pasteEntry), -1)
            syncing = false
        }
        gtk_label_set_text(op(pasteReading), paste.reading ?? "")
        gtk_widget_set_visible(pasteReading, paste.reading == nil || paste.message != nil ? 0 : 1)
        let message = paste.message.map { "\($0.title)\n\($0.detail)" } ?? ""
        gtk_label_set_text(op(pasteMessage), message)
        gtk_widget_set_visible(pasteMessage, paste.message == nil ? 0 : 1)
    }

    func syncPassword(_ password: FirstRunPlan.PasswordField?) {
        gtk_widget_set_visible(passwordBox, password == nil ? 0 : 1)
        guard let password else { return }
        gtk_label_set_text(op(passwordNote), password.note ?? "")
        gtk_widget_set_visible(passwordNote, password.note == nil ? 0 : 1)
        if Dialogs.entryText(passwordEntry) != password.text {
            syncing = true
            gtk_editable_set_text(op(passwordEntry), password.text)
            syncing = false
        }
    }

    func syncDiscovery(installing: Bool) {
        let visible = discoveryRequested || installing
        gtk_widget_set_visible(discoveryBox, visible ? 1 : 0)
        guard installing != watching else { return }
        watching = installing
        guard installing else { return }
        watchRounds = 0
        tailnetKeys = []
        discovery?.scan()
        scheduleWatch()
    }

    func scheduleWatch() {
        Gtk.after(8000) { [self] in
            guard !closed, watching else { return }
            if tailscale?.isUp ?? false { discovery?.scan() }
            scheduleWatch()
        }
    }

    func sighted(_ suggestion: TailnetScanner.Suggestion) {
        guard watching else { return }
        if watchRounds == 0 {
            tailnetKeys.insert(suggestion.dedupeKey)
            return
        }
        guard !tailnetKeys.contains(suggestion.dedupeKey) else { return }
        tailnetKeys.insert(suggestion.dedupeKey)
        watching = false
        send { await $0.adopt(suggestion) }
    }

    func scanFinished() {
        watchRounds += 1
    }

    func addFromScan(_ suggestion: TailnetScanner.Suggestion) {
        let flow = flow
        Task {
            await flow.adopt(suggestion)
            if case .found = await flow.snapshot.machine { await flow.connect() }
        }
    }

    func readClipboard() {
        guard !closed else { return }
        let box = Unmanaged.passRetained(ClipboardBox { [weak self] text in
            guard let self else { return }
            self.send { await $0.clipboard(text) }
        }).toOpaque()
        let callback: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = {
            text, raw in
            guard let raw else { return }
            let box = Unmanaged<ClipboardBox>.fromOpaque(raw).takeRetainedValue()
            box.handler(text.map { String(cString: $0) })
        }
        tailscode_clipboard_read_text(callback, box)
    }

    final class ClipboardBox {
        let handler: (String?) -> Void
        init(_ handler: @escaping (String?) -> Void) { self.handler = handler }
    }

    func pollTailnet() {
        Task.detached { [self] in
            while !closed {
                let reading = TailnetStatusLinux.read().reading
                Gtk.onMain { [self] in
                    guard !closed else { return }
                    tailscale = reading
                }
                await flow.tailscale(reading)
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func finish() {
        let flow = flow
        Task {
            let saved = await flow.saved
            let landing = await flow.landing
            Gtk.onMain { [self] in self.landing = landing }
            onSaved()
            await checkPermissions(saved?.profile)
        }
    }
}
