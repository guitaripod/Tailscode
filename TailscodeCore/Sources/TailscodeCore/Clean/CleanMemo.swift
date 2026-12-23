import Foundation

/// What a pure reading of a piece of a reply said, by the piece. A reply is read again with every
/// word that arrives, and all of its sentences but the one being written are the ones read a moment
/// ago, so remembering what each said leaves only that one to read.
///
/// It keeps what was asked for lately and no more: when `capacity` readings have come in, the ones
/// not asked for since the last time that happened are gone.
final class CleanMemo<Value: Sendable>: @unchecked Sendable {
    /// A piece longer than this is read every time rather than kept.
    static var longest: Int { 4_096 }

    private let capacity: Int
    private let lock = NSLock()
    private var recent: [String: Value] = [:]
    private var earlier: [String: Value] = [:]

    init(capacity: Int = 1_024) {
        self.capacity = max(1, capacity)
    }

    /// How many readings are held, for a check of the bound.
    var count: Int { lock.withLock { recent.count + earlier.count } }

    func value(of text: String, _ read: (String) -> Value) -> Value {
        guard text.utf8.count <= Self.longest else { return read(text) }
        if let known = known(text) { return known }
        let made = read(text)
        lock.withLock { keep(made, for: text) }
        return made
    }

    private func known(_ text: String) -> Value? {
        lock.withLock {
            if let value = recent[text] { return value }
            guard let value = earlier[text] else { return nil }
            keep(value, for: text)
            return value
        }
    }

    private func keep(_ value: Value, for text: String) {
        if recent.count >= capacity {
            earlier = recent
            recent = [:]
        }
        recent[text] = value
    }
}
