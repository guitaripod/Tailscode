import Foundation

/// Which of a conversation's turns the model is given. It holds a few pages at once, so a long
/// conversation is read from its end: the newest turns that fit, whole, and never one with its
/// middle left out.
public enum DeviceChatWindow {
    /// What the model is taken to hold until it has said: the least any of its versions does.
    static let usual = 4_096

    /// The most of the window kept free for the answer, and for what a tool hands back.
    static let answerCeiling = 1_500

    public static func answerTokens(window: Int) -> Int { min(answerCeiling, window / 4) }

    public enum Fit: Sendable, Equatable {
        /// The turns from this one on are read.
        case from(Int)
        /// The newest turn alone is more than the model holds; the tokens it takes and the most it
        /// may.
        case tooLong(takes: Int, most: Int)
    }

    /// - Parameters:
    ///   - weights: what each turn takes, oldest first; the last is the one to be answered.
    ///   - opens: whether a turn may be the first one read, which only the person's may.
    public static func fit(weights: [Int], opens: [Bool], window: Int, fixed: Int) -> Fit {
        let most = max(0, window - fixed - answerTokens(window: window))
        guard let newest = weights.last, newest <= most else {
            return .tooLong(takes: weights.last ?? 0, most: most)
        }
        var room = most
        var start = weights.count - 1
        for index in weights.indices.reversed() {
            guard weights[index] <= room else { break }
            room -= weights[index]
            if opens[index] { start = index }
        }
        return .from(start)
    }

    /// Words of ordinary prose a number of tokens comes to, said roundly.
    public static func words(tokens: Int) -> Int {
        let words = Double(max(0, tokens)) * 0.75
        let step = words >= 2_000 ? 500.0 : 100.0
        return Int((words / step).rounded(.down) * step)
    }
}

/// The room left for what the model looks up during one answer. A small model reads one chat after
/// another when it is let, twenty of them for one question, and answers worse for it: so it is given
/// a few lookups and none of them twice, and what no longer fits is said instead of handed over.
actor DeviceChatRoom {
    /// The most the model looks up for one answer, which ``DeviceChatWords/limits`` tells the person.
    static let mostLookups = 3

    private let model: any DeviceChatModel
    private var left: Int
    private var asked = 0
    private var seen: Set<String> = []
    private var found: [String] = []
    private var running = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(_ tokens: Int, model: any DeviceChatModel) {
        left = tokens
        self.model = model
    }

    nonisolated func holding(_ tool: DeviceChatTool) -> DeviceChatTool {
        DeviceChatTool(
            name: tool.name, purpose: tool.purpose, argument: tool.argument, argumentPurpose: tool.argumentPurpose,
            seeks: tool.seeks, leave: { words in await self.leave("\(tool.name) \(tool.seeks(words))") },
            run: { words in await self.fitted(await tool.run(words)) })
    }

    /// Knows a lookup by what it seeks, which is the same for one chat however the model words its
    /// title. The model asks for several at once, so the last word is only given when
    /// those it was granted have come back.
    private func leave(_ lookup: String) async -> DeviceChatLeave {
        guard asked < Self.mostLookups else {
            if running > 0 { await withCheckedContinuation { waiting.append($0) } }
            return .spent
        }
        asked += 1
        guard seen.insert(lookup).inserted else { return .held("You have this already. Answer from it.") }
        running += 1
        return .granted
    }

    private func fitted(_ output: String) async -> String {
        let weight = await model.weight(of: DeviceChatTurn(.model, output))
        defer { came() }
        guard weight <= left else {
            return "There is no room to read more for this answer. Answer from what you have, and say that you could not read it all."
        }
        left -= weight
        found.append(output)
        return output
    }

    private func came() {
        running -= 1
        guard running <= 0 else { return }
        waiting.forEach { $0.resume() }
        waiting = []
    }

    /// What the person said, with what was found for it.
    func closing(_ said: DeviceChatTurn) -> DeviceChatTurn {
        guard !found.isEmpty else { return said }
        return DeviceChatTurn(
            said.speaker,
            """
            \(said.text)

            This is all that could be looked up for the answer. If the message asked for more than this, say that \
            you read only \(found.count) of them.
            \(found.joined(separator: "\n\n"))
            """,
            pictures: said.pictures)
    }
}
