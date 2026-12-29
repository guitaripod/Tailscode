import AppKit
import os
import CodingAgentKit
import TailscodeCore

extension TranscriptViewController {
    /// The strip that says whose conversation this pane is — only worth its line once a second
    /// pane exists, so a lone pane stays exactly the window it always was.
    func setIdentityVisible(_ visible: Bool) {
        let changed = identityGlass?.isHidden == visible
        identityGlass?.isHidden = !visible
        identityStrip?.isHidden = !visible
        refreshIdentity()
        if changed { chatSide.needsLayout = true }
    }

    /// What the tiling adds to the pane's name: a pin when the person asked to keep it live, and
    /// which other pane shows the same chat, so two views of one conversation are never mistaken
    /// for two conversations.
    func setIdentityExtras(pinned: Bool, alsoOpenIn other: Int?) {
        identityPin.isHidden = !pinned
        identityAlso.isHidden = other == nil
        if let other {
            identityAlso.stringValue = "· " + Localized.text("also open in pane %@", "\(other)")
        }
    }

    /// A pane holds one thing at a time. A chat opened into a slot binds, streams, retitles the
    /// window and starts notifying behind a player that still covers the pane edge to edge — live
    /// and invisible, with no way back short of closing the pane — so the slot goes first.
    func clearSlot() {
        guard isSlot else { return }
        preview?.shutdown()
        preview?.removeFromSuperview()
        preview = nil
        draw?.shutdown()
        draw?.removeFromSuperview()
        draw = nil
        #if !TAILSCODE_MAS
            video?.shutdown()
            video?.removeFromSuperview()
            video = nil
        #endif
        page?.shutdown()
        page?.removeFromSuperview()
        page = nil
        setChatFurnitureVisible(true)
        refreshIdentity()
        onVideoChanged?()
    }

    /// Whether the pane is a slot rather than a chat.
    var isSlot: Bool { isWatching || page != nil || draw != nil || preview != nil }

    /// A pane that holds an unanswered question or a slot is not an empty pane looking for a chat, and has no
    /// chat that a key could be about.
    var isAnswering: Bool { chooser != nil || isSlot }

    /// Gives the keyboard to what a pane without a chat is typed into: the words of a Studio, a page or its
    /// address, the box of a film that is still asked for, what a preview asks for. A film that plays and a
    /// preview that runs have nothing to type into, and leave it with the app. Whether this is such a pane.
    @discardableResult
    func enterSlot() -> Bool {
        guard isSlot else { return false }
        if let slotWords { slotWords() } else { leaveComposer() }
        return true
    }

    /// Whether anything in the pane can be typed into as it is now.
    var takesWords: Bool { isSlot ? slotWords != nil : !composer.isHidden }

    /// Whether the keyboard is in what the pane is typed into.
    var isTypedIn: Bool {
        guard isSlot, let window = view.window else { return composer.editorHasFocus }
        return KeyLayer.types(in: window) && KeyLayer.holder(in: window)?.isDescendant(of: view) == true
    }

    private var slotWords: (() -> Void)? {
        if let page { return { page.takeKeyboard() } }
        if let draw { return { draw.focusPrompt() } }
        #if !TAILSCODE_MAS
            if let video, video.showsPrompt { return { video.focusPrompt() } }
        #endif
        if let preview, preview.takesWords { return { preview.focusPrompt() } }
        return nil
    }

    /// What was asked for is being opened. With vim the next key is a command, as when a chat is chosen;
    /// without it the keyboard goes into the page, as in any browser.
    private func slotOpened() {
        guard isFocusedPane else { return }
        if PromptEditor.vimPreferred { leaveComposer() } else { enterSlot() }
    }

    #if !TAILSCODE_MAS
        /// Turns this pane into a video slot, or points the one it already is at something else.
        /// The chat furniture is hidden rather than destroyed, so a slot is a state of a pane and
        /// not a second kind of object the tiling would have to learn.
        func showVideo(_ target: VideoTarget?) {
            chooser = nil
            chooserView.isHidden = true
            if video == nil {
                let slot = VideoSlotView(target: target)
                slot.translatesAutoresizingMaskIntoConstraints = false
                chatSide.addSubview(slot, positioned: .below, relativeTo: identityGlass)
                NSLayoutConstraint.activate([
                    slot.leadingAnchor.constraint(equalTo: chatSide.leadingAnchor),
                    slot.trailingAnchor.constraint(equalTo: chatSide.trailingAnchor),
                    slot.topAnchor.constraint(equalTo: chatSide.topAnchor),
                    slot.bottomAnchor.constraint(equalTo: chatSide.bottomAnchor),
                ])
                video = slot
                slot.onChange = { [weak self] in
                    self?.refreshIdentity()
                    self?.onVideoChanged?()
                }
                slot.onOpened = { [weak self] in self?.slotOpened() }
                setChatFurnitureVisible(false)
            } else if let target {
                video?.point(at: target)
            }
            if target == nil { video?.focusPrompt() }
            refreshIdentity()
        }
    #endif

