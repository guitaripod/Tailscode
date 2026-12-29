import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension ChatPane {
    /// A row's widget, with the answer's menu on it where the row is an answer's words.
    func makeRow(_ row: TranscriptRow) -> UnsafeMutablePointer<GtkWidget> {
        let widget = row.makeWidget(context: context)
        guard Self.answerBlock(of: row) != nil else { return widget }
        let key = row.key
        let bits = UInt(bitPattern: widget)
        Gtk.onWordsMenu(widget) { [weak self] x, y in
            Gtk.onMain { [weak self] in
                guard let self, let raw = UnsafeMutableRawPointer(bitPattern: bits), self.rowWidgets.contains(bits)
                else { return }
                self.presentAnswerMenu(rowKey: key, over: ptr(raw), x: x, y: y)
            }
        }
        return widget
    }

    /// What a row draws of an answer, or nil for a row that is not an answer's words.
    static func answerBlock(of row: TranscriptRow) -> AnswerMenu.Block? {
        switch row.kind {
        case .agentProse(let text, _): return .words(text)
        case .codeBlock(_, let body): return .code(body)
        case .table(let table): return .table(table)
        case .tableDraft(let draft): return .words(draft.reading)
        default: return nil
        }
    }

    /// The answer's menu (`AnswerMenu`) at a point on one of its rows: the words selected in the
    /// label under the pointer and the link it is on, then the block, then the whole answer. It
    /// hangs from the pane, because a row of an answer still being written is remade under it.
    func presentAnswerMenu(rowKey: String, over row: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double) {
        guard let place = Gtk.bounds(of: row, in: root) else { return }
        if let mark = Self.link(under: row, x: x, y: y), CleanMark.owns(mark) {
            openMessageMenu(on: root, x: place.x + x, y: place.y + y, sections: [cleanChoices(mark)])
            return
        }
        guard let menu = answerMenu(rowKey: rowKey, over: row, x: x, y: y),
            let shown = renderedRows.first(where: { $0.key == rowKey }), let id = hoverOwner(of: shown)
        else { return }
        let sections = menu.sections.map { items in
            items.map { item -> (title: String, detail: String?, action: @Sendable () -> Void) in
                (item.title, nil, { [weak self] in Gtk.onMain { [weak self] in self?.perform(item.act, on: id) } })
            }
        }
        openMessageMenu(on: root, x: place.x + x, y: place.y + y, heading: menu.heading, sections: sections)
    }

    /// What a Clean mark offers: opening or tidying what it stands for, and moving the whole chat a
    /// stop, said once it has moved.
    func cleanChoices(_ mark: URL) -> [(title: String, detail: String?, action: @Sendable () -> Void)] {
        CleanMark.choices(mark, surface: .regular).map { choice in
            (choice.title, nil, { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let level = CleanMark.take(choice.act, at: mark, surface: .regular) else { return }
                    self?.host?.toast("\(CleanSetting.current.name(of: level)) · \(level.caption)")
                }
            })
        }
    }

    func answerMenu(rowKey: String, over row: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double) -> AnswerMenu? {
        guard let shown = renderedRows.first(where: { $0.key == rowKey }), let id = hoverOwner(of: shown),
            let message = lastState?.messages.last(where: { $0.id == id })
        else { return nil }
        var character: Int32 = -1
        let label = tailscode_label_under(row, x, y, &character)
        return AnswerMenu.make(
            for: message, block: Self.answerBlock(of: shown), selection: label.flatMap(Self.selection),
            link: label.flatMap { Self.link(in: $0, at: Int(character)) },
            branch: offersBranch(message, in: lastState?.messages ?? []),
            modelName: message.modelID.map {
                modelName(of: ModelSelection(providerID: message.providerID ?? "server", modelID: $0))
            })
    }

    /// Opens a message's menu and keeps the hover plate away while it stands.
    func openMessageMenu(
        on widget: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double, heading: String? = nil,
        sections: [[(title: String, detail: String?, action: @Sendable () -> Void)]]
    ) {
        guard sections.contains(where: { !$0.isEmpty }) else { return }
        messageBar.dismiss()
        messageMenuOpen = true
        Gtk.contextMenu(on: widget, x: x, y: y, heading: heading, sections: sections) { [weak self] in
            Gtk.onMain { [weak self] in
                self?.messageMenuOpen = false
                self?.quietHover()
            }
        }
    }

    private static func selection(in label: UnsafeMutablePointer<GtkWidget>) -> String? {
        guard let words = tailscode_label_selection(label) else { return nil }
        defer { g_free(words) }
        return String(cString: words)
    }

    private static func link(under row: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double) -> URL? {
        var character: Int32 = -1
        return tailscode_label_under(row, x, y, &character).flatMap { link(in: $0, at: Int(character)) }
    }

    private static func link(in label: UnsafeMutablePointer<GtkWidget>, at character: Int) -> URL? {
        guard character >= 0, let markup = tailscode_label_markup(label),
            let address = PangoLinks.address(at: character, in: String(cString: markup)),
            let url = URL(string: address)
        else { return nil }
        return url
    }

    private func perform(_ act: AnswerMenu.Act, on id: String) {
        switch act {
        case .openLink(let link):
            if let sessionID = PeerChatRef.sessionID(in: link) {
                mainWindow?.openSession(withID: sessionID)
            } else {
                tailscode_open_uri(hoverOverlay, link.absoluteString)
            }
        case .copyLink(let link): copy(link.absoluteString)
        case .copyWords(let words): copy(words)
        case .copyAnswer: copyMessage(id)
        case .copyPlain: copyPlainMessage(id)
        case .quote(let quote): replyWithQuote(quote)
        case .branch: tryWithAnotherModel(answerID: id)
        }
    }

    private func copy(_ words: String) {
        Gtk.copyToClipboard(words)
        host?.toast(Localized.text("Copied"))
    }
}

/// Where a label's links stand in its text. GTK knows, and says it only for the link a click or
/// the keyboard last landed on, so the markup the label was given is read instead.
enum PangoLinks {
    /// The address of the link drawn at a character of the text `markup` stands for.
    static func address(at character: Int, in markup: String) -> String? {
        var position = 0
        var open: String?
        var rest = Substring(markup)
        while let next = rest.first {
            if next == "<", let end = rest.firstIndex(of: ">") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                if tag.hasPrefix("a ") { open = target(of: tag) } else if tag == "/a" { open = nil }
                rest = rest[rest.index(after: end)...]
                continue
            }
            var drawn = rest.prefix(1)
            if next == "&", let end = rest.firstIndex(of: ";") { drawn = rest[...end] }
            let width = next == "&" ? 1 : drawn.unicodeScalars.count
            if character < position + width { return open }
            position += width
            rest = rest[drawn.endIndex...]
        }
        return nil
    }

    private static func target(of tag: Substring) -> String? {
        guard let start = tag.range(of: "href=\""), let end = tag[start.upperBound...].firstIndex(of: "\"")
        else { return nil }
        return tag[start.upperBound..<end]
            .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
    }
}
