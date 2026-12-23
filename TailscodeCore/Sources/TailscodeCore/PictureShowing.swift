import CodingAgentKit
import Foundation

/// Which of the pictures an agent's tools handed back it actually showed the person.
///
/// A tool that reads a picture hands it to the model and to the transcript alike, so every
/// screenshot an agent took to check its own work landed in the turn's strip: dozens of pictures
/// the agent looked at for itself, none of them meant for the reader, and the one it wanted seen
/// lost among them. An agent shows a picture by naming it, so a picture a tool handed back is
/// drawn only when the words the agent wrote in that turn name its file, and of several pictures
/// of one name only the newest, because a file taken again after a fix is the file the words are
/// about. A picture no tool handed back, and every picture the person sent, is always drawn.
///
/// The decision is about one turn's messages and nothing else, so a finished turn is read once. A
/// turn still being written is decided again for every word that arrives, and then only the words
/// that changed are searched (`NameSearch`): a turn of a hundred pictures and an hour of notes
/// was searched whole for every name on every token, and for seconds when its chat was opened.
public enum PictureShowing {
    /// The key a client gives the row it builds for a part, which is what `unshown(in:)` holds.
    public static func key(message: String, part: String) -> String { "\(message):\(part)" }

    /// The pictures to leave out of the transcript, by `key(message:part:)`. `scans` is what the
    /// chat found in these messages last time.
    public static func unshown(
        in messages: some Sequence<ChatMessage>, scans: TranscriptScans? = nil
    ) -> Set<String> {
        let scans = scans ?? TranscriptScans()
        var unshown = Set<String>()
        var turn = Turn()
        var count = 0
        for (index, message) in messages.enumerated() {
            count += 1
            if message.role == .user {
                unshown.formUnion(turn.unshown(ledger: ledger))
                turn = Turn()
            }
            turn.open(message)
            guard message.role == .assistant else { continue }
            turn.take(scans.pictures.scan(of: message, at: index, Scan.init))
        }
        scans.pictures.trim(to: count)
        unshown.formUnion(turn.unshown(ledger: ledger))
        return unshown
    }

    /// The names a picture can be pointed at by: its file's own name and the last part of the path
    /// it was read from, or, for a picture that carries neither, the path the tool that handed it
    /// back was given. Only a name with a stem and an extension counts, so "screenshot" said in
    /// passing names nothing.
    static func names(of file: FileReference, from call: ToolCall?) -> [String] {
        var own = [file.filename, file.path]
        if let url = file.url, url.hasPrefix("file://") {
            own.append(String(url.dropFirst("file://".count)).removingPercentEncoding)
        }
        let names = nameable(own)
        guard names.isEmpty else { return names }
        return nameable(["filePath", "file_path", "path"].map { call?.input?[$0]?.stringValue })
    }

