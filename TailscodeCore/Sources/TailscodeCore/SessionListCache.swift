import CodingAgentKit
import Foundation
import Synchronization

/// Persists the merged cross-server session list so a cold launch renders the
/// last-known chats instantly instead of empty sections while every server is
/// fetched over Tailscale. Liveness is only trustworthy fresh from the
/// network, so every sign of it is stripped on load (`AgentSession.remembered`) — a
/// cached list can never show phantom live sessions, whatever kept them alive.
public enum SessionListCache {
    private struct Entry: Codable, Equatable {
        let profileID: String
        let profileName: String
        let host: String
        let backendType: AgentType
        let session: AgentSession
    }

    private static let maxEntries = 200

    private static var fileURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("session-list.json")
    }

    public static func load() -> [SessionEntry] {
        (try? Data(contentsOf: fileURL)).map(read) ?? []
    }

    /// The chats a saved listing holds, none of them at work: that was true when it was written.
    static func read(_ data: Data) -> [SessionEntry] {
        guard let cached = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return cached.filter { !$0.session.isSubagent && !DemoMode.isOver(for: $0.profileID) }.map { entry in
            SessionEntry(
                profileID: entry.profileID, profileName: entry.profileName,
                host: entry.host, backendType: entry.backendType, session: entry.session.remembered)
        }
    }

    /// The listing's chats for a reader that asks often, decoded once for each write of the file.
    public static func sessions() -> [AgentSession] {
        let written = (try? FileManager.default.attributesOfItem(atPath: fileURL.path))?[
            .modificationDate] as? Date
        if let held = decoded.withLock({ $0 }), held.written == written { return held.sessions }
        let sessions = load().map(\.session)
        decoded.withLock { $0 = (written, sessions) }
        return sessions
    }

    private static let decoded = Mutex<(written: Date?, sessions: [AgentSession])?>(nil)

    /// What a listing is saved as.
    static func written(_ entries: [SessionEntry]) -> Data? { try? JSONEncoder().encode(kept(entries)) }

    private static func kept(_ entries: [SessionEntry]) -> [Entry] {
        entries.prefix(maxEntries).map {
            Entry(
                profileID: $0.profileID, profileName: $0.profileName, host: $0.host,
                backendType: $0.backendType, session: $0.session)
        }
    }

    public static func save(_ entries: [SessionEntry]) {
        let cached = kept(entries)
        guard lastSaved.withLock({ $0 != cached }) else { return }
        guard let data = try? JSONEncoder().encode(cached) else { return }
        guard lastWritten.withLock({ $0 != data }) else {
            lastSaved.withLock { $0 = cached }
            return
        }
        guard
            (try? data.write(
                to: fileURL,
                options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil
        else { return }
        lastWritten.withLock { $0 = data }
        lastSaved.withLock { $0 = cached }
    }

    /// The bytes the file holds. Every poll and every status change republishes the listing, and
    /// nearly all of them leave the two hundred rows exactly as they were, so a write that would
    /// replace the file with itself is not made.
    private static let lastWritten = Mutex<Data?>(nil)

    /// The rows last encoded. Comparing them costs a fraction of encoding two hundred sessions to
    /// find the bytes unchanged, which every refresh of a busy fleet did.
    private static let lastSaved = Mutex<[Entry]?>(nil)

    private static let heard = Mutex(HeardChats())

    /// The chats with who is working, as the servers last said, or nothing while no listing of
    /// theirs has come since the app was opened or came back. ``load()`` never says who works.
    public static var live: [SessionEntry]? { heard.withLock { $0.entries } }

    /// Posted on the main thread when a chat in ``live`` starts or stops working, for a screen that
    /// says so beside something else.
    public static let workingDidChange = Notification.Name("tailscode.sessionList.workingDidChange")

    @MainActor private static var pending: [SessionEntry]?
    @MainActor private static var writer: Task<Void, Never>?

    /// Coalesces the write storm a busy turn produces — a proto-2 bridge pushes
    /// an upsert every time a status moves — into one encode+write a few seconds
    /// later, off the main actor. The cache exists for the next cold launch, not
    /// for durability, so the trailing edge is the right edge.
    ///
    /// - Parameter listed: the servers were just asked for all of it, rather than one chat having
    ///   moved in a list that may still be the last launch's.
    @MainActor public static func scheduleSave(_ entries: [SessionEntry], listed: Bool = false) {
        if heard.withLock({ $0.hear(entries, listed: listed) }) {
            NotificationCenter.default.post(name: workingDidChange, object: nil)
        }
        pending = entries
        guard writer == nil else { return }
        writer = Task(priority: .utility) { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            writer = nil
            guard let entries = pending else { return }
            pending = nil
            await Task.detached(priority: .utility) { save(entries) }.value
        }
    }

    /// Writes whatever is still pending right now — for app backgrounding or
    /// window close, where the debounce window may never elapse, and after which nobody hears who
    /// is working until the next listing.
    @MainActor public static func flushPendingSave() {
        heard.withLock { $0 = HeardChats() }
        writer?.cancel()
        writer = nil
        guard let entries = pending else { return }
        pending = nil
        save(entries)
    }
    private static let coalescer = SessionListSaveCoalescer<[SessionEntry]>(delay: 2) { save($0) }

    /// The same two-second coalescing as ``scheduleSave(_:)`` for a caller that is not on the main
    /// actor — the Linux client's GTK thread, where libdispatch's main queue is never drained. The
    /// encode and write happen on a utility queue; the newest list wins.
    public static func enqueueSave(_ entries: [SessionEntry]) {
        coalescer.schedule(entries)
    }

    /// Writes whatever ``enqueueSave(_:)`` is holding, now, on the calling thread: for every exit
    /// path, where the coalescing window may never elapse.
    public static func flushEnqueuedSave() {
        coalescer.flush()
    }
}

/// Who is working, as far as it was heard: a chat that moves is only news of the whole once the
/// whole has been listed.
struct HeardChats {
    private(set) var entries: [SessionEntry]?
    private var working: Set<String> = []

    /// Whether the chats at work are others than before.
    @discardableResult
    mutating func hear(_ list: [SessionEntry], listed: Bool) -> Bool {
        guard listed || entries != nil else { return false }
        entries = list
        let now = PeerCandidates.working(list)
        defer { working = now }
        return now != working
    }
}

/// One trailing write of the newest value, `delay` after the first value of a burst, on a serial
/// utility queue; `flush` writes what is pending at once and in order with any write in flight.
final class SessionListSaveCoalescer<Value: Sendable>: @unchecked Sendable {
    private let delay: TimeInterval
    private let write: @Sendable (Value) -> Void
    private let queue = DispatchQueue(label: "tailscode.session-list-cache", qos: .utility)
    private let lock = NSLock()
    private var pending: Value?
    private var scheduled = false

    init(delay: TimeInterval, write: @escaping @Sendable (Value) -> Void) {
        self.delay = delay
        self.write = write
    }

    func schedule(_ value: Value) {
        lock.lock()
        pending = value
        let arm = !scheduled
        scheduled = true
        lock.unlock()
        guard arm else { return }
        queue.asyncAfter(deadline: .now() + delay) { [self] in drain() }
    }

    func flush() {
        queue.sync { drain() }
    }

    var isPending: Bool {
        lock.lock()
        defer { lock.unlock() }
        return pending != nil
    }

    private func drain() {
        lock.lock()
        let value = pending
        pending = nil
        scheduled = false
        lock.unlock()
        if let value { write(value) }
    }
}
