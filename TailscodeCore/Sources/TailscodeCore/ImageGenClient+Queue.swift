import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// What the machine is working through, by name: what it is painting, then what waits, in the order
/// it will be painted.
struct ImageGenLine: Sendable, Equatable {
    let running: [String]
    let waiting: [String]

    enum Place: Sendable, Equatable {
        case running
        case waiting(ahead: Int)
        case gone
    }

    func place(of id: String) -> Place {
        if running.contains(id) { return .running }
        if let index = waiting.firstIndex(of: id) { return .waiting(ahead: running.count + index) }
        return .gone
    }

    /// The waiting list is a heap in the server rather than a sorted one, so it is put in order
    /// before anybody is counted ahead.
    init(queue: [String: Any]) {
        func entries(_ key: String) -> [(number: Double, id: String)] {
            (queue[key] as? [[Any]] ?? []).compactMap { entry in
                guard entry.count > 1, let id = entry[1] as? String else { return nil }
                return ((entry[0] as? NSNumber)?.doubleValue ?? 0, id)
            }.sorted { $0.number < $1.number }
        }
        running = entries("queue_running").map(\.id)
        waiting = entries("queue_pending").map(\.id)
    }
}

/// What the machine says about a picture that is no longer in its line.
enum ImageGenEnding: Sendable, Equatable {
    case finished(ImageGenFinish)
    case failed(String)
    /// Interrupted, by this device or another.
    case stopped
    /// It has no record of the job: a restart forgets them all, and so does a job taken out of the
    /// line before its turn.
    case unknown

    /// A history entry read as an ending. The machine stamps each step of a run, so what a picture
    /// cost is the card's own time rather than how long this device happened to wait for it.
    init(entry: [String: Any]) {
        let status = entry["status"] as? [String: Any] ?? [:]
        let messages = (status["messages"] as? [[Any]] ?? []).reduce(into: [String: [String: Any]]()) {
            seen, message in
            guard let name = message.first as? String else { return }
            seen[name] = message.last as? [String: Any] ?? [:]
        }
        if status["status_str"] as? String == "error" {
            guard messages["execution_interrupted"] == nil else {
                self = .stopped
                return
            }
            self = .failed(RenderTrouble.words(messages["execution_error"] ?? [:]))
            return
        }
        let outputs = entry["outputs"] as? [String: [String: Any]] ?? [:]
        let images = outputs.sorted { $0.key < $1.key }
            .flatMap { $0.value["images"] as? [[String: Any]] ?? [] }
        guard
            let image = images.first(where: { ($0["type"] as? String ?? "output") == "output" }),
            let filename = image["filename"] as? String
        else {
            self = .failed(Localized.text("The render finished without a picture"))
            return
        }
        func stamp(_ name: String) -> Double? {
            (messages[name]?["timestamp"] as? NSNumber)?.doubleValue
        }
        var seconds: Double?
        if let start = stamp("execution_start"), let end = stamp("execution_success"), end > start {
            seconds = (end - start) / 1000
        }
        self = .finished(
            ImageGenFinish(
                item: ImageGenLibraryItem(
                    filename: filename, subfolder: image["subfolder"] as? String ?? ""),
                seconds: seconds))
    }
}

/// A picture the machine has finished: the file it wrote and the seconds it took.
struct ImageGenFinish: Sendable, Equatable {
    let item: ImageGenLibraryItem
    let seconds: Double?
}

/// The calls a queue of renders is run with. Each answers what the machine said or throws that it
/// did not, and none waits for a machine to wake: how long to go on asking is the queue's business,
/// because it is the one that knows whether anybody is still waiting.
extension ImageGenClient {
    /// The machine did not answer, or a proxy answered for it while it loads.
    struct Silence: Error, Equatable {}

