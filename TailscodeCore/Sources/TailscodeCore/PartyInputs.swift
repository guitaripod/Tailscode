import CodingAgentKit
import Foundation

/// What a party surface reads about the place it was opened from: the servers a model can run
/// on, with the one in hand marked, and the model and level that place runs now.
///
/// Every reading the surface draws comes from here (the six cards, what runs now, the recent
/// models, the list a search fills), so a popover on one desk, a sheet on the phone and the quick
/// ask all say the same thing about the same party.
public struct PartyInputs: Sendable {
    public let sources: [ModelSource]
    public let model: ModelSelection?
    public let effort: String?
    public let agentOptions: [String]
    /// The models used lately, newest first; nil reads the device's own.
    public var recent: [ModelSelection]?
    /// The icons chosen when this was read, which the list under the party wears as its slots do.
    let looks = MarkLooks.current

    public init(
        sources: [ModelSource], model: ModelSelection?, effort: String?, agentOptions: [String],
        recent: [ModelSelection]? = nil
    ) {
        self.sources = sources
        self.model = model
        self.effort = effort
        self.agentOptions = agentOptions
        self.recent = recent
    }

    /// Whether two readings are of the same place running the same thing in the same icons.
    public func reads(as other: PartyInputs) -> Bool {
        model == other.model && effort == other.effort && agentOptions == other.agentOptions
            && recent == other.recent && looks == other.looks && sources == other.sources
    }

    public var cards: [PartyCard] {
        PartyReading.cards(
            slots: ModelParty.slots(), sources: sources, model: model, effort: effort,
            agentOptions: agentOptions)
    }

    public var recents: [PartyRecent] {
        PartyReading.recents(
            slots: ModelParty.slots(), sources: sources, recent: recent ?? RecentModelsStore.all(),
            running: model, effort: effort, agentOptions: agentOptions)
    }

    public var now: PartyNow? {
        PartyReading.now(sources: sources, model: model, effort: effort, agentOptions: agentOptions)
    }

    public func switcher(_ purpose: PartySwitcher.Purpose, carriesChat: Bool) -> PartySwitcher {
        PartySwitcher(
            sources: sources, running: model, effort: effort, agentOptions: agentOptions,
            purpose: purpose, recents: recent ?? RecentModelsStore.all(), carriesChat: carriesChat)
    }

    /// The levels a card's model takes on the server that runs it, then the server's own choice
    /// and keeping whatever this place runs, each saying whether the slot holds it.
    public func levelChoices(for card: PartyCard) -> [(title: String, effort: PresetEffort, isOn: Bool)] {
        PartyReading.levelChoices(for: card, sources: sources, agentOptions: agentOptions)
    }

    /// A pick as the pair a slot holds: its own level where it came with one, else the level this
    /// place runs carried onto the model's own ladder. Nil for the server's own choice, which is
    /// no model to hold.
    public func preset(for pick: ModelPick) -> ModelPreset? {
        if let preset = pick.preset { return preset }
        guard let selection = pick.selection else { return nil }
        return preset(for: selection, profileID: pick.profileID)
    }

    public func preset(for selection: ModelSelection, profileID: String) -> ModelPreset {
        let source = sources.first { $0.profileID == profileID }
        let options = ModelEffort.ladder(
            models: source?.models ?? [], selection: selection, agent: source?.backend,
            agentOptions: agentOptions)
        let carried = ModelEffort.carry(effort, options: options)
        return ModelPreset(selection: selection, effort: carried.level.map { .level($0) } ?? .server)
    }
}
