import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The brief: the words, the chips under them, and the two ways of asking.
extension DrawPane {
    /// The dock's chips, in Core's order: the four decisions a picture is made from, then the ones
    /// that are not values that walk. They are built once and drawn from `StudioChips`.
    func buildChips() {
        dock.tray.fill([
            engineChip, aspectChip, sizeChip, detailChip, cutoutChip, avoidChip, seedChip,
            referenceChip, craftChip,
        ])
        nameKeys()
    }

    func buildAvoidCard(_ card: UnsafeMutablePointer<GtkWidget>) {
        Gtk.margins(card, 12)
        gtk_widget_set_size_request(card, 360, -1)
        let hint = Gtk.label(ImageGenWords.avoidHint, css: "draw-toggle-detail", wrap: true, selectable: false)
        gtk_label_set_max_width_chars(op(hint), 48)
        gtk_entry_set_placeholder_text(ptr(avoidEntry), ImageGenWords.avoidPlaceholder)
        Gtk.addClass(avoidEntry, "draw-avoid")
        gtk_widget_set_hexpand(avoidEntry, 1)
        gtk_box_append(ptr(card), hint)
        gtk_box_append(ptr(card), avoidEntry)
        Gtk.connect(UnsafeMutableRawPointer(avoidEntry), "changed") { [weak self] in
            guard let self, let raw = gtk_editable_get_text(op(self.avoidEntry)) else { return }
            let words = String(cString: raw)
            Gtk.onMain { [weak self] in self?.studio.setNegative(words) }
        }
    }

