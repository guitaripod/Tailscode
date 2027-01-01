import CodingAgentKit
import Foundation

/// What kind of media a file is, read from its type or, failing that, its extension.
public enum MediaKind: String, Sendable, CaseIterable {
    case picture
    case video
    case audio
    /// A 3D model, which a client shows as something to turn (`Model3DReading`).
    case model
    /// Words or a page to read (`DocumentKind`), which a client that has a reader shows as a card.
    case document

    /// Whether a player opens it, rather than an eye or a hand.
    public var isPlayed: Bool { self == .video || self == .audio }

    /// The kind and type a path's extension names, or nil for anything that is not media.
    public static func of(path: String) -> (kind: MediaKind, mime: String)? {
        guard let dot = path.lastIndex(of: "."), path[dot...].count > 1 else { return nil }
        let ext = path[path.index(after: dot)...].lowercased()
        guard !ext.contains("/") else { return nil }
        return types[ext]
    }

    public static func of(_ file: FileReference) -> MediaKind? {
        guard !MediaMisses.isMissed(file) else { return nil }
        let mime = (file.mime ?? "").lowercased()
        if mime.hasPrefix("image/") { return .picture }
        if mime.hasPrefix("video/") { return .video }
        if mime.hasPrefix("audio/") { return .audio }
        if mime.hasPrefix("model/") { return .model }
        return (file.filename ?? file.path).flatMap { of(path: $0)?.kind }
    }

    /// Whether AVFoundation plays a file of this extension. WebM, Matroska and Ogg are mpv's alone,
    /// so an Apple client says it cannot play them rather than showing a player that never starts.
    public static func playsOnApple(path: String) -> Bool {
        guard let dot = path.lastIndex(of: ".") else { return false }
        return applePlayable.contains(path[path.index(after: dot)...].lowercased())
    }

    private static let applePlayable: Set<String> = [
        "mp4", "m4v", "mov", "mp3", "m4a", "aac", "wav", "flac", "aif", "aiff", "caf",
    ]

    private static let types: [String: (kind: MediaKind, mime: String)] = [
        "png": (.picture, "image/png"), "jpg": (.picture, "image/jpeg"),
        "jpeg": (.picture, "image/jpeg"), "gif": (.picture, "image/gif"),
        "webp": (.picture, "image/webp"), "heic": (.picture, "image/heic"),
        "heif": (.picture, "image/heif"), "avif": (.picture, "image/avif"),
        "bmp": (.picture, "image/bmp"), "tif": (.picture, "image/tiff"),
        "tiff": (.picture, "image/tiff"),
        "mp4": (.video, "video/mp4"), "m4v": (.video, "video/x-m4v"),
        "mov": (.video, "video/quicktime"), "webm": (.video, "video/webm"),
        "mkv": (.video, "video/x-matroska"),
        "mp3": (.audio, "audio/mpeg"), "m4a": (.audio, "audio/mp4"), "aac": (.audio, "audio/aac"),
        "wav": (.audio, "audio/wav"), "flac": (.audio, "audio/flac"), "ogg": (.audio, "audio/ogg"),
        "oga": (.audio, "audio/ogg"), "opus": (.audio, "audio/ogg"), "aif": (.audio, "audio/aiff"),
        "aiff": (.audio, "audio/aiff"), "caf": (.audio, "audio/x-caf"),
        "blend": (.model, "model/x-blend"), "usdz": (.model, "model/vnd.usdz+zip"),
        "usd": (.model, "model/vnd.usd"), "usda": (.model, "model/vnd.usd"),
        "usdc": (.model, "model/vnd.usd"), "glb": (.model, "model/gltf-binary"),
        "gltf": (.model, "model/gltf+json"), "fbx": (.model, "model/x-fbx"),
        "obj": (.model, "model/obj"), "stl": (.model, "model/stl"), "ply": (.model, "model/x-ply"),
        "md": (.document, "text/markdown"), "markdown": (.document, "text/markdown"),
        "html": (.document, "text/html"), "htm": (.document, "text/html"),
    ]
}

