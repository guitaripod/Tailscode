import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatViewController {
    var predictionBoxEmpty: Bool {
        !composerHoldsWords && pendingPastes.isEmpty && pendingAttachments.isEmpty
            && !composer.isEditingQueued && !composer.dictation.isOpen
    }

    func refreshPrediction() {
        guard !ComposerPrediction.isMuted else { return }
        let sessionID = viewModel.session.id
        predictionDesk.show(session: sessionID)
        guard viewIfLoaded?.window != nil, UIApplication.shared.applicationState == .active else {
            cancelPredictionTask()
            predictionDesk.cancelAsk()
            return
        }
        guard let turn = ComposerPrediction.settledTurn(in: viewModel.state) else {
            cancelPredictionTask()
            if predictionDesk.phase != .idle { predictionDesk.dismiss() }
            composer.showPrediction(predictionDesk.suggestion)
            return
        }
        let waiting = pendingQuestion != nil || pendingPermission != nil
        let boxEmpty = predictionBoxEmpty
        if let token = predictionDesk.settled(
            turn: turn.turn, boxEmpty: boxEmpty, hasDraft: false,
            waitingOnPerson: waiting, hasAnswer: true
        ) {
            guard let backend = viewModel.backend as? any ComposerPredictionBackend else {
                composer.showPrediction(predictionDesk.suggestion)
                return
            }
            cancelPredictionTask()
            let session = sessionID
            predictionTask = Task { @MainActor [weak self] in
                let raw = try? await backend.composerPrediction(sessionID: session)
                guard !Task.isCancelled, let self, self.viewModel.session.id == session else { return }
                _ = self.predictionDesk.receive(
                    raw, assistant: turn.assistant, token: token)
                self.composer.showPrediction(self.predictionDesk.suggestion)
            }
        }
        composer.showPrediction(predictionDesk.suggestion)
    }

    func predictionBoxChanged() {
        guard isViewLoaded else { return }
        predictionDesk.boxChanged(hasWords: !predictionBoxEmpty)
        if predictionDesk.suggestion == nil { cancelPredictionTask() }
        composer.showPrediction(predictionDesk.suggestion)
    }

    func clearPredictionForSend() {
        cancelPredictionTask()
        predictionDesk.turnStarted()
        composer.showPrediction(nil)
    }

    func clearPredictionForLeaving() {
        cancelPredictionTask()
        predictionDesk.reset()
        composer.showPrediction(nil)
    }

    @objc func predictionResignedActive() {
        cancelPredictionTask()
        predictionDesk.cancelAsk()
    }

    func composerDidAcceptPrediction() {
        guard let words = predictionDesk.accept() else { return }
        cancelPredictionTask()
        composer.showPrediction(nil)
        fillComposer(words, focus: true, cursorAtEnd: true)
        Theme.Haptics.selection()
    }

    /// Clears the guess for this turn: the box says its ordinary words until the next answer settles.
    func composerDidDismissPrediction() {
        cancelPredictionTask()
        predictionDesk.dismiss()
        composer.showPrediction(nil)
    }

    private func cancelPredictionTask() {
        predictionTask?.cancel()
        predictionTask = nil
    }
}
