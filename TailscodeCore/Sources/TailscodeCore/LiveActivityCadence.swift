import Foundation

/// How often a working Live Activity is written again.
///
/// Every write wakes the widget extension to draw every presentation of the card, and a card
/// written at each change of tool kept that extension running for hours a day, the largest drain
/// on the phone's battery. So work moving on (a tool, a line, the pulse) waits until `progressGap`
/// has passed since the card was last written and is written as it stands by then, while a card
/// that starts, comes to need the person or stops needing them, or settles is written at once.
/// The gap sits inside `LiveActivityQuiet.after`, so a card still moving never reads as quiet
/// between two writes. tailscode-server pushes by the same rule.
///
/// While the app is in front the gap is `unseenGap`: iOS shows neither the island nor the Lock
/// Screen over the app a card belongs to, so a write then is a drawing nobody sees, and what waited
/// is written as the app leaves the screen. A card tailscode-server pushes is written here only
/// when a push is overdue (`pushedSlack`), so one piece of news is never drawn twice.
public enum LiveActivityCadence {
    public static let progressGap: TimeInterval = 30
    public static let unseenGap: TimeInterval = 300
    /// How much later than the server's own push this process says the same news itself.
    public static let pushedSlack: TimeInterval = 8

    /// The least time between two writes of work moving on.
    public static func gap(unseen: Bool, serverPushes: Bool) -> TimeInterval {
        if unseen { return unseenGap }
        return serverPushes ? progressGap + pushedSlack : progressGap
    }

    /// When a change to a card may be written: now when it cannot wait, otherwise once the gap
    /// since the last write, whoever made it, has passed.
    public static func writeAt(
        urgent: Bool, lastWrite: Date, now: Date, unseen: Bool = false, serverPushes: Bool = false
    ) -> Date {
        guard !urgent else { return now }
        return max(now, lastWrite.addingTimeInterval(gap(unseen: unseen, serverPushes: serverPushes)))
    }

    /// Whether a change from one detail to another cannot wait: the turn came to need the person,
    /// or stopped needing them.
    public static func isUrgent(from shown: LiveActivityDetail?, to next: LiveActivityDetail?) -> Bool {
        (shown?.wantsYou ?? false) != (next?.wantsYou ?? false)
    }
}
