import CodingAgentKit
import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#endif

/// One conversation's waiting messages, whole, on disk.
public struct SendQueueRecord: Sendable, Hashable, Codable {
    public var profileID: String
    public var sessionID: String
    public var items: [QueuedSend]
    public var updatedAt: Date

    public init(profileID: String, sessionID: String, items: [QueuedSend], updatedAt: Date = Date()) {
        self.profileID = profileID
        self.sessionID = sessionID
        self.items = items
        self.updatedAt = updatedAt
    }

    public var key: String { "\(profileID)/\(sessionID)" }
    public var queue: SendQueue { SendQueue(items: items) }
}

/// Every message this device is holding behind a running turn, kept across restarts and keyed
/// by the conversation it was written for.
///
/// A queue lived in whichever object happened to be showing the chat — a view model on the phone,
/// a pane on the desks — and both were the wrong owner. A pane that switched chats carried its
/// queue into the next conversation and drained it there, which is how a message written for one
/// chat was sent into another; and a process that quit took every waiting message with it, which
/// on a phone is the ordinary way a process ends. The owner is the conversation, so the store is
/// keyed the way ``DraftStore`` and ``ResumeStore`` are keyed — profile and session together —
/// and whoever shows that conversation next reads its queue back from here.
///
/// Written through rather than coalesced: a queue changes on a keystroke's worth of events per
/// minute, not per character, and the process dying between an append and the write is precisely
/// the case the store exists for. It is a file rather than a defaults key for the reason the
/// other two are: this is something a person wrote, and corelibs keys its defaults to the running
/// executable.
public enum SendQueueStore {
    public static let capacity = 64

    private static let lock = NSLock()
    private static let fileLock = NSLock()
    nonisolated(unsafe) private static var loaded: [SendQueueRecord]?
    private static let stampLock = NSLock()
    /// The file `loaded` was read from or written as. A take or a change reads the queue fresh
    /// from disk so another process's write is never missed, and with pictures in the queue that
    /// read is megabytes decoded on the press that queues a message; a file nobody has touched
    /// since is the one already in memory, so it is not read again.
    nonisolated(unsafe) private static var stamp: FileStamp?

    private struct FileStamp: Equatable {
        let file: Int
        let size: Int
        let modified: Date

        static func read() -> FileStamp? {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                let file = (attributes[.systemFileNumber] as? NSNumber)?.intValue,
                let size = (attributes[.size] as? NSNumber)?.intValue,
                let modified = attributes[.modificationDate] as? Date
            else { return nil }
            return FileStamp(file: file, size: size, modified: modified)
        }
    }

