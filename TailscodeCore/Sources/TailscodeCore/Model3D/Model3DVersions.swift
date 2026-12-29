import CodingAgentKit
import Foundation

/// The versions of one model a conversation went through.
///
/// An agent that is asked to change a model writes it again, under the same name or the next one
/// (`chair.blend`, `chair-v2.blend`), and somebody who has it open wants to see the change where they
/// are standing, not to open it a second time.
public enum Model3DVersions {
    /// What every version of one model shares.
    public static func key(of file: FileReference) -> String {
        PictureSeries.key(of: ServerFile.path(of: file) ?? file.path ?? file.filename ?? "")
    }

    /// The models a transcript shows, first to last.
    public static func files(in messages: [ChatMessage]) -> [FileReference] {
        messages.flatMap { message in
            message.parts.compactMap { part in
                guard case .file(let file) = part.kind, MediaKind.of(file) == .model else { return nil }
                return file
            }
        }
    }

    /// The last version of the model `file` is one of, or nil when `file` is the last itself.
    public static func newer(than file: FileReference, in files: [FileReference]) -> FileReference? {
        let key = key(of: file)
        guard let last = files.last(where: { self.key(of: $0) == key }), Model3DShelf.key(last) != Model3DShelf.key(file)
        else { return nil }
        return last
    }
}

/// A model somebody has open, followed as the agent works on it.
///
/// Only a version that is written while it stands open takes its place: somebody who opened an older
/// one from further up the conversation meant that one.
public struct Model3DFollowing: Sendable {
    public private(set) var file: FileReference
    private let seen: Set<String>

    /// `files` are the models the conversation shows as `file` is opened.
    public init(_ file: FileReference, among files: [FileReference]) {
        self.file = file
        seen = Set(files.map(Model3DShelf.key))
    }

    /// The version that came since, or nil when what is open is the newest.
    public func newer(in files: [FileReference]) -> FileReference? {
        Model3DVersions.newer(than: file, in: files.filter { !seen.contains(Model3DShelf.key($0)) })
    }

    /// The newer one stands there now.
    public mutating func move(to file: FileReference) { self.file = file }
}

/// Where a person last stood round each model, so its next version, or the same one opened full size,
/// is seen from there.
public enum Model3DPlaces {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var places: [String: Model3DOrbit] = [:]
    nonisolated(unsafe) private static var order: [String] = []
    static let capacity = 64

    public static func keep(_ orbit: Model3DOrbit, for file: FileReference) {
        let key = Model3DVersions.key(of: file)
        lock.withLock {
            order.removeAll { $0 == key }
            places[key] = orbit.isHome ? nil : orbit
            if !orbit.isHome { order.append(key) }
            if order.count > capacity { places[order.removeFirst()] = nil }
        }
    }

    /// The place to open a model from: where its last version was left, or its own first view.
    public static func start(_ home: Model3DOrbit, for file: FileReference) -> Model3DOrbit {
        lock.withLock { places[Model3DVersions.key(of: file)] }.map(home.carrying) ?? home
    }
}
