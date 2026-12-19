import CodingAgentKit

/// Compact "which model is driving this chat" text for session cards,
/// e.g. "Fable max" or "Sonnet high". Backends report either an alias
/// ("sonnet") or a full model id ("claude-fable-5"); both collapse to the
/// family name. Sessions without a reported model produce nothing.
public enum ModelBadge {
    public static func text(for session: AgentSession, catalog: [ModelInfo]) -> String? {
        guard let raw = session.model,
            let name = familyName(
                raw, providerID: session.modelProviderID, catalog: catalog, agent: hostName(of: session))
        else { return nil }
        guard let effort = shownEffort(session.reasoningEffort) else { return name }
        return "\(name) \(effort)"
    }

    /// Chip text for a pending choice: "Opus · max", or "Auto" while the server
    /// is the one deciding.
    public static func label(
        model: ModelSelection?, effort: String?, catalog: [ModelInfo]
    ) -> String {
        let name =
            model.flatMap { familyName($0.modelID, providerID: $0.providerID, catalog: catalog) }
            ?? Localized.text("Auto")
        guard let effort = shownEffort(effort) else { return name }
        return "\(name) · \(effort)"
    }

    /// The thinking level as a badge says it, nil where there is nothing to say: no level, or
    /// `default`, which is opencode's word for a model left at whatever level it starts on and
    /// reads beside a model's name as if it named something.
    static func shownEffort(_ effort: String?) -> String? {
        guard let trimmed = effort?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty,
            trimmed.lowercased() != unsetEffort
        else { return nil }
        return trimmed
    }

    static let unsetEffort = "default"

    /// The agent a session's model is reached through, as the session itself names it: what a
    /// badge falls back on while the catalog that would say so has not been read.
    private static func hostName(of session: AgentSession) -> String? {
        guard let agent = session.agentID, !agent.isEmpty, agent == session.modelProviderID else { return nil }
        return session.agentName
    }

    /// The agent that hosts every model reached through `providerID`, as the catalog names it.
    private static func hostName(of providerID: String?, in catalog: [ModelInfo]) -> String? {
        guard let providerID, !providerID.isEmpty else { return nil }
        return catalog.first { $0.providerID == providerID && $0.agentName != nil }?.agentName
    }

    /// The family name alone, for a legend or a table where the effort is not the point.
    public static func shortName(_ raw: String) -> String {
        familyName(raw, providerID: nil, catalog: []) ?? raw
    }

