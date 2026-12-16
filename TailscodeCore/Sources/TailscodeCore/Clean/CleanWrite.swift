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
