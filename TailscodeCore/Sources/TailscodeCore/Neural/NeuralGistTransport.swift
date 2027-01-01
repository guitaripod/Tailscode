import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// The model's server said the ask does not fit in its context, so a shorter log may.
public struct NeuralGistTooLong: Error, Equatable {
    public init() {}

    /// Whether an error body is a server's way of saying the context is full: llama.cpp's "Context
    /// size has been exceeded" or "exceeds the available context size", vLLM's "maximum context
    /// length", SGLang's "longer than the model's context length", Ollama's "longer than the context
    /// length currently available" (its 4096 tokens on a GPU under 24 GB).
    public static func says(_ body: Data) -> Bool {
        let text = String(decoding: body.prefix(2_000), as: UTF8.self).lowercased()
        guard text.contains("context") else { return false }
        return ["exceed", "maximum context", "longer than"].contains { text.contains($0) }
    }
}

/// The model's server refused to hold its answer to JSON (qwengine's "response_format_not_supported"),
/// so the same ask goes again without `response_format`: every reader finds the JSON in free text.
public struct NeuralGistFreeForm: Error, Equatable {
    public init() {}

    /// Whether an error body is a server refusing the ask's `response_format`.
    public static func says(_ body: Data) -> Bool {
        let text = String(decoding: body.prefix(2_000), as: UTF8.self).lowercased()
        return ["response_format", "json_schema", "grammar"].contains { text.contains($0) }
    }

    /// The ask's body without `response_format`, or nil when it carried none.
    public static func loosened(_ body: Data) -> Data? {
        guard var object = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
            object.removeValue(forKey: "response_format") != nil
        else { return nil }
        return try? JSONSerialization.data(withJSONObject: object)
    }
}

/// The one request a telling makes, behind a seam so a check answers it without a network.
public protocol NeuralGistTransport: Sendable {
    func post(_ url: URL, body: Data) async throws -> Data
}

/// An ephemeral session that keeps no cookies, no credentials and no cache and follows no
/// redirect, so an address that was vetted as the person's own is never sent somewhere else.
public final class NeuralGistURLTransport: NSObject, NeuralGistTransport, URLSessionTaskDelegate, @unchecked Sendable {
    public static let timeout: TimeInterval = 90
    private var session: URLSession!

    public override init() {
        super.init()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.timeout
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }

    #if canImport(FoundationNetworking)
        public func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    #else
        public func urlSession(
            _ session: URLSession, task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
            completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(nil)
        }
    #endif

    public func post(_ url: URL, body: Data) async throws -> Data {
        do {
            return try await send(url, body: body)
        } catch let refusal as NeuralGistFreeForm {
            guard let loose = NeuralGistFreeForm.loosened(body) else { throw refusal }
            return try await send(url, body: loose)
        }
    }

    private func send(_ url: URL, body: Data) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: Self.timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        let (data, answered) = try await QuietAsk.data(for: request, session: session)
        guard let status = answered, (200..<300).contains(status) else {
            if NeuralGistTooLong.says(data) { throw NeuralGistTooLong() }
            if NeuralGistFreeForm.says(data) { throw NeuralGistFreeForm() }
            throw URLError(.badServerResponse)
        }
        return data
    }
}
