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
    /// helper filed the machines near the painter are surveyed first and the best writer is
    /// filed. `instruction` turns the ask into a revision of the paragraph already written.
    func rewrite(_ brief: String, instruction: String? = nil) {
        let previous = instruction == nil ? nil : draft?.written
        let context = slot.rewriteContext(
            aspectChosen: aspectChosen, instruction: instruction, previous: previous)
        rewriter.start(
            brief: brief, context: context, filed: helper, near: slot.endpoint,
            onHelper: { found in
                ImageGenStore.remember(helper: found)
                SettingsFile.capture()
            },
            onChange: { [weak self] draft in self?.follow(draft) })
        draft = nil
        announce()
    }

    private func follow(_ draft: ImageGenRewriteDraft?) {
        guard let draft else {
            self.draft = nil
            say(ImageGenRewriteWords.noneFoundTitle)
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

    /// Asks every door near the painter and on this device what it serves, and files the best
    /// writer when none is filed yet.
    func surveyHelpers() {
        guard !surveying else { return }
        surveying = true
        announce()
        let endpoint = slot.endpoint
        Task.detached { [weak self] in
            let servers = await ImageGenHelperFinder.survey(near: endpoint)
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.surveying = false
                self.surveyedAt = Date()
                self.helperServers = servers
                if let found = ImageGenHelperFinder.preferred(across: servers),
                    self.helper?.yields(to: found) ?? true
                {
                    ImageGenStore.remember(helper: found)
                    SettingsFile.capture()
                }
                self.announce()
            }
        }
    }

    /// Files the helper a person picked from the list, which is kept over anything found later.
    func setHelper(_ helper: ImageGenHelper?) {
        var chosen = helper
        chosen?.chosenByHand = true
        ImageGenStore.remember(helper: chosen)
        SettingsFile.capture()
        announce()
    }

    /// Switches the filed helper off or on without forgetting it.
    func toggleHelper() {
        guard var current = helper else { return }
        current.enabled.toggle()
        ImageGenStore.remember(helper: current)
        SettingsFile.capture()
        announce()
    }
}
