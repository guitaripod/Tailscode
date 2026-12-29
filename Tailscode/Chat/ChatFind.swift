import CodingAgentKit
import Foundation
import TailscodeCore

/// What a row answers a text search with, and how matches are ordered — toolkit-free so the
/// find bar can stay about chrome while this stays about the transcript.
enum ChatFind {
    /// The same fields the desktop transcripts index: prose, code, tool names and their output,
    /// file names, subagent titles, seams and errors.
    static func searchText(for row: ChatRow, brain: (String) -> String = { _ in "" }) -> String {
        switch row.content {
        case .text(let text):
            return text
        case .code(let block):
            return "\(block.language ?? "") \(block.source)"
        case .table(let table):
            return (table.header + table.rows.flatMap { $0 }).joined(separator: " ")
        case .tableDraft(let draft):
            return draft.reading
        case .activity(let steps):
            return steps.map { step in
                switch step {
                case .reasoning(let text): return text
                case .tool(let call):
                    return "\(call.name) \(call.title ?? "") \(call.output?.prefix(4000) ?? "")"
                }
            }.joined(separator: " ")
        case .brain(let brainRow):
            return brain(brainRow.turnID)
        case .subagent(let card):
            return "\(card.agentType ?? "") \(card.title)"
        case .workflow(let run):
            return "\(run.name) \(run.summary ?? "") \(run.result ?? "")"
        case .workflowGroup(let group):
            guard !group.expanded else { return group.reading.title }
            return group.runs.map { "\($0.name) \($0.summary ?? "") \($0.result ?? "")" }
                .joined(separator: " ")
        case .subagentGroup(let group):
            return group.title
        case .peer(let card):
            return [card.run.name, card.run.machine, card.run.step, card.run.headline, card.run.failure]
                .compactMap { $0 }.joined(separator: " ")
        case .peerGroup(let group):
            return group.runs.map(\.name).joined(separator: " ")
        case .compaction(let row):
            return row.compaction?.summary ?? "compaction"
        case .taskBoard(let board):
            return board.items.map(\.subject).joined(separator: " ")
        case .designBoard(let sighting):
            let reading = DesignCardReading.make(sighting: sighting, board: nil)
            return "\(reading.title) \(reading.detail)"
        case .file(let reference), .image(let reference):
            return reference.filename ?? reference.path ?? ""
        case .timestamp:
            return ""
        case .failed(let turn):
            return "\(turn.title) \(turn.reason)"
        case .answerless(let turn):
            return "\(turn.title) \(turn.detail)"
        case .responseStats(let stats):
            return stats.spoken
        case .cleanHolding, .pictureFeed:
            return ""
        case .cleanAsking(let asking):
            return asking.decisions.map(\.question).joined(separator: " ")
        case .linkRail(let run):
            return run.addresses.joined(separator: " ")
        case .pictures(let files), .videos(let files):
            return files.map { $0.filename ?? $0.path ?? "" }.joined(separator: " ")
        case .note(let line):
            return line.text
        case .modelSeam(let seam):
            return seam.line
        case .voice(let voice):
            return voice.name
        case .chapterHeading(let heading):
            return heading.label + " " + heading.title
        case .asker(let task):
            return PeerReading.asks(task)
        case .carried(let reading):
            return reading.line
        case .pasted(let paste):
            return paste.text
        }
    }

    /// One match per row that contains the needle, in transcript order. Empty needle matches nothing.
    static func matchingIDs(
        needle: String, orderedIDs: [String], rowsByID: [String: ChatRow],
        brain: (String) -> String = { _ in "" }
    ) -> [String] {
        let key = TextNeedle(needle.trimmingCharacters(in: .whitespaces))
        guard !key.isEmpty else { return [] }
        return orderedIDs.filter { id in
            guard let row = rowsByID[id] else { return false }
            return key.isIn(searchText(for: row, brain: brain))
        }
    }

    /// Where the cursor should land after a retarget or a re-scan that kept a previous hit.
    static func cursor(
        matches: [String], previousID: String?, previousCursor: Int, retarget: Bool
    ) -> Int {
        if matches.isEmpty { return 0 }
        if retarget { return matches.count - 1 }
        if let previousID, let kept = matches.firstIndex(of: previousID) { return kept }
        return min(previousCursor, matches.count - 1)
    }
}
