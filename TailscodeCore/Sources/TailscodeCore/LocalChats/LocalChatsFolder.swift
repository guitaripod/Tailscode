import Foundation

#if canImport(Glibc)
    import Glibc
#elseif canImport(Musl)
    import Musl
#elseif canImport(Darwin)
    import Darwin
#endif

/// Finding the folder Claude Code keeps its chats in, and telling whether one somebody picked is it.
///
/// Nothing here opens a chat: a folder is known by the names of what is in it.
public enum LocalChatsFolder {
    public enum Reading: Equatable, Sendable {
        case chats(URL, count: Int)
        /// Claude Code's own folder, with no chat in it yet.
        case none(URL)
        /// One project's folder; the one that holds every project is the one above it.
        case project
        case elsewhere
        case unreadable
    }

    /// The person's home. A sandboxed Mac app is told that its container is, so there it is the
    /// account's; elsewhere it is what Claude Code itself goes by, which is `HOME`.
    public static var home: URL {
        #if canImport(Darwin)
            if let entry = getpwuid(getuid()), let path = entry.pointee.pw_dir {
                return URL(fileURLWithPath: String(cString: path), isDirectory: true)
            }
        #else
            if let path = ProcessInfo.processInfo.environment["HOME"], path.hasPrefix("/") {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
        #endif
        return URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
    }

    /// Where Claude Code keeps its chats unless it was told otherwise with `CLAUDE_CONFIG_DIR`.
    public static func usual(
        home: URL = home, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL {
        let moved = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : $0 }
        let own = moved.map { URL(fileURLWithPath: $0, isDirectory: true) }
            ?? home.appendingPathComponent(".claude", isDirectory: true)
        return own.appendingPathComponent(projects, isDirectory: true)
    }

    /// What `CLAUDE_CONFIG_DIR` has to be for a server to read these chats, nil where it reads them without.
    /// Claude Code keeps `.claude.json` inside a folder it was sent to that way, and beside `~/.claude`
    /// otherwise, so in the home folder itself it says nothing. A copy of somebody's chats has none, and a
    /// server sent there would find nobody signed in.
    public static func moved(_ chats: URL, home: URL = home) -> String? {
        let own = chats.standardizedFileURL.deletingLastPathComponent()
        let usual = home.appendingPathComponent(".claude", isDirectory: true).standardizedFileURL
        var about = stat()
        guard chats.lastPathComponent == projects, own.path != usual.path,
            own.path != home.standardizedFileURL.path,
            stat(own.appendingPathComponent(".claude.json").path, &about) == 0
        else { return nil }
        return own.path
    }

    /// Whether the folder is there, which a sandboxed app may ask of a folder it may not open.
    public static func exists(_ folder: URL) -> Bool {
        var about = stat()
        return stat(folder.path, &about) == 0 && about.st_mode & S_IFMT == S_IFDIR
    }

    /// What a picked folder is. Somebody shown a panel may stop a step early or a step late, so the
    /// home folder and `.claude` lead to the right one inside them, and one project's folder is told
    /// apart from a wrong one.
    public static func read(_ picked: URL) -> Reading {
        let inside = [
            picked.appendingPathComponent(".claude", isDirectory: true)
                .appendingPathComponent(projects, isDirectory: true),
            picked.appendingPathComponent(projects, isDirectory: true), picked,
        ]
        var empty: URL?
        for folder in inside where exists(folder) {
            guard let count = count(in: folder) else { continue }
            if count > 0 { return .chats(folder, count: count) }
            if empty == nil, isClaudeCodes(folder) { empty = folder }
        }
        if let empty { return .none(empty) }
        guard let names = names(in: picked) else { return .unreadable }
        return names.contains(where: isChat) ? .project : .elsewhere
    }

    /// How many chats are kept in the folder, nil when it cannot be read. Claude Code names a
    /// project's folder after the project's path, whose first slash becomes a dash, so only such
    /// folders are looked into: anybody else's are left alone.
    public static func count(in folder: URL) -> Int? {
        names(in: folder)?.lazy.filter { $0.hasPrefix("-") }.reduce(into: 0) { total, project in
            total += names(in: folder.appendingPathComponent(project))?.lazy.filter(isChat).count ?? 0
        }
    }

    private static let projects = "projects"

    private static func isClaudeCodes(_ folder: URL) -> Bool {
        folder.lastPathComponent == projects
            && (folder.deletingLastPathComponent().lastPathComponent == ".claude"
                || folder.standardizedFileURL == usual().standardizedFileURL)
    }

    private static func isChat(_ name: String) -> Bool {
        let ending = ".jsonl"
        return name.hasSuffix(ending) && UUID(uuidString: String(name.dropLast(ending.count))) != nil
    }

    private static func names(in folder: URL) -> [String]? {
        try? FileManager.default.contentsOfDirectory(atPath: folder.path)
    }
}
