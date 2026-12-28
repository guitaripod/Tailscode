import Foundation

/// A switch in the defaults that is asked for far more often than it is turned: while a row is built,
/// a pill is worded, a frame is waited for. The defaults of a desktop that is not Apple's are made
/// again whole at the first read after any write, eight milliseconds and more with a person's
/// settings in them, so a pick that files itself and then asks for a flag was late for the frame it
/// was seen in. The flag is read once and then known, because the one road that turns it passes here.
/// Apple's defaults cost nothing to ask and are changed from outside the process, so there they are asked.
struct HeldFlag: Sendable {
    private final class Known: @unchecked Sendable {
        let lock = NSLock()
        var value: Bool?
    }

    private let key: String
    private let known = Known()

    init(_ key: String) { self.key = key }

    var isOn: Bool {
        #if os(Linux)
            known.lock.withLock {
                if let value = known.value { return value }
                let value = UserDefaults.standard.bool(forKey: key)
                known.value = value
                return value
            }
        #else
            UserDefaults.standard.bool(forKey: key)
        #endif
    }

    /// What the flag was just turned to, wherever it was written.
    func turned(to value: Bool) { known.lock.withLock { known.value = value } }
}
