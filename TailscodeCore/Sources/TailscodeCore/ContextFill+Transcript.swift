import CodingAgentKit
import Foundation

/// The fill of a conversation as it stands.
extension ContextFill {
    /// The fill of a conversation as it stands, from the transcript and what is known of the model.
    ///
    /// - Parameters:
    ///   - messages: the transcript, oldest first.
    ///   - sessionModel: what the session record says it runs, for a chat with no answer in it yet.
    ///   - sessionProvider: the provider that session runs through, so a model id two providers
    ///     share is measured against the right one's window.
    ///   - catalog: the server's model catalog, whose stated limits outrank anything known by name.
    public static func read(
        messages: [ChatMessage], sessionModel: String? = nil, sessionProvider: String? = nil,
        catalog: [ModelInfo] = []
    ) -> ContextFill? {
        let author = messages.last(where: { $0.isOwnAnswer && $0.modelID != nil })
        let model = author?.modelID ?? sessionModel
        let provider = author == nil ? sessionProvider : author?.providerID
        var used: Int?
        var basis = Basis.estimated
        var tiers: MessageUsage?
        scan: for message in messages.reversed() {
            for part in message.parts.reversed() {
                if case .compaction(let compaction) = part.kind {
                    if let after = compaction.tokensAfter {
                        used = after
                        basis = .compacted
                    } else {
                        used = StatusFacts.estimateContextTokens([message])
                    }
                    break scan
                }
            }
            if message.isOwnAnswer, let context = message.context, !context.isEmpty {
                used = context.total
                tiers = context
                basis = .reported
                break
            }
        }
        if used == nil { used = StatusFacts.estimateContextTokens(messages) }
        guard let used else { return nil }
        let window = ContextWindow.resolve(
            model: model, providerID: provider, catalog: catalog, observed: used)
        return ContextFill(
            used: used, window: window, model: model, basis: basis, tiers: tiers,
            providerID: window == nil ? nil : provider)
    }
}
