import CodingAgentKit
import Foundation
import TailscodeCore

/// What the party's popover asks of the surface it is opened from.
final class PartyHooks: @unchecked Sendable {
    var inputs: () -> PartyInputs = { PartyInputs(sources: [], model: nil, effort: nil, agentOptions: []) }
    var take: (PartyCard) -> Void = { _ in }
    var pick: (ModelPick) -> Void = { _ in }
    /// A new chat on the pick's server, running it, with nothing carried.
    var fresh: (ModelPick) -> Void = { _ in }
    /// The level of the chat in hand, set from the bar's ladder. Nil is the server deciding.
    var setEffort: (String?) -> Void = { _ in }
    /// The full list, aimed at one slot.
    var fill: (Int) -> Void = { _ in }
    /// The full list may be opened next: aimed at a slot when one is being filled, at the chat
    /// otherwise. Whoever opens it has it ready.
    var foresee: (Int?) -> Void = { _ in }
    var catalog: () -> Void = {}
    /// Whether there is a conversation to bring along when a pick lands on another server.
    var carriesChat = true
}
