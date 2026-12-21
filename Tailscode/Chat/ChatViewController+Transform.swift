import TailscodeCore
import UIKit

extension ChatViewController {
    /// The box's power changed: the header's face wears it, and a climb the person's own typing
    /// made (the word that summons ultracode) transforms the agent.
    func auraChanged(from old: AuraForm, to new: AuraForm, byPerson: Bool) {
        showHeaderFace()
        guard byPerson, let move = AuraTransformation.climb(from: old, to: new) else { return }
        transform(move, from: old)
    }

    /// Runs a person's own pick of a level, a preset or a model, so the climb it makes transforms
    /// the agent; a chat drawn at the power it already had never does.
    @discardableResult
    func transforming<Result>(_ change: () -> Result) -> Result {
        let before = composer.aura.form
        let result = change()
        if let move = AuraTransformation.climb(from: before, to: composer.aura.form) { transform(move, from: before) }
        return result
    }

    /// A rung a hold on the level reached: worn at once, the box crackling round with the form it
    /// climbed into, the full transformation saved for when the finger lifts.
    func chargeRung(_ level: String?) {
        viewModel.setEffort(level)
        updateNavControls()
        composer.aura.flare(after: 0)
    }

    /// The finger lifts off a charge: the agent transforms into the form it climbed to, once.
    func chargeLanded(from old: AuraForm) {
        guard let move = AuraTransformation.climb(from: old, to: composer.aura.form) else { return }
        transform(move, from: old)
    }

    /// Plays `move` with the agent lifted out of the header, powering up from `old` into the form
    /// its crest wears now.
    private func transform(_ move: AuraTransformation, from old: AuraForm) {
        let after = headerCrest
        let lift = TransformationLift.Face(
            view: headerFace, before: AgentCrest(agent: after.agent, name: after.name, maker: after.maker, form: old),
            after: after, icon: headerFaceState.settled ? nil : headerFaceState.icon, seed: viewModel.session.id)
        TransformationStage.play(move, in: view.window, box: composer, aura: composer.aura, lift: lift, over: view)
    }
}
