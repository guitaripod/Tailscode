import CodingAgentKit
import Foundation

/// The compactions in a transcript, kept as it grows, so a render can ask whether there are any
/// without walking the conversation on every streamed token: what was found is trusted for as long
/// as the transcript still starts the way it did, and only the newest message counted and the ones
/// after it are read again. Anything else — a message dropped from the middle, a revert, another
/// conversation — is read again from the beginning.
public struct CompactionTally: Sendable {
    private var counted = 0
    private var found: [(index: Int, mark: CompactionMark)] = []
    private var landmarks: [String] = []
    private var promptID: String?

    public init() {}

    public mutating func marks(in messages: [ChatMessage]) -> [CompactionMark] {
        let start: Int
        if counted > 0, messages.count >= counted, standsAsCounted(in: messages) {
            start = counted - 1
            found.removeAll { $0.index >= start }
        } else {
            start = 0
            found = []
        }
        if start == 0 { promptID = nil }
        for index in start..<messages.count {
            if messages[index].role == .user { promptID = messages[index].id }
            for mark in CompactionMark.marks(in: messages[index], promptID: promptID) {
                found.append((index, mark))
            }
        }
        counted = messages.count
        landmarks = Self.places(upTo: messages.count).map { messages[$0].id }
        return found.map(\.mark)
    }

    private func standsAsCounted(in messages: [ChatMessage]) -> Bool {
        let places = Self.places(upTo: counted)
        guard places.count == landmarks.count else { return false }
        for (place, id) in zip(places, landmarks) where messages[place].id != id { return false }
        return true
    }

    /// The first, the middle and the last of the first `count` messages.
    private static func places(upTo count: Int) -> [Int] {
        guard count > 0 else { return [] }
        return Array(Set([0, count / 2, count - 1])).sorted()
    }
}