    /// The word a pill wears for a model the catalog lists. A Claude model answers to its family
    /// word; anything else to the catalog's own display name when that is short enough to sit in
    /// a pill (``catalogNameLimit``) and says more than the id does; and failing both, the id
    /// cleaned of the door it came through and the build it was packed as, keeping the tail that
    /// tells it from its siblings (`gpt-5.1-codex-max` against `-mini`). Never empty: an id with
    /// nothing in it is the server choosing, which is what *Auto* says everywhere else.
    public static func shortName(
        _ id: String, catalogName: String?, providerID: String? = nil
    ) -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        if let word = claudeWord(trimmed, providerID: providerID) { return word }
        let identity = trimmed.isEmpty ? "" : identityName(trimmed)
        if let name = catalogName?.trimmingCharacters(in: .whitespacesAndNewlines),
            !name.isEmpty, name.count <= catalogNameLimit,
            !isOnlyTheID(name, id: trimmed, identity: identity)
        {
            return name
        }
        let name = catalogName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !identity.isEmpty {
            return !name.isEmpty && name.count < identity.count && !isOnlyTheID(name, id: trimmed, identity: identity)
                ? name : identity
        }
        return name.isEmpty ? Localized.text("Auto") : name
    }

    /// The word for a pick everywhere a client names one: the catalog's own short name when it has
    /// one worth showing, the id with its packaging taken off otherwise, so a local build or a
    /// gateway id reads as what it is rather than as a Claude alias or a tail-truncated path.
    public static func word(for selection: ModelSelection, in models: [ModelInfo]) -> String {
        word(for: selection, in: models, namingAgent: ModelNaming.namesAgent)
    }

    /// The same with the agent's place said outright rather than read from the person's setting.
    public static func word(
        for selection: ModelSelection, in models: [ModelInfo], namingAgent: Bool
    ) -> String {
        let row = catalogRow(selection.modelID, providerID: selection.providerID, in: models)
        if let row, let agent = row.agentName {
            return agentWord(agent: agent, model: row, namingAgent: namingAgent)
        }
        if row == nil, let agent = hostName(of: selection.providerID, in: models) {
            return agentWord(agent: agent, unlisted: selection.modelID, namingAgent: namingAgent)
        }
        return shortName(selection.modelID, catalogName: row?.name, providerID: selection.providerID)
    }

    /// The longest catalog name a card or a list row wears whole; past it the pill's own word
    /// reads better than a name that takes three lines.
    public static let fullNameLimit = 30

    /// The model as a card and a list row name it. There is room there the pill does not have, so
    /// the catalog's own name is worn whole where it says more than the id: "DeepSeek V4.1 Flash"
    /// rather than the id it is filed under, and a model an agent hosts always wears its agent
    /// first, because a list across agents has two rows for one model and the agent is what
    /// tells them apart. A Claude model and a model the catalog does not name keep the pill's
    /// word.
    public static func fullName(for selection: ModelSelection, in models: [ModelInfo]) -> String {
        let word = word(for: selection, in: models, namingAgent: true)
        let id = selection.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let row = catalogRow(selection.modelID, providerID: selection.providerID, in: models),
            row.agentName == nil, claudeWord(id, providerID: selection.providerID) == nil
        else { return word }
        let name = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= fullNameLimit,
            !isOnlyTheID(name, id: id, identity: identityName(id))
        else { return word }
        return name
    }

    /// The longest catalog name a pill wears whole; past it the cleaned id, which keeps the
    /// distinguishing tail, reads better than a truncated display name.
    public static let catalogNameLimit = 20

    /// Whether the model runs on the server's own machine rather than through a hosted door, read
    /// from the door when the caller has it and from the id's own `provider/` prefix when it does
    /// not. `ollama/qwen3:14b` is free and local; `ollama-cloud/qwen3:14b` is the same model
    /// metered, and the two must not read alike.
    public static func runsLocally(_ id: String, providerID: String?) -> Bool {
        let door = providerID.flatMap { $0.isEmpty ? nil : $0 } ?? ProviderIdentity.provider(ofModel: id)
        return door.map(ProviderIdentity.isLocal) ?? false
    }

    /// The one-word mark a view adds beside a model that runs locally, or nil for a hosted one.
    public static func localMark(_ id: String, providerID: String?) -> String? {
        runsLocally(id, providerID: providerID) ? Localized.text("local") : nil
    }

    /// The badge as parts rather than a sentence, for a surface that colours the model by its
    /// family and the effort by its heat instead of folding both into one dim line.
    public static func chip(for session: AgentSession, catalog: [ModelInfo]) -> ModelChip? {
        chip(
            model: session.model, effort: session.reasoningEffort,
            providerID: session.modelProviderID, catalog: catalog, agent: hostName(of: session))
    }

    /// The chip for a listed conversation, read in the order the composer's own pill reads: the
    /// pick this device recorded for the chat wins over the server's session record, because the
    /// record lags a pick until the next turn lands — and a row must never name a different model
    /// than the composer open above it. Each fact falls back independently, so an effort picked
    /// without a model still colours the record's own model name. This is also the only reader
    /// that can say ultracode: the server maps the tier to xhigh in its store, so the word
    /// survives only in the device's own pick.
    public static func chip(for entry: SessionEntry) -> ModelChip? {
        let key = "\(entry.profileID)/\(entry.session.id)"
        let pick = pick(for: entry)
        return chip(
            model: pick.model,
            effort: EffortPreferenceStore.effort(forKey: key) ?? entry.session.reasoningEffort,
            providerID: pick.providerID, catalog: ModelCatalogStore.cached(entry.profileID),
            agent: pick.providerID == entry.session.modelProviderID ? hostName(of: entry.session) : nil)
    }

    /// The model a listed conversation runs and the door it comes through, the pick this device
    /// recorded winning over the server's record, each fact on its own.
    static func pick(for entry: SessionEntry) -> (model: String?, providerID: String?) {
        let pick = ModelPreferenceStore.model(forKey: "\(entry.profileID)/\(entry.session.id)")
        return (pick?.modelID ?? entry.session.model, pick?.providerID ?? entry.session.modelProviderID)
    }

    /// The chip with the door the model runs through, which is what decides whether a model
    /// carrying Claude's words is Claude's. `agent` is the name of the agent that hosts the
    /// model, for a caller that knows it from the session while the catalog may not say.
    public static func chip(
        model raw: String?, effort: String?, providerID: String?, catalog: [ModelInfo],
        agent: String? = nil
    ) -> ModelChip? {
        guard let raw, let name = familyName(raw, providerID: providerID, catalog: catalog, agent: agent)
        else { return nil }
        return ModelChip(
            name: name, family: ModelTint.family(raw, providerID: providerID), effort: shownEffort(effort))
    }

    public static func chip(
        selection: ModelSelection?, effort: String?, catalog: [ModelInfo]
    ) -> ModelChip? {
        chip(
            model: selection?.modelID, effort: effort, providerID: selection?.providerID,
            catalog: catalog)
    }

    /// The name a badge wears. Claude's models answer to a family word because every client of
    /// theirs does — *Opus* is how a person says `claude-opus-5` — and nothing else does: "GPT"
    /// for `gpt-oss:120b` or "Gemini" for a dated preview throws away the one word that says which
    /// model it is. The family word is only worn by a model that is Claude's (``ModelNeedles``):
    /// a Qwen distilled from Opus is a Qwen. A model the catalog names with something short wears
    /// that name, the codename its owner gave it (``catalogWord``); every other id is worn as
    /// itself (``identityName``). A model reached through an agent is named the same way whether
    /// or not the agent still offers it (``agentWord(agent:unlisted:namingAgent:)``), so every
    /// chat with one agent reads alike.
    private static func familyName(
        _ raw: String, providerID: String?, catalog: [ModelInfo], agent: String? = nil
    ) -> String? {
        familyName(raw, providerID: providerID, lookup: .list(catalog), agent: agent)
    }

    private static func familyName(
        _ raw: String, providerID: String?, lookup: CatalogLookup, agent: String? = nil
    ) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let row = lookup.row(trimmed, providerID: providerID)
        if let row, let agent = row.agentName {
            return agentWord(agent: agent, model: row)
        }
        if let agent = lookup.host(of: providerID) ?? agent {
            return agentWord(agent: agent, unlisted: trimmed)
        }
        return claudeWord(trimmed, providerID: providerID)
            ?? catalogWord(trimmed, row: row)
            ?? identityName(trimmed)
    }

    /// The two questions a badge asks of a catalog. A single badge walks the list; a picker
    /// dressing hundreds of rows asks an index built once, so each row costs a lookup rather than
    /// a walk of every model every server lists.
    private enum CatalogLookup {
        case list([ModelInfo])
        case index(ModelCatalogIndex)

        func row(_ id: String, providerID: String?) -> ModelInfo? {
            switch self {
            case .list(let catalog): ModelBadge.catalogRow(id, providerID: providerID, in: catalog)
            case .index(let index): index.row(id, providerID: providerID)
            }
        }

        func host(of providerID: String?) -> String? {
            switch self {
            case .list(let catalog): ModelBadge.hostName(of: providerID, in: catalog)
            case .index(let index): index.host(of: providerID)
            }
        }
    }

    /// ``chip(selection:effort:catalog:)`` asked of an index, for a list that dresses many rows
    /// from one catalog.
    public static func chip(
        selection: ModelSelection?, effort: String?, index: ModelCatalogIndex
    ) -> ModelChip? {
        guard let raw = selection?.modelID,
            let name = familyName(raw, providerID: selection?.providerID, lookup: .index(index))
        else { return nil }
        return ModelChip(
            name: name, family: ModelTint.family(raw, providerID: selection?.providerID),
            effort: shownEffort(effort))
    }

    /// A model reached through an ACP agent is named by its own word, and with the agent first,
    /// "Hermes · Bolt", where the person asked for that (``ModelNaming``): the agent is what
    /// answers, and the same Bolt through llama-swap is a different conversation, but it is also
    /// the same word on every chat with that agent. An agent that offers no model of its own
    /// wears its name alone.
    /// A name an agent prefixed with the door the model is served through ("xai/Grok 4.6", to
    /// tell it from the same model through another door in a picker) wears the name alone, and
    /// a name that is the id letter for letter wears the id cleaned of its packaging.
    public static func agentWord(
        agent: String, model: ModelInfo, namingAgent: Bool = ModelNaming.namesAgent
    ) -> String {
        guard model.id != unnamedAgentModel else { return agent }
        let bare = model.id.hasPrefix("custom:") ? String(model.id.dropFirst("custom:".count)) : model.id
        let name = ModelNeedles.lastSegment(model.name.trimmingCharacters(in: .whitespacesAndNewlines))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let spelledAsTheID = name == bare || name == ModelNeedles.lastSegment(bare)
        let named = !name.isEmpty && name.count <= catalogNameLimit && !spelledAsTheID
        let own = named ? name : identityName(bare)
        return namingAgent ? Localized.text("%@ · %@", agent, own) : own
    }

    /// The id a server gives a chat with an agent when nobody has said which model it runs on.
    static let unnamedAgentModel = "default"

    /// A model the agent's catalog does not list: one it offered once and no longer does, or one
    /// of a chat nobody has read the model of. It is named like every other model of that agent,
    /// by Claude's family word or the id as itself, and by the agent alone when the server could
    /// name no model at all, never the placeholder it stands in with.
    public static func agentWord(
        agent: String, unlisted id: String, namingAgent: Bool = ModelNaming.namesAgent
    ) -> String {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != unnamedAgentModel else { return agent }
        let word = claudeWord(trimmed, providerID: nil) ?? identityName(trimmed)
        return namingAgent ? Localized.text("%@ · %@", agent, word) : word
    }

    /// The catalog's own name for an id when it is short enough for a chip and says more than the
    /// id does, so a codename shows on a session row the way it does in the picker.
    private static func catalogWord(_ id: String, row: ModelInfo?) -> String? {
        guard let name = row?.name.trimmingCharacters(in: .whitespacesAndNewlines),
            !name.isEmpty, name.count <= catalogNameLimit,
            !isOnlyTheID(name, id: id, identity: identityName(id))
        else { return nil }
        return name
    }

    /// The row a model is listed by. A stated door picks its own row and nobody else's: the same id
    /// served by `llama-server` and by `ollama` is two models with two codenames, and a session on
    /// one must not wear the other's. Only an id with no door at all takes the first row that
    /// carries it.
    static func catalogRow(_ id: String, providerID: String?, in catalog: [ModelInfo]) -> ModelInfo? {
        guard let providerID, !providerID.isEmpty else { return catalog.first { $0.id == id } }
        return catalog.first { $0.id == id && $0.providerID == providerID }
    }

    /// The family word of a model that is Claude's and names its member. Mythos wears Fable's hue
    /// but keeps its own name, since nobody calls it Fable.
    private static func claudeWord(_ trimmed: String, providerID: String?) -> String? {
        guard ModelNeedles.isClaude(trimmed, providerID: providerID) else { return nil }
        let words = ModelNeedles.words(ModelNeedles.lastSegment(trimmed))
        for (word, name) in [("fable", "Fable"), ("opus", "Opus"), ("sonnet", "Sonnet"), ("haiku", "Haiku")]
        where words.contains(word) {
            return name
        }
        return nil
    }

    /// An id worn as itself: the path a gateway hung on it taken off (`ollama-cloud/gpt-oss:120b`
    /// names where it is served, never what it is), the build it was packed as dropped — a quant
    /// tag, `latest`, a `-GGUF` or `-AWQ` tail — and a size tag joined by a hyphen so it reads as
    /// one name. Never empty: an id that is nothing but packaging keeps its own last segment.
    static func identityName(_ trimmed: String) -> String {
        let segment = ModelNeedles.lastSegment(trimmed)
        let pieces = segment.split(separator: ":").map(String.init)
        guard let base = pieces.first else { return trimmed }
        let tag = pieces.dropFirst().flatMap { $0.split(separator: "-").map(String.init) }
            .filter { !isPackaging($0) }
        let name = ([withoutPackagingTail(base)] + tag).filter { !$0.isEmpty }
            .joined(separator: "-")
        if !name.isEmpty { return name }
        return segment.isEmpty ? trimmed : segment
    }

    private static func withoutPackagingTail(_ base: String) -> String {
        var parts = base.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        while parts.count > 1, let last = parts.last, isPackaging(last) {
            parts.removeLast()
        }
        return parts.joined(separator: "-")
    }

    private static let packagingWords: Set<String> = [
        "latest", "gguf", "ud", "awq", "gptq", "exl2", "mlx", "dwq", "nvfp4", "mxfp4", "fp4",
        "fp8", "fp16", "bf16", "f16", "f32", "int4", "int8", "3bit", "4bit", "6bit", "8bit",
    ]

    /// A word that says how the weights were packed rather than which model they are: a format,
    /// a precision, a `latest` pointer, or a llama.cpp quant name (`Q8_0`, `q4_K_M`, `IQ2_M`).
    private static func isPackaging(_ word: String) -> Bool {
        let lower = word.lowercased()
        if packagingWords.contains(lower) { return true }
        var rest = Substring(lower)
        if rest.hasPrefix("i") { rest = rest.dropFirst() }
        guard rest.hasPrefix("q"), let digit = rest.dropFirst().first, digit.isNumber else {
            return false
        }
        return rest.allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" }
    }

    /// A catalog name that only repeats the id says nothing the cleaned id does not say better.
    private static func isOnlyTheID(_ name: String, id: String, identity: String) -> Bool {
        let lower = name.lowercased()
        return lower == id.lowercased() || lower == ModelNeedles.lastSegment(id).lowercased()
            || lower == identity.lowercased()
    }
}

