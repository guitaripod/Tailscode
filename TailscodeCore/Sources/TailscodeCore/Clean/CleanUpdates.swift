import CodingAgentKit
import Foundation

/// The short lines an agent writes as its background work reports in: one message each, nothing of
/// the person's between them, each one superseding the last. Read whole they are a wall, so at a
/// stop that folds them a run reads as its newest line, whose last word wears the mark that opens the
/// ones before it (`CleanMark`). A line may follow a glance or two at the work's output (`glances` tool calls at
/// most). A reply of substance never folds: one that did more work than that, carries a picture,
/// code or a table, asks the person something, or runs past `longest` words stands as it is and
/// ends the run, as does the message still being written. The harness's notes that the work ended,
/// which set off each line, fold with the lines they set off, unless the work failed; one after the
/// newest line stays, since it opens whatever comes next.
///
/// Where Ironwit draws a turn's work (`workIsHeld`) the words before the turn's last step are already
/// his, and a turn still open may yet hand him its newest: such a line is neither folded nor counted,
/// since opening the fold would show nothing, and never the newest of a run, whose mark would go
/// with it.
public struct CleanUpdates: Sendable, Equatable {
    /// The messages folded under a newer status line.
    public let hidden: Set<String>
    /// What opens each run, by the message of its newest status line, whose words end on it.
    public let bars: [String: CleanBar]

    public static let none = CleanUpdates(hidden: [], bars: [:])

    /// The most words a status line runs to; past it a message is read as a reply of its own.
    public static let longest = 60
    /// The most tool calls a status line follows: reading the output it reports on.
    public static let glances = 3

    public static func read(
        _ messages: [ChatMessage], chat: String?, surface: CleanSurface, turnOpen: Bool,
        workIsHeld: Bool = false, scans: TranscriptScans? = nil
    ) -> CleanUpdates {
        let recipe = CleanSetting.current
        let level = recipe.level(chat: CleanChatLevels.level(for: chat), surface: surface)
        return read(
            messages, level: level, name: recipe.name(of: level), turnOpen: turnOpen, workIsHeld: workIsHeld,
            scans: scans)
    }

    /// The bars name no chat: opening a fold shows lines that were each already short, so it is
    /// not counted toward offering the chat a fuller stop.
    static func read(
        _ messages: [ChatMessage], level: CleanLevel, name: String, turnOpen: Bool,
        workIsHeld: Bool = false, scans: TranscriptScans? = nil
    ) -> CleanUpdates {
        guard level.foldsUpdates else { return .none }
        let scans = scans ?? TranscriptScans()
        let writing = turnOpen ? messages.last?.id : nil
        var hidden: Set<String> = []
        var bars: [String: CleanBar] = [:]
        var run: [String] = []
        var notices: [String] = []
        var waiting: [String] = []
        var afterAssistant = false
        var isPersonsTurn = true
        var workReportedBack = false
        var turnStart = (run: 0, notices: 0)
        func close() {
            defer {
                run.removeAll()
                notices.removeAll()
                waiting.removeAll()
                turnStart = (0, 0)
            }
            guard run.count > 1, let newest = run.last else { return }
            let key = "updates:\(run[0])"
            let unfolded = CleanUnfold.isOpen(key)
            if !unfolded { hidden.formUnion(run.dropLast() + notices) }
            bars[newest] = CleanBar(
                key: key, chat: nil, level: level, name: name, wordsBefore: 0, wordsAfter: 0, writer: nil,
                place: nil, unfolded: unfolded, writing: false, suggestion: nil, folded: run.count - 1)
        }
        func leaveTurnToIronwit() {
            waiting = notices[turnStart.notices...] + waiting
            notices.removeSubrange(turnStart.notices...)
            run.removeSubrange(turnStart.run...)
            if isPersonsTurn { afterAssistant = false }
        }
        for (index, message) in messages.enumerated() {
            if message.role == .system {
                if message.reportsWorkBack, message.parts.allSatisfy(Self.isQuietNote) { waiting.append(message.id) }
                if message.opensHarnessTurn, afterAssistant { workReportedBack = true }
                continue
            }
            if message.role == .user {
                isPersonsTurn = true
            } else if workReportedBack {
                isPersonsTurn = false
                turnStart = (run.count, notices.count)
            }
            workReportedBack = false
            if workIsHeld, message.role == .assistant,
                message.id == writing || scans.steps.scan(of: message, at: index, Self.takesStep)
            {
                leaveTurnToIronwit()
            }
            if afterAssistant, message.role == .assistant, message.id != writing,
                scans.statusLines.scan(of: message, at: index, isStatusLine)
            {
                run.append(message.id)
                notices += waiting
                waiting.removeAll()
            } else {
                close()
            }
            afterAssistant = message.role == .assistant
        }
        scans.statusLines.trim(to: messages.count)
        scans.steps.trim(to: messages.count)
        if workIsHeld, turnOpen { leaveTurnToIronwit() }
        close()
        return CleanUpdates(hidden: hidden, bars: bars)
    }

    private static func isQuietNote(_ part: MessagePart) -> Bool {
        if case .note(let note) = part.kind { return !note.tellsFailure }
        return false
    }

    private static func takesStep(_ message: ChatMessage) -> Bool {
        message.parts.contains { part in
            switch part.kind {
            case .tool: true
            case .reasoning(let words): NeuralTurns.hasWords(words)
            default: false
            }
        }
    }

    /// The key of a message's last words, `"<message id>:<part id>"`, which a run's mark stands after.
    static func lastWords(of message: ChatMessage) -> String? {
        message.parts.last { part in
            guard case .text(let words) = part.kind else { return false }
            return NeuralTurns.hasWords(words)
        }.map { "\(message.id):\($0.id)" }
    }

    /// A finished message of a few words after a glance at most, with nothing kept verbatim and no
    /// question to the person in it. It ends in its words: ones a step followed are narration.
    static func isStatusLine(_ message: ChatMessage) -> Bool {
        guard !message.isStreaming else { return false }
        var words: [String] = []
        var tools = 0
        var endsInWords = false
        for part in message.parts {
            switch part.kind {
            case .text(let text):
                words.append(text)
                if NeuralTurns.hasWords(text) { endsInWords = true }
            case .reasoning(let text):
                if NeuralTurns.hasWords(text) { endsInWords = false }
            case .tool:
                tools += 1
                endsInWords = false
            default: return false
            }
        }
        guard endsInWords, tools <= glances else { return false }
        let text = words.joined(separator: "\n\n")
        let blocks = CleanText.blocks(text)
        guard !blocks.isEmpty, !blocks.contains(where: \.isVerbatim), CleanText.words(text) <= longest else {
            return false
        }
        return CleanDecisions.read(blocks).decisions.isEmpty
    }
}
