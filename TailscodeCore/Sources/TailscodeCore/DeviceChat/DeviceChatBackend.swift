import CodingAgentKit
import Foundation

/// The desk as every list, chat and search already knows how to ask a machine.
public struct DeviceChatBackend: CodingAgentBackend, SessionListStreaming {
    private let desk: DeviceChatDesk

    public init(desk: DeviceChatDesk = .shared) {
        self.desk = desk
    }

    public var agentType: AgentType { .claudeCode }

    public var capabilities: BackendCapabilities {
        BackendCapabilities(
            supportsFileBrowsing: false, supportsDiffs: false, supportsPermissions: false,
            supportsMultipleSessions: true, supportsModelSelection: false,
            supportsAttachments: desk.model?.seesPictures ?? false, supportsForking: true, supportsAbort: true,
            supportsRenaming: true, supportsTranscriptSearch: true)
    }

    public func health() async throws -> ServerHealth { ServerHealth(healthy: true, hasClaudeCode: false) }

    public func listSessions() async throws -> [AgentSession] { await desk.sessions() }

    public func createSession(title: String?, directory: String?) async throws -> AgentSession {
        await desk.create(title: title)
    }

    public func deleteSession(_ sessionID: String) async throws { await desk.delete(sessionID) }

    public func messages(for sessionID: String) async throws -> [ChatMessage] {
        try await desk.snapshot(sessionID).messages
    }

    public func transcript(for sessionID: String) async throws -> TranscriptSnapshot {
        try await desk.snapshot(sessionID)
    }

    public func revision(for sessionID: String) async throws -> SessionRevision? {
        try await desk.revision(sessionID)
    }

    public func send(_ prompt: SendPrompt, to sessionID: String) async throws {
        try await desk.send(prompt, to: sessionID)
    }

    public func events(for sessionID: String) -> AsyncThrowingStream<BackendEvent, any Error> {
        desk.events(for: sessionID)
    }

    public func abort(sessionID: String) async throws { await desk.abort(sessionID) }

    public func attachmentData(_ file: FileReference) async throws -> Data { try await desk.attachment(file) }

    public func forkSession(_ sessionID: String) async throws -> AgentSession { try await desk.fork(sessionID) }

    public func renameSession(_ sessionID: String, title: String) async throws {
        try await desk.rename(sessionID, to: title)
    }

    public func availableModels() async throws -> [ModelInfo] {
        desk.catalog
    }

    public func defaultModel() async throws -> ModelSelection? { DeviceChat.selection }

    public func searchTranscripts(_ query: String, limit: Int) async throws -> TranscriptSearchResult {
        await desk.search(query, limit: limit)
    }

    public func sessionListChanges() async -> AsyncStream<SessionListChange>? { await desk.listChanges() }
}

extension DeviceChat {
    /// The model as a chooser lists it.
    static func info(window: Int, seesPictures: Bool) -> ModelInfo {
        ModelInfo(
            id: modelID, name: DeviceChatWords.model, providerID: agentID,
            capabilities: ModelCapabilities(attachment: seesPictures, imageInput: seesPictures, pdfInput: false),
            contextWindow: window, agentName: agentName)
    }
}