/// What a coloured model label is made of: the name, the family whose hue it wears — nil for a
/// model the catalog does not recognise, which keeps the quiet register — and the effort word,
/// which carries its own heat. Both facts stay words; the colour is on top, never instead.
public struct ModelChip: Hashable, Sendable {
    public let name: String
    public let family: ModelTint.Family?
    public let effort: String?

    public var isUltracode: Bool { effort?.lowercased() == Ultracode.effortLevel }

    public init(name: String, family: ModelTint.Family?, effort: String?) {
        self.name = name
        self.family = family
        self.effort = effort
    }
}

/// A catalog read once into what a badge asks of it: the row an id is listed by, through a stated
/// door or through any, and the agent that hosts a door. The first row wins each question, as a
/// walk of the list from the top would answer it.
public struct ModelCatalogIndex: Sendable, Equatable {
    private var anyDoor: [String: ModelInfo] = [:]
    private var byDoor: [String: [String: ModelInfo]] = [:]
    private var hosts: [String: String] = [:]

    public init(_ catalog: [ModelInfo]) {
        for model in catalog {
            if anyDoor[model.id] == nil { anyDoor[model.id] = model }
            if byDoor[model.providerID]?[model.id] == nil { byDoor[model.providerID, default: [:]][model.id] = model }
            if let agent = model.agentName, hosts[model.providerID] == nil { hosts[model.providerID] = agent }
        }
    }

    func row(_ id: String, providerID: String?) -> ModelInfo? {
        guard let providerID, !providerID.isEmpty else { return anyDoor[id] }
        return byDoor[providerID]?[id]
    }

    func host(of providerID: String?) -> String? {
        guard let providerID, !providerID.isEmpty else { return nil }
        return hosts[providerID]
    }
}