    func wireDock() {
        dock.onChange = { [weak self] in self?.wordsChanged() }
        dock.onSubmit = { [weak self] in Gtk.onMain { [weak self] in self?.submit() } }
        dock.onPaste = { [weak self] in self?.pasteIntoWords() ?? false }
        dock.onSeveral = { [weak self] count in self?.submit(count: count) }
        dock.severalNote = { [weak self] count in
            guard let self else { return nil }
            return ImageGenQueue.shared.clock.line(
                self.desk.ask(self.promptText), on: self.studio.endpoint, count: count)
        }
        Gtk.connect(UnsafeMutableRawPointer(dock.go), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.submit() }
        }
        Gtk.connect(UnsafeMutableRawPointer(dock.enhance), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in self?.enhancePressed() }
        }
        shell.setLowerCard(rewrite.root)
        shell.showLowerCard(false)
        rewrite.onUse = { [weak self] in self?.useRewrite() }
        rewrite.onKeep = { [weak self] in self?.studio.dismissRewrite() }
        rewrite.onStop = { [weak self] in self?.studio.dismissRewrite() }
        rewrite.onAgain = { [weak self] in
            guard let self, let draft = self.studio.draft else { return }
            self.studio.rewrite(draft.original)
        }
        rewrite.onRevise = { [weak self] words in
            guard let self, let draft = self.studio.draft, draft.isUsable else { return }
            self.studio.rewrite(draft.original, instruction: words)
        }
        machine.onPress = { [weak self] in self?.openChecklist() }
    }

    /// What the machine can paint with, as the shared checklist for images and video led by
    /// pictures. Changing the machine goes through the renderer picker and comes back here, and the
    /// studio follows the door to wherever the person pointed it. Pointed at the same machine again, it
    /// is looked at again.
    func openChecklist() {
        let held = studio
        MediaChecklistFlow.open(
            endpoint: studio.endpoint.forgeEndpoint, focus: .pictures, parent: hostWindow,
            onChanged: {
                Gtk.onMain {
                    held.adoptDoor()
                    held.recheckMachine()
                }
            })
    }

    /// The words changed under a person's hands: the one nudge this surface gives is a count in
    /// the box's tooltip, and the foot says what the render should cost. A box emptied by hand has
    /// left the sentence the helper wrote out behind, so there is nothing to go back to.
    func wordsChanged() {
        let words = dock.words
        studio.setWords(words)
        if words.isEmpty { beforeEnhance = nil }
        refreshDock()
    }

    /// Every decision the next render is made of, drawn from Core's reading of the slot. A chip
    /// that would change nothing is disabled rather than removed, so the row never moves under
    /// the pointer: an edit takes its frame from the picture it starts from, and the fast engine
    /// reads neither the sampler length nor the alpha channel.
    func refreshChips() {
        for reading in StudioChips.image(for: slot, sighting: studio.sighting) {
            switch reading.id {
            case .engine: engineChip.apply(reading, tooltip: slot.engine.detail)
            case .aspect:
                aspectChip.apply(
                    reading,
                    tooltip: slot.applies(.aspect) ? slot.aspect.short : ImageGenWords.aspectFollowsReference)
            case .size:
                sizeChip.apply(
                    reading,
                    tooltip: slot.applies(.size) ? slot.aspect.label(slot.size) : ImageGenWords.aspectFollowsReference)
            case .detail: detailChip.apply(reading, tooltip: slot.detail.detail)
            case .cutout: cutoutChip.apply(reading, tooltip: ImageGenWords.cutoutHint)
            case .avoid: avoidChip.apply(reading, tooltip: ImageGenWords.avoidHint)
            case .seed:
                seedChip.apply(
                    reading,
                    tooltip: slot.seed.isHeld ? ImageGenWords.seedHeldHint : ImageGenWords.seedRollsHint)
            case .reference:
                referenceChip.apply(
                    reading,
                    tooltip: slot.references.isEmpty ? ImageGenWords.attachHint : ImageGenWords.attachMoreHint)
            case .craft: craftChip.apply(reading, tooltip: ImageGenBrief.craftTitle)
            case .length, .smoothness, .sound: break
            }
        }
        dock.tray.relayout(force: false)
        if let current = gtk_editable_get_text(op(avoidEntry)).map({ String(cString: $0) }),
            current != slot.negative
        {
            gtk_editable_set_text(op(avoidEntry), slot.negative)
        }
        gtk_widget_set_sensitive(avoidEntry, slot.negativeApplies ? 1 : 0)
    }

    func refreshDock() {
        resetPlaceholder()
        dock.setGo(title: ImageGenWords.renderTitle(mode: slot.mode))
        let ask = desk.ask(promptText)
        let count = ImageGenStudioWords.countLine(
            words: ImageGenBrief.words(in: ask.prompt), engine: slot.engine)
        let cost = ImageGenQueue.shared.clock.line(ask, on: studio.endpoint)
        dock.setFoot(cost, tooltip: count)
        Tip.set(dock.go, cost)
        Tip.set(dock.promptView, count)
        refreshEnhance()
        refreshSlot()
    }

    /// The prompt says what it will do with what is attached, so the mode is legible in the one
    /// place a person is already looking.
    func resetPlaceholder() {
        let text: String
        switch slot.references.count {
        case 0: text = ImageGenNotice.emptyBody
        case 1: text = Localized.text("What to change in %@…", slot.references[0].called)
        default: text = ImageGenWords.addressHint
        }
        dock.setPlaceholder(text)
    }

    /// Words land in the dock with the caret at their end and nothing is sent. A surface that
    /// sent something the person did not type would be a surface nobody trusts twice.
    func fill(_ text: String) {
        promptText = text
        beforeEnhance = nil
        dock.placeCaretAtEnd()
        focusPrompt()
        refreshDock()
    }

    /// The craft, as one rule's words each and four worked briefs. Opening one fills the words
    /// rather than sending them: what the person types is theirs, always.
    func craftRows() -> [(title: String, detail: String?, action: @Sendable () -> Void)] {
        let pane = Weak(self)
        var rows: [(title: String, detail: String?, action: @Sendable () -> Void)] = []
        rows.append(
            (
                title: ImageGenWords.scaffoldTitle, detail: ImageGenWords.scaffoldHint,
                action: { Gtk.onMain { pane.value?.fill(ImageGenBrief.scaffold) } }
            ))
        for rule in ImageGenBrief.rules {
            rows.append((title: rule.title, detail: rule.detail, action: {}))
        }
        for example in ImageGenBrief.examples {
            let prompt = example.prompt
            let aspect = example.aspect
            rows.append(
                (
                    title: "\(ImageGenWords.examplePrefix) \(example.title)", detail: example.detail,
                    action: {
                        Gtk.onMain {
                            guard let pane = pane.value else { return }
                            pane.studio.choose(aspect: aspect)
                            pane.fill(prompt)
                        }
                    }
                ))
        }
        return rows
    }
}

/// Having the brief written out in full.
extension DrawPane {
    /// The one control that writes words rather than choosing a value, so it says which model
    /// will write them and never runs on its own.
    func refreshEnhance() {
        dock.showEnhance(
            host: studio, enhancing: studio.enhancing, canUndo: beforeEnhance != nil)
        refreshRewrite()
    }

    /// The card follows the draft, risen over the stage's lower third.
    func refreshRewrite() {
        shell.showLowerCard(rewrite.refresh(studio.draft, canUse: true))
    }

    /// Takes the paragraph: into the box, where it can still be edited, with the typed sentence
    /// one press away. The shape the helper chose is followed only where nobody chose one by
    /// hand, and never for an edit, which takes its shape from the picture.
    func useRewrite() {
        guard let draft = studio.draft, draft.isUsable else { return }
        let typed = promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? draft.original : promptText
        if let aspect = draft.aspect, !studio.aspectChosen, slot.applies(.aspect) {
            studio.follow(aspect: aspect)
        }
        fill(draft.written)
        beforeEnhance = typed
        studio.dismissRewrite()
        say(ImageGenWords.enhancedNotice(draft.helper))
        refreshEnhance()
    }

