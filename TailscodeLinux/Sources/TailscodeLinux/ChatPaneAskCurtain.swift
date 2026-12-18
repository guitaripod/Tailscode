import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The order an ask arrives in, by Core's `AskCurtain`, as the phone and the Mac keep it: the card
/// waits for the words before it, then rises into place while the page glides down to meet it,
/// and what the screen reader says is said as the card lands rather than before it.
extension ChatPane {
    /// The asks to keep off the page this pass, with a wake set for when one may come.
    func holdAsks(_ state: ConversationState) -> Set<String> {
        let asks = AskCurtain.ids(
            permissions: state.pendingPermissions.map(\.id),
            questions: state.pendingQuestions.map(\.id))
        let pass = askCurtain.pass(
            asks: asks, shown: shownAsks, opened: asksOpened,
            writing: cascade.key != nil && cascade.owes, at: CascadePainter.now)
        if !renderedRows.isEmpty { asksOpened = true }
        askCurtainGeneration += 1
        if let wakeAt = pass.wakeAt {
            let generation = askCurtainGeneration
            let wait = max(0, wakeAt - CascadePainter.now)
            Gtk.after(UInt32((wait * 1000).rounded(.up))) { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, self.askCurtainGeneration == generation,
                        let state = self.lastState
                    else { return }
                    self.renderPendingCards(state)
                }
            }
        }
        return pass.held
    }

    /// Called on every frame of the hand and when it gives up: the moment it has nothing left to
    /// write starts the beat before the held asks come.
    func liftAskCurtainIfWritten() {
        guard askCurtain.isWaitingOnWords, !(cascade.key != nil && cascade.owes),
            let state = lastState
        else { return }
        renderPendingCards(state)
    }

    /// A pane shown a different chat, or none, starts with nothing held and nothing shown.
    func resetAskCurtain() {
        askCurtainGeneration += 1
        askCurtain = AskCurtain()
        shownAsks = []
        asksOpened = false
        askGlide?.cancel()
        askGlide = nil
    }

    /// A card that fell in is said as it lands and the page glides down to it with the reader at
    /// the end; one shown in place is said at once.
    func landAsks(permissions: [PermissionRequest], questions: [QuestionRequest], falling: Bool) {
        let permissionIDs = permissions.map(\.id)
        let questionIDs = questions.map(\.id)
        guard falling else {
            announceArrivals(permissions: permissionIDs, questions: questionIDs)
            return
        }
        if followsBottom, canvasPromptKey == nil { glideToAsks() }
        Gtk.after(UInt32(AskCurtain.landing * 1000)) { [weak self] in
            Gtk.onMain { [weak self] in
                self?.announceArrivals(permissions: permissionIDs, questions: questionIDs)
            }
        }
    }

    private func glideToAsks() {
        guard let scroller = transcriptScroller,
            let adjustment = gtk_scrolled_window_get_vadjustment(op(scroller))
        else { return }
        askGlide?.cancel()
        let target: () -> Double? = {
            max(
                gtk_adjustment_get_lower(adjustment),
                gtk_adjustment_get_upper(adjustment) - gtk_adjustment_get_page_size(adjustment))
        }
        let glide = FreshCanvasScroll(
            clock: scroller, adjustment: adjustment, target: target, duration: AskCurtain.fall
        ) { [weak self] in
            guard let self else { return }
            self.askGlide = nil
            if self.followsBottom { self.pinToBottom() }
        }
        askGlide = glide
        glide.start(reduceMotion: false) { [weak self] value in
            self?.isAutoScrolling = true
            gtk_adjustment_set_value(adjustment, value)
            self?.isAutoScrolling = false
        }
    }
}
