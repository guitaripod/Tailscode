import Foundation
import TailscodeCore

extension TranscriptRow {
    /// What this row is for the purpose of the air around it. Cards that are blocks in their own
    /// right — a table, a board, a plan, a card that asks something of the reader — take the code
    /// block's gap, so a flat line beside them is not set as tightly as two lines beside each
    /// other. The turn break is not a class: it is a rule, and ``TranscriptGaps`` splits the turn
    /// gap across it.
    var chatClass: ChatRowClass? {
        switch kind {
        case .userText, .peerPrompt, .pastedText, .pendingSend, .queuedSend, .interruption:
            return .prompt
        case .agentProse, .cleanAsking, .cleanHolding:
            return .prose
        case .codeBlock, .table, .tableDraft, .workflow, .designBoard, .taskBoard, .answerless,
            .failed, .interruptedTurn, .providerRetry, .backgroundTurn, .revertBanner, .queuePaused,
            .peerStart, .peerUnseated:
            return .code
        case .reasoning, .tool, .run, .subagent, .subagentGroup, .workflowGroup, .note, .responseStats,
            .brain, .pictureFeed:
            return .furniture
        case .compaction, .modelSeam, .carried, .chapterHeading:
            return .seam
        case .voice:
            return .voice
        case .linkRail:
            return .rail
        case .pictures, .videos:
            return .picture
        case .file:
            return .picture
        case .turnBreak:
            return nil
        }
    }
}

extension TranscriptRow {
    /// Whether this row is a paste folded under the words of its own message, which it belongs to
    /// rather than following as a turn of its own.
    func foldsUnder(_ previous: TranscriptRow) -> Bool {
        guard case .pastedText(_, let messageID) = kind else { return false }
        switch previous.kind {
        case .userText(_, let id), .pastedText(_, let id): return id == messageID
        case .pendingSend(let send, _): return TranscriptRow.echoMessageID(send.id) == messageID
        default: return false
        }
    }
}

/// The margin above each row of a transcript, from `ChatMetrics.gap(from:to:)` over the rows'
/// classes. One function, so the transcript's rhythm is one table and not a spacing per widget.
enum TranscriptGaps {
    /// The top margin of every row in order. The first row has none; a turn break takes half the
    /// turn gap above its rule and the row after it the other half, so a turn is set apart by
    /// the same distance whether or not the rule is drawn between.
    static func margins(for rows: [TranscriptRow], metrics: ChatMetrics) -> [Double] {
        var result: [Double] = []
        result.reserveCapacity(rows.count)
        var previous: ChatRowClass?
        var afterBreak = false
        for (index, row) in rows.enumerated() {
            if row.kind == .turnBreak {
                result.append(index == 0 ? 0 : metrics.turnGap / 2)
                afterBreak = true
                continue
            }
            let next = row.chatClass
            if afterBreak {
                result.append(metrics.turnGap / 2)
            } else if index > 0, row.foldsUnder(rows[index - 1]) {
                result.append(metrics.paragraphGap)
            } else if let next {
                result.append(metrics.gap(from: previous, to: next))
            } else {
                result.append(0)
            }
            afterBreak = false
            previous = next
        }
        return result
    }

    /// The top margin of the row at `index`, which is the entry ``margins(for:metrics:)`` holds for
    /// it. A margin is decided by the row and the one before it and by nothing further back, so a
    /// transcript that changed in one place is re-set from that place and not from the top.
    static func margin(at index: Int, in rows: [TranscriptRow], metrics: ChatMetrics) -> Double {
        let row = rows[index]
        if case .turnBreak = row.kind { return index == 0 ? 0 : metrics.turnGap / 2 }
        if index > 0, case .turnBreak = rows[index - 1].kind { return metrics.turnGap / 2 }
        guard let next = row.chatClass else { return 0 }
        if index > 0, row.foldsUnder(rows[index - 1]) { return metrics.paragraphGap }
        return metrics.gap(from: index > 0 ? rows[index - 1].chatClass : nil, to: next)
    }

    /// The numbers every pointer transcript is laid out with.
    static var metrics: ChatMetrics {
        ChatMetrics.metrics(for: Preferences.chatDensity, input: .pointer)
    }
}
