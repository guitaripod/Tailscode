import CodingAgentKit
import Foundation

/// The provider inside an agent that one of its models is served through. An agent a machine
/// hosts is a door to its own providers, and it files every model under one of them:
/// opencode's `deepseek/deepseek-v4-pro` is DeepSeek's own key, `opencode-go/deepseek-v4-pro`
/// the same model on the plan. The gate is that first part of the id, read once so a row can
/// say it on its second line instead of wearing it in its name.
public struct ModelGate: Sendable, Hashable {
    public let id: String

    /// The provider's name. opencode's own provider is OpenCode Zen: as a gate it is called that,
    /// because "OpenCode" beside the agent's "opencode" on one strip reads as the same thing
    /// counted twice.
    public var title: String {
        id.lowercased() == Self.zen ? "OpenCode Zen" : ProviderIdentity.displayName(id)
    }
    public var isLocal: Bool { ProviderIdentity.isLocal(id) }
    public var kind: ModelDoorKind { ModelDoorKind.classify(id) }

    /// The gate an agent's model names, or nothing for a model that is not an agent's or whose
    /// id is the model alone.
    public static func of(_ model: ModelInfo) -> ModelGate? {
        guard model.agentName != nil, !model.id.hasPrefix(customPrefix) else { return nil }
        if let tuple = ModelNeedles.tuple(model.id), !tuple.provider.isEmpty {
            return ModelGate(id: tuple.provider)
        }
        guard let slash = model.id.firstIndex(of: "/"), slash != model.id.startIndex else {
            return nil
        }
        return ModelGate(id: String(model.id[..<slash]))
    }

    /// The selection as the provider that serves it knows it. A hosted agent files its models under
    /// its own name with the real provider in front of the id, so the agent is looked through: who
    /// pays is a fact about that provider and never about the agent. Any other selection is itself.
    static func behind(_ selection: ModelSelection) -> ModelSelection {
        guard AgentType.allCases.contains(where: { $0.hostedID == selection.providerID }),
            let slash = selection.modelID.firstIndex(of: "/"), slash != selection.modelID.startIndex
        else { return selection }
        return ModelSelection(
            providerID: String(selection.modelID[..<slash]),
            modelID: String(selection.modelID[selection.modelID.index(after: slash)...]))
    }

    /// The model's name without the gate an agent wrote in front of it. opencode names its
    /// models "deepseek/DeepSeek V4 Pro" to tell two doors apart in its own list; here the door
    /// has a line of its own, and the name is the model's.
    public static func bareName(_ model: ModelInfo) -> String {
        let name = model.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let gate = of(model) else { return name }
        let prefix = gate.id.lowercased() + "/"
        guard name.lowercased().hasPrefix(prefix), name.count > prefix.count else { return name }
        return String(name.dropFirst(prefix.count))
    }

    /// The id as its gate knows it: the gate taken off the front, and the mark of a model somebody
    /// typed in taken off with it.
    public static func bareID(_ model: ModelInfo) -> String {
        if model.agentName != nil, model.id.hasPrefix(customPrefix) {
            return String(model.id.dropFirst(customPrefix.count))
        }
        if let tuple = ModelNeedles.tuple(model.id) { return tuple.model }
        guard let gate = of(model) else { return model.id }
        return String(model.id.dropFirst(gate.id.count + 1))
    }

    /// How the gates of one model are ordered when nothing the person did settles it: a key of
    /// the model's own house, then a plan, then a free tier, then a gateway that bills per token.
    var standing: Int {
        switch kind {
        case .local: return 0
        case .key: return 1
        case .subscription: return 2
        case .free: return 3
        case .gateway: return 4
        case .agent: return 5
        }
    }

    private static let customPrefix = "custom:"
    private static let zen = "opencode"
}
