import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore

/// Why a document could not be had.
enum DocumentFailure: Error, Equatable {
    case missing
    case unreadable
    case unsendable
    case unreachable

    init(_ error: Error) {
        switch error as? AgentError {
        case .http(let status, _)? where status == 404 || status == 403: self = .missing
        case .unsupported?: self = .unsendable
        default: self = (error as? DocumentFailure) ?? .unreachable
        }
    }

    var isRetryable: Bool { self == .unreachable }

    /// The same without the name, for where that stands above it.
    func sentence(_ name: String) -> String {
        let said = words(name).replacingOccurrences(of: name + " · ", with: "")
        return said.prefix(1).localizedUppercase + said.dropFirst()
    }

    func words(_ name: String) -> String {
        switch self {
        case .missing: MediaTileReading.missing(name)
        case .unreadable: Localized.text("%@ · not text this app can read", name)
        case .unsendable: MediaTileReading.unsendable(name)
        case .unreachable: MediaTileReading.unreachable(name)
        }
    }
}

/// What this device knows of the documents its chats name: each one's title and first words for its
/// card, and the text of the last few so a card pressed opens on its words at once.
///
/// It is all in memory. A document is the machine's, it is written again while it is read, and the
/// copy worth showing is the one that is there now.
@MainActor
final class DocumentShelf {
    static let shared = DocumentShelf()
    static let didChange = Notification.Name("DocumentShelf.didChange")
    static let keyInfo = "key"

    enum State: Equatable {
        case reading
        case ready(DocumentGlance)
        case failed(DocumentFailure)
    }

    private final class Held {
        let text: String
        init(_ text: String) { self.text = text }
    }

    private var states: [String: State] = [:]
    /// Which naming of a document its card was last read for, so a later message that names it again
    /// reads it again.
    private var read: [String: String] = [:]
    private var order: [String] = []
    private let texts = NSCache<NSString, Held>()
    private static let mostGlances = 300
    private static let mostText = 8 << 20
    /// The most of a file taken: what the server hands out whole.
    static let limit = 40 << 20

    private init() { texts.totalCostLimit = Self.mostText }

    static func key(_ path: String, on profileID: String) -> String { profileID + "\u{0}" + path }

    func state(of path: String, on profileID: String) -> State? { states[Self.key(path, on: profileID)] }

    func text(of path: String, on profileID: String) -> String? {
        texts.object(forKey: Self.key(path, on: profileID) as NSString)?.text
    }

    /// Reads a document for its card, once for each time it is named. Asked from a row being built, so
    /// nothing is told before that is over: a card told at once would measure itself inside its list.
    func read(
        _ path: String, on profileID: String, named revision: String, backend: (any CodingAgentBackend)?,
        again: Bool = false
    ) {
        let key = Self.key(path, on: profileID)
        guard let backend, again || read[key] != revision else { return }
        read[key] = revision
        Task {
            if case .ready? = states[key] {} else { settle(.reading, for: key) }
            do {
                try await keep(Self.fetch(path, from: backend), of: path, on: profileID)
            } catch {
                let failure = DocumentFailure(error)
                MidgarLog.info("document not read: \(failure)", category: .chat)
                settle(.failed(failure), for: key)
            }
        }
    }

    /// Takes the newest text of a document in, for its card and for the next opening.
    func keep(_ text: String, of path: String, on profileID: String) async {
        let key = Self.key(path, on: profileID)
        texts.setObject(Held(text), forKey: key as NSString, cost: text.utf8.count)
        let glance = await Task.detached(priority: .userInitiated) { DocumentGlance.of(text, path: path) }.value
        settle(.ready(glance), for: key)
    }

    private func settle(_ state: State, for key: String) {
        guard states[key] != state else { return }
        if states[key] == nil { order.append(key) }
        states[key] = state
        while order.count > Self.mostGlances {
            let oldest = order.removeFirst()
            states[oldest] = nil
            read[oldest] = nil
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil, userInfo: [Self.keyInfo: key])
    }

    /// The document as it is on its machine now. The whole file is asked for by its bytes, because the
    /// route that answers with text cuts a long one short, and that route is what is left for a server
    /// that sends no files.
    nonisolated static func fetch(_ path: String, from backend: any CodingAgentBackend) async throws -> String {
        do {
            let data = try await backend.attachmentData(ServerFile.reference(path: path, mime: nil, revision: nil))
            return try text(data)
        } catch let error as AgentError {
            guard [.missing, .unsendable].contains(DocumentFailure(error)), let files = backend as? any FileBrowsingBackend,
                let text = try? await files.fileContent(path: path), !text.isEmpty
            else { throw error }
            return text
        }
    }

    nonisolated static func text(_ data: Data) throws -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]), let text = String(data: data, encoding: .utf16) {
            return text
        }
        guard !data.prefix(4096).contains(0), let text = String(data: data, encoding: .windowsCP1252) else {
            throw DocumentFailure.unreadable
        }
        return text
    }
}

/// A document's place on a machine, and what the reader needs to go and get it.
struct DocumentPlace {
    let path: String
    let profileID: String
    let backend: any CodingAgentBackend
    /// The folder the chat works in, whose styles and pictures a page may have too.
    var project: String?

    var name: String { (path as NSString).lastPathComponent }
    var kind: DocumentKind { DocumentKind.of(path: path) ?? .markdown }

    func beside(_ path: String) -> DocumentPlace {
        DocumentPlace(path: path, profileID: profileID, backend: backend, project: project)
    }

    /// A file named inside the document, as the address its server answers.
    func bytes(_ path: String) async throws -> Data {
        try await backend.attachmentData(ServerFile.reference(path: path, mime: MediaKind.of(path: path)?.mime, revision: nil))
    }
}

/// A copy of a document handed to another app. There is one folder of them and it is emptied before
/// each, so what was shared never gathers.
enum DocumentExport {
    static func file(_ data: Data, name: String) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shared-document", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let file = folder.appendingPathComponent(name.isEmpty ? "document" : name)
            try data.write(to: file, options: .atomic)
            return file
        } catch {
            MidgarLog.error("document copy not written: \(error.localizedDescription)", category: .chat)
            return nil
        }
    }
}
