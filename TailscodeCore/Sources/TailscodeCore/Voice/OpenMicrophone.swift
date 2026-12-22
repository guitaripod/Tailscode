import Foundation

/// Whether anything in the app is listening: a dictation, a call. Whoever opens a microphone keeps
/// what `hold()` answers for as long as it is open, and what plays for pleasure is quiet until the
/// last of those is let go. An audio session cannot be asked instead: its category stays a recording
/// one long after the microphone has closed.
public final class OpenMicrophone: Sendable {
    public static let changed = Notification.Name("tailscode.microphone.changed")

    private final class Count: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0

        var isAny: Bool { lock.withLock { value > 0 } }

        /// Whether that opened the first or closed the last.
        func add(_ step: Int) -> Bool {
            lock.withLock {
                let before = value > 0
                value += step
                return before != (value > 0)
            }
        }
    }

    private static let count = Count()

    public static var isOpen: Bool { count.isAny }

    public static func hold() -> OpenMicrophone { OpenMicrophone() }

    private init() {
        if Self.count.add(1) { NotificationCenter.default.post(name: Self.changed, object: nil) }
    }

    deinit {
        if Self.count.add(-1) { NotificationCenter.default.post(name: Self.changed, object: nil) }
    }
}
