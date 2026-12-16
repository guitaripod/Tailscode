import CodingAgentKit
import Foundation
import TailscodeCore

extension ChatPane {
    var predictionBoxEmpty: Bool {
        !composerHoldsWords && attachments.isEmpty && editingQueued == nil && !dictation.isOpen
            && !editor.dictating
    }

    func refreshPrediction() {
        guard !ComposerPrediction.isMuted else { return }
        guard let entry else { return }
        let sessionID = entry.session.id
        predictionDesk.show(session: sessionID)
        guard let host, host.windowIsActive, host.activePane === self, let state = lastState else {
            cancelPredictionTask()
            predictionDesk.cancelAsk()
            return
        }
        guard let turn = ComposerPrediction.settledTurn(in: state) else {
            cancelPredictionTask()
            if predictionDesk.phase != .idle { predictionDesk.dismiss() }
            editor.showSuggestion(predictionDesk.suggestion)
            return
        }
        let waiting = !state.pendingPermissions.isEmpty || !state.pendingQuestions.isEmpty
        if let token = predictionDesk.settled(
            turn: turn.turn, boxEmpty: predictionBoxEmpty, hasDraft: false,
            waitingOnPerson: waiting, hasAnswer: true
        ) {
            guard let backend = self.backend as? any ComposerPredictionBackend else {
                editor.showSuggestion(predictionDesk.suggestion)
                return
            }
            cancelPredictionTask()
            let session = sessionID
            predictionTask = Task { [weak self] in
                let raw = try? await backend.composerPrediction(sessionID: session)
                guard !Task.isCancelled else { return }
                Gtk.onMain { [weak self] in
                    guard let self, self.entry?.session.id == session else { return }
                    _ = self.predictionDesk.receive(raw, assistant: turn.assistant, token: token)
                    self.editor.showSuggestion(self.predictionDesk.suggestion)
                }
            }
        }
        editor.showSuggestion(predictionDesk.suggestion)
    }

    func predictionBoxChanged() {
        predictionDesk.boxChanged(hasWords: !predictionBoxEmpty)
        if predictionDesk.suggestion == nil { cancelPredictionTask() }
        editor.showSuggestion(predictionDesk.suggestion)
    }

    func acceptPrediction() -> Bool {
        guard let words = predictionDesk.accept() else { return false }
        cancelPredictionTask()
        editor.showSuggestion(nil)
        editor.setText(words, caretAtEnd: true)
        vim.reset(to: words, cursor: words.count, mode: .insert)
        updateVimBadge()
        editor.focus()
        return true
    }

    func clearPredictionForSend() {
        cancelPredictionTask()
        predictionDesk.turnStarted()
        editor.showSuggestion(nil)
    }

    func resetPrediction() {
        cancelPredictionTask()
        predictionDesk.reset()
        editor.showSuggestion(nil)
    }

    private func cancelPredictionTask() {
        predictionTask?.cancel()
        predictionTask = nil
    }
}
