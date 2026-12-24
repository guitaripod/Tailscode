import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// Whether the chat here can only be read: it is one Claude Code keeps on this computer, and no
    /// server here answers for it yet.
    var watchesOnly: Bool {
        if let backend { return backend.capabilities.watchesOnly }
        return entry.map { host?.watchesOnly($0.profileID) == true } ?? false
    }

    /// Whether the pages and pictures this chat's words name are looked up on the web. Read on any thread, and
    /// only once an agent's steps are here: the chat may have changed hands while they were asked for.
    var asksTheWeb: Bool { Preferences.linkEmbeds(staysHere: rowBuilder.staysHere) }

    /// Has no model on another machine read the chat here while it is one this computer only watches,
    /// which is promised to stay on it, and none of its addresses looked up.
    func keepWordsHere(_ staysHere: Bool) {
        brains.staysHere = staysHere
        rowBuilder.setCleanChat(entry?.session.id, staysHere: staysHere)
    }

    /// The gate of everything this pane sends. A chat that can only be read needs a server on this
    /// computer first: what it takes stands over the box, the words stay in it, and `action` runs by
    /// itself once the server is there. `action` never runs on the way in.
    /// - Parameters:
    ///   - words: what the box holds, where the press sends that.
    ///   - said: what the press sends, where that is not what the box holds.
    ///   - message: the whole of what goes out, where it is words alone and could be sent without this pane.
    func maySteer(
        sending words: String? = nil, saying said: String? = nil, message: String? = nil,
        _ action: @escaping @Sendable () -> Void
    ) -> Bool {
        guard watchesOnly else { return true }
        LocalAnswerDesk.shared.ask(in: self, words: words, saying: said, message: message, then: action)
        return false
    }

    /// The card over the box, or nothing: this pane asked for nothing, or shows another chat by now.
    func refreshAnswerCard() {
        let desk = LocalAnswerDesk.shared
        guard let card = desk.card(in: self) else { return putAnswerCardAway() }
        let slot = answerSlot ?? makeAnswerSlot()
        slot.card.show(card)
        desk.sit(self)
        reveal(slot, true)
    }

    /// The box was written in: words that are not the ones that were sent any more are a draft again.
    func answerWordsMoved() {
        guard answerSlot?.isShown == true else { return }
        refreshAnswerCard()
    }

    /// A card that had the keyboard hands it back to the box.
    private func putAnswerCardAway() {
        LocalAnswerDesk.shared.leave(self)
        guard let slot = answerSlot, slot.isShown else { return }
        let focused = host?.windowWidget.flatMap { tailscode_focused_widget($0) }
        let hadTheKeyboard = focused.map { gtk_widget_is_ancestor($0, slot.reveal) != 0 } == true
        reveal(slot, false)
        if hadTheKeyboard, entry != nil { focusComposer() }
    }

    private func reveal(_ slot: LocalAnswerSlot, _ shown: Bool) {
        guard slot.isShown != shown else { return }
        slot.isShown = shown
        gtk_revealer_set_transition_duration(op(slot.reveal), RepeatingMotion.allowed ? 180 : 0)
        gtk_revealer_set_reveal_child(op(slot.reveal), shown ? 1 : 0)
    }

    /// Made the first time this pane is asked for an answer it cannot send, which is once at most.
    private func makeAnswerSlot() -> LocalAnswerSlot {
        let slot = LocalAnswerSlot { [weak self] in
            if let self { LocalAnswerDesk.shared.dismiss(in: self) }
        }
        gtk_box_insert_child_after(ptr(root), slot.reveal, bandReveal)
        answerSlot = slot
        return slot
    }

    /// The chat here is answered by a server now where it was only read. It is the same chat under the
    /// same name, so its page, its folds and what is in the box stay as they are. What its agents did is
    /// asked for again as a card is drawn, since the pages and pictures it names may be shown from now on.
    func takeServer(_ profile: ConnectionProfile, backend: any CodingAgentBackend) {
        guard let host, let current = entry, current.profileID == profile.id else { return }
        let served = SessionEntry(
            profileID: profile.id, profileName: profile.name, host: profile.baseURL.host ?? profile.name,
            backendType: profile.backend, session: current.session)
        let key = LiveKey(served)
        entry = served
        self.backend = backend
        keepWordsHere(backend.capabilities.watchesOnly)
        context.subagentRows = [:]
        context.agentFeeds = [:]
        context.peerSteps = [:]
        inFlightSubagents = []
        conversation = nil
        fileMentions = nil
        agentStreamTask?.cancel()
        agentStreamTask = nil
        agentStreamSessionID = nil
        pendingSignature = "\u{0}"
        lastPillsSignature = ""
        lastStatusSignature = ""
        lastNetworkFactsAt = nil
        lastGitFactsAt = nil
        gtk_widget_set_visible(authBanner, 0)
        host.live.edges.note(served)
        loadSessionExtras(backend: backend, directory: served.session.directory, sessionID: key.sessionID)
        call.chatChanged()
        dictation.refresh()
        refreshMasterSurface()
        refreshPills()
        refreshIdentity()
        updateStatus()
        adoptConversation(of: served)
    }

    /// Takes the hub's conversation for the chat on show, which is what a send goes out through. A pane
    /// hidden behind another one holds no lease and may find none: it takes one as it is shown again
    /// (`unpark`), and what waited for it goes out without this pane.
    func adoptConversation(of entry: SessionEntry) {
        guard let hub = host?.live.hub else { return }
        let key = LiveKey(entry)
        track(Task { [weak self] in
            let conversation = await hub.conversation(for: key)
            guard !Task.isCancelled else { return }
            if let conversation {
                await self?.adoptConversation(conversation, for: entry)
            } else {
                Gtk.onMain { [weak self] in
                    guard let self, self.liveKey == key, self.conversation == nil else { return }
                    self.stashDraft()
                    self.letGoUnserved()
                }
            }
        })
    }

    /// Runs `action` once this pane holds its server's conversation, or `instead` where it lets go of the
    /// chat before that.
    func onceServed(_ action: @escaping @Sendable () -> Void, or instead: @escaping @Sendable () -> Void) {
        guard conversation == nil else { return action() }
        onServed = (action, instead)
    }

    /// The chat whose server this pane waited for is shown here no more. Its draft is kept by now.
    func letGoUnserved() {
        let left = onServed
        onServed = nil
        left?.instead()
    }
}

/// Where a pane draws what it takes to answer: under the band and over the box, on a card of its own.
final class LocalAnswerSlot: @unchecked Sendable {
    let reveal = gtk_revealer_new()!
    let card: LocalAnswerCardView
    var isShown = false

    init(dismiss: @escaping @Sendable () -> Void) {
        card = LocalAnswerCardView(onClose: dismiss)
        gtk_revealer_set_transition_type(op(reveal), GTK_REVEALER_TRANSITION_TYPE_SLIDE_UP)
        Gtk.addClass(card.widget, "card")
        Gtk.addClass(card.widget, "answer-setup")
        gtk_revealer_set_child(op(reveal), card.widget)
    }
}
