import TailscodeCore
import UIKit

extension ChatViewController {
    /// The box's power changed: the header's face wears it, and a climb the person's own typing
    /// made (the word that summons ultracode) transforms the agent.
    func auraChanged(from old: AuraForm, to new: AuraForm, byPerson: Bool) {
        showHeaderFace()
        guard byPerson, let move = AuraTransformation.climb(from: old, to: new) else { return }
        TransformationStage.play(move, in: view.window, box: composer, aura: composer.aura)
    }

    /// Runs a person's own pick of a level, a preset or a model, so the climb it makes transforms
    /// the agent; a chat drawn at the power it already had never does.
    @discardableResult
    func transforming<Result>(_ change: () -> Result) -> Result {
        let before = composer.aura.form
        let result = change()
        if let move = AuraTransformation.climb(from: before, to: composer.aura.form) {
            TransformationStage.play(move, in: view.window, box: composer, aura: composer.aura)
        }
        return result
    }
}
