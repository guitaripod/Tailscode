import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// One pill for the model and the effort, because on a desk they are one decision: a tinted
    /// dot, the model's word, the level's word in its own heat, and a five-bar meter that says
    /// the tier before the word does. The wheel over it steps the level without opening anything.
    func makeDialPill() -> UnsafeMutablePointer<GtkWidget> {
        let popover = ModelDialPopover(
            makeState: { [weak self] in
                self?.dialState()
                    ?? ModelDialState(
                        sources: [], selected: nil, effort: nil, options: [], modelWord: "")
            },
            onPick: { [weak self] pick, effort, notice in
                Gtk.onMain { [weak self] in
                    self?.take(pick, effort: effort, notice: notice)
                }
            },
            onEffort: { [weak self] level in
                Gtk.onMain { [weak self] in self?.setChosenEffort(level) }
            },
            onOpenCatalog: { [weak self] in
                Gtk.onMain { [weak self] in self?.openModelChooser() }
            })
        let pill = DialPill(css: ["chip-ctl"], dial: popover, party: makePartyPopover()) {
            [weak self] delta in
            self?.stepEffort(by: delta)
        }
        pill.onRestate = { [weak self] in self?.refreshPills() }
        pill.onNear = { [weak self] in self?.readyPickers(after: 0) }
        dial = pill
        return pill.button
    }

    /// The dial as it would open right now: this pane's fleet, pick, level and the levels the
    /// model takes, read fresh so a wheel notch or a pick since the last open is what it shows.
    func dialState() -> ModelDialState {
        ModelDialState(
            sources: modelSources(), selected: chosenModel ?? activeSelection,
            effort: resolvedEffort(), options: effortOptions(), modelWord: modelPillText(),
            quotas: modelQuotas(), agentOptions: backend?.reasoningEffortOptions ?? [])
    }

    /// A row taken in the dial: the model first, then the level the ladder showed for it through
    /// the same road a live step takes, and the carry said once — by the dial, which saw it,
    /// rather than again by the model change underneath.
    func take(_ pick: ModelPick, effort: EffortAsk, notice: String?) {
        if pick.isElsewhere {
            continueElsewhere(pick) {
                if case .set(let level) = effort {
                    EffortPreferenceStore.recordPick(
                        level, sessionKey: nil, contextID: pick.profileID)
                    SettingsFile.capture()
                }
            }
            return
        }
        guard case .set(let level) = effort else {
            setChosenModel(pick.selection)
            return
        }
        setChosenModel(pick.selection, announcing: false)
        setChosenEffort(level)
        if let notice { host?.toast(notice) }
    }

    /// One notch of the wheel or one chord from the editor: the level moves one stop along the
    /// model's own ladder, pinned at the ends, and the pill's word and bars are the whole answer to
    /// anyone who can see them — nothing is written over a step, at either end or anywhere between.
    /// A screen reader is told where the level landed, or that it is pinned, once the hand
    /// pauses. Only a model that takes no level at all speaks on screen, because there the wheel
    /// is inert and the pill has nothing to show.
    func stepEffort(by delta: Int) {
        let options = effortOptions()
        guard ModelEffort.isOffered(options: options) else {
            host?.flash(ModelDial.headline(modelName: modelPillText(), options: []))
            return
        }
        let notch = ModelDial.notch(from: resolvedEffort(), by: delta, options: options)
        effortVoice.note(notch)
        guard notch.level != resolvedEffort() else { return }
        setChosenEffort(notch.level)
    }

    /// The ring this chat's machine can run: the party's filled slots in slot order, and while the
    /// party is empty the pinned pairs in the order they were pinned.
    func reachablePresets() -> [ModelPreset] {
        let accepts =
            modelSources().first { $0.profileID == entry?.profileID }?.acceptsAnyModelID
            ?? (backend?.agentType == .claudeCode)
        return ModelPresetCycle.reachable(
            ModelParty.ring(), models: models, acceptsAnyModelID: accepts)
    }

    /// ⌃⌥←/→: the next pinned pair round the ring, from the one this chat runs now.
    func stepPreset(by delta: Int) {
        let presets = reachablePresets()
        guard
            let preset = ModelPresetCycle.step(
                presets, model: chosenModel ?? activeSelection, effort: resolvedEffort(), by: delta)
        else {
            host?.flash(Localized.text("Pin a model and level with ⌃S in the model dial"))
            return
        }
        take(preset)
    }

    /// ⌃⌥1–9. While the party holds anything, 1 to 6 are the slots themselves: the nth slot, or
    /// the word for why it cannot be taken here. With an empty party the nth pinned pair this
    /// machine can run, as before.
    func takePreset(number: Int) {
        if (1...ModelParty.size).contains(number), !ModelParty.presets().isEmpty {
            takeSlot(number)
            return
        }
        let presets = reachablePresets()
        guard !presets.isEmpty else {
            host?.flash(Localized.text("Pin a model and level with ⌃S in the model dial"))
            return
        }
        guard presets.indices.contains(number - 1) else { return }
        take(presets[number - 1])
    }

    /// A pair is a model pick followed by its level, so the level goes through the same carry any
    /// pick does and the toast says what the chat now runs at, and what moved if anything did.
    func take(_ preset: ModelPreset) {
        let carry = preset.applied(
            currentEffort: resolvedEffort(), models: models,
            agentOptions: backend?.reasoningEffortOptions ?? [])
        setChosenModel(preset.selection, announcing: false)
        setChosenEffort(carry.level)
        let name = modelName(of: preset.selection)
        let said = ModelPresetCycle.said(preset, modelName: name)
        host?.flash(carry.notice(modelName: name).map { said + " — " + $0 } ?? said)
    }

    func modelName(of selection: ModelSelection) -> String {
        models.first { $0.providerID == selection.providerID && $0.id == selection.modelID }?.name
            ?? models.first { $0.id == selection.modelID }?.name
            ?? ModelBadge.label(model: selection, effort: nil, catalog: models)
    }

    func openModelDial() {
        dial?.openDial()
    }

    func openParty(announcing words: String? = nil) {
        if let words { dial?.party?.announce(words) }
        dial?.open()
    }

    func renderDial(_ face: DialFace) {
        dial?.render(face, modelTint: modelTintClass(), mark: modelMark())
        queueLaneFit()
    }

    /// The icon the pill leads with, by the model itself and never by the word it wears.
    func modelMark() -> MarkLook? {
        activeSelection.flatMap { MarkLook.maker(of: $0, in: models) }
    }

    func modelTintClass() -> String? {
        guard let active = activeModelID, let chip = ModelBadge.chip(
                model: active, effort: nil, providerID: nil, catalog: models)
        else { return nil }
        return ModelTint.identityClass(family: chip.family, name: chip.name)
    }

    /// What the chat is actually being answered by: the explicit pick, else the model observed on
    /// the last assistant turn, else the session's own record.
    var activeModelID: String? {
        chosenModel?.modelID ?? observedModelID() ?? entry?.session.model
    }

    /// The model a send from here would run on, with the door it runs through — the pick, else
    /// the transcript's own record, else the session's, resolved against the catalog before the
    /// door is given up. Every quota reading bills against this.
    var activeSelection: ModelSelection? {
        ActiveModel.selection(
            picked: chosenModel, messages: lastState?.messages ?? [], session: entry?.session,
            catalog: models)
    }

    func modelPillText() -> String {
        if let chosenModel { return ModelBadge.word(for: chosenModel, in: models) }
        if let observed = observedModelID() {
            return ModelBadge.label(
                model: ModelSelection(providerID: "server", modelID: observed), effort: nil, catalog: models)
        }
        if let stored = entry?.session.model {
            return ModelBadge.label(
                model: ModelSelection(providerID: "server", modelID: stored), effort: nil, catalog: models)
        }
        return Localized.text("model")
    }

    /// What the pill wears: the name the person gave this model in their party, or its own word.
    func modelPillWord() -> ModelPillWord {
        ModelPill.named(
            modelPillText(), for: chosenModel ?? activeSelection, effort: resolvedEffort(),
            profileID: entry?.profileID)
    }

    /// The door the pill's model goes through, said on hover where the server has several.
    func modelPillDoor() -> String? {
        guard let id = chosenModel?.modelID ?? observedModelID() ?? entry?.session.model else {
            return nil
        }
        return ModelDoor.name(providerID: chosenModel?.providerID, modelID: id, in: models)
    }

    func observedModelID() -> String? {
        guard let messages = lastState?.messages else { return nil }
        for message in messages.reversed() where message.role == .assistant {
            if let id = message.modelID, !id.isEmpty { return id }
        }
        return nil
    }

    /// The level a send from here would carry, or nil for the server deciding: the pick, else
    /// the session's own record, else what the last answer ran at — each surviving what the
    /// model actually takes, so a stranded level is the server's choice rather than a word.
    func resolvedEffort() -> String? {
        let options = effortOptions()
        guard !options.isEmpty else { return nil }
        if let kept = ModelEffort.surviving(chosenEffort, options: options) { return kept }
        if let stored = ModelEffort.surviving(entry?.session.reasoningEffort, options: options) {
            return stored
        }
        return ModelEffort.surviving(observedEffort(), options: options)
    }

    func observedEffort() -> String? {
        guard let messages = lastState?.messages else { return nil }
        for message in messages.reversed() where message.role == .assistant {
            if let effort = message.reasoningEffort, !effort.isEmpty { return effort }
        }
        return nil
    }

    /// Effort is a property of the model on servers whose catalog says so; the backend-wide list
    /// is the fallback for agents where every model takes the same levels. The rule is Core's, so
    /// what this offers and what the phone offers for the same model can never differ. Ultracode
    /// is the ladder's last rung for a model whose agent answers the word, which is why it is a
    /// level of this dial rather than a control of its own.
    func effortOptions() -> [String] {
        ModelEffort.ladder(
            models: models,
            selection: chosenModel
                ?? activeModelID.map { ModelSelection(providerID: "server", modelID: $0) },
            agent: backend?.agentType, agentOptions: backend?.reasoningEffortOptions ?? [],
            host: entry?.session.agentID)
    }

    /// What the picked model can be handed. A capability is the model's far more often than the
    /// server's — one opencode machine fronts a hundred, and half of them cannot see a picture.
    var abilities: ModelAbilities {
        ModelAbilities.resolve(
            supportsAttachments: backend?.capabilities.supportsAttachments != false,
            models: models,
            selection: chosenModel
                ?? activeModelID.map { ModelSelection(providerID: "server", modelID: $0) },
            uploads: backend?.capabilities.supportsUploads ?? false)
    }

    func openModelChooser() {
        ModelChooserWindow.present(chooserOrder(), over: host?.windowWidget ?? root)
    }

    /// The full list for this chat: what it is made from and what a press in it does here.
    func chooserOrder() -> ModelChooserOrder {
        ModelChooserOrder(
            sources: modelSources(), selected: chosenModel, quotas: modelQuotas(),
            aim: chooserAim(), masters: chooserMasters(), note: chooserMasterNote(),
            onRefresh: { [weak self] in self?.refreshModelCatalog() },
            onAddToParty: { [weak self] pick, anchor in
                let bits = UInt(bitPattern: anchor)
                Gtk.onMain { [weak self] in
                    guard let held = UnsafeMutablePointer<GtkWidget>(bitPattern: bits) else { return }
                    self?.addToParty(pick, on: held)
                }
            },
            onMaster: { [weak self] row in
                Gtk.onMain { [weak self] in self?.pickedMaster(row) }
            },
            onPick: { [weak self] pick in
                Gtk.onMain { [weak self] in self?.apply(pick) }
            })
    }

    /// Has both pickers laid out for this chat before a press asks for one: the party in its
    /// popover and the full list behind the window. Only the chat in hand, since the window keeps
    /// one of each; every change to what they say comes through here, and so does the pointer
    /// reaching the pill.
    func readyPickers(after delay: UInt32) {
        guard host?.splitHost?.activePane === self else { return }
        dial?.party?.warmUp(after: delay)
        foreseeChooser(filling: nil, after: delay + 40)
    }

    func foreseeChooser(filling slot: Int?, after delay: UInt32) {
        SheetStack.shared?.chooserRoom.want(after: delay) { [weak self] in
            guard let self, self.host?.splitHost?.activePane === self else { return nil }
            return slot.map { self.partyFillOrder(slot: $0) } ?? self.chooserOrder()
        }
    }

    /// How long the window is left to settle after a change before the pickers are laid out for
    /// it: a chat that opens changes its model, its level and its catalog within a few frames.
    static let pickerCalm: UInt32 = 450

    /// A press in the open chooser, not a restart: the watch behind `models` already gave up
    /// re-asking once the server answered, so a model that server picked up since — a llama-swap
    /// entry just wired in, say — needs its own ask rather than waiting for this pane to reopen.
    func refreshModelCatalog() {
        guard let backend, let profileID = entry?.profileID, let sessionID else { return }
        track(Task { [weak self] in
            let reading = await ModelCatalogWatch.refreshOnce(profileID: profileID, backend: backend)
            Gtk.onMain { [weak self] in
                guard let self, self.sessionID == sessionID else { return }
                self.models = reading.models
                self.modelsReachable = reading.reachable
                ModelChooserWindow.updateOpen(sources: self.modelSources())
                self.refreshPills()
                self.readyPickers(after: Self.pickerCalm)
            }
        })
    }

    /// Every server this app is connected to, with this pane's own at the front. A catalog is a
    /// fact about a machine, so the list can name what the other machine runs without this pane
    /// ever having talked to it — and whether this one answered its last ask, so a restart reads
    /// as a state rather than a machine with no models. A machine that is only read runs nothing, so
    /// it is here for its own chats alone.
    func modelSources() -> [ModelSource] {
        let profiles = (host?.fleetProfiles() ?? []).filter { !$0.isLocalChats || $0.id == entry?.profileID }
        var reachability: [String: Bool] = [:]
        if let profileID = entry?.profileID, let reachable = modelsReachable {
            reachability[profileID] = reachable
        }
        let sources = ModelFleet.sources(
            profiles: profiles, current: entry?.profileID, currentModels: models,
            reachability: reachability, engine: chatEngine)
        guard sources.isEmpty else { return sources }
        return [
            ModelSource(
                profileID: entry?.profileID ?? "", name: "", backend: backend?.agentType ?? .claudeCode,
                models: models, isCurrent: true, allowsServerDefault: true,
                acceptsAnyModelID: backend?.agentType == .claudeCode,
                isReachable: modelsReachable)
        ]
    }

    /// A model on this machine changes what this chat runs. A model on another one cannot: the
    /// conversation is a process on the machine that answers it, so the pick is remembered as that
    /// server's own choice and the pane opens a new chat there.
    func apply(_ pick: ModelPick) {
        guard pick.isElsewhere else {
            if let preset = pick.preset {
                take(preset)
            } else {
                setChosenModel(pick.selection)
            }
            return
        }
        continueElsewhere(pick)
    }

    /// What this chat is aiming with, for a chooser that says the level each pick would run at.
    func chooserAim() -> ChooserAim {
        ChooserAim(
            effort: resolvedEffort(), agentOptions: backend?.reasoningEffortOptions ?? [])
    }

    /// A level the new model has no word for moves to the nearest cooler one it takes and is said
    /// aloud; `announcing` is false where the caller sets the level itself and says it once.
    func setChosenModel(_ selection: ModelSelection?, announcing: Bool = true) {
        chosenModel = selection
        if let entry {
            ModelPreferenceStore.recordPick(
                selection, sessionKey: Self.preferenceKey(entry), contextID: entry.profileID)
        }
        let carry = ModelEffort.adoption(
            chosenEffort, for: selection, models: models,
            agentOptions: backend?.reasoningEffortOptions ?? [])
        if announcing, let notice = carry.notice(modelName: selection.map(modelName(of:)) ?? modelPillText()) {
            host?.toast(notice)
        }
        if carry.level != chosenEffort {
            setChosenEffort(carry.level)
            return
        }
        if let entry {
            SettingsFile.capture()
        }
        refreshPills()
        updateStatus()
    }

    /// Takes the model a turn begun after this device's pick ran — another device switched this
    /// chat — so the pill names it and the next send keeps it instead of switching it back.
    func followNewestTurn() {
        guard let entry, let state = lastState else { return }
        let key = Self.preferenceKey(entry)
        guard
            let adoption = modelFollow.check(
                picked: chosenModel, pickedAt: ModelPreferenceStore.pickedAt(forKey: key),
                messages: state.messages, catalog: models, contextID: entry.profileID)
        else { return }
        Trace.mark("model follows newest turn model=\(adoption.model.rawValue)")
        chosenModel = adoption.model
        ModelPreferenceStore.follow(adoption.model, forKey: key, at: adoption.at)
        let carry = ModelEffort.adoption(
            chosenEffort, for: adoption.model, models: models,
            agentOptions: backend?.reasoningEffortOptions ?? [])
        if carry.level != chosenEffort {
            chosenEffort = carry.level
            EffortPreferenceStore.setEffort(carry.level, forKey: key)
        }
        SettingsFile.capture()
        refreshPills()
        refreshUltracodeAura()
        updateStatus()
    }

    func setChosenEffort(_ level: String?) {
        let old = resolvedEffort()
        editor.shiftingAura(level: { resolvedEffort() }) {
            chosenEffort = level
            if let entry {
                EffortPreferenceStore.recordPick(
                    level, sessionKey: Self.preferenceKey(entry), contextID: entry.profileID)
                SettingsFile.capture()
            }
            refreshPills()
            refreshUltracodeAura()
        }
        updateStatus()
        EffortCostTipDialog.offer(
            model: (chosenModel ?? activeSelection)?.modelID, from: old, to: level,
            parent: host?.windowWidget)
        if lastState?.status == .running, let entry, backend?.capabilities.supportsLiveEffort == true {
            runningEffort.note(
                level,
                turnRunsAt: SentEffort.effort(forKey: Self.preferenceKey(entry)) ?? SentEffort.served(by: entry.session))
        }
    }

    static func preferenceKey(_ entry: SessionEntry) -> String {
        "\(entry.profileID)/\(entry.session.id)"
    }

    /// The light the box wears: lit by the level the chat runs at, by the word in a draft, and by
    /// a turn already sent with it — the aura is Core's, so every client agrees on what counts as
    /// ultracode happening.
    func refreshUltracodeAura() {
        let was = editor.auraActive
        let tier = editor.auraTier(
            effort: chosenEffort ?? entry?.session.reasoningEffort,
            inFlight: ultracodeInFlight && chosenEffort == Ultracode.effortLevel)
        editor.wearAura(tier)
        guard editor.auraActive != was else { return }
        host?.refreshOrb()
    }

    /// Which agent this chat is with, so a pick of another one carries the conversation rather
    /// than asking an agent to take over a session it never had. A chat that has said nothing yet
    /// is open to any of them.
    var chatEngine: ChatEngine {
        let hasTurns = !(lastState?.messages.isEmpty ?? true)
        return ChatEngine.of(agentID: entry?.session.agentID, hasTurns: hasTurns)
    }
}

