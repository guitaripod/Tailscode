import Foundation
import TailscodeCore

/// The small model that writes a brief out in full, and the machines it could be on.
extension ImageStudio {
    /// The small model that thickens a thin brief, when this device knows one.
    var helper: ImageGenHelper? { ImageGenStore.helper() }

    /// Whether a rewrite is out right now. The card says so and the composer stays the person's
    /// to edit while it runs.
    var enhancing: Bool { draft?.isWriting == true }

    /// Asks the helper for the paragraph, streaming it into ``draft`` as it is written. With no
    /// helper filed the person's machines are surveyed first and the best model is filed. `instruction` turns the ask into a revision of the paragraph already written.
    func rewrite(_ brief: String, instruction: String? = nil) {
        let previous = instruction == nil ? nil : draft?.written
        let context = slot.rewriteContext(
            aspectChosen: aspectChosen, instruction: instruction, previous: previous)
        rewriter.start(
            brief: brief, context: context, filed: helper, on: SettingsYourModelPage.places,
            onChange: { [weak self] draft in self?.follow(draft) })
        draft = nil
        announce()
    }

    private func follow(_ draft: ImageGenRewriteDraft?) {
        guard let draft else {
            self.draft = nil
            say(ImageGenRewriteWords.nobodyWrites)
            return announce()
        }
        let grewOnly = self.draft?.isWriting == true && draft.isWriting
        self.draft = draft
        if grewOnly { announceRewrite() } else { announce() }
    }

    /// A token a few times a second is a change to one text view, and a surface that rebuilt itself
    /// for each starved the frame clock and painted nothing until the paragraph was done. Coalesced
    /// to a few a second.
    private func announceRewrite() {
        guard !rewriteAnnouncePending else { return }
        rewriteAnnouncePending = true
        Gtk.after(70) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.rewriteAnnouncePending = false
                NotificationCenter.default.post(name: ImageStudio.rewriteDidChange, object: self)
            }
        }
    }

    /// Stops a rewrite, or closes the card on a finished one, keeping nothing. The words in the box
    /// were never touched.
    func dismissRewrite() {
        rewriter.cancel()
        draft = nil
        announce()
    }

    /// Asks every machine of the person's what it serves, and files the best model where nobody
    /// chose one.
    func surveyHelpers() {
        guard !surveying else { return }
        surveying = true
        announce()
        Task.detached { [weak self] in
            let servers = await YourModelSurvey.survey(await SettingsYourModelPage.places())
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.surveying = false
                self.surveyedAt = Date()
                self.helperServers = servers
                YourModelStore.adopt(servers)
                self.announce()
            }
        }
    }

    /// Files the helper a person picked from the list, which is kept over anything found later.
    func setHelper(_ candidate: YourModelCandidate) {
        YourModelStore.chooseForStudio(candidate)
        announce()
    }

    /// Switches the filed helper off or on without forgetting it.
    func toggleHelper() {
        guard let current = helper else { return }
        YourModelStore.setStudio(!current.enabled)
        announce()
    }
}
