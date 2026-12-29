import CodingAgentKit
import Foundation

/// A chat the machine paused to free memory, in the words every client says it in.
///
/// Said short in a row and whole in the chat's own card. The size is there because it is the one
/// thing a person can act on: a chat that held fourteen gigabytes is a build that could ask for less.
public enum PendingReading {
    /// The line under the row's title.
    public static func line(_ pending: PendingWork?) -> String {
        guard pending?.picksUp != false else { return Localized.text("Stopped to free memory, waits for you") }
        guard let size = size(pending) else { return Localized.text("Paused to free memory, goes on by itself") }
        return Localized.text("Paused to free %@, goes on by itself", size)
    }

    public static func title(_ pending: PendingWork) -> String {
        pending.picksUp ? Localized.text("Paused to free memory") : Localized.text("Stopped to free memory")
    }

    public static func detail(_ pending: PendingWork, now: Date = Date()) -> String {
        let when = InterruptedTurnReading.elapsed(from: pending.since, to: now)
        guard pending.picksUp else {
            return Localized.text(
                "The computer ran out of memory every time this went on, the last time %@. It waits for you now.", when)
        }
        guard let size = size(pending) else {
            return Localized.text(
                "The computer ran out of memory, so this was paused %@. It goes on by itself once there is room.", when)
        }
        return Localized.text(
            "The computer ran out of memory and this held %@ of it, so it was paused %@. It goes on by itself once there is room.",
            size, when)
    }

    /// What it held, nil where nobody measured it.
    static func size(_ pending: PendingWork?) -> String? {
        guard let bytes = pending?.bytes, bytes > 0 else { return nil }
        return MediaReading.size(bytes)
    }

    /// The two things a person can do about it, from a row's menu or its card.
    public static var resumeTitle: String { Localized.text("Continue now") }
    public static var dismissTitle: String { Localized.text("Let it go") }
}
