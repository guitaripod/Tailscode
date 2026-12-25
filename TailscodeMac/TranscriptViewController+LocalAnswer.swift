import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension TranscriptViewController {
    /// Whether the chat here can only be read: this Mac watches it, and no server serves it yet.
    var watchesOnly: Bool {
        if let backend { return backend.capabilities.watchesOnly }
        return entry.map { ServerDirectory.shared.watchesOnly($0.profileID) } ?? false
    }

    /// Whether the chat is with the model inside this Mac.
    var isDeviceChat: Bool { entry?.profileID == DeviceChat.profileID }

    /// Whether this chat was promised to stay on this Mac: one it only watches, or one with the model inside it.
    var staysHere: Bool { watchesOnly || isDeviceChat }

    /// Whether the pages and pictures this chat's words name are looked up on the web.
    var asksTheWeb: Bool { LinkEmbedsSetting.isEnabled(staysHere: staysHere) }

    /// What the model inside this Mac cannot do, over the box of every chat with it. Nothing puts it away.
    func configureDeviceBar() -> NSView {
        deviceBar.onAgent = { [weak self] in self?.composer.handToAgent() }
        let glass = MacTheme.glass(around: deviceBar, cornerRadius: MacTheme.Radius.card)
        glass.isHidden = true
        deviceGlass = glass
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshDeviceBar), name: DeviceChatDesk.didChange, object: nil)
        return glass
    }

    /// The bar follows the chat, how much of the model's memory it has used and whether the model can answer.
    @objc func refreshDeviceBar() {
        deviceGlass?.isHidden = !isDeviceChat
        guard isDeviceChat else { return }
        deviceBar.show(used: contextFill?.used)
    }

    /// The gate of everything this pane sends (`SteerGate`). A chat that can only be watched also needs
    /// a server on this Mac: what it takes stands over the box, the words stay in it, and `action` runs
    /// by itself once the server is there. `action` never runs on the way in.
    /// - Parameters:
    ///   - words: what the box holds, where the press sends that.
    ///   - said: what the press sends, where that is not what the box holds.
    ///   - message: the whole of what goes out, where it is words alone and could be sent without this pane.
    func maySteer(
        sending words: String? = nil, saying said: String? = nil, message: String? = nil,
        _ action: @escaping @MainActor () -> Void
    ) -> Bool {
        guard watchesOnly, !SteerGate.showsLock else {
            return SteerGate.steer(action)
        }
        LocalAnswerDesk.shared.ask(in: self, words: words, saying: said, message: message, then: action)
        return false
    }

    func configureAnswerCard() -> NSView {
        answerCard.edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.m, left: MacTheme.Spacing.m, bottom: MacTheme.Spacing.m,
            right: MacTheme.Spacing.m)
        let glass = MacTheme.glass(around: answerCard, cornerRadius: MacTheme.Radius.card)
        glass.isHidden = true
        answerGlass = glass
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshAnswerCard), name: LocalAnswerDesk.didChange, object: nil)
        return glass
    }

    /// The card over the box, or nothing: this pane asked for nothing, or shows another chat by now.
    @objc func refreshAnswerCard() {
        let desk = LocalAnswerDesk.shared
        guard let card = desk.card(in: self) else { return putAnswerCardAway() }
        answerGlass?.isHidden = false
        answerCard.show(card)
        desk.sit(self)
    }

    /// A card that had the keyboard hands it back to the box.
    private func putAnswerCardAway() {
        LocalAnswerDesk.shared.leave(self)
        guard answerGlass?.isHidden == false else { return }
        let holder = KeyLayer.shared.walk?.view ?? view.window?.firstResponder as? NSView
        let hadTheKeyboard = holder?.isDescendant(of: answerCard) == true
        answerGlass?.isHidden = true
        if hadTheKeyboard, entry != nil { takeKeyboard() }
    }

    /// The chat this pane shows is served now where it was only read. It is the same chat under the
    /// same name, so its page, its folds and what is in the box stay as they are. What its agents did is
    /// asked for again as a card is drawn, and a page set aside is drawn anew, since the pages and pictures
    /// they name may be shown from now on.
    func takeServer(_ profile: ConnectionProfile, backend: any CodingAgentBackend) {
        keptPages = keptPages.filter { !$0.key.hasPrefix(SessionPinStore.key(profile.id, "")) }
        keptOrder.removeAll { keptPages[$0] == nil }
        guard let current = entry, current.profileID == profile.id else { return }
        context.subagentRows = [:]
        context.agentFeeds = [:]
        inFlightSubagents = []
        let served = SessionEntry(
            profileID: profile.id, profileName: profile.name, host: profile.baseURL.host ?? profile.name,
            backendType: profile.backend, session: current.session)
        entry = served
        self.backend = backend
        conversation = TileRuntime.shared.conversation(for: served, backend: backend)
        composer.takeServer(served, backend: backend)
        debriefSlot.bind(served, backend: backend)
        calls.bind(served)
        refreshTurnFacts()
        refreshAuthBanner()
        refreshIdentity()
    }
}
