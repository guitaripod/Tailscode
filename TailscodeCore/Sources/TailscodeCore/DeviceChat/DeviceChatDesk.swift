import CodingAgentKit
import Foundation
import Synchronization

/// Every chat with the model inside the device: who is asked, what was said and which answer is
/// being written. It stands where a server would, so a client reaches it through a backend
/// (``DeviceChatBackend``) and never holds a turn of its own.
public actor DeviceChatDesk {
    public static let shared = DeviceChatDesk(shelf: DeviceChatShelf(folder: DeviceChatShelf.usual))

    /// Posted when whether the model can answer may have changed, and when the first chat with it
    /// begins or the last one goes.
    public static let didChange = Notification.Name("tailscode.deviceChat.didChange")

    private let shelf: DeviceChatShelf
    private nonisolated let asked = Mutex<(any DeviceChatModel)?>(nil)
    private nonisolated let reach = Mutex<DeviceChatReach>(.nothing)
    private nonisolated let holds = Mutex<Bool?>(nil)

    private var records: [String: DeviceChatRecord]?
    /// What each message takes of the model's window, counted once.
    private var weights: [String: Int] = [:]
    /// The answer being written in a chat, by the message it is written into.
    private var answers: [String: DeviceChatAnswer] = [:]
    private var listeners: [String: [UUID: AsyncThrowingStream<BackendEvent, any Error>.Continuation]] = [:]
    private var watchers: [UUID: AsyncStream<SessionListChange>.Continuation] = [:]

    init(shelf: DeviceChatShelf) {
        self.shelf = shelf
    }

    /// Hands the desk the model to ask and what that model may look at. Called once at launch by a
    /// client that can link one.
    public nonisolated func use(_ model: any DeviceChatModel, reach: DeviceChatReach) {
        asked.withLock { $0 = model }
        self.reach.withLock { $0 = reach }
        announce()
    }

    /// Says that whether the model can answer may have changed.
    public nonisolated func announce() {
        StoreNotice.post(Self.didChange, object: nil)
    }

    nonisolated var model: (any DeviceChatModel)? { asked.withLock { $0 } }

    public nonisolated var readiness: DeviceChatReadiness { model?.readiness ?? .missing }

    /// The model as a chooser lists it, and nothing while it cannot answer.
    public nonisolated var catalog: [ModelInfo] {
        guard let model, model.readiness == .ready else { return [] }
        return [DeviceChat.info(window: model.window, seesPictures: model.seesPictures)]
    }

    /// How many tokens the model holds at once, and nothing while there is none.
    public nonisolated var window: Int { model?.window ?? 0 }

    /// Whether the model is listed among the machines: it can answer, or there are chats with it to
    /// read. A device that can do neither is not told of something it cannot have.
    public nonisolated var isOffered: Bool { readiness == .ready || holdsChats }

    /// Whether the guide has a page for it: anywhere it could be had, so a person whose Apple
    /// Intelligence is off is told what to turn on.
    public nonisolated var isExplained: Bool { readiness != .missing || holdsChats }

    /// Why it cannot answer now, and nothing while it can.
    public nonisolated var blocker: String? {
        readiness == .ready ? nil : DeviceChatWords.said(of: readiness)
    }

    nonisolated var holdsChats: Bool {
        holds.withLock { held in
            if let held { return held }
            let found = shelf.holdsAny
            held = found
            return found
        }
    }

    private func loaded() -> [String: DeviceChatRecord] {
        if let records { return records }
        let read = Dictionary(shelf.load().map { ($0.session.id, $0) }) { first, _ in first }
        records = read
        return read
    }

    private func record(_ id: String) throws -> DeviceChatRecord {
        guard let record = loaded()[id] else { throw AgentError.server(DeviceChatWords.gone) }
        return record
    }

    /// Keeps a conversation as it now stands, on disk too unless it is only a word further.
    private func set(_ record: DeviceChatRecord, onDisk: Bool = true) {
        _ = loaded()
        records?[record.session.id] = record
        if onDisk { try? shelf.keep(record) }
        noteHolding()
    }

    private func noteHolding() {
        let now = records?.isEmpty == false
        let changed = holds.withLock { held in
            defer { held = now }
            return held != now
        }
        if changed { announce() }
    }

    func sessions() -> [AgentSession] {
        loaded().values.map(\.session).sorted { $0.updatedAt > $1.updatedAt }
    }

    func snapshot(_ id: String) throws -> TranscriptSnapshot {
        let record = try record(id)
        return TranscriptSnapshot(messages: record.messages, status: answers[id] == nil ? .idle : .running)
    }

    func revision(_ id: String) throws -> SessionRevision {
        SessionRevision(updatedAt: try record(id).session.updatedAt, running: answers[id] != nil)
    }

    func create(title: String?, now: Date = Date()) -> AgentSession {
        let named = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let session = AgentSession(
            id: UUID().uuidString, agentType: .claudeCode,
            title: named.isEmpty ? AgentSession.untitledTitle : named, createdAt: now, updatedAt: now,
            isActive: false, model: DeviceChat.modelID, modelProviderID: DeviceChat.agentID,
            agentID: DeviceChat.agentID, agentName: DeviceChat.agentName, turnOpen: false)
        set(DeviceChatRecord(session: session, messages: [], isNamed: !named.isEmpty))
        tell(.upsert(session))
        return session
    }

    func delete(_ id: String) {
        answers.removeValue(forKey: id)?.task?.cancel()
        guard loaded()[id] != nil else { return }
        records?[id] = nil
        shelf.remove(id)
        listeners.removeValue(forKey: id)?.values.forEach { $0.finish() }
        tell(.remove(id))
        noteHolding()
    }

    func rename(_ id: String, to title: String) throws {
        var record = try record(id)
        record.session.title = title
        record.isNamed = true
        set(record)
        tell(.upsert(record.session))
    }

    func fork(_ id: String, now: Date = Date()) throws -> AgentSession {
        var copy = try record(id)
        copy.closeOpenTurn(at: now)
        let old = copy.session
        copy.session = AgentSession(
            id: UUID().uuidString, agentType: old.agentType, title: old.title, createdAt: now, updatedAt: now,
            isActive: false, model: old.model, modelProviderID: old.modelProviderID, agentID: old.agentID,
            agentName: old.agentName, lastWords: old.lastWords, turnOpen: false)
        copy.messages = shelf.copyPictures(of: copy, from: id)
        set(copy)
        tell(.upsert(copy.session))
        return copy.session
    }

    func attachment(_ file: FileReference) throws -> Data {
        guard let place = shelf.place(of: file) else { throw AgentError.unsupported("attachment") }
        return try Data(contentsOf: place)
    }

    /// Takes what the person said and begins the answer. It returns once the turn is open, as a
    /// server's would, and it throws before anything is written down when the model cannot take it.
    func send(_ prompt: SendPrompt, to id: String, now: Date = Date()) async throws {
        var record = try record(id)
        guard answers[id] == nil else { throw AgentError.server(DeviceChatWords.busy) }
        guard let model, model.readiness == .ready else {
            throw AgentError.server(DeviceChatWords.said(of: readiness))
        }
        try Self.check(prompt.attachments, seesPictures: model.seesPictures)
        let message = ChatMessage(
            id: UUID().uuidString, role: .assistant, agentType: .claudeCode, createdAt: now, isStreaming: true,
            providerID: DeviceChat.agentID, modelID: DeviceChat.modelID)
        answers[id] = DeviceChatAnswer(message: message, began: now)
        do {
            let pictures = try prompt.attachments.compactMap { attachment in
                try attachment.data.map { try shelf.keep(picture: $0, mime: attachment.mime, in: id) }
            }
            let said = Self.message(prompt.text, pictures: pictures, at: now)
            record.messages.append(said)
            let ask = try await ask(for: record, style: prompt.replyStyle, of: model)
            guard var answer = answers[id], answer.message.id == message.id else { return }
            answer.message.context = MessageUsage(input: ask.holds)
            answers[id] = answer
            open(record, reading: ask, saying: said, answer: answer.message, at: now)
            answers[id]?.task = Task { await write(ask, to: id, message: message.id, with: model) }
        } catch {
            answers[id] = nil
            throw error
        }
    }

    /// One question answered in place, which keeps no chat: what Siri and a Shortcut ask.
    public func answer(once words: String, now: Date = Date()) async throws -> String {
        guard let model, model.readiness == .ready else {
            throw AgentError.server(DeviceChatWords.said(of: readiness))
        }
        let session = AgentSession(
            id: UUID().uuidString, agentType: .claudeCode, title: "", createdAt: now, updatedAt: now)
        let said = Self.message(words, pictures: [], at: now)
        let reading = try await ask(
            for: DeviceChatRecord(session: session, messages: [said], isNamed: true), style: nil, of: model)
        defer { weights[said.id] = nil }
        var answer = ""
        do {
            for try await piece in model.answer(reading.ask) {
                if case .answer(let soFar) = piece { answer = soFar }
            }
        } catch let failure as DeviceChatFailure {
            throw AgentError.server(DeviceChatWords.said(of: failure))
        }
        return answer
    }

    private static func check(_ attachments: [PromptAttachment], seesPictures: Bool) throws {
        guard !attachments.isEmpty else { return }
        guard seesPictures else { throw AgentError.server(DeviceChatWords.noPictures) }
        guard attachments.allSatisfy({ $0.mime.hasPrefix("image/") && $0.data != nil }) else {
            throw AgentError.server(DeviceChatWords.onlyPictures)
        }
    }

    private static func message(_ text: String, pictures: [FileReference], at now: Date) -> ChatMessage {
        var parts = [MessagePart(id: "text", kind: .text(text), startedAt: now)]
        for (index, picture) in pictures.enumerated() {
            parts.append(MessagePart(id: "picture-\(index)", kind: .file(picture)))
        }
        return ChatMessage(
            id: UUID().uuidString, role: .user, agentType: .claudeCode, parts: parts, createdAt: now,
            completedAt: now)
    }

    /// What the model is given for a conversation: as many of its newest turns as fit beside what it
    /// is told of itself and room for the answer.
    private func ask(
        for record: DeviceChatRecord, style: String?, of model: any DeviceChatModel
    ) async throws -> DeviceChatReading {
        let reach = reach.withLock { $0 }
        let overview = DeviceChatOverview(await reach.chats())
        let tools = overview.tools(reach)
        let style = style ?? ReplyStyleSource.style(for: record.session.id)
        let device = DeviceChatWords.device
        let instructions = DeviceChatBrief.instructions(device: device, overview: overview, style: style)
        let read = record.messages.compactMap { message in turn(message).map { (message.id, $0) } }
        let told = await model.weight(of: instructions, tools: tools)
        let fixed = told + (tools.isEmpty ? 0 : DeviceChatOverview.lookingRoom)
        let weights = await weigh(read, upTo: model.window, by: model)
        let fit = DeviceChatWindow.fit(
            weights: weights, opens: read.map { $0.1.speaker == .person }, window: model.window, fixed: fixed)
        switch fit {
        case .tooLong(let takes, let most):
            throw AgentError.server(DeviceChatWords.tooLong(takes: takes, most: most))
        case .from(let index):
            let answer = DeviceChatWindow.answerTokens(window: model.window)
            let holds = told + weights[index...].reduce(0, +)
            let room = DeviceChatRoom(model.window - holds - answer, model: model)
            let turns = read[index...].map(\.1)
            let said = turns.last ?? DeviceChatTurn(.person, "")
            return DeviceChatReading(
                ask: DeviceChatAsk(
                    instructions: instructions, turns: turns, tools: tools.map(room.holding), answerTokens: answer,
                    closing: {
                        let plain = DeviceChatBrief.instructions(
                            device: device, overview: overview, style: style, looksUp: false)
                        return (plain, await room.closing(said))
                    }),
                from: index == 0 ? nil : read[index].0, holds: holds)
        }
    }

    /// What each turn takes, newest first and only until the window is full: what lies further back
    /// cannot be read whatever it takes.
    private func weigh(
        _ read: [(String, DeviceChatTurn)], upTo window: Int, by model: any DeviceChatModel
    ) async -> [Int] {
        var found = [Int](repeating: window + 1, count: read.count)
        var sum = 0
        for index in read.indices.reversed() where sum <= window {
            let (id, turn) = read[index]
            let weight: Int
            if let known = weights[id] {
                weight = known
            } else {
                weight = await model.weight(of: turn)
                weights[id] = weight
            }
            found[index] = weight
            sum += weight
        }
        return found
    }

    /// A message as the model reads it again: words and pictures, never what a tool handed back,
    /// which the answer it was looked up for has already been written from.
    private func turn(_ message: ChatMessage) -> DeviceChatTurn? {
        let text = message.text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch message.role {
        case .system: return nil
        case .assistant: return text.isEmpty ? nil : DeviceChatTurn(.model, text)
        case .user:
            let pictures = message.parts.compactMap { part -> URL? in
                guard case .file(let file) = part.kind else { return nil }
                return shelf.place(of: file)
            }
            return text.isEmpty && pictures.isEmpty ? nil : DeviceChatTurn(.person, text, pictures: pictures)
        }
    }

    /// Opens the turn. A line stands where the part the model still reads begins, and it moves as
    /// the conversation grows, so a reader is asked to read the conversation again when it does.
    private func open(
        _ record: DeviceChatRecord, reading: DeviceChatReading, saying said: ChatMessage, answer: ChatMessage,
        at now: Date
    ) {
        var record = record
        let id = record.session.id
        let moved = record.readsFrom != reading.from
        if moved { record.draws(from: reading.from) }
        if record.isNamed != true, let words = DeviceChatRecord.name(from: said.text) {
            record.session.title = record.session.title == AgentSession.untitledTitle ? words : record.session.title
        }
        record.messages.append(answer)
        record.session.isActive = true
        record.session.turnOpen = true
        record.session.updatedAt = now
        set(record)
        emit(.messageUpserted(said, replaceParts: true), in: id)
        emit(.messageUpserted(answer, replaceParts: true), in: id)
        emit(.status(.running), in: id)
        if moved { emit(.resync, in: id) }
        tell(.upsert(record.session))
    }

    private func write(_ reading: DeviceChatReading, to id: String, message: String, with model: any DeviceChatModel) async {
        do {
            for try await piece in model.answer(reading.ask) {
                try Task.checkCancellation()
                take(piece, in: id, message: message)
            }
            await remember(id, message: message, by: model)
            settle(id, message: message, failure: nil)
        } catch is CancellationError {
            return
        } catch {
            await remember(id, message: message, by: model)
            settle(id, message: message, failure: error as? DeviceChatFailure ?? .broken(error.localizedDescription))
        }
        await name(id, with: model)
    }

    private func take(_ piece: DeviceChatPiece, in id: String, message: String) {
        guard var answer = answers[id], answer.message.id == message else { return }
        let events = answer.take(piece, now: Date())
        answers[id] = answer
        guard var record = records?[id] else { return }
        record.replace(answer.message)
        set(record, onDisk: false)
        for event in events { emit(event, in: id) }
    }

    /// Adds what was just answered to how much of the model's memory the conversation takes. What was
    /// looked up for it is no part of that: the model is never given it again.
    private func remember(_ id: String, message: String, by model: any DeviceChatModel) async {
        guard let answer = answers[id]?.message, answer.id == message, let read = turn(answer) else { return }
        let weight = await model.weight(of: read)
        guard answers[id]?.message.id == message else { return }
        weights[message] = weight
        answers[id]?.message.context?.output = weight
    }

    /// Closes the turn: an answer whole, one stopped by hand or one the model gave up on.
    private func settle(_ id: String, message: String, failure: DeviceChatFailure?, stopped: Bool = false) {
        guard var answer = answers[id], answer.message.id == message, var record = records?[id] else { return }
        answers[id] = nil
        let now = Date()
        answer.close(at: now, stopped: stopped, failure: failure)
        record.replace(answer.message)
        record.session.isActive = false
        record.session.turnOpen = false
        record.session.updatedAt = now
        record.session.lastWords = DeviceChatRecord.last(of: answer.message) ?? record.session.lastWords
        set(record)
        emit(.messageUpserted(answer.message, replaceParts: true), in: id)
        emit(.status(.idle), in: id)
        tell(.upsert(record.session))
    }

    func abort(_ id: String) {
        guard let answer = answers[id] else { return }
        answer.task?.cancel()
        guard records?[id]?.messages.contains(where: { $0.id == answer.message.id }) == true else {
            answers[id] = nil
            return
        }
        settle(id, message: answer.message.id, failure: nil, stopped: true)
    }

    /// Gives a conversation a name of a few words once its first answer is in, unless the person
    /// named it.
    private func name(_ id: String, with model: any DeviceChatModel) async {
        guard let record = records?[id], record.isNamed != true,
            record.messages.count(where: { $0.role == .user }) == 1,
            let first = record.messages.first(where: { $0.role == .user }),
            let title = await model.title(for: DeviceChatRecord.words(first.text)),
            var latest = records?[id], latest.isNamed != true
        else { return }
        latest.session.title = title
        set(latest)
        tell(.upsert(latest.session))
    }

    func search(_ query: String, limit: Int) -> TranscriptSearchResult {
        let chats = loaded().values.sorted { $0.session.updatedAt > $1.session.updatedAt }
        let hits = chats.compactMap { $0.hit(for: query) }
        return TranscriptSearchResult(
            hits: Array(hits.prefix(limit)), scanned: chats.count, truncated: hits.count > limit)
    }

    /// Everything a chat's reader hears from here on.
    nonisolated func events(for id: String) -> AsyncThrowingStream<BackendEvent, any Error> {
        AsyncThrowingStream { continuation in
            let listener = UUID()
            continuation.onTermination = { _ in Task { await self.leave(id, listener) } }
            Task { await self.listen(id, listener, continuation) }
        }
    }

    private func listen(
        _ id: String, _ listener: UUID, _ continuation: AsyncThrowingStream<BackendEvent, any Error>.Continuation
    ) {
        guard loaded()[id] != nil else {
            continuation.finish(throwing: AgentError.http(status: 404, body: DeviceChatWords.gone))
            return
        }
        listeners[id, default: [:]][listener] = continuation
        continuation.yield(.attached)
        continuation.yield(.status(answers[id] == nil ? .idle : .running))
    }

    private func leave(_ id: String, _ listener: UUID) {
        listeners[id]?[listener] = nil
        if listeners[id]?.isEmpty == true { listeners[id] = nil }
    }

    private func emit(_ event: BackendEvent, in id: String) {
        listeners[id]?.values.forEach { $0.yield(event) }
    }

    func listChanges() -> AsyncStream<SessionListChange> {
        let watcher = UUID()
        let (stream, continuation) = AsyncStream<SessionListChange>.makeStream()
        continuation.onTermination = { _ in Task { await self.unwatch(watcher) } }
        watchers[watcher] = continuation
        return stream
    }

    private func unwatch(_ watcher: UUID) { watchers[watcher] = nil }

    private func tell(_ change: SessionListChange) {
        watchers.values.forEach { $0.yield(change) }
    }
}

/// What the model is about to be given, the first message of it when some no longer fit, and the
/// tokens it takes with what the model is told of itself.
struct DeviceChatReading: Sendable {
    let ask: DeviceChatAsk
    let from: String?
    let holds: Int
}