/// Media an agent shows by writing where it is.
///
/// An agent that renders a picture, cuts a clip or bounces a song tells the person where it put it,
/// and until now that was words: a path nobody on a phone can open. A reply that names a file by
/// its absolute path (or a home-relative `~/` one) and a media extension now carries the file
/// itself, drawn right after the paragraph that names it the way a picture a tool handed back is
/// drawn, fetched from the machine the conversation runs on. The decision is Core's so the three
/// clients draw the same files for the same words.
///
/// Only settled words count: a path is complete only once the sentence around it is, so a reply
/// still streaming, and the newest message of a turn still open (which a bridge does not mark as
/// streaming), is read when it settles, never once per token. A path may hold spaces, in its
/// directories or its name, wherever it is written: a line of its own, a code span, a link, or a
/// sentence that names it after a colon. A command is not a showing, so inside fenced code a path
/// counts only when it is the whole line. A turn shows each file once, after the last paragraph
/// that names it, or, when no words do, the last call's version of it, and a picture a tool already handed back in that turn under the same name is left
/// to `PictureShowing`, which draws it from its own copy.
public enum MediaMentions {
    /// The part id a mention is drawn under, after the text part `part` that names it.
    public static func partID(after part: String, index: Int) -> String { "\(part)\(marker)\(index)" }

    /// Whether a part id (bare, or `"messageID:partID"`) is one `partID(after:index:)` made. Asked
    /// of every part of a transcript each time its rows are built, so it reads the id's end and
    /// never searches it.
    public static func isMention(_ partID: String) -> Bool {
        let bytes = partID.utf8
        var end = bytes.endIndex
        while end > bytes.startIndex, isDigit(bytes[bytes.index(before: end)]) { end = bytes.index(before: end) }
        guard end < bytes.endIndex else { return false }
        return bytes[..<end].reversed().starts(with: marker.utf8.reversed())
    }

    /// Whether a mention's file was named by the words of `message`, rather than proved to have been
    /// made by a call (`ToolCall.made`), which its address says: it carries the one or the other.
    static func isNaming(_ file: FileReference, by message: String) -> Bool {
        guard let path = file.path else { return false }
        return file.url == ServerFile.reference(path: path, mime: file.mime, revision: message).url
    }

    private static func isDigit(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x39 }

    private static let marker = "#media"

