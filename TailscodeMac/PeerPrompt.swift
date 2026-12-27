import AppKit
import CodingAgentKit
import TailscodeCore

/// A sent message that named peers, read the way the box wrote it (docs/model-swarm.md §3.5): the
/// person's words with every `@handle` drawn as its chip again, the roster the bridge wrote after
/// them gone, and a `<peer-task>` header folded to the line that says who asked: the lead of a peer's
/// chat, or another of the person's chats that has a question for this one (docs/chat-links.md §4.4).
enum PeerPrompt {
    /// A chip standing in a prompt's words, at its UTF-16 range.
    struct Placed: Hashable {
        let range: NSRange
        let handle: String
        let chip: PeerChip
    }

    /// The message's words with its peer tags taken off, the roster it carried, and whether another of
    /// the person's chats wrote it. The header over a peer chat's first message becomes a row of its
    /// own ahead of the words, and so does a question's wherever in the chat it was put.
    static func read(
        _ text: String, key: String, isFirst: Bool, into rows: inout [TranscriptRow]
    ) -> (words: String, roster: [PeerRosterLine], isAsk: Bool) {
        guard PeerMark.mayHold(text) else { return (text, [], false) }
        let split = PeerMark.split(text)
        let isAsk = split.task?.isAsk == true
        if isFirst || isAsk, let task = split.task {
            rows.append(TranscriptRow(key: "\(key):task", kind: .peerTask(task)))
        }
        return (split.words, split.roster, isAsk)
    }

    /// The prompt's word rows told where their chips stand, and whose words they are.
    static func marked(_ rows: [TranscriptRow], roster: [PeerRosterLine], isAsk: Bool = false) -> [TranscriptRow] {
        guard !roster.isEmpty || isAsk else { return rows }
        return rows.map { row in
            guard case .userText(let text, _) = row.kind else { return row }
            var marked = row
            marked.isAsk = isAsk
            marked.peerSpans = spans(in: text, roster: roster)
            marked.peerRoster = roster
            return marked
        }
    }

    /// Where the roster's handles stand in `words`, by Core's own reading: the words read again with
    /// the roster written after them, offset past any leading space the reading trims.
    static func spans(in words: String, roster: [PeerRosterLine]) -> [PeerSpan] {
        let lines = roster.map { "@" + $0.handles.joined(separator: ", @") + ": " + $0.facts }
        let block = "<peers lead=\"\" machine=\"\">\n" + lines.joined(separator: "\n") + "\n</peers>"
        let lead = words.prefix(while: \.isWhitespace).count
        return PeerMark.split(words + "\n\n" + block).spans.map { span in
            var shifted = span
            shifted.start += lead
            return shifted
        }
    }

    /// The chips a prompt row draws, each at the range its `@handle` holds in the words.
    static func chips(_ row: TranscriptRow) -> [Placed] {
        guard case .userText(let text, _) = row.kind, !row.peerSpans.isEmpty else { return [] }
        let characters = Array(text)
        return row.peerSpans.compactMap { span in
            guard span.start + span.length <= characters.count else { return nil }
            let location = String(characters[..<span.start]).utf16.count
            let length = String(characters[span.start..<(span.start + span.length)]).utf16.count
            return Placed(
                range: NSRange(location: location, length: length), handle: span.handle,
                chip: chip(span.handle, roster: row.peerRoster))
        }
    }

    /// A chip as the roster names it: the name from the handle, the model from the roster's
    /// words for its line, and a copy for each `handle-n` the bridge wrote for it.
    static func chip(_ handle: String, roster: [PeerRosterLine]) -> PeerChip {
        let line = roster.first { $0.handles.contains(handle) }
            ?? roster.first { $0.handles.contains { isCopy($0, of: handle) } }
        if let chip = line?.chatChip { return chip }
        let copies = line.map { found in found.handles.contains(handle) ? 1 : found.handles.filter { isCopy($0, of: handle) }.count } ?? 1
        let label = line.map { found in
            found.facts.components(separatedBy: ", ").first.map { first in
                first.components(separatedBy: " on ").dropLast().joined(separator: " on ")
            } ?? found.facts
        } ?? handle
        return PeerChip(
            name: name(of: handle), model: label.isEmpty ? handle : label, label: label, copies: copies,
            server: PeerServerRef(id: "", name: ""))
    }

    private static func isCopy(_ candidate: String, of handle: String) -> Bool {
        guard candidate.hasPrefix(handle + "-") else { return false }
        return Int(candidate.dropFirst(handle.count + 1)) != nil
    }

    /// "qwen-2" reads "Qwen 2": a handle's words, the first capitalised.
    static func name(of handle: String) -> String {
        let words = handle.split(separator: "-").map(String.init)
        guard let first = words.first else { return handle }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + words.dropFirst()).joined(separator: " ")
    }

    /// `text` with each chip drawn over its `@handle`, last first so earlier ranges hold. A range
    /// the fold cut off, or one that no longer says its handle, is left as words.
    @MainActor
    static func wearing(_ chips: [Placed], _ text: NSAttributedString, font: NSFont) -> NSAttributedString {
        guard !chips.isEmpty else { return text }
        let worn = NSMutableAttributedString(attributedString: text)
        let string = worn.string as NSString
        for placed in chips.sorted(by: { $0.range.location > $1.range.location }) {
            guard NSMaxRange(placed.range) <= string.length,
                string.substring(with: placed.range) == "@" + placed.handle
            else { continue }
            let attributes = worn.attributes(at: placed.range.location, effectiveRange: nil)
            let chip = NSMutableAttributedString(attachment: PeerChipAttachment(chip: placed.chip, font: font))
            chip.addAttributes(attributes, range: NSRange(location: 0, length: chip.length))
            if let link = placed.chip.chat.flatMap({ URL(string: $0.link) }) {
                chip.addAttribute(.link, value: link, range: NSRange(location: 0, length: chip.length))
            }
            worn.replaceCharacters(in: placed.range, with: chip)
        }
        return worn
    }

    /// "Asked by Opus in “Mushroom game”", the folded header's words, or "Opus asks from “Store page”"
    /// over a question.
    static func askedLine(_ task: PeerTaskHeader) -> String {
        guard !task.isAsk else { return PeerReading.asks(task) }
        return PeerReading.askedBy(
            PeerAskedBy(machine: task.machine, sessionID: "", title: task.chat, model: task.lead, run: task.run))
    }

    /// The folded header: who asked from which chat, on which machine, in which role, and a press
    /// that opens the lead's chat.
    @MainActor
    static func taskLine(_ task: PeerTaskHeader, context: TranscriptContext) -> NSView {
        guard !task.isAsk else { return ChatAskerLine.make(task) }
        var words = "⤷ " + askedLine(task)
        if !task.machine.isEmpty { words += " · " + task.machine }
        let label = RowKit.label(words, font: MacTheme.Ramp.font(.seamFootnote), color: MacTheme.Color.secondaryLabel)
        label.lineBreakMode = .byTruncatingTail
        var views: [NSView] = [label]
        if let role = task.role { views.append(PeerCardView.tag(PeerReading.role(role))) }
        views.append(RowKit.label("›", font: MacTheme.Ramp.font(.seamFootnote), color: MacTheme.Color.tertiaryLabel))
        let row = NSStackView(views: views)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 6
        let press = PressSurface(content: row)
        press.onPress = { [weak context] in context?.openPeerLead?() }
        press.toolTip = Localized.text("Open %@'s chat", task.leadName)
        press.setAccessibilityLabel(words)
        return press
    }
}