    /// Turns this pane into a browser slot, or points the one it already is at another address.
    func showWeb(_ target: WebTarget?) {
        chooser = nil
        chooserView.isHidden = true
        if page == nil {
            let slot = WebSlotView(target: target)
            slot.translatesAutoresizingMaskIntoConstraints = false
            chatSide.addSubview(slot, positioned: .below, relativeTo: identityGlass)
            NSLayoutConstraint.activate([
                slot.leadingAnchor.constraint(equalTo: chatSide.leadingAnchor),
                slot.trailingAnchor.constraint(equalTo: chatSide.trailingAnchor),
                slot.topAnchor.constraint(equalTo: chatSide.topAnchor),
                slot.bottomAnchor.constraint(equalTo: chatSide.bottomAnchor),
            ])
            page = slot
            slot.onChange = { [weak self] in
                self?.refreshIdentity()
                self?.onVideoChanged?()
            }
            slot.onOpened = { [weak self] in self?.slotOpened() }
            setChatFurnitureVisible(false)
        } else if let target {
            page?.point(at: target)
        }
        if target == nil { page?.focusPrompt() }
        refreshIdentity()
    }

    /// Turns this pane into a draw slot, or points the one it already is at another machine. The
    /// slot is the Studio's Image lane at pane size — the same stage, dock and shelf over a studio
    /// of its own — so a pane is never a second implementation of making a picture, and it is the
    /// same in both distributions: the machine is reached over the network and nothing else is asked.
    func showDraw(_ endpoint: ImageGenEndpoint?) {
        chooser = nil
        chooserView.isHidden = true
        if draw == nil {
            let slot = DrawSlotView(endpoint: endpoint, pane: place ?? paneID)
            slot.translatesAutoresizingMaskIntoConstraints = false
            chatSide.addSubview(slot, positioned: .below, relativeTo: identityGlass)
            NSLayoutConstraint.activate([
                slot.leadingAnchor.constraint(equalTo: chatSide.leadingAnchor),
                slot.trailingAnchor.constraint(equalTo: chatSide.trailingAnchor),
                slot.topAnchor.constraint(equalTo: chatSide.topAnchor),
                slot.bottomAnchor.constraint(equalTo: chatSide.bottomAnchor),
            ])
            draw = slot
            slot.onChange = { [weak self] in
                self?.refreshIdentity()
                self?.onVideoChanged?()
            }
            setChatFurnitureVisible(false)
        } else if let endpoint {
            draw?.point(at: endpoint)
        }
        if endpoint == nil { draw?.focusPrompt() }
        refreshIdentity()
        onVideoChanged?()
    }

    /// Turns this pane into a preview slot, or points the one it already is at another app. A pane
    /// built from a snapshot starts its runner at once; one asked for with no target asks in its own
    /// body, and `fixedHost` names the Mac the chooser row already chose.
    func showPreview(
        _ target: PreviewTarget?, fixedHost: String? = nil, runs: Bool = true,
        secrets: (any SecretStore)? = nil
    ) {
        chooser = nil
        chooserView.isHidden = true
        if preview == nil {
            let slot = PreviewSlotView(
                target: target, fixedHost: fixedHost, runs: runs, secrets: secrets)
            slot.translatesAutoresizingMaskIntoConstraints = false
            chatSide.addSubview(slot, positioned: .below, relativeTo: identityGlass)
            NSLayoutConstraint.activate([
                slot.leadingAnchor.constraint(equalTo: chatSide.leadingAnchor),
                slot.trailingAnchor.constraint(equalTo: chatSide.trailingAnchor),
                slot.topAnchor.constraint(equalTo: chatSide.topAnchor),
                slot.bottomAnchor.constraint(equalTo: chatSide.bottomAnchor),
            ])
            preview = slot
            slot.onChange = { [weak self] in
                self?.refreshIdentity()
                self?.onVideoChanged?()
            }
            slot.onAskAgent = { [weak self] words in self?.onPreviewAskAgent?(words) }
            slot.onOpened = { [weak self] in self?.slotOpened() }
            setChatFurnitureVisible(false)
            if isParked { slot.park() }
            chatSide.needsLayout = true
        } else if let target {
            preview?.point(at: target)
        } else {
            preview?.ask()
        }
        if target == nil { preview?.focusPrompt() }
        refreshIdentity()
        onVideoChanged?()
    }

