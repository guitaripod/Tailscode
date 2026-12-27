import CodingAgentKit
import Foundation

/// Finding a conversation by what it shipped.
///
/// A chat list is ordered by when a conversation last moved, and a person who runs many an hour
/// cannot find one by that. What they remember is the change: the pill that wraps, the file they
/// were in, a commit they are looking at. Every server that can says which of its conversations
/// made which commit (`WorkObservingBackend`), and this matches a person's words against all of
/// them at once: a commit's subject, the paths it changed, its hash, and the conversation's own
/// title, as one ranked list where each row is a commit that opens the chat that made it.
///
/// The ledgers are read once and matched on this device, so a query costs no round trip: the
/// answer is there before the every-conversation search beside it has heard from its first server.
public enum ShippedSearch {
    /// One server to ask.
    public struct Source: Sendable {
        public let profileID: String
        public let name: String
        public let backend: any CodingAgentBackend

        public init(profileID: String, name: String, backend: any CodingAgentBackend) {
            self.profileID = profileID
            self.name = name
            self.backend = backend
        }
    }

    public enum Coverage: Equatable, Sendable {
        /// The server answered. `complete` is false while it is still reading its own history.
        case read(complete: Bool)
        /// A backend with no such route, or a bridge from before it.
        case cannotSay
        case failed
    }

    public struct Outcome: Equatable, Sendable, Identifiable {
        public let profileID: String
        public let name: String
        public let coverage: Coverage

        public var id: String { profileID }

        public init(profileID: String, name: String, coverage: Coverage) {
            self.profileID = profileID
            self.name = name
            self.coverage = coverage
        }
    }

    /// One commit on one server, with its words folded once so a query is a byte search.
    public struct Entry: Sendable, Hashable, Identifiable {
        public let profileID: String
        public let profileName: String
        public let commit: WorkCommit
        /// The subject, the paths and the conversation's title with its project, lowercased, as
        /// one run of bytes. `subjectEnd` and `pathsEnd` say where each part stops.
        let haystack: ContiguousArray<UInt8>
        let subjectEnd: Int
        let pathsEnd: Int

        public var id: String { "\(profileID)/\(commit.hash)" }

        public init(profileID: String, profileName: String, commit: WorkCommit) {
            self.profileID = profileID
            self.profileName = profileName
            self.commit = commit
            var bytes = ContiguousArray(commit.subject.lowercased().utf8)
            subjectEnd = bytes.count
            for path in commit.paths {
                bytes.append(0x0a)
                bytes.append(contentsOf: path.lowercased().utf8)
            }
            pathsEnd = bytes.count
            bytes.append(0x0a)
            bytes.append(contentsOf: commit.title.lowercased().utf8)
            bytes.append(0x0a)
            bytes.append(contentsOf: commit.project.lowercased().utf8)
            haystack = bytes
        }

        public static func == (lhs: Entry, rhs: Entry) -> Bool {
            lhs.profileID == rhs.profileID && lhs.commit == rhs.commit
                && lhs.profileName == rhs.profileName
        }

        public func hash(into hasher: inout Hasher) {
            hasher.combine(profileID)
            hasher.combine(commit.hash)
        }
    }

    /// Every commit the fleet's conversations are known to have made, newest first.
    public struct Index: Sendable, Equatable {
        public let entries: [Entry]
        public let outcomes: [Outcome]

        public init(entries: [Entry] = [], outcomes: [Outcome] = []) {
            self.entries = entries
            self.outcomes = outcomes
        }

        /// Whether any server could say anything. A fleet where none can has no Shipped section
        /// at all, rather than one that always reads as empty.
        public var answers: Bool {
            outcomes.contains {
                if case .read = $0.coverage { return true }
                return false
            }
        }

        /// The commits one conversation made, newest first.
        public func commits(profileID: String, sessionID: String) -> [WorkCommit] {
            entries.filter { $0.profileID == profileID && $0.commit.sessionID == sessionID }
                .map(\.commit)
        }

        /// The conversation that made a commit, by its hash or any prefix of it.
        public func maker(of hash: String) -> Entry? {
            let wanted = hash.lowercased()
            guard wanted.count >= 4 else { return nil }
            return entries.first { $0.commit.hash.hasPrefix(wanted) }
        }
    }

    /// One result: a commit, the conversation that made it, and why it matched.
    public struct Row: Sendable, Hashable, Identifiable {
        public let entry: Entry
        /// The changed path the words matched, when they matched a path rather than the subject.
        public let path: String?
        /// One sentence from the person's own model on why this is the one. Only ever on the
        /// first row, and only when a model was asked.
        public var why: String?

