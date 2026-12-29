import CodingAgentKit
import Foundation
import Synchronization

/// The small mark a chat row draws before its project's name.
///
/// A project that ships an icon is recognised by it before a word is read. One without wears a mark
/// only when its server worked out which project the chat is about, because the person never said so;
/// a folder they chose needs none.
public enum ProjectMark: Hashable, Sendable {
    /// The project's own icon, whose picture ``ProjectIconDesk`` holds.
    case icon(String)
    /// The server read the project from what the chat did.
    case traced

    public static let tracedSymbol = "sparkle"
    public static let tracedGlyph = "✦"

    /// The side of an icon beside words of a given line height, and how round its corners are.
    public static func side(lineHeight: Double) -> Double { (lineHeight * 0.88).rounded() }
    public static let cornerShare = 0.24

    static func of(_ entry: SessionEntry, desk: ProjectIconDesk = .shared) -> ProjectMark? {
        if let id = entry.session.projectIcon, desk.data(id, on: entry.profileID) != nil { return .icon(id) }
        return entry.session.worksUnplaced ? .traced : nil
    }
}

extension AgentSession {
    /// Whether the project its row names is one the server worked out.
    var worksUnplaced: Bool { workedIn.map { !$0.name.isEmpty } ?? false }

    /// The folder of the project the conversation is about: the one its server worked out, or else the
    /// one it was given. Nil in the folder a server runs chats without one in, which is no project.
    public var projectFolder: String? {
        if worksUnplaced { return workedIn?.path }
        return directory.flatMap(ProjectScope.folder)
    }

    /// The project as it is read aloud, where "+1" would be read as a sum.
    var projectSpoken: String? {
        guard worksUnplaced, let workedIn, let others = workedIn.others, others > 0 else { return projectLabel }
        return Localized.text("%@ and %@ more", workedIn.name, "\(others)")
    }

    /// Where a project nobody chose came from, for the help over its name.
    public var projectOrigin: String? {
        guard worksUnplaced, let workedIn else { return nil }
        return Localized.text("Found from the files this chat worked on: %@", MasterReading.shortPath(workedIn.path))
    }

    /// The project a row names: the one the server worked out for a chat with no folder, with how many
    /// others it touched as much, or else the folder the chat was given.
    var projectLabel: String? {
        guard worksUnplaced, let workedIn else { return directory.flatMap(SessionRowModel.projectName) }
        guard let others = workedIn.others, others > 0 else { return workedIn.name }
        return "\(workedIn.name) +\(others)"
    }
}

/// The icons of the projects in the lists, each asked of its server once and kept.
///
/// A row asks for a picture as it is worded and is answered from memory or from disk at once. One that
/// is neither is fetched, and ``didChange`` says when it is here, so a row never waits. The folder in
/// Caches keeps to an age and a size (``prune(now:)``).
public final class ProjectIconDesk: @unchecked Sendable {
    public static let shared = ProjectIconDesk(
        folder: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("project-icons", isDirectory: true))

    /// Posted when a picture a row asked for has arrived.
    public static let didChange = Notification.Name("tailscode.projectIcons.didChange")

    static let keep: TimeInterval = 60 * 86_400
    static let cap = 4 << 20
    private static let most = 256
    private static let largest = 256 << 10
    private static let asksAgainAfter: TimeInterval = 600

    private struct State {
        var held: [String: Data] = [:]
        var asked: [String: Date] = [:]
        var isTelling = false
        var backend: (@Sendable (String) async -> (any CodingAgentBackend)?)?
    }

    private let folder: URL
    private let state = Mutex(State())

    init(folder: URL) { self.folder = folder }

    /// - Parameter backend: the server behind a profile, which its icons are asked of.
    public func configure(_ backend: @escaping @Sendable (String) async -> (any CodingAgentBackend)?) {
        state.withLock { $0.backend = backend }
    }

    /// The picture, when it is on this device.
    public func data(_ id: String) -> Data? {
        if let held = state.withLock({ $0.held[id] }) { return held }
        guard Self.isID(id), let data = try? Data(contentsOf: file(id)) else { return nil }
        CacheDiet.used(file(id))
        hold(data, as: id)
        return data
    }

    /// The same, and asks `profileID`'s server for one that is not.
    func data(_ id: String, on profileID: String) -> Data? {
        let backend = state.withLock { state -> (@Sendable (String) async -> (any CodingAgentBackend)?)? in
            guard state.held[id] == nil, let backend = state.backend,
                state.asked[id].map({ Date().timeIntervalSince($0) > Self.asksAgainAfter }) ?? true
            else { return nil }
            return backend
        }
        if let data = data(id) { return data }
        guard let backend, Self.isID(id) else { return nil }
        state.withLock { $0.asked[id] = Date() }
        Task(priority: .utility) {
            guard let server = await backend(profileID) as? any ProjectIconBackend,
                let data = try? await server.projectIcon(id), data.count <= Self.largest
            else { return }
            take(data, as: id)
        }
        return nil
    }

    /// Keeps a picture and says it is here.
    func take(_ data: Data, as id: String) {
        guard Self.isID(id), !data.isEmpty else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? data.write(to: file(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        hold(data, as: id)
        tell()
    }

    /// A list's first icons arrive together, and are told of once.
    private func tell() {
        let isFirst = state.withLock { state in
            defer { state.isTelling = true }
            return !state.isTelling
        }
        guard isFirst else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            state.withLock { $0.isTelling = false }
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
    }

    private func hold(_ data: Data, as id: String) {
        state.withLock { state in
            if state.held.count >= Self.most { state.held.removeAll() }
            state.held[id] = data
        }
    }

    /// An id is a file's name here, so nothing but letters and digits is one.
    private static func isID(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.count <= 64 && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private func file(_ id: String) -> URL { folder.appendingPathComponent(id + ".png") }

    public func prune(now: Date = Date()) {
        CacheDiet.prune(folder, keep: Self.keep, cap: Self.cap, now: now)
    }
}