    private static func remember(_ next: FileStamp?) {
        stampLock.withLock { stamp = next }
    }

    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("queue.json")
    }

    static var unreadableURL: URL { url.appendingPathExtension("unreadable") }

    static var lockURL: URL { url.appendingPathExtension("lock") }

    /// Takes the head of one conversation's queue, atomically across threads and processes.
    ///
    /// Reading the queue, taking its head and saving the rest were three calls, and a pane and a
    /// background watch on one chat could both read the same head between them and both send it.
    /// Here the read comes fresh from disk under the store's lock and an advisory lock on the
    /// file, so a second process holding the same queue cannot take the same message either. Nil
    /// when the conversation holds nothing.
    public static func takeFirst(profileID: String, sessionID: String) -> QueuedSend? {
        takeFirst(profileID: profileID, sessionID: sessionID, where: { _ in true })
    }

    /// The same atomic take, for a head only the caller may send: the device drains the messages
    /// it holds itself and leaves the ones that belong to the server's queue where they are.
    /// Nil when the conversation holds nothing or its head is not one `accepts` wants.
    public static func takeFirst(
        profileID: String, sessionID: String, where accepts: (QueuedSend) -> Bool
    ) -> QueuedSend? {
        lock.lock()
        defer { lock.unlock() }
        fileLock.lock()
        defer { fileLock.unlock() }
        return withFileLock {
            var records = restoreFromDisk()
            guard let index = records.firstIndex(where: {
                $0.profileID == profileID && $0.sessionID == sessionID
            }) else {
                loaded = records
                return nil
            }
            var queue = records[index].queue
            guard let first = queue.items.first, accepts(first) else {
                loaded = records
                return nil
            }
            let head = queue.takeFirst()
            if queue.isEmpty {
                records.remove(at: index)
            } else {
                records[index] = SendQueueRecord(
                    profileID: profileID, sessionID: sessionID, items: queue.items)
            }
            loaded = records
            writeLocked(records)
            return head
        }
    }

    /// Changes one conversation's queue as a single read, edit and write, atomically across
    /// threads and processes, and answers what it holds afterwards.
    ///
    /// A copy a pane keeps in memory and saves whole would put back a message that the store had
    /// already handed to the server in the meantime, which is how a message goes out twice. Every
    /// change is therefore made here, to what the disk holds now.
    @discardableResult
    public static func update(
        profileID: String, sessionID: String, _ change: (inout SendQueue) -> Void
    ) -> SendQueue {
        lock.lock()
        defer { lock.unlock() }
        fileLock.lock()
        defer { fileLock.unlock() }
        return withFileLock {
            var records = restoreFromDisk()
            var queue = records.first {
                $0.profileID == profileID && $0.sessionID == sessionID
            }?.queue ?? SendQueue()
            let before = queue
            change(&queue)
            guard queue != before else {
                loaded = records
                return queue
            }
            records.removeAll { $0.profileID == profileID && $0.sessionID == sessionID }
            if !queue.isEmpty {
                records.append(
                    SendQueueRecord(profileID: profileID, sessionID: sessionID, items: queue.items))
            }
            records = bounded(records)
            loaded = records
            writeLocked(records)
            return queue
        }
    }

    /// Every conversation with something waiting, oldest write first.
    public static func all() -> [SendQueueRecord] {
        lock.lock()
        defer { lock.unlock() }
        return recordsLocked().sorted { $0.updatedAt < $1.updatedAt }
    }

    /// What one conversation is holding, in the order it goes out.
    public static func queue(profileID: String, sessionID: String) -> SendQueue {
        lock.lock()
        defer { lock.unlock() }
        return recordsLocked().first { $0.profileID == profileID && $0.sessionID == sessionID }?
            .queue ?? SendQueue()
    }

    /// Records what a conversation is holding now. An empty queue is a record removed rather than
    /// an empty record kept, so `all()` names only conversations with something to send.
    public static func save(_ queue: SendQueue, profileID: String, sessionID: String) {
        lock.lock()
        var records = recordsLocked()
        records.removeAll { $0.profileID == profileID && $0.sessionID == sessionID }
        if !queue.isEmpty {
            records.append(
                SendQueueRecord(profileID: profileID, sessionID: sessionID, items: queue.items))
        }
        loaded = bounded(records)
        remember(nil)
        let snapshot = loaded ?? []
        lock.unlock()
        write(snapshot)
    }

    public static func clear(profileID: String, sessionID: String? = nil) {
        lock.lock()
        var records = recordsLocked()
        let before = records.count
        records.removeAll {
            $0.profileID == profileID && (sessionID == nil || $0.sessionID == sessionID)
        }
        guard records.count != before else {
            lock.unlock()
            return
        }
        loaded = records
        remember(nil)
        let snapshot = records
        lock.unlock()
        write(snapshot)
    }

    public static func removeAll() {
        lock.lock()
        loaded = []
        remember(nil)
        lock.unlock()
        write([])
    }

    /// Files what is waiting for a moved server's conversations under the server and the ids
    /// they are on now. A message waits with the model it was written for, spelled the old
    /// server's way, so each is respelled, or left to the conversation where the new server has
    /// no match.
    static func rehome(_ move: ChatRehoming) {
        lock.lock()
        var records = recordsLocked()
        guard records.contains(where: { $0.profileID == move.from }) else {
            lock.unlock()
            return
        }
        records = records.map { record in
            guard record.profileID == move.from else { return record }
            var items = record.items
            for index in items.indices { items[index].model = items[index].model.flatMap(move.model) }
            return SendQueueRecord(
                profileID: move.to, sessionID: move.session(record.sessionID), items: items,
                updatedAt: record.updatedAt)
        }
        loaded = records
        remember(nil)
        lock.unlock()
        write(records)
    }

    private static func recordsLocked() -> [SendQueueRecord] {
        if let loaded { return loaded }
        let records = restoreFromDisk()
        loaded = records
        return records
    }

    /// A file that exists but will not decode is put aside rather than treated as absent, so the
    /// next write is not the thing that destroys what a truncated one left behind.
    private static func restoreFromDisk() -> [SendQueueRecord] {
        let current = FileStamp.read()
        if let loaded, let current, stampLock.withLock({ stamp == current }) { return loaded }
        guard let data = try? Data(contentsOf: url) else {
            remember(nil)
            return []
        }
        if let decoded = try? JSONDecoder().decode([SendQueueRecord].self, from: data) {
            remember(current)
            return decoded
        }
        remember(nil)
        try? FileManager.default.removeItem(at: unreadableURL)
        try? FileManager.default.moveItem(at: url, to: unreadableURL)
        return []
    }

    private static func bounded(_ records: [SendQueueRecord]) -> [SendQueueRecord] {
        guard records.count > capacity else { return records }
        return Array(records.sorted { $0.updatedAt > $1.updatedAt }.prefix(capacity))
            .sorted { $0.updatedAt < $1.updatedAt }
    }

    private static func write(_ records: [SendQueueRecord]) {
        fileLock.lock()
        defer { fileLock.unlock() }
        withFileLock { writeLocked(records) }
    }

    private static func writeLocked(_ records: [SendQueueRecord]) {
        let directory = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(records) else {
            remember(nil)
            return
        }
        do {
            try data.write(to: url, options: .atomic)
            remember(FileStamp.read())
        } catch {
            remember(nil)
        }
    }

    /// Runs `body` holding an exclusive advisory lock on the queue's lock file, which another
    /// process taking or saving the queue also takes. A lock file that cannot be opened degrades to
    /// the in-process locks alone rather than to no write at all.
    private static func withFileLock<T>(_ body: () -> T) -> T {
        try? FileManager.default.createDirectory(
            at: lockURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let fd = open(lockURL.path, O_RDWR | O_CREAT, 0o600)
        guard fd >= 0 else { return body() }
        defer { close(fd) }
        while flock(fd, LOCK_EX) != 0, errno == EINTR {}
        defer { _ = flock(fd, LOCK_UN) }
        return body()
    }
}

