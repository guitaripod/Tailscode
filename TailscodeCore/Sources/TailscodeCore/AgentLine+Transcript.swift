import CodingAgentKit
import Foundation

/// What a conversation's latest turn is doing and has done, read from its transcript.
extension AgentLine {
    /// What an agent is doing right now: the call that is out, or the thing a turn does between
    /// calls. Nil when nothing is running.
    public static func doing(in state: ConversationState) -> String? {
        let calls = LiveActivityReading.turnCalls(in: state)
        switch ActivityKind.inFlight(in: state) {
        case .needsApproval?, .needsAnswer?:
            return Localized.text("Waiting for you")
        case .compacting?:
            return Localized.text("Compacting the conversation")
        case .retrying?:
            return Localized.text("Waiting on the provider")
        case .writing?:
            return Localized.text("Writing the answer")
        case .thinking?:
            return Localized.text("Thinking")
        case .usingTool?:
            guard let call = calls.last(where: { outcome(of: $0) == .running }) ?? calls.last
            else { return Localized.text("Working") }
            return words(for: call)
        default:
            return nil
        }
    }

    static let longestObject = 600

    /// The object of the call that is out, in full, for the line under "Doing now". Nil when the
    /// agent is between calls or the call has no object a person could read.
    public static func object(in state: ConversationState) -> AgentObject? {
        guard case .usingTool? = ActivityKind.inFlight(in: state) else { return nil }
        let calls = LiveActivityReading.turnCalls(in: state)
        guard let call = calls.last(where: { outcome(of: $0) == .running }) ?? calls.last else {
            return nil
        }
        let summary = call.summary
        switch summary.kind {
        case .shell:
            guard let command = summary.command ?? summary.title, !command.isEmpty else { return nil }
            return AgentObject(kind: .command, text: bounded(command, to: longestObject))
        case .fileRead, .fileEdit, .fileWrite:
            guard let path = summary.filePath ?? summary.title, !path.isEmpty else { return nil }
            return AgentObject(
                kind: .path, text: path, added: summary.diffStats?.added,
                removed: summary.diffStats?.removed)
        default:
            return nil
        }
    }

    /// The last few steps of the latest turn, newest first. Only the steps asked for are said:
    /// building a call's reading parses its input, which is not a price to pay for a whole turn.
    public static func steps(in state: ConversationState, limit: Int = 5) -> [AgentStep] {
        LiveActivityReading.turnCalls(in: state).suffix(limit).reversed().map { call in
            let summary = call.summary
            let object = object(of: summary, call: call)
            return AgentStep(
                id: call.id, words: words(for: call, summary: summary), outcome: outcome(of: call),
                plain: AgentPlain.words(for: call).text, kind: summary.kind,
                object: object.isEmpty ? nil : bounded(object, to: 120),
                added: summary.diffStats?.added, removed: summary.diffStats?.removed)
        }
    }

    /// The files the latest turn changed, newest last, each once, with the lines its finished edits
    /// and writes added and removed. A file is kept by its path, so two files that share a name are
    /// two files; an edit that failed or has not run yet changed nothing and is not counted.
    public static func edits(in state: ConversationState) -> [WallFile] {
        var order: [String] = []
        var counts: [String: (added: Int, removed: Int)] = [:]
        for call in LiveActivityReading.turnCalls(in: state) where call.status == .completed {
            switch call.summaryKind {
            case .fileEdit, .fileWrite:
                let summary = call.summary
                guard let path = summary.filePath ?? summary.title else { continue }
                if counts[path] == nil { order.append(path) }
                counts[path, default: (0, 0)].added += summary.diffStats?.added ?? 0
                counts[path, default: (0, 0)].removed += summary.diffStats?.removed ?? 0
            default:
                continue
            }
        }
        return order.map {
            WallFile(name: basename($0), added: counts[$0]?.added ?? 0, removed: counts[$0]?.removed ?? 0)
        }
    }

    /// What the agent said last in the latest turn, in plain words and at most `limit` characters;
    /// nil when it has said nothing since the person did.
    public static func said(in state: ConversationState, limit: Int = 280) -> String? {
        for message in state.messages.reversed() {
            if message.role == .user { return nil }
            guard message.role == .assistant else { continue }
            for part in message.parts.reversed() {
                guard case .text(let text) = part.kind else { continue }
                let words = NoticeWords.plain(text).trimmingCharacters(in: .whitespacesAndNewlines)
                if !words.isEmpty { return NoticeWords.cut(words, to: limit) }
            }
        }
        return nil
    }

    /// The agent's own plan, folded from the board calls in the conversation's latest messages.
    /// Bounded by `window` messages so a long conversation costs the same as a short one; a plan
    /// older than that has stopped being the work in hand.
    public static func plan(in state: ConversationState, window: Int = 400) -> TaskBoard? {
        var calls: [ToolCall] = []
        for message in state.messages.suffix(window) where message.role == .assistant {
            for part in message.parts {
                if case .tool(let call) = part.kind, TaskBoard.isBoardCall(call.name) {
                    calls.append(call)
                }
            }
        }
        guard !calls.isEmpty else { return nil }
        let board = TaskBoard.fold(calls)
        return board.isEmpty ? nil : board
    }

    /// The files the latest turn changed, newest last, each once.
    public static func touched(in state: ConversationState, limit: Int = 12) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for call in LiveActivityReading.turnCalls(in: state) {
            switch call.summaryKind {
            case .fileEdit, .fileWrite:
                let summary = call.summary
                guard let path = summary.filePath ?? summary.title else { continue }
                let name = basename(path)
                if seen.insert(name).inserted { names.append(name) }
            default:
                continue
            }
        }
        return Array(names.suffix(limit))
    }
}

extension AgentPlain {
    /// What an agent is doing right now, as `AgentLine.doing` says it but plainly.
    public static func doing(in state: ConversationState) -> PlainLine? {
        let calls = LiveActivityReading.turnCalls(in: state)
        switch ActivityKind.inFlight(in: state) {
        case .needsApproval?, .needsAnswer?:
            return PlainLine(Localized.text("Waiting for you"))
        case .compacting?:
            return PlainLine(Localized.text("Tidying up the conversation to free room"))
        case .retrying?:
            return PlainLine(Localized.text("The AI service is busy, trying again"))
        case .writing?:
            return PlainLine(Localized.text("Writing the answer"))
        case .thinking?:
            return PlainLine(Localized.text("Thinking"))
        case .usingTool?:
            guard let call = calls.last(where: { AgentLine.outcome(of: $0) == .running }) ?? calls.last
            else { return PlainLine(Localized.text("Working")) }
            return words(for: call)
        default:
            return nil
        }
    }
}