        public var id: String { entry.id }
        public var profileID: String { entry.profileID }
        public var sessionID: String { entry.commit.sessionID }
        public var commit: WorkCommit { entry.commit }

        public init(entry: Entry, path: String? = nil, why: String? = nil) {
            self.entry = entry
            self.path = path
            self.why = why
        }
    }

    public static let defaultLimit = 1500
    public static let rowLimit = 8

    /// Asks every server for its ledger at once. A server that cannot say or did not answer is an
    /// outcome, never silence, and never holds the others up past the deadline.
    public static func load(
        sources: [Source], since: Date? = nil, limit: Int = defaultLimit, deadline: Double = 12
    ) async -> Index {
        var entries: [Entry] = []
        var outcomes: [Outcome] = []
        await withTaskGroup(of: (found: [Entry], outcome: Outcome).self) { group in
            for source in sources {
                group.addTask {
                    guard let backend = source.backend as? any WorkObservingBackend else {
                        return ([], outcome(source, .cannotSay))
                    }
                    do {
                        let ledger = try await withDeadline(seconds: deadline) {
                            try await backend.work(
                                since: since, limit: limit, sessionID: nil, hash: nil)
                        }
                        guard let ledger else { return ([], outcome(source, .cannotSay)) }
                        return (
                            ledger.commits.map {
                                Entry(
                                    profileID: source.profileID, profileName: source.name,
                                    commit: $0)
                            }, outcome(source, .read(complete: ledger.complete))
                        )
                    } catch {
                        return ([], outcome(source, .failed))
                    }
                }
            }
            for await answer in group {
                entries.append(contentsOf: answer.found)
                outcomes.append(answer.outcome)
            }
        }
        return Index(entries: merged(entries), outcomes: outcomes.sorted { $0.name < $1.name })
    }

    private static func outcome(_ source: Source, _ coverage: Coverage) -> Outcome {
        Outcome(profileID: source.profileID, name: source.name, coverage: coverage)
    }

    private struct Timeout: Error {}

    private static func withDeadline<Value: Sendable>(
        seconds: Double, _ work: @escaping @Sendable () async throws -> Value
    ) async throws -> Value {
        try await withThrowingTaskGroup(of: Value.self) { group in
            group.addTask { try await work() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw Timeout()
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw Timeout() }
            return first
        }
    }

    /// One list, newest first, each commit once. Two machines can both claim a commit: one made
    /// it and the other amended it or carried it across. The claim whose command named the
    /// subject outranks one placed by time, and between equals the first server keeps it.
    static func merged(_ entries: [Entry]) -> [Entry] {
        var kept: [String: Entry] = [:]
        var order: [String] = []
        for entry in entries {
            guard let held = kept[entry.commit.hash] else {
                kept[entry.commit.hash] = entry
                order.append(entry.commit.hash)
                continue
            }
            if entry.commit.sure, !held.commit.sure { kept[entry.commit.hash] = entry }
        }
        return order.compactMap { kept[$0] }.sorted {
            ($0.commit.at, $0.commit.hash) > ($1.commit.at, $1.commit.hash)
        }
    }

    /// Words that say nothing about a change. They are dropped only while other words remain, so
    /// a search for "it" alone still looks for it.
    static let fillers: Set<String> = [
        "a", "an", "the", "on", "in", "of", "to", "at", "is", "it", "its", "and", "or", "for",
        "with", "when", "where", "that", "this", "my", "i", "was", "does", "not",
    ]