    /// The pane's name and face as the overflow strip wears them, for a preview that has no room.
    var previewIdentity: (title: String, activity: ActivityKind?)? {
        preview.map { ("\($0.slot.title) · \($0.slot.subtitle)", $0.slot.light.activity) }
    }

    /// A preview pane claims only plain letters, and only while the person is not typing into one
    /// of its fields: the picture takes no keys, so everything else belongs to the window.
    func handlePreviewChord(_ chord: KeyChord) -> Bool {
        guard let preview, !preview.isAsking, let command = PreviewCommand.command(for: chord),
            !command.foldsDuo
        else { return false }
        preview.handle(command)
        return true
    }

    var webTarget: WebTarget? {
        page.flatMap { slot in slot.currentAddress.map(WebTarget.page) ?? slot.target }
    }

    /// Whether the keyboard is in this pane's page or in its address.
    var pageHasFocus: Bool { page.map { $0.keyboard != .commands } ?? false }

    /// A browsing pane claims only the chords a browser owns; every other key belongs to the page,
    /// which is typing into a form as often as not. True when the key is spent, false when the page is to have
    /// it, and nothing when this pane has no use for it.
    func handleWebChord(_ chord: KeyChord, typing: Bool) -> Bool? {
        guard let page, let command = webCommand(for: chord, typing: typing) else { return nil }
        page.handle(command)
        switch command {
        case .own: return false
        case .page: return nil
        case .leave: leaveComposer()
        default: break
        }
        return true
    }

    /// What a key means to the page in this pane. What is typed into any other field is that field's.
    func webCommand(for chord: KeyChord, typing: Bool) -> WebCommand? {
        guard let page, typing == pageHasFocus else { return nil }
        return page.slot.command(for: chord, from: page.keyboard)
    }

    /// Everything the pane draws for a conversation, out of the way while it holds a stream —
    /// walked rather than named so a new piece of chat chrome cannot forget to hide itself, and
    /// remembered rather than re-derived on the way back, because what was hidden is not what is
    /// wanted: unhiding the whole list shows an empty completion popover and a find bar nobody
    /// opened.
    private func isVideoSlot(_ subview: NSView) -> Bool {
        #if TAILSCODE_MAS
            return false
        #else
            return subview === video
        #endif
    }

    private func setChatFurnitureVisible(_ visible: Bool) {
        guard !visible else {
            furnitureHidden.forEach { $0.isHidden = false }
            furnitureHidden = []
            return
        }
        guard furnitureHidden.isEmpty else { return }
        modelDesk.leave()
        calls.leave(because: "something else took the pane")
        hoverBar.dismiss()
        railController.dismiss()
        furnitureHidden = chatSide.subviews.filter { subview in
            subview !== identityGlass && subview !== page && subview !== draw
                && subview !== preview && !subview.isHidden && !isVideoSlot(subview)
        }
        furnitureHidden.forEach { $0.isHidden = true }
    }

    func refreshIdentity() {
        identityBadge.activity = preview?.slot.light.activity
        if identityBadge.activity == nil { identityBadge.isHidden = true }
        if let preview {
            identityLabel.stringValue = "\(preview.slot.title) · \(preview.slot.subtitle)"
            return
        }
        if let draw {
            identityLabel.stringValue = draw.title
            return
        }
        if let page {
            identityLabel.stringValue = "\(page.slot.title) · \(page.slot.subtitle)"
            return
        }
        #if !TAILSCODE_MAS
            if let video {
                identityLabel.stringValue = "\(video.slot.title) · \(video.slot.subtitle)"
                return
            }
        #endif
        guard let entry else {
            identityLabel.stringValue = Localized.text("No conversation")
            return
        }
        let title =
            entry.session.hasPlaceholderTitle
            ? Localized.text("New conversation") : entry.session.title
        let peers = PeerReading.header(lead: peerLeadWord, runs: agents.compactMap(\.peer))
        identityLabel.stringValue = peers.map { title + " · " + $0 } ?? title
    }
}
