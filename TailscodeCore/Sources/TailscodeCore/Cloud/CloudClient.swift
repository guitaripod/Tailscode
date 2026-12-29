import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The server's routes, read into what the app shows and does.
public struct CloudClient: CloudPainter {
    /// How long one request may take. A picture at the largest size is here in half a minute; the server says
    /// that it is still at it every few seconds.
    static let patience: TimeInterval = 150

    private let door: any CloudDoor
    private let session: URLSession
    private let model: @Sendable () -> CloudCatalog.Model?
    private let note: @Sendable (String) -> Void

    /// - Parameters:
    ///   - note: hears why a finished picture could not be brought here, for a client's log. It never
    ///     names the file, whose address is all it takes to open it.
    ///   - model: what the catalog names now.
    public init(
        door: any CloudDoor, session: URLSession = .shared, note: @escaping @Sendable (String) -> Void = { _ in },
        model: @escaping @Sendable () -> CloudCatalog.Model?
    ) {
        self.door = door
        self.session = session
        self.note = note
        self.model = model
    }

    public func catalog() async throws -> CloudCatalog {
        let (status, data) = try await ask("v1/images/models", query: [URLQueryItem(name: "sizes", value: "1")])
        guard status == 200 else { throw CloudWire.refusal(status, data) ?? CloudRefusal(.silent) }
        return try CloudCatalog.read(data)
    }

    public func standing() async throws -> CloudStanding {
        let (status, data) = try await ask("v1/credits/balance", device: true)
        guard status == 200 else { throw CloudWire.refusal(status, data) ?? CloudRefusal(.silent) }
        guard let standing = try CloudStanding.read(data) else { throw CloudRefusal(.away) }
        return standing
    }

    /// Says yes to a version of the page that names what leaves the network.
    public func agree(to version: Int) async throws {
        let body = try JSONEncoder().encode(["version": version])
        let (status, data) = try await ask("v1/pictures/consent", method: "POST", body: body)
        guard status == 200 else { throw CloudWire.refusal(status, data) ?? CloudRefusal(.silent) }
    }

    public func takeBackConsent() async throws {
        let (status, data) = try await ask("v1/pictures/consent", method: "DELETE")
        guard status == 200 else { throw CloudWire.refusal(status, data) ?? CloudRefusal(.silent) }
    }

    public func paint(_ order: CloudOrder) async -> CloudAnswer {
        guard let model = model() else { return .refused(CloudRefusal(.away)) }
        guard order.words.count <= CloudLimits.characters, order.references.count <= min(model.references, CloudLimits.pictures)
        else { return .refused(CloudRefusal(.tooMuch)) }
        var pictures: [CloudAttachment] = []
        for path in order.references {
            guard let picture = await door.attachment(at: path) else { return .refused(CloudRefusal(.source)) }
            pictures.append(picture)
        }
        guard !Task.isCancelled else { return .silent }
        let path = pictures.isEmpty ? "v1/images/generations" : "v1/images/edits"
        do {
            let (status, data) = try await ask(
                path, method: "POST", body: try CloudWire.body(order, model: model, pictures: pictures),
                headers: ["Idempotency-Key": order.name, "Accept": "text/event-stream"], device: true,
                patience: Self.patience)
            return CloudWire.answer(status, data, asked: order.size)
        } catch let refusal as CloudRefusal {
            return .refused(refusal)
        } catch {
            return Self.neverLeft(error) ? .unreached : .silent
        }
    }

    /// Whether no connection was ever made, so that nothing can have come of it.
    private static func neverLeft(_ error: any Error) -> Bool {
        switch (error as? URLError)?.code {
        case .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed,
            .internationalRoamingOff:
            return true
        default: return false
        }
    }

    public func collect(_ name: String) async -> CloudAnswer {
        do {
            let (status, data) = try await ask("v1/pictures/\(name)")
            return CloudWire.answer(status, data, asked: nil)
        } catch let refusal as CloudRefusal {
            return .refused(refusal)
        } catch {
            return .silent
        }
    }

    public func forget(_ name: String) async -> Bool {
        guard let (status, _) = try? await ask("v1/pictures/\(name)", method: "DELETE") else { return false }
        return status == 200 || status == 404
    }

    public func fetch(_ painted: CloudPainted) async throws -> Data {
        var request = URLRequest(url: painted.url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.timeoutInterval = 60
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            note("a finished picture did not come: error \((error as NSError).code)")
            throw error
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200:
            guard PictureHead.dimensions(data) != nil else {
                note("a finished picture was no picture: \(data.count) bytes")
                throw CloudRefusal(.silent)
            }
            return await door.marked(data)
        case 404, 410: throw CloudRefusal(.gone)
        default:
            note("a finished picture was not handed over: status \(status)")
            throw URLError(.badServerResponse)
        }
    }

    /// Asks once, and once more with new papers where the first were turned away.
    private func ask(
        _ path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil,
        headers: [String: String] = [:], device: Bool = false, patience: TimeInterval = 30
    ) async throws -> (status: Int, data: Data) {
        var parts = URLComponents(url: door.base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        if !query.isEmpty { parts?.queryItems = query }
        guard let url = parts?.url else { throw CloudRefusal(.wrong) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = patience
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        if device, let token = await door.device() {
            request.setValue(token, forHTTPHeaderField: "X-Midgar-Device-Token")
        }
        for renewed in [false, true] {
            for (name, value) in try await door.headers(renewed: renewed) {
                request.setValue(value, forHTTPHeaderField: name)
            }
            let (data, response) = try await session.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status != 401 { return (status, data) }
        }
        throw CloudRefusal(.account)
    }
}