    /// The messages with each settled reply's named media added after the text that names it, or
    /// `messages` itself when no reply names any. `turnOpen` says the newest message is still
    /// being written, and `scans` is what the chat found in these messages last time. `documents` is
    /// for a client that draws a document it is handed: any other keeps the words that name one.
    ///
    /// A document is also found by a shorter name when a call of the turn wrote it, because an agent
    /// that has just written `docs/plan.md` says so, and never where the project is.
    public static func expanded(
        _ messages: [ChatMessage], turnOpen: Bool = false, scans: TranscriptScans? = nil, documents: Bool = false
    ) -> [ChatMessage] {
        let scans = scans ?? TranscriptScans()
        let writing = turnOpen ? messages.indices.last : nil
        var placements: [Placement] = []
        var turnStart = 0
        var turnPlacements: [String: Placement] = [:]
        var order: [String] = []
        var made: [(path: String, mime: String, kind: MediaKind, revision: String)] = []
        var madeAt: [String: Int] = [:]
        var lastSaid: (message: Int, part: Int)?
        var lastPart: (message: Int, part: Int)?
        var written: [String] = []
        var shortNames: [(message: Int, part: Int, name: String)] = []
        func closeTurn(before end: Int) {
            defer {
                written.removeAll(keepingCapacity: true)
                shortNames.removeAll(keepingCapacity: true)
                made.removeAll(keepingCapacity: true)
                madeAt.removeAll(keepingCapacity: true)
                lastSaid = nil
                lastPart = nil
            }
            if let anchor = lastSaid ?? lastPart {
                for file in made where turnPlacements[file.path] == nil {
                    order.append(file.path)
                    turnPlacements[file.path] = Placement(
                        message: anchor.message, part: anchor.part, path: file.path,
                        kind: file.kind, mime: file.mime, revision: file.revision, isMade: true)
                }
            }
            for short in shortNames {
                guard let path = written.last(where: { $0.hasSuffix("/" + short.name) }),
                    let media = MediaKind.of(path: path)
                else { continue }
                if let held = turnPlacements[path] {
                    guard (held.message, held.part) < (short.message, short.part) else { continue }
                } else {
                    order.append(path)
                }
                turnPlacements[path] = Placement(
                    message: short.message, part: short.part, path: path, kind: media.kind, mime: media.mime)
            }
            guard !turnPlacements.isEmpty else { return }
            var handed = Set<String>()
            for index in turnStart..<end where messages[index].role == .assistant {
                let names = scans.handedPictures.scan(of: messages[index], at: index, toolPictureNames)
                if !names.isEmpty { handed.formUnion(names) }
            }
            let folded = Model3DSiblings.folded(
                order.compactMap { path in
                    turnPlacements[path].flatMap { $0.kind == .model ? (path, $0.isMade) : nil }
                })
            for path in order {
                guard let placement = turnPlacements[path], !folded.contains(path) else { continue }
                if !placement.isMade, placement.kind == .picture,
                    handed.contains(ServerFileName.of(path))
                {
                    continue
                }
                placements.append(placement)
            }
            turnPlacements.removeAll(keepingCapacity: true)
            order.removeAll(keepingCapacity: true)
        }
        for (messageIndex, message) in messages.enumerated() {
            if message.role == .user {
                closeTurn(before: messageIndex)
                turnStart = messageIndex
                continue
            }
            guard message.role == .assistant, !message.isStreaming, messageIndex != writing else {
                continue
            }
            let found = scans.media.scan(of: message, at: messageIndex, Scan.init)
            if let part = found.lastPart { lastPart = (messageIndex, part) }
            if let part = found.lastSaid { lastSaid = (messageIndex, part) }
            for file in found.made {
                if let at = madeAt[file.path] {
                    made[at].revision = file.call
                } else {
                    madeAt[file.path] = made.count
                    made.append((file.path, file.mime, file.kind, file.call))
                }
            }
            if documents {
                written += found.written
                shortNames += found.shortNames.map { (messageIndex, $0.part, $0.name) }
            }
            for named in found.named where documents || named.kind != .document {
                if turnPlacements[named.path] == nil { order.append(named.path) }
                turnPlacements[named.path] = Placement(
                    message: messageIndex, part: named.part, path: named.path, kind: named.kind,
                    mime: named.mime)
            }
        }
        closeTurn(before: messages.count)
        scans.media.trim(to: messages.count)
        scans.handedPictures.trim(to: messages.count)
        guard !placements.isEmpty else { return messages }
        let misses = MediaMisses.revision
        var byMessage: [Int: [Placement]] = [:]
        for placement in placements { byMessage[placement.message, default: []].append(placement) }
        var expanded = messages
        for (messageIndex, placed) in byMessage {
            expanded[messageIndex].parts = scans.expansions.parts(
                of: messages[messageIndex], placed, misses: misses)
        }
        return expanded
    }

