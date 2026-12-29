import AppKit
import CodingAgentKit
import TailscodeCore

extension CleanReading {
    /// What follows a reply's words: its mark on its last run of prose, even with code or a table
    /// after it, or by itself under a reply with no prose, then its questions.
    func append(_ shown: CleanShown, key: String, of message: ChatMessage, to rows: inout [TranscriptRow]) {
        if let bar = bar(under: shown, key: key, of: message) { Self.mark(bar, lastOf: key, in: &rows) }
        if let asking = asking(shown, key: key) {
            rows.append(TranscriptRow(key: "\(key):asking", kind: .cleanAsking(asking)))
        }
    }

    /// Hangs the mark on the reply's last run of prose, so it costs no line of its own.
    private static func mark(_ bar: CleanBar, lastOf key: String, in rows: inout [TranscriptRow]) {
        for index in rows.indices.reversed().prefix(while: { rows[$0].key.hasPrefix("\(key):s") }) {
            guard case .agentProse(let text, let rendered) = rows[index].kind else { continue }
            rows[index] = TranscriptRow(
                key: rows[index].key, kind: .agentProse(text: text, rendered: marked(rendered, with: bar)))
            return
        }
        rows.append(
            TranscriptRow(
                key: "\(key):clean", kind: .agentProse(text: "", rendered: marked(NSAttributedString(), with: bar))))
    }

    /// The glyph after the last word, in the dimmest ink unless a model wrote the short version,
    /// faded while a model is still writing it, and pressed through its address (`CleanMark`).
    private static func marked(_ words: NSAttributedString, with bar: CleanBar) -> NSAttributedString {
        let font = MacTheme.Ramp.font(.rowMeta)
        let ink = (bar.writer == nil ? MacTheme.Color.tertiaryLabel : MacTheme.Color.mark)
            .withAlphaComponent(bar.writing ? 0.45 : 1)
        guard
            let image = NSImage(systemSymbolName: CleanMark.symbol(bar), accessibilityDescription: CleanMark.spoken(bar))?
                .withSymbolConfiguration(
                    NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
                        .applying(NSImage.SymbolConfiguration(hierarchicalColor: ink)))
        else { return words }
        let result = NSMutableAttributedString(attributedString: words)
        var tail = result.length > 0 ? result.attributes(at: result.length - 1, effectiveRange: nil) : [:]
        tail[.link] = nil
        tail[.attachment] = nil
        tail[.toolTip] = nil
        let lead = (tail[.font] as? NSFont) ?? MacTheme.Ramp.font(.answer)
        tail[.font] = lead
        if result.length > 0 { result.append(NSAttributedString(string: "\u{00A0}", attributes: tail)) }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(
            x: 0, y: (lead.capHeight - image.size.height) / 2, width: image.size.width, height: image.size.height)
        let glyph = NSMutableAttributedString(attachment: attachment)
        var marked = tail
        marked[.link] = CleanMark.address(bar)
        marked[.toolTip] = CleanMark.spoken(bar)
        glyph.addAttributes(marked, range: NSRange(location: 0, length: glyph.length))
        result.append(glyph)
        return result
    }
}

extension TranscriptRow {
    /// The Clean mark a reply's last words end on, if they end on one, with what it says, so the
    /// press is offered to a reader who cannot point at the glyph.
    static func cleanMark(in rendered: NSAttributedString) -> (address: URL, spoken: String)? {
        guard rendered.length > 0 else { return nil }
        let end = rendered.length - 1
        guard let address = rendered.attribute(.link, at: end, effectiveRange: nil) as? URL, CleanMark.owns(address),
            let spoken = rendered.attribute(.toolTip, at: end, effectiveRange: nil) as? String
        else { return nil }
        return (address, spoken)
    }
    /// What a mark's menu offers, for a reader who cannot open it.
    @MainActor
    static func cleanVerbs(
        _ mark: (address: URL, spoken: String), context: TranscriptContext?
    ) -> [NSAccessibilityCustomAction] {
        CleanMark.choices(mark.address, surface: .regular).map { choice in
            RowKit.verb(choice.act == .toggle ? mark.spoken : choice.title) { [weak context] in
                takeCleanMark(choice.act, at: mark.address, toast: context?.toast)
            }
        }
    }

    /// Does what a mark's menu says, and says where the chat landed when it moved a stop.
    @MainActor
    static func takeCleanMark(_ act: CleanMark.Choice.Act, at address: URL, toast: ((String) -> Void)?) {
        guard let level = CleanMark.take(act, at: address, surface: .regular) else { return }
        toast?("\(CleanSetting.current.name(of: level)) · \(level.caption)")
    }
}
