import CodingAgentKit
import Foundation

/// One picture of a turn: one the agent looked at, one it made, or one it only named.
public struct SeenPicture: Sendable, Equatable, Identifiable {
    /// The address it is fetched by, which names the call as well as the file, so every version of
    /// one file is a picture of its own.
    public let id: String
    public let file: FileReference
    public let name: String
    /// Whether a call wrote it, whether the model was handed it, and whether the chat shows it.
    public internal(set) var isMade: Bool
    public internal(set) var isLookedAt: Bool
    public internal(set) var isShown: Bool
    /// What the step that made it or looked at it said it was doing, where it said.
    public let caption: String?
    /// Which version of its picture this is, from one, and how many the turn has.
    public internal(set) var version: Int
    public internal(set) var versions: Int
    public let series: String
    /// The rows of the transcript that draw it, by `PictureShowing.key(message:part:)`.
    public let rows: [String]

    public var kindWords: String {
        if isShown { return Localized.text("Shown to you") }
        if isMade { return Localized.text("Made") }
        return Localized.text("Looked at")
    }

    /// "Version 5 of 12", or nothing for a picture there is one of.
    public var versionWords: String? {
        versions > 1 ? Localized.text("Version %1$@ of %2$@", "\(version)", "\(versions)") : nil
    }

