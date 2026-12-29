/// When the rows on a page are words that were already there, rather than words being written.
///
/// Three things make them so. The screen has just opened onto the chat. A read has brought the
/// conversation up to date after it was opened, dialled again or lost its place
/// (`ConversationState.catchUps`), which for a chat opened from its cache is the second account of
/// it and the first with its last words. Or the page was showing words as they came without
/// writing them, an unfocused pane or a device that wants no motion, and has just begun to.
public struct StandingRows: Sendable {
    private var catchUps: Int?
    private var writes = false

    public init() {}

    /// The page is showing a chat afresh: whatever it is given next was there before it.
    public mutating func reopen() { catchUps = nil }

    /// Whether the rows drawn now were already there. Asked once for every draw.
    public mutating func areFound(catchUps: Int, writes: Bool) -> Bool {
        let found = self.catchUps != catchUps || (writes && !self.writes)
        self.catchUps = catchUps
        self.writes = writes
        return found
    }
}
