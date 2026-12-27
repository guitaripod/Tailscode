import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension QuickAskWindow {
    var targetServer: ConnectionProfile { servers[targetIndex] }

    var draftScope: DraftScope { .quickAsk(profileID: targetServer.id) }

    /// A question survives the surface it was being written in: the window is opened by a chord
    /// pressed in the middle of something else and closed by the same reflex, so what is in the
    /// entry is filed as it is typed and handed back the next time this machine is aimed at.
    func stashDraft() {
        guard !asking else { return }
        DraftStore.record(editor.text, for: draftScope)
    }

    /// The words filed under the machine aimed at, or an empty box where none are.
    func restoreDraft() {
        write(DraftStore.text(for: draftScope))
    }

    /// Every path that puts words in the box lands here, so the vim document that shadows it is
    /// never left describing a draft that has been replaced underneath it.
    func write(_ text: String) {
        editor.setText(text)
        editor.vim.reset(to: text, cursor: text.count, mode: .insert)
        updateVimBadge()
    }

    /// Moving the question to another machine leaves the words filed under the one being left and
    /// hands back whatever was last written for the one arrived at, the way re-aiming Home's
    /// composer does — a draft belongs to the machine it was written for.
    func retarget(to index: Int) {
        watchCatalog()
        guard index != targetIndex else { return }
        stashDraft()
        targetIndex = index
        refreshTarget()
        write(DraftStore.text(for: draftScope))
        refreshAura()
        loadCommands()
    }

    /// A question typed here can be a command, so the surface has to know what the machine it is
    /// aimed at answers to. What that server last published is read straight away — a list that is
    /// blank for the first second is a list nobody trusts — and the fetch behind it only corrects
    /// it. There is no project, so the catalog is the machine's own and the commands that read a
    /// transcript are dropped: the conversation this send mints has nothing for them to read.
    func loadCommands() {
        holdTargetBackend()
        let server = targetServer
        commands = CommandCatalogStore.forQuickAsk(CommandCatalogStore.cached(server.id))
        completion?.catalogSize = commands.count
        Task { [weak self] in
            let profiles = await ServerDirectory.shared.servers()
            guard let profile = profiles.first(where: { $0.id == server.id }),
                let backend = await ServerDirectory.shared.backend(for: profile),
                backend.capabilities.supportsCommands
            else { return }
            let fetched = await CommandCatalogStore.refresh(profileID: server.id, backend: backend)
            Gtk.onMain { [weak self] in
                guard let self, self.targetServer.id == server.id else { return }
                self.commands = CommandCatalogStore.forQuickAsk(fetched)
                self.completion?.catalogSize = self.commands.count
                self.updateSlashCompletion()
            }
        }
    }

    func updateSlashCompletion() {
        guard let completion else { return }
        let typing = !Preferences.vimComposer || editor.vim.mode.types
        guard typing else {
            completion.dismiss()
            return
        }
        completion.renderCompletion(
            SlashPresentation.of(
                text: editor.text, commands: commands,
                recents: SlashRecents.surviving(in: commands)),
            cursor: completion.cursor)
    }

    func acceptSlashCommand(_ command: AgentCommand) {
        SlashRecents.record(command.name)
        write(command.takesArguments ? "/\(command.name) " : "/\(command.name)")
        editor.focus()
        updateSlashCompletion()
    }

    func cycleTarget(by step: Int = 1) {
        guard servers.count > 1, !asking else { return }
        retarget(to: (targetIndex + step + servers.count) % servers.count)
        AppLog.write(.ui, "ASK target=\(targetServer.name)")
    }

    /// The whole catalog, from the fleet's own cache — a machine's models are a fact about that
    /// machine, so the chooser can name what another server runs without this ask ever having
    /// talked to it, and a pick landing there re-aims the question rather than moving a chat.
    func chooseModel() {
        guard !asking else { return }
        let server = targetServer
        ModelChooserWindow.present(
            sources: ModelFleet.sources(profiles: servers, current: server.id),
            selected: QuickAskDefaults.model(forProfileID: server.id), parent: stage.dialogParent,
            context: .composer, aim: chooserAim(),
            onRefresh: { [weak self] in self?.refreshModelCatalog(for: server) },
            onAddToParty: { pick, anchor in
                let bits = UInt(bitPattern: anchor)
                Gtk.onMain {
                    guard let held = UnsafeMutablePointer<GtkWidget>(bitPattern: bits) else { return }
                    QuickAskWindow.open?.addToParty(pick, on: held)
                }
            }
        ) { [weak self] pick in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                QuickAskDefaults.adopt(pick)
                switch pick.preset?.effort {
                case .level(let level)?:
                    QuickAskDefaults.recordEffort(level, forProfileID: pick.profileID)
                case .server?:
                    QuickAskDefaults.recordEffort(nil, forProfileID: pick.profileID)
                case .keep?, nil:
                    break
                }
                if let index = self.servers.firstIndex(where: { $0.id == pick.profileID }) {
                    self.retarget(to: index)
                }
                self.refreshTarget()
                FileHandle.standardOutput.write(
                    Data("ASK model=\(self.targetServer.name)\n".utf8))
            }
        }
        stage.stepAside(until: ModelChooserWindow.openWindow)
    }

    /// A press in the open chooser: this window draws the catalog out of the fleet's cache, which
    /// is only ever as new as the last time something asked that machine. Asking it again is the
    /// one road to a model the server picked up since.
    func refreshModelCatalog(for server: ConnectionProfile) {
        Task { [weak self] in
            guard let backend = await ServerDirectory.shared.backend(for: server) else { return }
            _ = await ModelCatalogWatch.refreshOnce(profileID: server.id, backend: backend)
            Gtk.onMain { [weak self] in
                guard let self else { return }
                ModelChooserWindow.updateOpen(
                    sources: ModelFleet.sources(profiles: self.servers, current: server.id))
            }
        }
    }

    /// The machine the box is aimed at, once it has been asked for: large files go to it while the
    /// question is still being written.
    var targetBackend: (any CodingAgentBackend)? { heldBackend?.id == targetServer.id ? heldBackend?.backend : nil }

    /// Asks for the aimed machine's backend, and starts it on what is already in hand.
    private func holdTargetBackend() {
        let id = targetServer.id
        guard heldBackend?.id != id else { return }
        Task { [weak self] in
            let backend = await ServerDirectory.shared.backend(forProfileID: id)
            await UploadLauncher.ask(backend)
            Gtk.onMain { [weak self] in
                guard let self, let backend, self.targetServer.id == id else { return }
                self.heldBackend = (id, backend)
                if !self.attachments.isEmpty { self.renderAttachments() }
            }
        }
    }

    /// What the aim can be handed, re-read whenever either half of it moves. A picture already in
    /// the strip that the new model cannot read is dropped out loud rather than carried to a send
    /// the other machine would refuse.
    var abilities: ModelAbilities {
        let server = targetServer
        let selection = QuickAskDefaults.model(forProfileID: server.id)
        let capabilities = selection.flatMap { pick in
            ModelCatalogStore.cached(server.id).first {
                $0.providerID == pick.providerID && $0.id == pick.modelID
            }?.capabilities
        }
        return ModelAbilities.resolve(
            supportsAttachments: true, model: capabilities,
            uploads: targetBackend?.capabilities.supportsUploads ?? false)
    }

    /// Where the question goes, as a menu rather than a cycle: every server named with the
    /// agent that would answer and the address it lives at, the aimed one ticked. Cycling hid
    /// the list and made reaching the third machine two blind presses.
    func serverRows() -> [(title: String, detail: String?, action: @Sendable () -> Void)] {
        servers.enumerated().map { index, server in
            let aimed = index == targetIndex
            return (
                (aimed ? "✓ " : "") + server.name + " · " + ServerLabel.server(server.backend),
                server.baseURL.absoluteString,
                { Gtk.onMain { QuickAskWindow.open?.retarget(to: index) } }
            )
        }
    }

    /// The dial as it would open now: the fleet with the aimed machine first, the quick ask's own
    /// model and level on that machine, and the levels that model takes.
    func dialState() -> ModelDialState {
        let server = targetServer
        return ModelDialState(
            sources: ModelFleet.sources(profiles: servers, current: server.id),
            selected: QuickAskDefaults.model(forProfileID: server.id),
            effort: QuickAskDefaults.effort(forProfileID: server.id), options: effortOptions(),
            modelWord: modelWord(), agentOptions: agentEfforts[server.id] ?? [])
    }

    /// One notch of the wheel or one chord: the level moves one stop along the aimed model's own
    /// ladder, pinned at the ends, and the dial shows where it landed; a screen reader is told.
    func stepEffort(by delta: Int) {
        guard !asking else { return }
        let server = targetServer
        let options = effortOptions()
        guard ModelEffort.isOffered(options: options) else {
            setHint(ModelDial.headline(modelName: modelWord(), options: []))
            return
        }
        let current = ModelEffort.surviving(
            QuickAskDefaults.effort(forProfileID: server.id), options: options)
        let notch = ModelDial.notch(from: current, by: delta, options: options)
        if notch.level != current { setEffort(notch.level, on: server.id, refocus: false) }
        effortVoice.note(notch)
    }

    func announceEffort(_ words: String) {
        guard tailscode_can_announce() != 0, !words.isEmpty else { return }
        tailscode_accessible_announce(window, words, 0)
    }

    func modelWord() -> String {
        let server = targetServer
        let picked = QuickAskDefaults.model(forProfileID: server.id)
        let catalog = ModelCatalogStore.cached(server.id)
        return picked == nil && catalog.isEmpty
            ? Localized.text("Model…") : ModelBadge.label(model: picked, effort: nil, catalog: catalog)
    }

    func modelTintClass() -> String? {
        let server = targetServer
        guard let picked = QuickAskDefaults.model(forProfileID: server.id),
            let chip = ModelBadge.chip(
                model: picked.modelID, effort: nil, providerID: nil,
                catalog: ModelCatalogStore.cached(server.id))
        else { return nil }
        return ModelTint.identityClass(family: chip.family, name: chip.name)
    }

    /// A row from the dial: the server's own choice is filed against the aimed machine, a model
    /// against the machine that runs it — which re-aims the question there when that is not the
    /// machine already aimed at. The level the dial showed for the row goes with it, into the
    /// quick ask's own memory for that machine and never the chat's.
    func pick(_ pick: ModelPick, effort: EffortAsk, notice: String?) {
        let profileID = pick.profileID.isEmpty ? targetServer.id : pick.profileID
        if pick.selection == nil, !pick.isElsewhere {
            QuickAskDefaults.recordModel(nil, forProfileID: targetServer.id)
        } else {
            QuickAskDefaults.adopt(pick)
        }
        if case .set(let level) = effort {
            QuickAskDefaults.recordEffort(level, forProfileID: profileID)
        }
        if pick.selection != nil || pick.isElsewhere,
            let index = servers.firstIndex(where: { $0.id == pick.profileID })
        {
            retarget(to: index)
        }
        refreshTarget()
        if let notice { setHint(notice) }
        editor.focus()
    }

    /// The catalog is asked once per aim, in the background: a server that has never been
    /// opened has an empty cache, and a model chip hidden for that read as "this server has
    /// no models" when the truth was only that nobody had asked yet.
    func watchCatalog() {
        catalogWatch?.cancel()
        let server = targetServer
        catalogWatch = Task { [weak self] in
            let profiles = await ServerDirectory.shared.servers()
            guard let profile = profiles.first(where: { $0.id == server.id }),
                let backend = await ServerDirectory.shared.backend(for: profile)
            else { return }
            var drawn = ModelCatalogStore.cached(server.id)
            for await reading in ModelCatalogWatch.readings(
                profileID: server.id, backend: backend)
            {
                guard let self, self.targetServer.id == server.id else { return }
                let changed = reading.models != drawn
                drawn = reading.models
                ModelCatalogStore.store(reading.models, for: server.id)
                Gtk.onMain { [weak self] in
                    guard let self else { return }
                    let moved = reading.reachable.map { self.reachability[server.id] != $0 } ?? false
                    if let reachable = reading.reachable { self.reachability[server.id] = reachable }
                    guard changed || moved else { return }
                    self.refreshTarget()
                }
            }
        }
    }

    func refreshTarget() {
        let server = targetServer
        gtk_menu_button_set_label(op(target), "● " + ServerLabel.display(server))
        Tip.set(target, ServerLabel.address(server))
        gtk_widget_set_sensitive(target, servers.count > 1 && !asking ? 1 : 0)
        let levels = effortOptions()
        dropUnofferedEffort(on: server.id, options: levels)
        dial.render(
            ModelDial.face(
                ModelPill.named(
                    modelWord(), for: QuickAskDefaults.model(forProfileID: server.id),
                    effort: QuickAskDefaults.effort(forProfileID: server.id), profileID: server.id),
                effort: QuickAskDefaults.effort(forProfileID: server.id), options: levels),
            modelTint: modelTintClass(),
            mark: QuickAskDefaults.model(forProfileID: server.id).flatMap {
                MarkLook.maker(of: $0, in: ModelCatalogStore.cached(server.id))
            })
        refreshAura()
        let able = abilities
        gtk_widget_set_visible(attach, able.attachments || isLocalAim ? 1 : 0)
        gtk_widget_set_visible(screenChip, ScreenGrab.shared.isAvailable && able.vision ? 1 : 0)
        refreshTerminalAim()
        let kept = attachments.filter { able.accepts(mime: $0.mime) }
        let dropped = attachments.count - kept.count
        attachments = kept
        renderAttachments()
        renderStarters()
        refreshSend()
        guard !asking, dropped > 0 else { return }
        setHint(QuickAskComposition.droppedNotice(count: dropped))
    }
}
