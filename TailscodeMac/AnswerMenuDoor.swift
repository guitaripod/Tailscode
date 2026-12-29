import AppKit
import CodingAgentKit
import TailscodeCore

/// The page a transcript's rows stand on, asked for an answer's menu by whatever on it was clicked.
/// A click on words reaches their label, one on a label with a selection its editor, which asks the
/// label, and one beside the words the page itself.
@MainActor
protocol AnswerMenuHost: NSView {
    var answerMenu: ((NSEvent, URL?, String?) -> NSMenu?)? { get }
}

final class TranscriptPage: FillingStack, AnswerMenuHost {
    var answerMenu: ((NSEvent, URL?, String?) -> NSMenu?)?

    override func menu(for event: NSEvent) -> NSMenu? {
        answerMenu?(event, nil, nil) ?? super.menu(for: event)
    }
}

@MainActor
enum AnswerMenuDoor {
    static func menu(over view: NSView, event: NSEvent, link: URL? = nil, selection: String? = nil) -> NSMenu? {
        var up: NSView? = view
        while let here = up {
            if let host = here as? any AnswerMenuHost { return host.answerMenu?(event, link, selection) }
            up = here.superview
        }
        return nil
    }
}

extension TranscriptViewController {
    /// What a secondary click on an answer opens (`AnswerMenu`), or on its Clean mark: nil over
    /// anything else, whose own menu then answers.
    func answerMenu(for event: NSEvent, link: URL?, selection: String?) -> NSMenu? {
        if let link, CleanMark.owns(link) {
            hoverBar.dismiss()
            return cleanMenu(link)
        }
        let point = canvas.convert(event.locationInWindow, from: nil)
        guard let target = messageTarget(at: point), !target.isPrompt,
            let message = lastState?.messages.last(where: { $0.id == target.messageID })
        else { return nil }
        hoverBar.dismiss()
        return menu(
            AnswerMenu.make(
                for: message, block: answerBlock(at: point), selection: selection, link: link,
                branch: !message.isStreaming && composer.offersBranch(from: message.id),
                modelName: message.modelID.map {
                    ModelBadge.word(
                        for: ModelSelection(providerID: message.providerID ?? "server", modelID: $0),
                        in: composer.catalog)
                }),
            of: message)
    }

    /// Opening or tidying what the mark stands for, and moving the whole chat a stop.
    private func cleanMenu(_ mark: URL) -> NSMenu {
        let menu = NSMenu()
        for choice in CleanMark.choices(mark, surface: .regular) {
            let item = ClosureMenuItem(title: choice.title) { [weak self] in
                TranscriptRow.takeCleanMark(choice.act, at: mark, toast: self?.onToast)
            }
            item.image = NSImage(systemSymbolName: choice.symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        return menu
    }

    private func answerBlock(at point: NSPoint) -> AnswerMenu.Block? {
        guard let index = rowIndex(atCanvasY: point.y), index < renderedRows.count else { return nil }
        switch renderedRows[index].kind {
        case .agentProse(let text, _): return .words(text)
        case .codeBlock(_, let body): return .code(body)
        case .table(let table): return .table(table)
        case .tableDraft(let draft): return .words(draft.reading)
        default: return nil
        }
    }

    private func menu(_ answer: AnswerMenu, of message: ChatMessage) -> NSMenu? {
        guard !answer.sections.isEmpty else { return nil }
        let menu = NSMenu()
        menu.addItem(.sectionHeader(title: answer.heading))
        for (index, section) in answer.sections.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            for entry in section {
                let item = ClosureMenuItem(title: entry.title) { [weak self] in self?.perform(entry.act, on: message) }
                item.image = NSImage(systemSymbolName: entry.symbol, accessibilityDescription: nil)
                menu.addItem(item)
            }
        }
        return menu
    }

    private func perform(_ act: AnswerMenu.Act, on message: ChatMessage) {
        switch act {
        case .openLink(let link): RowKit.ProseLabel.open(link)
        case .copyLink(let link): copy(link.absoluteString)
        case .copyWords(let words): copy(CopiedWords.plain(words))
        case .copyAnswer: copy(MessageHover.words(of: message))
        case .copyPlain: copy(PlainReading.words(of: message))
        case .quote(let quote): composer.insertText(quote)
        case .branch: composer.openBranchChooser(from: message.id)
        }
    }

    private func copy(_ words: String) {
        RowKit.copyToClipboard(words)
        onToast?(Localized.text("Copied"))
    }
}