    /// Press once to have the brief written out, press again while it writes to stop it, and
    /// press once more after taking it to get your own sentence back.
    func enhancePressed() {
        if let original = beforeEnhance {
            fill(original)
            return
        }
        if studio.enhancing {
            studio.dismissRewrite()
            return
        }
        let brief = promptText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !brief.isEmpty else {
            focusPrompt()
            return
        }
        studio.rewrite(brief)
    }
}

/// Asking, and the keys.
extension DrawPane {
    /// Asks for what the brief says. Pictures wait in line, so this is never refused for one that is
    /// already out.
    func submit(count: Int = 1) {
        guard desk.ask(promptText).hasWords else {
            focusPrompt()
            return
        }
        studio.submit(promptText, count: count)
        render()
    }

    /// A key while this pane is the one in front, in the sheet or in the grid. The words have the
    /// keyboard from the moment it opens, so what means nothing to a text box works from inside them
    /// too. Return is the words' own there, and a focused button's anywhere else. Esc takes the helper's
    /// paragraph away while that is up, and is otherwise for whoever holds this pane.
    func take(_ chord: KeyChord, in window: UnsafeMutablePointer<GtkWidget>) -> Bool {
        if chord.keyval == Keymap.escape {
            guard studio.draft != nil else { return false }
            studio.dismissRewrite()
            return true
        }
        guard let command = ImageGenCommand.command(for: chord) else { return false }
        let isTyping = Gtk.focusTakesText(window)
        guard !isTyping || command.worksWhileTyping else { return false }
        switch command {
        case .submit where isTyping:
            guard dock.hasFocus, !chord.shift else { return false }
        case .submit:
            guard chord.control || !Gtk.focusIsButton(in: window) else { return false }
        case .stop:
            guard desk.stoppable != nil || studio.draft != nil else { return false }
        default: break
        }
        handle(command)
        return true
    }

    /// Names the chips after the keys that change them, so they can wear them.
    func nameKeys() {
        for (chip, command) in [
            (engineChip, ImageGenCommand.engine), (aspectChip, .aspect), (sizeChip, .size), (detailChip, .detail),
            (cutoutChip, .cutout), (seedChip, .seed), (referenceChip, .reference),
        ] {
            chip.widget.answers(to: command.key)
        }
    }

    func handle(_ command: ImageGenCommand) {
        switch command {
        case .submit: submit()
        case .submitSeveral: submit(count: ImageGenAction.severalCount)
        case .stop: if desk.stoppable == nil { studio.dismissRewrite() } else { studio.stop() }
        case .enhance: enhancePressed()
        case .engine: studio.advance(.engine)
        case .aspect: studio.advance(.aspect)
        case .size: studio.advance(.size)
        case .detail: studio.advance(.detail)
        case .cutout: if slot.cutoutApplies { studio.setCutout(!slot.cutout) }
        case .seed: studio.toggleSeedHold()
        case .reference: offerReference()
        case .again: again()
        case .several: again(count: ImageGenAction.severalCount)
        case .save: act(.save)
        case .copy: act(.copy)
        case .editThis: act(.reference)
        case .open: act(.open)
        case .next: step(by: 1)
        case .previous: step(by: -1)
        }
        render()
    }

    /// Walks the shelf: the newest is first, so "next" moves back through what was made the way
    /// the eye reads it rather than the way the list is stored. Stops where the shelf does.
    func step(by delta: Int) {
        guard let next = StudioShelf.step(from: selectedTile, by: delta, in: entries) else { return }
        choose(tile: next)
        shelf.reveal(next)
    }

    /// More of what the stage is about: the picture on it, the one it is waiting for, or with nothing
    /// there yet, what the brief says.
    private func again(count: Int = 1) {
        switch desk.stage {
        case .making(let job, _): studio.again(job.ask, count: count)
        case .failed(let job, _) where count == 1: studio.retry(job)
        case .failed(let job, _): studio.again(job.ask, count: count)
        case .showing(let exhibit): studio.again(exhibit, count: count)
        case .empty: submit(count: count)
        }
    }

    /// A key that works on a finished picture has nothing to work on while the stage is waiting for
    /// one, whatever is still held under it.
    private func act(_ action: ImageGenAction) {
        if case .making = desk.stage { return }
        guard let exhibit = desk.exhibit else { return }
        perform(action, on: exhibit)
    }
}
