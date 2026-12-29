import CodingAgentKit
import CodingAgentKitApple
import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The 3D models a transcript names, as this device knows them: what the server says of each,
/// Blender's picture of it, and the copy a live view turns.
///
/// A row is rebuilt all the time and holds nothing: it reads its state here and listens for
/// `didChange`. The picture comes with the answer and stays on disk with what the server said, so a
/// chat opened again shows its models at once, and with no server too. The copy to turn is fetched
/// when somebody first touches the model, once, however many places ask.
public final class Model3DShelf: @unchecked Sendable {
    public static let shared = Model3DShelf()

    /// Posted with the changed model's key under `keyInfo`, on whichever thread the answer came in.
    public static let didChange = Notification.Name("Model3DShelf.didChange")
    public static let keyInfo = "key"

    public enum State: Sendable {
        case reading
        case ready(Held)
        case failed(Model3DFailure)
    }

    /// A model this device can draw.
    public struct Held: Sendable, Equatable {
        public let facts: Facts
        /// Blender's picture on this device's disk, or nil when the machine that made it has no Blender.
        public let still: URL?

        public init(facts: Facts, still: URL?) {
            self.facts = facts
            self.still = still
        }
    }

    /// What a server said of a model, without the addresses, which run out.
    public struct Facts: Sendable, Equatable, Codable {
        public var isClear = true
        public var camera: ModelView.Camera?
        public var light: ModelView.Light?
        public var size: SIMD3<Double>?
        public var middle: SIMD3<Double>?
        public var parts: Int?
        public var triangles: Int?
        public var isWhole = true
        public var seconds: Double?
        /// How far into the animation Blender's picture was taken.
        public var moment: Double?
        public var backdrop: SIMD3<Double>?
        public var names: [String: String] = [:]
        fileprivate var still: String?

        public init() {}

        public init(_ view: ModelView) {
            isClear = view.isClear
            camera = view.camera
            light = view.light
            size = view.size
            middle = view.middle
            parts = view.parts
            triangles = view.triangles
            isWhole = view.isWhole
            seconds = view.seconds
            moment = view.moment
            backdrop = view.backdrop
            names = view.names
        }

        /// The view the model opens on.
        public var orbit: Model3DOrbit { Model3DOrbit(camera: camera, size: size, middle: middle) }
    }

    /// The copy a live view draws from, on every client.
    static let live = ModelFormat.glb

    static let keep: TimeInterval = 14 * 86_400
    static let cap = 512 << 20
    static let round: Duration = .seconds(6 * 3600)

    private let folder: URL
    private let lock = NSLock()
    private var states: [String: State] = [:]
    private var copies: [String: Task<URL, any Error>] = [:]
    private var addresses: [String: URL] = [:]
    private var isTidied = false

    init(folder: URL? = nil) {
        self.folder =
            folder
            ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("chat-models", isDirectory: true)
    }

    public static func key(_ file: FileReference) -> String { file.url ?? file.path ?? "" }

    public func state(for file: FileReference) -> State? { lock.withLock { states[Self.key(file)] } }

    public func held(for file: FileReference) -> Held? {
        guard case .ready(let held)? = state(for: file) else { return nil }
        return held
    }

    /// Finds out what a named model is, once: asking again for one already read, or being read, costs
    /// nothing. `again` has one that failed tried over, by the server too.
    public func read(_ file: FileReference, backend: (any CodingAgentBackend)?, again: Bool = false) {
        let key = Self.key(file)
        let isAsked = lock.withLock {
            if let known = states[key] {
                guard again, case .failed = known else { return false }
            }
            states[key] = .reading
            return true
        }
        guard isAsked else { return }
        if again { announce(key) }
        Task.detached(priority: .userInitiated) { [self] in
            tidyInRounds()
            let state: State
            if let held = kept(key) {
                state = .ready(held)
            } else if let backend {
                do {
                    state = .ready(try await fetched(file, key: key, backend: backend, again: again))
                } catch {
                    let failure = Model3DFailure(error)
                    if failure == .missing { MediaMisses.note(file) }
                    state = .failed(failure)
                }
            } else {
                lock.withLock { states[key] = nil }
                return
            }
            if case .ready = state { MediaMisses.hold(file) }
            lock.withLock { states[key] = state }
            announce(key)
        }
    }

    /// The copy a live view turns, on this device's disk: fetched the first time, shared by everybody
    /// who asks while it is on its way.
    public func model(for file: FileReference, backend: (any CodingAgentBackend)?) async throws -> URL {
        try await copy(of: file, as: Self.live, backend: backend)
    }