/// When a waiting message may go, decided once for every client and every watcher.
///
/// The queue drains the moment the turn yields and never while one is running, never while a
/// compaction is, never into a connection whose last send failed, and never while the composer is
/// holding one of its messages open for rewriting — sending it out from under the person editing
/// it is the one thing the queue exists to prevent. A conversation nobody is looking at follows
/// the same rule from a background watch, because a message written for a chat goes when that
/// chat's turn ends, whichever chat is on screen.
///
/// Only the messages this device holds itself are drained here. Where the server keeps the queue
/// it drains it, and a message this device still holds for it (see ``ConversationQueue``) is
/// handed over, not sent. What the device drains waits for the server's queue to be empty, so a
/// command the server could not take does not overtake the messages written before it.
public enum SendQueueDrain {
    public static func mayDrain(_ state: ConversationState, editing: Bool = false) -> Bool {
        state.status.isSettled && state.compaction?.isRunning != true
            && state.lastFailure == nil && !editing && state.queue.isEmpty
    }

    /// The same rule for a surface that sends from the desk: nothing goes while the last send is
    /// still becoming a turn, because the server reads idle for that whole stretch.
    public static func mayDrain(
        _ state: ConversationState, editing: Bool = false, handoff: TurnHandoff
    ) -> Bool {
        !handoff.isOpen && mayDrain(state, editing: editing)
    }
}

extension BackendStatus {
    /// Whether the server has said there is no turn open. `unknown` is a conversation nobody has
    /// told anything yet — the state a chat is in when it is reopened from the cache, a moment
    /// before its first read says whether the turn it was left running has ended — and a queue
    /// that takes it for idle sends its waiting message into a turn that is still going.
    var isSettled: Bool { self == .idle || self == .stable }
}

/// The stretch between a send leaving this device and the server saying the turn it began is
/// running.
///
/// The server reads idle for all of it — the prompt is echoed into the transcript a beat before
/// the status moves — and a queue that asks only whether a turn is running takes that beat for a
/// finished turn and sends the next waiting message into it, then the next, until every message
/// written during one turn has gone out at once. A backend that folds whatever is waiting into one
/// pass (opencode does) then answers the last of them and never the rest. Each send therefore
/// holds the queue until the turn is seen running, or has visibly answered without ever being
/// seen to, or ``patience`` has run out on a turn that never came.
public struct TurnHandoff: Sendable, Equatable {
    /// How long a send may wait to become a turn before the queue stops waiting for it.
    public static let patience: TimeInterval = 45

    private var openedAt: Date?
    private var baseline = 0

    public init() {}

    public var isOpen: Bool { openedAt != nil }

    public mutating func begin(after state: ConversationState?, now: Date = Date()) {
        openedAt = now
        baseline = state?.messages.count ?? 0
    }

    public mutating func end() {
        openedAt = nil
    }

    /// Closes the handoff once the conversation shows the turn: running, or an assistant message
    /// newer than the send with no send of this device's still on its way.
    public mutating func observe(
        _ state: ConversationState, sendsInFlight: Bool, now: Date = Date()
    ) {
        guard let openedAt else { return }
        let answered =
            !sendsInFlight && state.messages.count > baseline
            && state.messages.last?.role == .assistant
        if state.status == .running || state.compaction?.isRunning == true || answered
            || now.timeIntervalSince(openedAt) > Self.patience
        {
            end()
        }
    }
}