    /// The absolute and home-relative paths with a media extension that a text names, in the order
    /// it names them, each once.
    public static func paths(in text: String) -> [String] {
        guard text.utf8.contains(UInt8(ascii: "/")) else { return [] }
        var found: [String] = []
        var fence: Substring?
        func keep(_ candidate: Substring) {
            guard let path = normalized(candidate), !found.contains(path) else { return }
            found.append(path)
        }
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)[...]
            if let marker = fenceMarker(line) {
                if let open = fence {
                    if marker.first == open.first, marker.count >= open.count,
                        line.dropFirst(marker.count).allSatisfy(\.isWhitespace)
                    {
                        fence = nil
                    }
                } else {
                    fence = marker
                }
                continue
            }
            if fence != nil {
                if onePath(unwrapped(line)) { keep(unwrapped(line)) }
                continue
            }
            if wholeLinePath(line) { keep(unwrapped(line)) }
            let words = line.split(whereSeparator: \.isWhitespace)
            let candidates =
                codeSpans(in: line) + linkTargets(in: line) + words.map(trimmed)
                + spacedPaths(in: line, words: words)
            for candidate in candidates.sorted(by: { $0.startIndex < $1.startIndex }) {
                keep(candidate)
            }
        }
        return found
    }

    /// What a settled reply holds that bears on the media its turn shows.
    struct Scan {
        /// The files its calls are proved to have made (`ToolCall.made`).
        var made: [(path: String, mime: String, kind: MediaKind, call: String)] = []
        /// The media its words name, under the part that names each.
        var named: [(part: Int, path: String, mime: String, kind: MediaKind)] = []
        var lastSaid: Int?
        var lastPart: Int?
        /// The documents its calls wrote, by their whole path.
        var written: [String] = []
        /// The documents its words name by less than a whole path.
        var shortNames: [(part: Int, name: String)] = []

        init(_ message: ChatMessage) {
            lastPart = message.parts.indices.last
            for (index, part) in message.parts.enumerated() {
                switch part.kind {
                case .tool(let call):
                    if let path = MediaMentions.writtenDocument(call) { written.append(path) }
                    for file in call.made ?? [] {
                        guard let path = file.path, let media = MediaKind.of(path: path) else { continue }
                        made.append((path, file.mime ?? media.mime, media.kind, call.id))
                    }
                case .text(let text):
                    guard !text.isEmpty else { continue }
                    lastSaid = index
                    let names = ledger.names(message: message.id, part: part.id, text: text)
                    shortNames += names.documents.map { (index, $0) }
                    for path in names.paths {
                        guard let media = MediaKind.of(path: path) else { continue }
                        named.append((index, path, media.mime, media.kind))
                    }
                default:
                    continue
                }
            }
        }
    }

    /// The document a call wrote or changed, by the absolute path it was given.
    private static func writtenDocument(_ call: ToolCall) -> String? {
        switch call.summaryKind {
        case .fileWrite, .fileEdit: break
        default: return nil
        }
        let named = ["file_path", "filePath", "path"].lazy.compactMap { call.input?[$0]?.stringValue }.first
        guard let named, named.hasPrefix("/"), DocumentKind.of(path: named) != nil else { return nil }
        return named
    }

    /// The documents a text names by less than a whole path: `plan.md`, `docs/plan.md`.
    static func shortDocumentNames(in text: String) -> [String] {
        guard text.contains(".md") || text.contains(".htm") || text.contains(".markdown") else { return [] }
        var found: [String] = []
        for word in text.split(whereSeparator: { $0.isWhitespace || $0 == "`" || $0 == "(" || $0 == ")" }) {
            var name = trimmed(word)
            if name.hasPrefix("./") { name = name.dropFirst(2) }
            guard !name.isEmpty, name.count <= 400, !startsAPath(name), !name.contains("://"), !name.contains(".."),
                !name.contains(where: refused.contains), DocumentKind.of(path: String(name)) != nil,
                !found.contains(String(name))
            else { continue }
            found.append(String(name))
        }
        return found
    }

    /// The parts of the replies that show media, with the media among them, kept while the reply,
    /// what it shows and the files known to be missing are what they were: a reply whose parts are
    /// the same array is one every later pass can tell has not moved.
    struct Expansions {
        private struct Entry {
            let parts: [MessagePart]
            let placed: [Placement]
            let misses: Int
            let shown: [MessagePart]
        }

        private var entries: [String: Entry] = [:]

        fileprivate mutating func parts(
            of message: ChatMessage, _ placed: [Placement], misses: Int
        ) -> [MessagePart] {
            if let entry = entries[message.id], entry.misses == misses, entry.placed == placed,
                isSameStorage(entry.parts, message.parts)
            {
                return entry.shown
            }
            let shown = MediaMentions.withMentions(message, placed, checkMisses: misses > 0).parts
            entries[message.id] = Entry(
                parts: message.parts, placed: placed, misses: misses, shown: shown)
            return shown
        }
    }

    fileprivate struct Placement: Equatable {
        let message: Int
        let part: Int
        let path: String
        let kind: MediaKind
        let mime: String
        /// What tells this showing of the file from an earlier one: the call that made it, or the
        /// message that names it.
        var revision: String? = nil
        /// Whether the server proved a call made it (`ToolCall.made`), rather than words naming it.
        var isMade = false
    }

    fileprivate static func withMentions(
        _ message: ChatMessage, _ placed: [Placement], checkMisses: Bool
    ) -> ChatMessage {
        var after: [Int: [Placement]] = [:]
        for placement in placed { after[placement.part, default: []].append(placement) }
        var parts: [MessagePart] = []
        parts.reserveCapacity(message.parts.count + placed.count)
        let shown = Set(placed.map(\.path))
        for (index, part) in message.parts.enumerated() {
            if case .text(let text) = part.kind {
                let rest = ledger.shownText(message: message.id, part: part.id, text: text, shown: shown)
                if !rest.isEmpty {
                    var kept = part
                    kept.kind = .text(rest)
                    parts.append(kept)
                }
            } else {
                parts.append(part)
            }
            for (offset, placement) in (after[index] ?? []).enumerated() {
                var file = ServerFile.reference(
                    path: placement.path, mime: placement.mime,
                    revision: placement.revision ?? message.id)
                if checkMisses, let url = file.url, MediaMisses.contains(url) {
                    if placement.isMade { continue }
                    file.mime = MediaMisses.missingMime
                }
                parts.append(
                    MessagePart(
                        id: partID(after: part.id, index: offset), kind: .file(file),
                        startedAt: part.startedAt))
            }
        }
        var copy = message
        copy.parts = parts
        return copy
    }

    /// A text without the lines that are nothing but a path its tiles already show, so a reply
    /// that lists the files it made reads as its words and its tiles, never the paths twice. Runs
    /// of blank lines left behind close up, and a fenced block is left as it was written.
    static func withoutShownLines(_ text: String, shown: Set<String>) -> String {
        guard !shown.isEmpty else { return text }
        var lines: [Substring] = []
        var fence: Substring?
        var dropped = false
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)[...]
            if let marker = fenceMarker(line) {
                fence = fence == nil ? marker : (marker.first == fence?.first ? nil : fence)
                lines.append(rawLine)
                continue
            }
            if fence == nil, let path = lonePath(line), shown.contains(path) {
                dropped = true
                continue
            }
            lines.append(rawLine)
        }
        guard dropped else { return text }
        var closed: [Substring] = []
        for line in lines {
            let blank = line.allSatisfy(\.isWhitespace)
            if blank, closed.last?.allSatisfy(\.isWhitespace) ?? true { continue }
            closed.append(line)
        }
        while let last = closed.last, last.allSatisfy(\.isWhitespace) { closed.removeLast() }
        return closed.joined(separator: "\n")
    }

    /// The path a line names when the line is that path alone, bare, quoted, in a code span, a
    /// list item or a link whose words are the path or its name.
    private static func lonePath(_ line: Substring) -> String? {
        var bare = line
        for bullet in ["- ", "* ", "+ ", "• "] where bare.hasPrefix(bullet) {
            bare = bare.dropFirst(bullet.count)
        }
        bare = Substring(bare.trimmingCharacters(in: .whitespaces))
        if bare.hasPrefix("["), bare.hasSuffix(")"), let targets = linkTargets(in: bare).first,
            let close = bare.range(of: "](")
        {
            let label = trimmed(bare[bare.index(after: bare.startIndex)..<close.lowerBound])
            guard let path = normalized(targets) else { return nil }
            return label == path[...] || label == ServerFileName.of(path)[...] ? path : nil
        }
        let inner = trimmed(unwrapped(bare))
        guard onePath(inner) else { return nil }
        return normalized(inner)
    }

    /// The names of the pictures tools handed back in a message, which `PictureShowing` draws
    /// itself.
    private static func toolPictureNames(in message: ChatMessage) -> [String] {
        var names: [String] = []
        var afterTool = false
        for part in message.parts {
            switch part.kind {
            case .tool:
                afterTool = true
            case .file(let file):
                guard afterTool, (file.mime ?? "").hasPrefix("image/") else { continue }
                for name in [file.filename, file.path].compactMap({ $0 }) {
                    names.append(ServerFileName.of(name))
                }
            default:
                continue
            }
        }
        return names
    }

    private static func fenceMarker(_ line: Substring) -> Substring? {
        guard let first = line.first, first == "`" || first == "~" else { return nil }
        let marker = line.prefix { $0 == first }
        return marker.count >= 3 ? marker : nil
    }

    /// A line that is nothing but one path, which may hold spaces: a file under "My Videos" named
    /// on a line of its own is still one file.
    private static func wholeLinePath(_ line: Substring) -> Bool {
        let bare = unwrapped(line)
        return bare.contains(" ") && onePath(bare)
    }

    /// The paths a sentence names that hold spaces, read from the word that ends them back to the
    /// word that starts them: "Framed: /home/me/Clips/launch film.mp4" is one file, though its
    /// words are three, and so is one under "My Videos".
    ///
    /// A path ends where a media name does, so a run of words that already held one never swallows
    /// the next: "/tmp/out/clip.mp4 from raw.mov" is the clip alone. A run also stops at a flag, at
    /// a word that closes its phrase and at a word that starts a path of its own, so "/tmp/render to
    /// /tmp/out/final.mp4" is the final file alone, and a sentence has no length to it, so a run of
    /// more than eight words is prose that happens to end in a media name.
    private static func spacedPaths(in line: Substring, words: [Substring]) -> [Substring] {
        guard words.count > 1, line.contains(" ") else { return [] }
        var found: [Substring] = []
        for (end, word) in words.enumerated()
        where namesAMediaFile(trimmed(word)) && !startsAPath(trimmed(word)) {
            let started = words[..<end].lastIndex { startsAPath(trimmed($0)) }
            guard let start = started ?? (startsAPath(trimmed(word)) ? end : nil),
                start < end, continuesOnePath(words[start...end])
            else { continue }
            found.append(trimmed(line[words[start].startIndex..<words[end].endIndex]))
        }
        return found
    }

    /// Whether a word, once trimmed, is a media file's whole name: the end of a path.
    private static func namesAMediaFile(_ word: Substring) -> Bool {
        guard !word.isEmpty, word.last != "/" else { return false }
        return MediaKind.of(path: String(word)) != nil
    }

    private static func startsAPath(_ word: Substring) -> Bool {
        word.hasPrefix("/") || word.hasPrefix("~/") || word.hasPrefix("file://")
    }

    /// Whether a run of words is one path's name all the way to the word that ends it, rather than
    /// two files, a flag or the end of a sentence in the middle.
    private static func continuesOnePath(_ words: ArraySlice<Substring>) -> Bool {
        guard words.count > 1, words.count <= 8 else { return false }
        guard let start = words.first.map(trimmed), !start.hasSuffix("/") else { return false }
        for (offset, word) in words.enumerated() where offset < words.count - 1 {
            let bare = trimmed(word)
            if namesAMediaFile(bare) || bare.hasPrefix("-") { return false }
            if offset > 0, startsAPath(bare) { return false }
            if let last = word.last, phraseEnds.contains(last) { return false }
        }
        return true
    }

    /// The words a path never continues through: they close the sentence around it.
    private static let phraseEnds: Set<Character> = [".", "!", "?", ":", ";"]

    /// Whether words that start like a path are one path rather than a command line: no second
    /// path and no flag after a space.
    private static func onePath(_ words: Substring) -> Bool {
        guard words.hasPrefix("/") || words.hasPrefix("~/") || words.hasPrefix("file://") else {
            return false
        }
        return !words.contains(" /") && !words.contains(" -") && !words.contains(" ~/")
    }

    private static func unwrapped(_ line: Substring) -> Substring {
        var bare = line
        for (open, close) in [("`", "`"), ("\"", "\""), ("'", "'"), ("<", ">")] {
            if bare.count > 2, bare.hasPrefix(open), bare.hasSuffix(close) {
                bare = bare.dropFirst().dropLast()
            }
        }
        return bare
    }

    private static func codeSpans(in line: Substring) -> [Substring] {
        guard line.contains("`") else { return [] }
        var spans: [Substring] = []
        var rest = line[...]
        while let open = rest.firstIndex(of: "`") {
            let after = rest[rest.index(after: open)...]
            guard let close = after.firstIndex(of: "`") else { break }
            spans.append(after[..<close])
            rest = after[after.index(after: close)...]
        }
        return spans
    }

    private static func linkTargets(in line: Substring) -> [Substring] {
        guard line.contains("](") else { return [] }
        var targets: [Substring] = []
        var rest = line[...]
        while let open = rest.range(of: "](") {
            let after = rest[open.upperBound...]
            guard let close = after.firstIndex(of: ")") else { break }
            var target = after[..<close]
            if target.hasPrefix("<"), let end = target.firstIndex(of: ">") {
                target = target[target.index(after: target.startIndex)..<end]
            } else if let space = target.firstIndex(of: " ") {
                target = target[..<space]
            }
            targets.append(target)
            rest = after[after.index(after: close)...]
        }
        return targets
    }

    private static let leading: Set<Character> = ["(", "[", "<", "\"", "'", "`", "*", "_"]
    private static let trailing: Set<Character> = [
        ".", ",", ";", ":", "!", "?", ")", "]", ">", "\"", "'", "`", "*", "_",
    ]

    private static func trimmed(_ token: Substring) -> Substring {
        var token = token
        while let first = token.first, leading.contains(first) { token = token.dropFirst() }
        while let last = token.last, trailing.contains(last) { token = token.dropLast() }
        return token
    }

    private static let refused: Set<Character> = ["*", "?", "<", ">", "$", "{", "}", "|", "\\"]

    /// A candidate as the path a server can be asked for, or nil when it is not one: not absolute
    /// or home-relative, a glob or a placeholder, or not a media file.
    private static func normalized(_ candidate: Substring) -> String? {
        var path = String(candidate.trimmingCharacters(in: .whitespaces))
        if path.hasPrefix("file://") {
            path = String(path.dropFirst("file://".count))
            path = path.removingPercentEncoding ?? path
        }
        guard path.count > 3, path.count <= 1024 else { return nil }
        guard (path.hasPrefix("/") && !path.hasPrefix("//")) || path.hasPrefix("~/") else {
            return nil
        }
        guard !path.contains(where: { refused.contains($0) || $0.isNewline }),
            !path.hasPrefix("/path/to/")
        else { return nil }
        guard !path.hasSuffix("/"), MediaKind.of(path: path) != nil else { return nil }
        let name = ServerFileName.of(path)
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
        return path
    }

    private static let ledger = Ledger()

    /// The paths already read out of each settled text part, held while the part's words are the
    /// same string: a transcript rebuild runs on every streamed token, and a settled reply is read
    /// once rather than on every one.
    private final class Ledger: @unchecked Sendable {
        private let lock = NSLock()
        private struct Key: Hashable {
            let message: String
            let part: String
        }

        private var entries: [Key: (text: String, paths: [String], documents: [String])] = [:]
        private var stripped: [Key: (text: String, shown: Set<String>, rest: String)] = [:]

        func shownText(message: String, part: String, text: String, shown: Set<String>) -> String {
            let key = Key(message: message, part: part)
            lock.lock()
            if let entry = stripped[key], entry.shown == shown, entry.text == text {
                lock.unlock()
                return entry.rest
            }
            lock.unlock()
            let rest = MediaMentions.withoutShownLines(text, shown: shown)
            lock.lock()
            if stripped.count >= Self.capacity, stripped[key] == nil { stripped.removeAll() }
            stripped[key] = (text, shown, rest)
            lock.unlock()
            return rest
        }
        private static let capacity = 8192

        /// The paths a text names, and the documents it names by less than one.
        func names(message: String, part: String, text: String) -> (paths: [String], documents: [String]) {
            let key = Key(message: message, part: part)
            lock.lock()
            if let entry = entries[key], entry.text == text {
                lock.unlock()
                return (entry.paths, entry.documents)
            }
            lock.unlock()
            let paths = MediaMentions.paths(in: text)
            let documents = MediaMentions.shortDocumentNames(in: text)
            lock.lock()
            if entries.count >= Self.capacity, entries[key] == nil { entries.removeAll() }
            entries[key] = (text, paths, documents)
            lock.unlock()
            return (paths, documents)
        }
    }
}

/// The last component of a path, read without Foundation's path APIs.
enum ServerFileName {
    static func of(_ path: String) -> String { PictureShowing.basename(path) }
}
