import CodingAgentKit
import Foundation

/// A chat is one conversation however many devices drive it, so the model it runs on is the newest
/// word about it: this device's pick until a turn begins after it, then the model that turn ran.
/// Without this a pick made here outranked every later turn sent from elsewhere, the pill named a
/// model the chat had left, and the next send from here quietly switched it back.
public struct ModelFollow: Sendable {
    /// A model to take as the chat's own, and the moment the turn that ran it began.
    public struct Adoption: Sendable, Equatable {
        public let model: ModelSelection
        public let at: Date
    }

    private var lastLook: String?

    public init() {}

    /// The adoption the newest answer asks for, judged once per answer: a state arrives per
    /// streamed token, and only a new answer, a new pick or a grown catalog can change the verdict.
    public mutating func check(
        picked: ModelSelection?, pickedAt: Date?, messages: [ChatMessage], catalog: [ModelInfo],
        contextID: String
    ) -> Adoption? {
        guard let newest = messages.last(where: Self.answered) else { return nil }
        let look = [
            newest.id, newest.modelID ?? "", newest.providerID ?? "", picked?.rawValue ?? "",
            String(pickedAt?.timeIntervalSince1970 ?? 0), String(catalog.count), contextID,
        ].joined(separator: "|")
        guard look != lastLook else { return nil }
        lastLook = look
        return Self.adoption(
            picked: picked, pickedAt: pickedAt, messages: messages, catalog: catalog,
            contextID: contextID)
    }

    /// The newest answer's model when its turn began after this device's pick and the two read as
    /// different models. Words are compared, never ids, so an alias against the id it resolves to
    /// is one model. A chat left to the server's choice follows only a chat that has changed model
    /// at some point, since a server default is a fine name for a model nobody ever switched.
    public static func adoption(
        picked: ModelSelection?, pickedAt: Date?, messages: [ChatMessage], catalog: [ModelInfo],
        contextID: String
    ) -> Adoption? {
        guard let newestIndex = messages.lastIndex(where: answered),
            let modelID = messages[newestIndex].modelID
        else { return nil }
        let newest = messages[newestIndex]
        if let pickedAt, turnBegan(before: newestIndex, in: messages) <= pickedAt { return nil }
        let ran = word(of: newest, catalog)
        if let picked {
            guard ModelBadge.word(for: picked, in: catalog) != ran else { return nil }
        } else {
            guard messages.contains(where: { answered($0) && word(of: $0, catalog) != ran }) else {
                return nil
            }
        }
        guard
            let model = ModelPreferenceStore.resolveSessionModel(
                modelID, contextID: contextID, providerID: newest.providerID),
            ModelBadge.word(for: model, in: catalog) == ran
        else { return nil }
        return Adoption(model: model, at: newest.createdAt)
    }

    /// When the turn that wrote the answer at `index` began: its prompt, not the answer itself. A
    /// turn already running when a pick is made keeps writing answers on the model it started on,
    /// and each of those lands after the pick; judged by the answer, the pick was taken back the
    /// moment it was made.
    private static func turnBegan(before index: Int, in messages: [ChatMessage]) -> Date {
        messages[..<index].last(where: { $0.role == .user })?.createdAt ?? messages[index].createdAt
    }

    private static func answered(_ message: ChatMessage) -> Bool {
        message.role == .assistant && !(message.modelID ?? "").isEmpty
    }

    private static func word(of message: ChatMessage, _ catalog: [ModelInfo]) -> String {
        ModelBadge.word(
            for: ModelSelection(providerID: message.providerID ?? "", modelID: message.modelID ?? ""),
            in: catalog)
    }
}