    /// The line a viewer puts under its name: which version it is, whose it was, what the step was.
    public var story: String {
        [versionWords, versionWords == nil || !isShown ? kindWords : nil, caption]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// Every picture of one turn, in the order the agent worked through them, under the words it said on
/// the way: what the model saw.
public struct PictureFeed: Sendable, Equatable {
    /// A stretch of the work: what the agent said before it, and the pictures that followed.
    public struct Section: Sendable, Equatable, Identifiable {
        public let id: String
        public let words: String?
        public let at: Date
        public internal(set) var pictures: [SeenPicture]
    }

    public enum Filter: Int, Sendable, CaseIterable {
        case all
        case made
        case lookedAt

        public var title: String {
            switch self {
            case .all: return Localized.text("All")
            case .made: return Localized.text("Made")
            case .lookedAt: return Localized.text("Looked at")
            }
        }

        func holds(_ picture: SeenPicture) -> Bool {
            switch self {
            case .all: return true
            case .made: return picture.isMade
            case .lookedAt: return picture.isLookedAt
            }
        }
    }

    public let turn: String
    public let isOpen: Bool
    public internal(set) var sections: [Section]

    public var pictures: [SeenPicture] { sections.flatMap(\.pictures) }
    public var count: Int { sections.reduce(0) { $0 + $1.pictures.count } }

    /// The feed as it is read: the newest work first, each stretch in the order it happened.
    public func newestFirst(_ filter: Filter = .all) -> [Section] {
        sections.reversed().compactMap { section in
            guard filter != .all else { return section }
            var kept = section
            kept.pictures = section.pictures.filter(filter.holds)
            return kept.pictures.isEmpty ? nil : kept
        }
    }

    /// The picture a row of the transcript draws.
    public func picture(row key: String) -> SeenPicture? {
        for section in sections {
            if let found = section.pictures.first(where: { $0.rows.contains(key) }) { return found }
        }
        return nil
    }

    /// The versions of the picture `id` is one of, oldest first.
    public func versions(of id: String) -> [SeenPicture] {
        let all = pictures
        guard let series = all.first(where: { $0.id == id })?.series else { return [] }
        return all.filter { $0.series == series }
    }

    public var title: String { PictureFeedLine.title(isOpen: isOpen) }
    public var subtitle: String { PictureGalleryReading.label(count: count) }
}

/// The line after a turn's pictures that opens everything the agent worked through.
public struct PictureFeedLine: Sendable, Equatable, Hashable {
    /// The id of the message that began the turn, which is what `TurnPictures.feed` is asked for.
    public let turn: String
    public let count: Int
    public let isOpen: Bool
    /// The newest pictures of the turn, newest last, for the small stack the line wears.
    public let newest: [FileReference]

    public static let stack = 3

    public var key: String { "seen:\(turn)" }

    static func title(isOpen: Bool) -> String {
        isOpen ? Localized.text("What the model sees") : Localized.text("What the model saw")
    }

    public var title: String { Self.title(isOpen: isOpen) }
    public var countWords: String { "\(count)" }
    public var spoken: String { "\(title), \(PictureGalleryReading.label(count: count))" }
}

/// Which of a turn's pictures, videos and songs the chat shows, and which are the work on the way there.
///
/// An agent asked for one picture makes it thirty times and looks at each: the reader wants the
/// thirtieth. So a turn that has ended shows the pictures its closing words name, the words after its
/// last call, because that is where an agent hands over what it was asked for. A turn still at work has
/// handed over nothing, so it shows only what its words name by where it is: what it makes and looks at
/// meanwhile is the model's to see, and a strip of it pushed the conversation off the page. A turn that
/// ended and names nothing shows the newest version of each picture (`PictureSeries`) with the ones the
/// same call made beside it, or, where that is more than `most`, only what its last call made. Everything
/// else is behind one line, `PictureFeedLine`, which opens the whole of it as a feed.
///
/// What is played follows the same rule, decided together with the pictures: words that name a picture
/// leave out the clips the turn cut on the way, and the other way round. The feed is of pictures alone.
///
/// `PictureShowing` decides first which of the pictures tools handed back were meant to be seen at
/// all; this only ever takes more away. Pictures from the web and the person's own are neither's.
///
/// Read for every word of an answer, so a turn is decided again only when one of its messages holds
/// something new: each finding carries a stamp, and a turn whose stamps are what they were is what
/// it was.
public enum TurnPictures {
    /// The most pictures a turn shows when nothing says which it is about.
    public static let most = 6

    public struct Reading: Sendable, Equatable {
        /// The rows to leave out, by `PictureShowing.key(message:part:)`.
        public let unshown: Set<String>
        /// The line each turn wears, by the id of the message it is drawn after.
        public let lines: [String: PictureFeedLine]

        public static let none = Reading(unshown: [], lines: [:])
    }

    /// Reads a transcript whose named media is already among its parts (`MediaMentions.expanded`).
    public static func read(
        in messages: some Sequence<ChatMessage>, turnOpen: Bool = false, scans: TranscriptScans? = nil
    ) -> Reading {
        let scans = scans ?? TranscriptScans()
        var unshown = PictureShowing.unshown(in: messages, scans: scans)
        var lines: [String: PictureFeedLine] = [:]
        var turn = Turn()
        var count = 0
        func close(open: Bool) {
            guard turn.hasMedia else { return }
            let decided = scans.turnPictures.decision(of: turn, open: open, handed: unshown)
            unshown.formUnion(decided.unshown)
            if let line = decided.line, let anchor = decided.anchor { lines[anchor] = line }
        }
        for (index, message) in messages.enumerated() {
            count += 1
            if message.role == .user {
                close(open: false)
                turn = Turn(id: message.id)
                continue
            }
            guard message.role == .assistant else { continue }
            turn.take(scans.seenPictures.scan(of: message, at: index, Scan.init), of: message.id)
        }
        scans.seenPictures.trim(to: count)
        close(open: turnOpen)
        return Reading(unshown: unshown, lines: lines)
    }

    /// The whole of one turn's pictures, for the feed. `messages` are the conversation's own, before
    /// anything was added to them.
    public static func feed(turn id: String, in messages: [ChatMessage], turnOpen: Bool) -> PictureFeed? {
        guard let start = messages.firstIndex(where: { $0.id == id }) else { return nil }
        let after = messages.index(after: start)
        let end = messages[after...].firstIndex { $0.role == .user } ?? messages.endIndex
        let first = messages[start].role == .user ? after : start
        let isOpen = turnOpen && end == messages.endIndex
        let own = MediaMentions.expanded(Array(messages[first..<end]), turnOpen: isOpen)
        let reading = read(in: own, turnOpen: isOpen)
        var turn = Turn(id: id)
        for message in own where message.role == .assistant { turn.take(Scan(message), of: message.id) }
        let entries = turn.entries()
        let shown = Set(entries.indices.filter { entries[$0].isShown(hiding: reading.unshown) })
        var totals: [String: Int] = [:]
        for entry in entries { totals[entry.series, default: 0] += 1 }
        var counted: [String: Int] = [:]
        var sections: [PictureFeed.Section] = []
        var words = Words(own)
        for (index, entry) in entries.enumerated() {
            counted[entry.series, default: 0] += 1
            let picture = SeenPicture(
                id: entry.id, file: entry.file, name: MediaTileReading.name(of: entry.file),
                isMade: entry.isMade, isLookedAt: entry.isHanded, isShown: shown.contains(index),
                caption: words.caption(of: entry), version: counted[entry.series] ?? 1,
                versions: totals[entry.series] ?? 1, series: entry.series, rows: entry.rows)
            let said = words.said(before: entry)
            if sections.last?.id == said.id {
                sections[sections.count - 1].pictures.append(picture)
            } else {
                sections.append(
                    PictureFeed.Section(id: said.id, words: said.words, at: said.at, pictures: [picture]))
            }
        }
        return PictureFeed(turn: id, isOpen: isOpen, sections: sections)
    }

    /// The feed behind every line a finished conversation shows, by turn, for one that is read inside
    /// another: a subagent's own, whose messages nobody keeps once its rows are built.
    public static func feeds(in messages: [ChatMessage]) -> [String: PictureFeed] {
        let turns = read(in: MediaMentions.expanded(messages)).lines.values.map(\.turn)
        return Dictionary(
            turns.compactMap { turn in feed(turn: turn, in: messages, turnOpen: false).map { (turn, $0) } },
            uniquingKeysWith: { first, _ in first })
    }

    /// The feed of the turn a message belongs to, for a picture opened out of the transcript.
    public static func feed(around message: String, in messages: [ChatMessage], turnOpen: Bool) -> PictureFeed? {
        guard let at = messages.firstIndex(where: { $0.id == message }) else { return nil }
        let start = messages[...at].lastIndex { $0.role == .user }
        let turn = start.map { messages[$0].id } ?? messages.first { $0.role == .assistant }?.id
        return turn.flatMap { feed(turn: $0, in: messages, turnOpen: turnOpen) }
    }

    /// One picture as a turn meets it.
    struct Entry: Equatable {
        var id: String
        var file: FileReference
        let path: String?
        let series: String
        var message: String
        var part: Int
        /// The call that made it, which is what a batch has in common.
        var call: String?
        var isMade = false
        var isHanded = false
        /// The rows that draw it, by `PictureShowing.key(message:part:)`.
        var rows: [String] = []
        /// Whether words name it, and where the last of them stand.
        var named: (message: String, part: Int)?

        static func == (left: Entry, right: Entry) -> Bool {
            left.id == right.id && left.rows == right.rows
        }

        func isShown(hiding unshown: Set<String>) -> Bool {
            rows.contains { !unshown.contains($0) }
        }
    }

    /// What one message holds that bears on its turn's pictures.
    struct Scan {
        fileprivate enum Found {
            case made(FileReference, call: String, part: Int)
            case handed(FileReference, path: String?, part: Int, key: String)
            case named(FileReference, path: String, part: Int, key: String)
            /// A row the client builds for a file a call made, which is the made picture itself. It
            /// stands after the turn's words, so it may be met before the call it belongs to.
            case row(url: String, key: String)
        }

        fileprivate var found: [Found] = []
        fileprivate var played: [Played] = []
        fileprivate var hasCall = false
        /// The words after the message's last call, or all of them when it makes none.
        fileprivate var closing: [(text: String, part: Int)] = []
        fileprivate let stamp = Stamps.next()

        init(_ message: ChatMessage) {
            var call: ToolCall?
            for (index, part) in message.parts.enumerated() {
                switch part.kind {
                case .tool(let tool):
                    call = tool
                    hasCall = true
                    closing.removeAll(keepingCapacity: true)
                    for file in tool.made ?? [] where MediaKind.of(file) == .picture {
                        found.append(.made(file, call: tool.id, part: index))
                    }
                case .text(let text):
                    if !text.isEmpty { closing.append((text, index)) }
                case .file(let file):
                    if let clip = Played(file, of: message, part: part, at: index) {
                        played.append(clip)
                        continue
                    }
                    guard (file.mime ?? "").hasPrefix("image/"), WebPicture.address(of: file) == nil else {
                        continue
                    }
                    let key = PictureShowing.key(message: message.id, part: part.id)
                    guard MediaMentions.isMention(part.id), let url = file.url,
                        let path = ServerFile.path(of: file)
                    else {
                        guard let call else { continue }
                        let named = ["filePath", "file_path", "path"].lazy
                            .compactMap { call.input?[$0]?.stringValue }.first
                        found.append(
                            .handed(file, path: file.path ?? named ?? file.filename, part: index, key: key))
                        continue
                    }
                    found.append(
                        MediaMentions.isNaming(file, by: message.id)
                            ? .named(file, path: path, part: index, key: key) : .row(url: url, key: key))
                default:
                    continue
                }
            }
        }
    }

    /// A video or a song a turn named or made, which one row of the transcript plays.
    fileprivate struct Played {
        let path: String
        let part: Int
        let key: String
        let isNamed: Bool

        init?(_ file: FileReference, of message: ChatMessage, part: MessagePart, at index: Int) {
            guard MediaMentions.isMention(part.id), MediaKind.of(file)?.isPlayed == true, let path = file.path
            else { return nil }
            self.path = path
            self.part = index
            key = PictureShowing.key(message: message.id, part: part.id)
            isNamed = MediaMentions.isNaming(file, by: message.id)
        }
    }

    /// A number no two findings share, so a turn's findings are told apart without comparing them.
    private enum Stamps {
        private static let lock = NSLock()
        nonisolated(unsafe) private static var last: UInt64 = 0
        static func next() -> UInt64 {
            lock.withLock {
                last += 1
                return last
            }
        }
    }

    /// The messages of one turn that hold pictures, what is played, or the words that close it.
    struct Turn {
        var id: String?
        fileprivate var scans: [(message: String, scan: Scan)] = []
        fileprivate var hasMedia = false

        init(id: String? = nil) { self.id = id }

        mutating func take(_ scan: Scan, of message: String) {
            if id == nil { id = message }
            if !scan.found.isEmpty || !scan.played.isEmpty { hasMedia = true }
            scans.append((message, scan))
        }

        fileprivate var stamps: [UInt64] { scans.map(\.scan.stamp) }

        fileprivate var played: [(message: String, clip: Played)] {
            scans.flatMap { message, scan in scan.played.map { (message, $0) } }
        }

        /// Every picture once, in the order the agent met them. One that was made and then looked at
        /// is one picture, and one of a file that has been written again since is another.
        fileprivate func entries() -> [Entry] {
            var entries: [Entry] = []
            var byURL: [String: Int] = [:]
            var newest: [String: Int] = [:]
            var rows: [(url: String, key: String)] = []
            func add(_ entry: Entry) {
                byURL[entry.id] = entries.count
                if let path = entry.path { newest[path] = entries.count }
                entries.append(entry)
            }
            for (message, scan) in scans {
                for found in scan.found {
                    switch found {
                    case .made(let file, let call, let part):
                        guard let url = file.url, byURL[url] == nil, let path = file.path else { continue }
                        if let at = newest[path], !entries[at].isMade, !entries[at].isHanded {
                            byURL[url] = at
                            entries[at].id = url
                            entries[at].file = file
                            entries[at].message = message
                            entries[at].part = part
                            entries[at].call = call
                            entries[at].isMade = true
                            continue
                        }
                        var entry = Entry(
                            id: url, file: file, path: path, series: PictureSeries.key(of: path),
                            message: message, part: part)
                        entry.call = call
                        entry.isMade = true
                        add(entry)
                    case .handed(let file, let path, let part, let key):
                        if let path, let at = newest[path], entries[at].isMade, !entries[at].isHanded {
                            entries[at].isHanded = true
                            entries[at].rows.append(key)
                            continue
                        }
                        var entry = Entry(
                            id: file.url ?? key, file: file, path: path,
                            series: PictureSeries.key(of: path ?? key), message: message, part: part)
                        entry.isHanded = true
                        entry.rows = [key]
                        add(entry)
                    case .named(let file, let path, let part, let key):
                        if let at = newest[path] {
                            entries[at].rows.append(key)
                            entries[at].named = (message, part)
                            continue
                        }
                        var entry = Entry(
                            id: file.url ?? key, file: file, path: path, series: PictureSeries.key(of: path),
                            message: message, part: part)
                        entry.rows = [key]
                        entry.named = (message, part)
                        add(entry)
                    case .row(let url, let key): rows.append((url, key))
                    }
                }
            }
            for row in rows { if let at = byURL[row.url] { entries[at].rows.append(row.key) } }
            return entries
        }

        /// The words after the turn's last call, with where each stands.
        fileprivate var closing: [(message: String, part: Int, text: String)] {
            var words: [(message: String, part: Int, text: String)] = []
            for (message, scan) in scans {
                if scan.hasCall { words.removeAll(keepingCapacity: true) }
                words += scan.closing.map { (message, $0.part, $0.text) }
            }
            return words
        }
    }

    fileprivate struct Decision {
        let stamps: [UInt64]
        let isOpen: Bool
        let unshown: [String]
        let line: PictureFeedLine?
        let anchor: String?
    }

    /// The turns already decided, kept by the chat (`TranscriptScans`).
    struct Decisions {
        private var held: [String: Decision] = [:]
        /// How many turns were decided, for the tests that say what a word may cost.
        private(set) var made = 0

        fileprivate mutating func decision(
            of turn: Turn, open: Bool, handed unshown: Set<String>
        ) -> Decision {
            let id = turn.id ?? ""
            let stamps = turn.stamps
            if let before = held[id], before.isOpen == open, before.stamps == stamps { return before }
            made += 1
            let decided = TurnPictures.decide(turn, id: id, stamps: stamps, open: open, handed: unshown)
            held[id] = decided
            return decided
        }
    }

    private static func decide(
        _ turn: Turn, id: String, stamps: [UInt64], open: Bool, handed unshown: Set<String>
    ) -> Decision {
        let entries = turn.entries()
        let standing = entries.indices.filter { entries[$0].isShown(hiding: unshown) }
        let played = turn.played
        var chosen: Set<Int>
        var playing: Set<String>
        if open {
            chosen = newest(of: standing.filter { entries[$0].named != nil }, entries)
            playing = newest(of: played.map(\.clip).filter(\.isNamed))
        } else {
            chosen = closing(of: turn, among: standing, entries)
            playing = closing(of: turn, among: played)
            if chosen.isEmpty, playing.isEmpty {
                chosen = newest(of: standing, entries)
                playing = newest(of: played.map(\.clip))
            }
        }
        var hidden = played.map(\.clip.key).filter { !playing.contains($0) }
        for (index, entry) in entries.enumerated() {
            let rows = entry.rows.filter { !unshown.contains($0) }
            hidden += chosen.contains(index) ? Array(rows.dropFirst()) : rows
        }
        let line =
            entries.count > chosen.count
            ? PictureFeedLine(
                turn: id, count: entries.count, isOpen: open,
                newest: entries.suffix(PictureFeedLine.stack).map(\.file)) : nil
        return Decision(
            stamps: stamps, isOpen: open, unshown: hidden, line: line, anchor: entries.first?.message)
    }

    /// The pictures the words after the turn's last call name.
    private static func closing(of turn: Turn, among standing: [Int], _ entries: [Entry]) -> Set<Int> {
        let words = turn.closing
        guard !words.isEmpty else { return [] }
        return Set(
            standing.filter { index in
                let entry = entries[index]
                if let named = entry.named,
                    words.contains(where: { $0.message == named.message && $0.part < named.part })
                {
                    return true
                }
                guard let path = entry.path else { return false }
                let name = PictureShowing.basename(path)
                guard PictureShowing.isNameable(name), entry.id == newestID(named: name, entries) else {
                    return false
                }
                return words.contains { $0.text.contains(name) }
            })
    }

    /// The rows of what is played that the words after the turn's last call name.
    private static func closing(of turn: Turn, among played: [(message: String, clip: Played)]) -> Set<String> {
        guard !played.isEmpty else { return [] }
        let words = turn.closing
        return Set(
            played.filter { message, clip in
                if clip.isNamed, words.contains(where: { $0.message == message && $0.part < clip.part }) { return true }
                let name = PictureShowing.basename(clip.path)
                return PictureShowing.isNameable(name) && words.contains { $0.text.contains(name) }
            }.map(\.clip.key))
    }

    /// The rows of the newest version of everything played, or of the last alone where those are too many.
    private static func newest(of played: [Played]) -> Set<String> {
        var last: [String: String] = [:]
        for clip in played { last[PictureSeries.clipKey(of: clip.path)] = clip.key }
        guard last.count > most, let final = played.last else { return Set(last.values) }
        return [final.key]
    }

    private static func newestID(named name: String, _ entries: [Entry]) -> String? {
        entries.last { $0.path.map { PictureShowing.basename($0) == name } ?? false }?.id
    }

    /// The newest version of each picture, with the ones its call made beside it. More of them than
    /// `most` are the pieces of some work rather than its result, so then it is the last call's alone.
    private static func newest(of standing: [Int], _ entries: [Entry]) -> Set<Int> {
        var last: [String: Int] = [:]
        for index in standing { last[entries[index].series] = index }
        let kept = standing.filter { index in
            guard let newest = last[entries[index].series] else { return false }
            if index == newest { return true }
            guard let call = entries[index].call else { return false }
            return call == entries[newest].call
        }
        guard kept.count > most, let final = kept.last else { return Set(kept) }
        let beside = kept.filter { $0 == final || (entries[$0].call != nil && entries[$0].call == entries[final].call) }
        return Set(beside.suffix(most))
    }

    /// What the agent said and did around its pictures, read once the feed is opened.
    private struct Words {
        private let messages: [String: ChatMessage]
        private var said: (id: String, words: String?, at: Date)
        private var at: (message: Int, part: Int) = (0, 0)
        private let order: [ChatMessage]

        init(_ messages: [ChatMessage]) {
            order = messages.filter { $0.role == .assistant }
            self.messages = Dictionary(order.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            said = (order.first?.id ?? "", nil, order.first?.createdAt ?? .distantPast)
        }

        /// The last words before a picture, which head the stretch it belongs to.
        mutating func said(before entry: Entry) -> (id: String, words: String?, at: Date) {
            while at.message < order.count {
                let message = order[at.message]
                let isLast = message.id == entry.message
                while at.part < message.parts.count, !isLast || at.part < entry.part {
                    if case .text(let text) = message.parts[at.part].kind,
                        let line = Self.heading(text)
                    {
                        said = ("\(message.id):\(message.parts[at.part].id)", line,
                            message.parts[at.part].startedAt ?? message.createdAt)
                    }
                    at.part += 1
                }
                if isLast { break }
                at = (at.message + 1, 0)
            }
            return said
        }

        func caption(of entry: Entry) -> String? {
            guard let parts = messages[entry.message]?.parts else { return nil }
            for part in parts.prefix(entry.part + 1).reversed() {
                guard case .tool(let call) = part.kind else { continue }
                if let said = call.input?["description"]?.stringValue, !said.isEmpty { return said }
                return nil
            }
            return nil
        }

        /// The last line of a paragraph as plain words, which is where an agent says what it does next.
        private static func heading(_ text: String) -> String? {
            let lines = text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard let line = lines.last(where: { !$0.isEmpty && !$0.hasPrefix("```") }) else { return nil }
            let plain = NoticeWords.plain(line)
            return plain.isEmpty ? nil : plain
        }
    }
}