    private func answer(
        _ path: String, method: String = "GET", body: [String: Any]? = nil,
        timeout: TimeInterval = 15
    ) async throws -> (data: Data, status: Int) {
        guard let url = endpoint.url(path) else { throw ImageGenFailure.unreachable }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard status < 500 else { throw Silence() }
        return (data, status)
    }

    private static func object(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    func line() async throws -> ImageGenLine {
        let (data, status) = try await answer("/queue")
        guard status == 200, let queue = Self.object(data) else { throw Silence() }
        return ImageGenLine(queue: queue)
    }

    func ending(of id: String) async throws -> ImageGenEnding {
        let (data, status) = try await answer("/history/" + id)
        guard status == 200, let history = Self.object(data) else { throw Silence() }
        guard let entry = history[id] as? [String: Any] else { return .unknown }
        return ImageGenEnding(entry: entry)
    }

    /// The whole of one finished file. Only a machine that is awake and says it has no such file has
    /// lost it; anything else is a machine to ask again.
    func fetch(_ item: ImageGenLibraryItem) async throws -> Data {
        guard let url = viewURL(item) else { throw ImageGenFailure.unreachable }
        let (data, response) = try await session.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status < 500, status != 0 else { throw Silence() }
        guard status == 200 else { throw ImageGenFailure.refused("\(status)") }
        guard !data.isEmpty else { throw Silence() }
        return data
    }

    /// Whether the machine has a file, asked for one byte of it.
    func holds(_ item: ImageGenLibraryItem) async throws -> Bool {
        guard let url = viewURL(item) else { return false }
        var request = URLRequest(url: url, timeoutInterval: 15)
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        let (_, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status < 500 else { throw Silence() }
        return status == 200 || status == 206
    }

    /// Puts a job on the machine under the name this device chose for it, and hands back the name
    /// it is filed under. A machine too old to take a name answers with one of its own.
    func queue(
        _ graph: [String: Any], id: String, clientID: String, readiness: MediaReadiness = .shared
    ) async throws -> String {
        let body: [String: Any] = ["prompt": graph, "client_id": clientID, "prompt_id": id]
        let (data, status) = try await answer("/prompt", method: "POST", body: body, timeout: 30)
        let object = Self.object(data)
        guard status == 200 else {
            throw ImageGenFailure.refused(await refusal(object, of: graph, readiness))
        }
        guard let filed = object?["prompt_id"] as? String, !filed.isEmpty else {
            throw ImageGenFailure.invalid(
                Localized.text("%@ took the render but named no job", endpoint.shortName))
        }
        return filed
    }

    /// Why the machine would not take a graph. A missing model file reads as a list of names it
    /// does have, so the readiness check is asked again and speaks first when it knows better.
    private func refusal(
        _ answer: [String: Any]?, of graph: [String: Any], _ readiness: MediaReadiness
    ) async -> String {
        let errors = answer?["node_errors"] as? [String: [String: Any]] ?? [:]
        let first = errors.sorted { $0.key < $1.key }
            .compactMap { ($0.value["errors"] as? [[String: Any]])?.first }.first
        let detail = first?["details"] as? String ?? ""
        if detail.contains("Invalid image file") {
            return ImageGenJobWords.referenceGone(machine: endpoint.shortName)
        }
        let found = await readiness.verdict(for: endpoint.forgeEndpoint, force: true)
        if let engine = Self.engine(of: graph), let blocker = found.image(engine) {
            return blocker.sentence
        }
        let said =
            first?["message"] as? String
            ?? (answer?["error"] as? [String: Any])?["message"] as? String
        return said ?? Localized.text("%@ would not take the render", endpoint.shortName)
    }

    /// Takes one job off the machine and leaves everybody else's alone. A machine with the call for
    /// it needs nothing but the name; an older one is asked where the job stands first, because a
    /// waiting job is deleted and a running one interrupted, and the older interrupt stops whatever
    /// happens to be running.
    ///
    /// - Returns: whether the machine heard it, which one that is asleep or still loading has not.
    func cancel(_ id: String) async -> Bool {
        let asked = try? await answer("/api/jobs/\(id)/cancel", method: "POST", body: [:])
        if let asked, asked.status == 200, Self.object(asked.data)?["cancelled"] as? Bool == true {
            return true
        }
        guard let line = try? await line() else { return false }
        let told: (data: Data, status: Int)?
        switch line.place(of: id) {
        case .running:
            told = try? await answer("/interrupt", method: "POST", body: ["prompt_id": id])
        case .waiting:
            told = try? await answer("/queue", method: "POST", body: ["delete": [id]])
        case .gone:
            return true
        }
        return told?.status == 200
    }

    /// Makes sure the machine can open a picture a render starts from, and answers with the name it
    /// opens it by.
    ///
    /// A picture it already keeps is named where it is. Anything else travels under a name made
    /// from its own bytes: two different photos can both be called `IMG_0001`, and with several
    /// renders waiting the second would have replaced the first under a job that had not started;
    /// and the same photo asked for again is already there, so nothing travels twice. `sending` is
    /// called as the bytes set out, by which time the machine has answered that it is up.
    func place(
        _ reference: ImageGenReference, sending: @Sendable () -> Void = {}
    ) async throws -> String {
        if let kept = reference.kept, try await holds(kept) { return kept.annotatedName }
        guard !reference.path.isEmpty,
            let data = FileManager.default.contents(atPath: reference.path), !data.isEmpty
        else {
            throw ImageGenFailure.invalid(
                reference.kept == nil
                    ? Localized.text("The reference picture could not be read")
                    : ImageGenJobWords.referenceGone(machine: endpoint.shortName))
        }
        ImageGenFiles.used(reference.path)
        let picture = ImageBytes.portable(
            data, named: (reference.path as NSString).lastPathComponent)
        let name = Self.placedName(for: picture.data, like: picture.name)
        let item = ImageGenLibraryItem(filename: name, folder: .input)
        if try await holds(item) { return item.annotatedName }
        sending()
        return try await put(picture.data, named: name)
    }

    /// The bytes said as a name: the same picture is the same file, and different ones never are.
    static func placedName(for data: Data, like name: String) -> String {
        let suffix = (name as NSString).pathExtension.lowercased()
        let mark = String(format: "%016llx", data.fingerprint)
        return "tailscode-\(mark)-\(data.count).\(suffix.isEmpty ? "png" : suffix)"
    }

    private func put(_ data: Data, named name: String) async throws -> String {
        guard let url = endpoint.url("/upload/image") else { throw ImageGenFailure.unreachable }
        let boundary = "tailscode-" + UUID().uuidString
        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue(
            "multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.multipart(data, named: name, boundary: boundary)
        let (answer, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status < 500 else { throw Silence() }
        guard status == 200, let object = Self.object(answer),
            let stored = object["name"] as? String
        else {
            throw ImageGenFailure.refused(
                Localized.text("ComfyUI would not take the reference picture"))
        }
        let subfolder = object["subfolder"] as? String ?? ""
        return subfolder.isEmpty ? stored : subfolder + "/" + stored
    }
}

extension Data {
    /// FNV-1a taken a word at a time, the last few bytes on their own. It names a file rather than
    /// guards one, so it only has to tell a person's own photos apart, and quickly.
    var fingerprint: UInt64 {
        withUnsafeBytes { raw in
            var hash: UInt64 = 0xcbf2_9ce4_8422_2325
            let prime: UInt64 = 0x0000_0100_0000_01b3
            var offset = 0
            while offset + 8 <= raw.count {
                hash ^= raw.loadUnaligned(fromByteOffset: offset, as: UInt64.self)
                hash = hash &* prime
                hash ^= hash >> 32
                offset += 8
            }
            while offset < raw.count {
                hash ^= UInt64(raw[offset])
                hash = hash &* prime
                offset += 1
            }
            return hash
        }
    }
}