    /// The words as the search treats them: lowercased, fillers dropped, and each cut back to its
    /// stem, because a person types the complaint ("the pill wraps") and a commit states the fix
    /// ("Wrap the pill"). A stem is found inside every form of its word.
    public static func terms(in query: String) -> [String] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let telling = words.filter { !fillers.contains($0) }
        return (telling.isEmpty ? words : telling).map(stem)
    }

    /// A word without the ending that marks its tense or number, when what is left is still a
    /// word's worth of letters.
    static func stem(_ word: String) -> String {
        guard word.allSatisfy({ $0.isLetter }) else { return word }
        for ending in ["ing", "ed", "es", "s"] where word.hasSuffix(ending) {
            let cut = word.dropLast(ending.count)
            if cut.count >= 4 { return String(cut) }
        }
        return word
    }

    /// What matching found: the rows, how many commits matched in all, and whether they say
    /// every word or are only the closest there are.
    public struct Found: Sendable, Equatable {
        public let rows: [Row]
        public let total: Int
        /// No commit says every word, so these are the ones that say the most of them.
        public let closest: Bool
    }

    /// The commits that say the words, best first.
    ///
    /// A commit that says every word is a match, and when any does only those are shown. When
    /// none does, the commits that say the most of the words are offered as the closest there
    /// are, since a person's words for a change are rarely the commit's. A word in the subject
    /// outranks one in a path, a path's own file name outranks its folders, and the
    /// conversation's title counts least: the subject is what the commit is for, the rest is
    /// where it happened. A word that is most of a hash finds that commit whatever else it says.
    /// Recency breaks every tie, because the thing being looked for is usually recent.
    public static func match(
        _ query: String, in index: Index, limit: Int = rowLimit
    ) -> Found {
        let words = terms(in: query)
        guard !words.isEmpty else { return Found(rows: [], total: 0, closest: false) }
        let needles = words.map { ContiguousArray($0.utf8) }
        let hash = words.count == 1 && isHash(words[0]) ? words[0] : nil
        var scored: [(said: Int, score: Int, offset: Int, path: String?)] = []
        for (offset, entry) in index.entries.enumerated() {
            if let hash, entry.commit.hash.hasPrefix(hash) {
                scored.append((needles.count, 1000, offset, nil))
                continue
            }
            let found = score(entry, needles: needles)
            guard found.said > 0 else { continue }
            scored.append((found.said, found.score, offset, found.path))
        }
        let whole = scored.filter { $0.said == needles.count }
        let closest = whole.isEmpty
        let kept = closest ? scored.filter { $0.said * 2 >= needles.count } : whole
        let ranked = kept.sorted { lhs, rhs in
            if lhs.said != rhs.said { return lhs.said > rhs.said }
            return lhs.score != rhs.score ? lhs.score > rhs.score : lhs.offset < rhs.offset
        }
        return Found(
            rows: ranked.prefix(limit).map { Row(entry: index.entries[$0.offset], path: $0.path) },
            total: ranked.count, closest: closest && !ranked.isEmpty)
    }

    /// Six or more hex digits with a digit among them: a word that could be a hash and is
    /// unlikely to be a word.
    public static func isHash(_ word: String) -> Bool {
        word.count >= 6 && word.count <= 40 && word.allSatisfy(\.isHexDigit)
            && word.contains(where: \.isNumber)
    }

    /// How many of the words a commit says, and how well.
    private static func score(
        _ entry: Entry, needles: [ContiguousArray<UInt8>]
    ) -> (said: Int, score: Int, path: String?) {
        var total = 0
        var said = 0
        var pathHit: Int?
        entry.haystack.withUnsafeBufferPointer { bytes in
            guard let base = bytes.baseAddress else { return }
            for needle in needles {
                let worth: Int = needle.withUnsafeBufferPointer { word in
                    guard let sought = word.baseAddress, word.count > 0 else { return 0 }
                    if let at = memmem(base, entry.subjectEnd, sought, word.count) {
                        let offset = base.distance(to: at.assumingMemoryBound(to: UInt8.self))
                        return offset == 0 || !isWordByte(base[offset - 1]) ? 4 : 3
                    }
                    let pathsCount = entry.pathsEnd - entry.subjectEnd
                    if pathsCount > 0,
                        let at = memmem(base + entry.subjectEnd, pathsCount, sought, word.count)
                    {
                        let offset = base.distance(to: at.assumingMemoryBound(to: UInt8.self))
                        if pathHit == nil { pathHit = offset }
                        var end = offset
                        while end < entry.pathsEnd, base[end] != 0x0a { end += 1 }
                        return bytes[offset..<end].contains(0x2f) ? 1 : 2
                    }
                    let tail = bytes.count - entry.pathsEnd
                    if tail > 0, memmem(base + entry.pathsEnd, tail, sought, word.count) != nil {
                        return 1
                    }
                    return 0
                }
                if worth > 0 { said += 1 }
                total += worth
            }
        }
        return (said, total, pathHit.flatMap { path(in: entry, at: $0) })
    }

    private static func isWordByte(_ byte: UInt8) -> Bool {
        (byte >= 0x30 && byte <= 0x39) || (byte >= 0x61 && byte <= 0x7a) || byte >= 0x80
    }

    /// The path a byte offset of the haystack falls in, as the commit spells it.
    private static func path(in entry: Entry, at offset: Int) -> String? {
        var start = entry.subjectEnd
        for path in entry.commit.paths {
            let end = start + 1 + path.lowercased().utf8.count
            if offset < end { return path }
            start = end
        }
        return nil
    }
}
