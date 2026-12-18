import Foundation

/// Which row of a tidied reply the cascade should be writing, and how far the transcript may show.
///
/// A reply watched being written is held until the model (or the rules, if the model does not
/// land) has a version. That version arrives whole, after the turn is over, and longer than
/// anything the cascade would replay — which is what history looks like, and history is pasted.
/// The rows of one such reply are written in order instead: the first that has not been written
/// is the live row even though the turn is over, and everything after it waits, so a reply that
/// landed as several rows is written from the start rather than pasted and then typed from the end.
public enum CleanWrite {
    /// The row to write, and the exclusive end of the rows to show.
    public struct Window: Equatable, Sendable {
        /// Index of the streamed row the cascade should write from nothing.
        public let live: Int
        /// Exclusive end of the rows a client may put on screen. Everything after `live` waits.
        public let end: Int
    }

    /// `writes` is true for a streamed row born from a reply that was held until it was tidied.
    /// `done` is a row the cascade has already written. Nil when nothing is waiting, so the
    /// ordinary live-row rule applies.
    public static func window(_ writes: [Bool], done: (Int) -> Bool) -> Window? {
        guard let live = writes.indices.first(where: { writes[$0] && !done($0) }) else { return nil }
        return Window(live: live, end: live + 1)
    }
}

/// The tidied rows one screen has written, or found standing when it opened onto its chat.
///
/// A reply stays marked for writing for as long as `CleanDesk` remembers it was watched live, which
/// outlasts the screen that watched it: the phone builds a new screen every time a chat is
/// entered, and a pane takes up a chat another pane was showing. A screen that started from an
/// empty record took every such reply for one just landed, wrote it again from nothing and held
/// back everything under it while it did, so the page shrank to that reply and the reader was
/// thrown up the conversation to watch an old answer being rewritten. So the rows a screen first
/// sees are history, and only a row that arrives while it is showing the chat is written.
public struct CleanWriteLedger: Sendable {
    private var done: Set<String> = []
    private var opened = false

    public init() {}

    public func contains(_ id: String) -> Bool { done.contains(id) }

    /// Records `id` as written. Says whether it was not already.
    @discardableResult
    public mutating func insert(_ id: String) -> Bool { done.insert(id).inserted }

    /// The screen is showing a chat afresh: the next rows it is given are what was already there.
    public mutating func reopen() { opened = false }

    /// The window for these rows, taking the first rows given since the screen opened as written.
    public mutating func window(ids: [String], writes: [Bool]) -> CleanWrite.Window? {
        if !opened, !ids.isEmpty {
            opened = true
            for (id, write) in zip(ids, writes) where write { done.insert(id) }
        }
        return CleanWrite.window(writes) { done.contains(ids[$0]) }
    }
}