    private static func nameable(_ paths: [String?]) -> [String] {
        var names: [String] = []
        for case let path? in paths {
            let name = basename(path)
            if isNameable(name), !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// The last component of a path, read without Foundation's path APIs, which trap on Linux for
    /// some of the relative paths a tool call carries.
    static func basename(_ path: String) -> String {
        var trimmed = Substring(path)
        while trimmed.count > 1, trimmed.hasSuffix("/") { trimmed = trimmed.dropLast() }
        guard let slash = trimmed.lastIndex(of: "/") else { return String(trimmed) }
        return String(trimmed[trimmed.index(after: slash)...])
    }

    /// Whether a name is specific enough that finding it in prose means the prose is about it.
    static func isNameable(_ name: String) -> Bool {
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return false }
        return name.index(after: dot) != name.endIndex
    }

    private static let ledger = Ledger()

    fileprivate struct Picture: Equatable {
        let key: String
        let names: [String]
    }

    /// What a message holds that bears on the pictures its turn shows.
    struct Scan {
        fileprivate var prose: [String] = []
        fileprivate var pictures: [Picture] = []

        init(_ message: ChatMessage) {
            var call: ToolCall?
            for part in message.parts {
                switch part.kind {
                case .tool(let tool):
                    call = tool
                case .text(let text):
                    guard !text.isEmpty else { continue }
                    prose.append(text)
                case .file(let file):
                    guard let call, (file.mime ?? "").hasPrefix("image/"),
                        !MediaMentions.isMention(part.id)
                    else { continue }
                    pictures.append(
                        Picture(
                            key: PictureShowing.key(message: message.id, part: part.id),
                            names: PictureShowing.names(of: file, from: call)))
                default:
                    continue
                }
            }
        }
    }

    /// What decides a turn: the pictures its tools handed back and the words the agent wrote,
    /// held as a print that differs whenever either does.
    private struct Turn {
        var anchor: String?
        var print = Print()

        mutating func open(_ message: ChatMessage) {
            if anchor == nil { anchor = message.id }
            print.messages += 1
            print.last = message.id
        }

        mutating func take(_ scan: Scan) {
            if !scan.prose.isEmpty { print.prose += scan.prose }
            if !scan.pictures.isEmpty { print.pictures += scan.pictures }
        }

        func unshown(ledger: Ledger) -> [String] {
            guard let anchor, !print.pictures.isEmpty else { return [] }
            let before = ledger.decision(turn: anchor)
            if let before, before.print == print { return before.unshown }
            let places = findNames(after: before)
            let decided = decide { places[$0] != Decision.nowhere }
            ledger.keep(Decision(print: print, places: places, unshown: decided), turn: anchor)
            return decided
        }

        /// Which of the turn's texts says each name first. What an earlier decision found in the
        /// leading texts both hold stands: only the texts after them are searched for a name it
        /// looked for, and all of them for a name that is new.
        private func findNames(after before: Decision?) -> [String: Int] {
            var held = 0
            if let old = before?.print.prose {
                while held < min(old.count, print.prose.count), old[held] == print.prose[held] { held += 1 }
            }
            var places: [String: Int] = [:]
            var again: [String] = []
            var fresh: [String] = []
            for picture in print.pictures {
                for name in picture.names where places[name] == nil {
                    let place = before?.places[name]
                    if let place, place < held {
                        places[name] = place
                        continue
                    }
                    places[name] = Decision.nowhere
                    if place == nil { fresh.append(name) } else { again.append(name) }
                }
            }
            for (names, start) in [(fresh, 0), (again, held)] {
                var search = NameSearch(names)
                for index in print.prose.indices.dropFirst(start) where !search.isDone {
                    for name in search.take(from: print.prose[index]) { places[name] = index }
                }
            }
            return places
        }

        private func decide(isNamed: (String) -> Bool) -> [String] {
            var newest: [String: String] = [:]
            var hidden: [String] = []
            var shownAs: [(key: String, name: String)] = []
            for picture in print.pictures {
                guard let name = picture.names.first(where: isNamed) else {
                    hidden.append(picture.key)
                    continue
                }
                newest[name] = picture.key
                shownAs.append((picture.key, name))
            }
            for (key, name) in shownAs where newest[name] != key {
                hidden.append(key)
            }
            return hidden
        }
    }

    /// A turn as the ledger compares it. The words are held, not counted: a finished turn hands
    /// back the same strings on every rebuild, which compare at once, and two turns that only
    /// match in length are still told apart.
    private struct Print: Equatable {
        var messages = 0
        var last = ""
        var prose: [String] = []
        var pictures: [Picture] = []
    }

    /// What was decided of a turn, and what it was decided from.
    private struct Decision {
        static let nowhere = Int.max

        let print: Print
        /// The first text that says each name, or `nowhere`.
        let places: [String: Int]
        let unshown: [String]
    }

    /// The turns already decided, by the id of the message that opens each.
    private final class Ledger: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String: Decision] = [:]
        private static let capacity = 4096

        func decision(turn: String) -> Decision? { lock.withLock { entries[turn] } }

        func keep(_ decision: Decision, turn: String) {
            lock.withLock {
                if entries.count >= Self.capacity, entries[turn] == nil { entries.removeAll() }
                entries[turn] = decision
            }
        }
    }
}
