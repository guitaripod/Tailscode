import CodingAgentKit
import Foundation

/// Everything that waits for this computer's server: one answer for each chat, and one thing asked for
/// where no chat's box is, which stands on a sheet. What is asked for again takes the place of what
/// waited there.
public struct LocalAnswerWaits<Pane: AnyObject, Action> {
    private struct Held {
        let wait: LocalAnswerWait
        let since: Date
        weak var pane: Pane?
        let action: Action
    }

    /// What the server's coming sets going.
    public struct Release {
        /// What goes on where it was asked, with the pane it was asked in.
        public var here: [(wait: LocalAnswerWait, pane: Pane?, action: Action)] = []
        /// Answers to chats their pane shows no more, which are sent without one.
        public var elsewhere: [LocalAnswerErrand] = []
        /// What takes its pane, or waited for so long that it would go out unseen as a surprise.
        public var left: [LocalAnswerWait] = []

        public var isEmpty: Bool { here.isEmpty && elsewhere.isEmpty && left.isEmpty }
    }

    /// How long after it was asked for an answer still goes out with nobody looking at its chat.
    static var patience: TimeInterval { 900 }

    private var held: [Held] = []

    public init() {}

    public var isEmpty: Bool { held.isEmpty }
    public var steers: Bool { held.contains { $0.wait.steers } }
    /// What the sheet was asked for, which is of no chat.
    public var sheet: LocalAnswerWait { held.first { $0.wait.chat == nil }?.wait ?? .nothing }

    public mutating func hold(_ wait: LocalAnswerWait, in pane: Pane?, since: Date = Date(), then action: Action) {
        letGo(of: wait.chat)
        held.append(Held(wait: wait, since: since, pane: pane, action: action))
    }

    /// - Parameter chat: nil for what the sheet was asked for.
    public mutating func letGo(of chat: LiveKey?) {
        held.removeAll { $0.wait.chat == chat }
    }

    public mutating func letGoOfAll() { held = [] }

    /// What waits in the chat a pane shows. It stands in the pane it was asked in, and in another that
    /// shows the chat once that one shows it no more.
    public func wait(in pane: Pane, showing: (Pane) -> LiveKey?) -> LocalAnswerWait? {
        guard let chat = showing(pane), let held = held.first(where: { $0.wait.chat == chat }) else { return nil }
        if let asked = held.pane, asked !== pane, showing(asked) == chat { return nil }
        return held.wait
    }

    /// Everything that waited, sorted by how it goes on now that the server is there. A box that was
    /// written in since holds a draft, which stays where it is.
    /// - Parameters:
    ///   - box: what a pane's box holds, in the form its draft is kept in.
    ///   - draft: what is kept as the draft of a chat no pane may show.
    public mutating func release(
        now: Date = Date(), showing: (Pane) -> LiveKey?, box: (Pane) -> String?,
        draft: (LiveKey) -> String = LocalAnswerWait.draft
    ) -> Release {
        var release = Release()
        for held in held {
            let shown = held.pane.flatMap(showing)
            if held.wait.goesOn(in: shown, words: held.pane.flatMap(box)) {
                release.here.append((held.wait, held.pane, held.action))
                continue
            }
            guard let chat = held.wait.chat, shown != chat, held.wait.isKept(as: draft) else { continue }
            guard let errand = held.wait.errand, now.timeIntervalSince(held.since) < Self.patience else {
                release.left.append(held.wait)
                continue
            }
            release.elsewhere.append(errand)
        }
        held = []
        return release
    }
}

/// An answer sent with no pane to send it, straight to the server that answers its chat now.
public struct LocalAnswerErrand: Sendable, Equatable {
    public let entry: SessionEntry
    let message: String
    /// What the box of its chat held, which is let go of once the answer is out.
    public let words: String?
    let quote: String

    /// Lets go of the kept draft of the chat while it is still what was sent.
    public func forgetDraft() {
        let scope = DraftScope.chat(profileID: entry.profileID, sessionID: entry.session.id)
        if let words, DraftStore.text(for: scope) == words { DraftStore.clear(scope) }
    }

    /// Sends each at once, on the model and level its chat would open on.
    /// - Returns: why one did not go, by its place; nil for one that did.
    public static func send(_ errands: [LocalAnswerErrand], through backend: any CodingAgentBackend) async -> [String?] {
        await withTaskGroup(of: (Int, String?).self) { group in
            for (place, errand) in errands.enumerated() {
                group.addTask {
                    do {
                        try await backend.send(
                            SendPrompt.opening(errand.message, on: errand.entry), to: errand.entry.session.id)
                        return (place, nil)
                    } catch {
                        return (place, AgentErrorText.readable(error))
                    }
                }
            }
            var reasons = [String?](repeating: nil, count: errands.count)
            for await (place, reason) in group { reasons[place] = reason }
            return reasons
        }
    }

    /// What became of the answers whose chats nobody is looking at, said at once.
    /// - Parameters:
    ///   - reasons: what ``send(_:through:)`` gave back.
    ///   - left: what was promised to go out by itself and did not.
    public static func sentence(
        _ errands: [LocalAnswerErrand], reasons: [String?], left: [LocalAnswerWait]
    ) -> String {
        var parts = zip(errands, reasons).map { errand, reason in
            reason.map { Localized.text("“%@” did not go: %@", errand.quote, $0) }
                ?? Localized.text("Sent “%@”", errand.quote)
        }
        parts += left.map { Localized.text("Open “%@” to send “%@”.", $0.entry?.session.title ?? "", $0.quote) }
        return parts.joined(separator: " · ")
    }
}