    /// The copy Apple's own viewer stands in a room, fetched when somebody asks to see it there.
    public func room(for file: FileReference, backend: (any CodingAgentBackend)?) async throws -> URL {
        try await copy(of: file, as: .usdz, backend: backend)
    }

    private func copy(
        of file: FileReference, as format: ModelFormat, backend: (any CodingAgentBackend)?
    ) async throws -> URL {
        let key = Self.key(file)
        let way = Self.way(key, format)
        let task = lock.withLock {
            if let known = copies[way] { return known }
            let task = Task.detached(priority: .userInitiated) { [self] in
                try await fetchedCopy(of: file, key: key, as: format, backend: backend)
            }
            copies[way] = task
            return task
        }
        defer { lock.withLock { if copies[way] == task { copies[way] = nil } } }
        do {
            return try await task.value
        } catch {
            throw Model3DFailure(error)
        }
    }

    private static func way(_ key: String, _ format: ModelFormat) -> String { format.rawValue + " " + key }

    private func fetchedCopy(
        of file: FileReference, key: String, as format: ModelFormat, backend: (any CodingAgentBackend)?
    ) async throws -> URL {
        let target = self.file(key, format.rawValue)
        if FileManager.default.fileExists(atPath: target.path) {
            CacheDiet.touch(target)
            return target
        }
        if let address = lock.withLock({ addresses[Self.way(key, format)] }), (try? await take(address, to: target)) != nil {
            return target
        }
        guard let backend else { throw Model3DFailure.unreachable }
        try await take(asked(file, key: key, as: format, backend: backend, again: false).model.url, to: target)
        return target
    }

    private func fetched(
        _ file: FileReference, key: String, backend: any CodingAgentBackend, again: Bool
    ) async throws -> Held {
        let view = try await asked(file, key: key, as: Self.live, backend: backend, again: again)
        var facts = Facts(view)
        if let still = view.still {
            let ext = view.isClear ? "png" : "jpg"
            if (try? await take(still.url, to: self.file(key, ext))) != nil { facts.still = ext }
        }
        if facts.still != nil || view.still == nil, let written = try? JSONEncoder().encode(facts) {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? written.write(to: self.file(key, "json"), options: .atomic)
        }
        return held(facts, key: key)
    }

    private func asked(
        _ file: FileReference, key: String, as format: ModelFormat, backend: any CodingAgentBackend, again: Bool
    ) async throws -> ModelView {
        guard let backend = backend as? any ModelViewingBackend,
            let view = try await backend.modelView(for: file, format: format, again: again)
        else { throw Model3DFailure.oldServer }
        lock.withLock { addresses[Self.way(key, format)] = view.model.url }
        return view
    }

    /// What an earlier run of the app left of a model. A picture that has since been cleared away
    /// takes what was said of it along.
    private func kept(_ key: String) -> Held? {
        let file = self.file(key, "json")
        guard let data = try? Data(contentsOf: file), let facts = try? JSONDecoder().decode(Facts.self, from: data)
        else { return nil }
        let held = held(facts, key: key)
        guard facts.still == nil || held.still.map({ FileManager.default.fileExists(atPath: $0.path) }) == true
        else { return nil }
        CacheDiet.used(file)
        held.still.map { CacheDiet.used($0) }
        return held
    }

    private func held(_ facts: Facts, key: String) -> Held {
        Held(facts: facts, still: facts.still.map { self.file(key, $0) })
    }

    private func file(_ key: String, _ ext: String) -> URL {
        folder.appendingPathComponent(PictureFiling.hashed(key) + "." + ext)
    }

    private func take(_ address: URL, to target: URL) async throws {
        guard address.isFileURL else {
            return try await FileDownload.perform(URLRequest(url: address), to: target)
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(contentsOf: address).write(to: target, options: .atomic)
    }

    /// Clears out what nobody has looked at, now and every few hours for as long as the app runs.
    private func tidyInRounds() {
        let isFirst = lock.withLock {
            defer { isTidied = true }
            return !isTidied
        }
        guard isFirst else { return }
        Task.detached(priority: .background) { [weak self] in
            while let folder = self?.folder {
                CacheDiet.prune(folder, keep: Self.keep, cap: Self.cap)
                guard (try? await Task.sleep(for: Self.round)) != nil else { return }
            }
        }
    }

    private func announce(_ key: String) {
        NotificationCenter.default.post(name: Self.didChange, object: self, userInfo: [Self.keyInfo: key])
    }
}
