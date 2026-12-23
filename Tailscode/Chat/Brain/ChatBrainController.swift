import CodingAgentKit
import TailscodeCore
import UIKit

/// Everything a chat screen needs to hold brains without holding any of their logic: it reads the
/// conversation into a layout for the row builder, tells which calls are waiting on the person,
/// carries the actions a cell asks for, and feels a node fire.
///
/// One lives per chat screen. The screen stays the owner of rows and the data source; this object
/// owns the `BrainStore`, and answers only in values.
@MainActor
final class ChatBrainController {
    let store = BrainStore()

    private var feltSteps: [NeuralStep] = []
    private var feltTurn: String?

    /// Whether the transcript draws brains at all right now: the person's style, and a machine that
    /// can draw the head.
    var isActive: Bool { BrainStore.isActive }

    /// What the builder and the brains are to read of a conversation. A debug launch may stage the
    /// last turn into a state; a release build hands the conversation back as it is.
    struct Reading {
        let messages: [ChatMessage]
        let running: Bool
        let awaiting: NeuralAwaiting
    }

    /// `echoPending` is a prompt this device sent that the transcript does not hold yet: the
    /// server may already call the conversation running, but its last turn is the finished one
    /// before the prompt, and drawing that as running reopened it under the question.
    func reading(of state: ConversationState, stalled: Bool, echoPending: Bool = false) -> Reading {
        guard BrainDebug.forcedActivity != nil else {
            return Reading(
                messages: state.messages, running: state.status == .running && !echoPending,
                awaiting: NeuralAwaiting(state, stalled: stalled))
        }
        let staged = BrainDebug.staged(state.messages)
        return Reading(
            messages: staged.messages, running: staged.running, awaiting: staged.awaiting)
    }

    /// Reads the conversation into brains. `facts` says what the conversation is doing now, which
    /// only the latest turn wears; every turn knows who answered it, and wears the level the chat
    /// is on (`effort`, what the composer's pill shows) when its own messages recorded none.
    func layout(
        reading: Reading, facts: StatusFacts, call: VoiceCallFace?, providerID: String?,
        effortOptions: [String], effort: String?
    ) -> BrainLayout {
        guard isActive else {
            if store.count > 0 { store.forgetEverything() }
            return .none
        }
        let activity = BrainDebug.forcedActivity ?? facts.activity
        let layout = store.prepare(
            messages: reading.messages, running: reading.running, awaiting: reading.awaiting
        ) { isLatest in
            guard isLatest else {
                return NeuralBrainContext(
                    providerID: providerID, effortOptions: effortOptions, effort: effort)
            }
            return NeuralBrainContext(
                activity: activity, fill: facts.context, call: call, providerID: providerID,
                effortOptions: effortOptions, effort: effort)
        }
        feel()
        return layout
    }

    /// A turn's work as an exported transcript reads it: Megatron's own account — the in-short
    /// title and stages, then the counts its collapsed card carries — never the commands, thoughts
    /// and outputs the brain is there to hold instead.
    func summary(for turnID: String, prompt: String? = nil, answer: String? = nil) -> String {
        guard let model = store.model(for: turnID) else { return "" }
        return NeuralTurnSummary.lines(model: model, prompt: prompt, answer: answer)
            .joined(separator: "\n")
    }

    /// A node of the live turn firing is a step of the work landing while the person waits, and
    /// the cue is the one the activity rows have always played; repeats inside its gap are the
    /// engine's to drop.
    private func feel() {
        guard let id = store.openTurnID ?? store.latestTurnID, let model = store.model(for: id)
        else { return }
        guard model.turn.outcome == .running else {
            feltSteps = []
            feltTurn = nil
            return
        }
        if feltTurn != id {
            feltTurn = id
            feltSteps = []
        }
        let steps = model.steps
        let first = feltSteps.isEmpty
        let fired = NeuralFiring.hasFired(steps, since: feltSteps)
        feltSteps = steps
        if fired, !first { Theme.Haptics.step() }
    }
}
