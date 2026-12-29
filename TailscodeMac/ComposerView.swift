import AppKit
import CodingAgentKit
import TailscodeCore

/// The writing surface: chips for what rides along, the prompt box that grows with the draft,
/// and the pill row that says where the words go and how. Composition lives here — vim, slash
/// completion, drafts, attachments, the model and effort choice — and execution goes out through
/// closures the conversation owner wires, so this view never touches a socket.
@MainActor
final class ComposerView: NSView {
    var onSubmitPrompt: ((String, ModelSelection?, String?, [PromptAttachment]) -> Void)?
    /// Whether what is in the box may go now, asked before anything leaves it (`maySteer(sending:_:)`).
    var maySteer: (_ words: String?, _ action: @escaping @MainActor () -> Void) -> Bool = { _, action in
        SteerGate.steer(action)
    }
    /// The words in the box moved.
    var onWordsChanged: (() -> Void)?
    var onRunCommand: ((AgentCommand, String?, ModelSelection?, String?) -> Void)?
    var onCompactRequested: ((String) -> Void)?
    var onDesignRequested: ((String) -> Void)?
    /// `/delegate`, with the words after it as the goal: the pane hands the task to its machine's
    /// dispatcher.
    var onDelegateRequested: ((String) -> Void)?
    var onStop: (() -> Void)?
    var onCall: (() -> Void)?
    var onLane: ((QuickAskLane) -> Void)?
    /// ↑ from an empty box: the pane takes its last waiting message back for rewriting, and says
    /// whether it did — the key belongs to the text view otherwise.
    var onTakeBackQueued: (() -> Bool)?
    /// A send that emptied the box while its letters were commands: the box lets go of the keyboard, so
    /// the next key is a command too.
    var onLetGo: (() -> Void)?
    /// Esc with nothing left for vim to leave: the keyboard goes back to the app.
    var onLeave: (() -> Void)?
    /// Whether the pane is holding a waiting message open in this box.
    var isEditingQueued: (() -> Bool)?
    var onToast: ((String) -> Void)?
    /// A toast that answers a control turned in quick steps — the wheel, a preset chord — where
    /// each step's sentence replaces the last rather than queueing behind it.
    var onDialToast: ((String) -> Void)?
    /// The attachments-in-waiting changed — the status band counts them.
    var onAttachmentsChanged: (() -> Void)?
    /// A model picked on another machine, move confirmed: the hub opens a new chat there.
    var onMoveToServer: ((String, CarryPlan?) -> Void)?
    /// A master picked in the chooser: the hub starts a task there, carrying this conversation.
    var onHandToMaster: ((MasterRow) -> Void)?

    let completion = CompletionPopover()
    /// The `@` list, a sibling of the slash list hung in the same place.
    let mention = PeerMentionPopover()
    let peerLines = PeerLinesView()
    /// The `@` word the list answers, while it shows.
    var mentionRange: NSRange?
    /// The chips a send carried, held for the pane to take with the words.
    var outgoingPeers: [PeerChip] = []
    /// The `@` list's models, made off the main thread so a keystroke only reads them.
    var heldPeerCandidates: [PeerCandidate]?
    /// The person's other chats as the `@` list and a paste take them, made beside the models.
    var heldLinkableChats: [PeerCandidate] = []
    /// Every chat this Mac lists, with who is working where a server said so.
    var listedChats: @Sendable () -> [SessionEntry] = { SessionListCache.live ?? SessionListCache.load() }
    /// Where the `@` being typed starts, so its opening is noticed once.
    var peerMentionStart: Int?
    /// How many files the lead's tree has changed and not committed, for the carry line.
    var peerUncommitted: (() -> Int)?
    private(set) lazy var dictation = MacDictationController(host: self)

    var attachmentCount: Int { attachments.count }
    var availableCommands: [AgentCommand] {
        CommandCatalogStore.forComposer(
            commands, supportsDesign: supportsDesign, supportsDelegate: supportsDelegate)
    }

    var serverID: String? { entry?.profileID }

    /// Whether a design board could be read back at all. The brief is only worth spending a turn on
    /// where this server hands files over — otherwise the mocks would be written somewhere no
    /// client could ever open them.
    var supportsDesign: Bool { backend?.capabilities.supportsFileBrowsing == true }

    /// A chat whose machine is known by name can hand a task to that machine's dispatcher.
    var supportsDelegate: Bool {
        entry.map { !$0.host.isEmpty && $0.profileID != DeviceChat.profileID } ?? false
            && backend?.capabilities.watchesOnly != true
    }

    /// A turn that runs in a terminal nobody here can stop.
    private var canStop: Bool { running && backend?.capabilities.watchesOnly != true }

    let editor = PromptEditor(placeholder: Localized.text("Message… (/ for commands)"))
    let sendButton = NSButton()
    let chips = AttachmentChips()
    let pills = PillsRow()
    var vim: VimEngine { editor.vim }

    var entry: SessionEntry?
    var backend: (any CodingAgentBackend)?
    var lastState: ConversationState?
    private(set) var running = false
    /// Carries a level picked while the agent works to the turn under way.
    lazy var runningEffort = RunningEffort.Courier(
        send: { [weak self] level in
            guard let self else { throw CancellationError() }
            return try await self.sendRunningEffort(level)
        })
    var predictionDesk = ComposerPredictionDesk()
    var predictionTask: Task<Void, Never>?
    /// The pill row as it was last handed over, so a streamed state that repeats it is dropped
    /// before it reaches the views.
    var pillReading: PillReading?
    /// The answer's model and level as the composer last read them: the two readings of the state
    /// that move the pill, kept so the rest of a turn's frames cost a comparison.
    var pillObservedModel: String?
    var pillObservedEffort: String?
    /// The text this composer last handed the draft store. Two panes can hold the same chat, and
    /// so the same scope, over two independent text views — only the one whose box has moved since
    /// it last recorded has anything left to say about that draft.
    var lastRecordedDraft = ""
    var attachments: [PendingAttachment] = []
    var pastes: [FoldedPaste] = []
    var pastedImageCount = 0
    /// Opens a fold waiting beside the box in the reader, where it can be put back as words.
    var onReadPaste: ((FoldedPaste) -> Void)?
    /// The conversation this chat was carried from, waiting to ride in its first message. It is
    /// the chat's own — kept on the shelf by the chat, so a switch to another and back finds it —
    /// and goes when the message is sent or the person says to start fresh.
    var carry: ConversationBrief? {
        didSet {
            guard carry != oldValue else { return }
            if let entry {
                CarryShelf.hold(carry, profileID: entry.profileID, sessionID: entry.session.id)
            }
            chips.set(attachments, carry: carry, pastes: pastes)
        }
    }
    var models: [ModelInfo] = []
    /// The server's catalog as this composer last heard it, for surfaces that read a model's
    /// limits rather than pick one.
    var catalog: [ModelInfo] { models }
    var commands: [AgentCommand] = []
    /// Whether the last ask for this server's models failed rather than came back empty. Saying a
    /// server lists no models is a claim about that server, and a timeout is not that claim.
    var modelsByProfile: [String: [ModelInfo]] = [:]
    var reachableByProfile: [String: Bool] = [:]
    var commandsBySession: [String: [AgentCommand]] = [:]
    var chosenModel: ModelSelection?
    var chosenEffort: String?
    var modelFollow = ModelFollow()
    var modelSheet: ModelChooserSheet?
    var dialPopover: ModelDialPopover?
    /// When the dial last closed. A transient popover closes on the mouse-down that lands on its
    /// own pill, and the pill's action then arrives on the mouse-up — so a press meant to close
    /// the dial would reopen it, and the moment of the close is what tells the two apart.
    var dialClosedAt: Date?
    var partyPopover: PartyPopover?
    /// The party made for this pane, kept from one opening to the next.
    var keptParty: PartyPopover?
    var readying: Task<Void, Never>?
    /// Whether this is the pane a hand would press in next: the one with the focus has its pickers
    /// standing ready, and any other has them made as the pointer comes onto its pill.
    var keepsPickersReady = false {
        didSet { if keepsPickersReady, !oldValue { readyPickers() } }
    }
    var makeRoomPopover: PartyPopover?
    var partyClosedAt: Date?
    var catalogWatch: Task<Void, Never>?

    /// What a prompt sent outside the text box should travel with — the same model and effort
    /// the next Enter in this composer would use.
    var promptChoice: (model: ModelSelection?, effort: String?) {
        (chosenModel, ModelEffort.surviving(chosenEffort, options: effortOptions()))
    }
    var pickedModel: ModelSelection? { chosenModel }
    /// The model a send from here would run on, with the door it runs through — the pick, else
    /// the transcript's own record, else the session's, resolved against the catalog before the
    /// door is given up. Every quota reading bills against this.
    var activeSelection: ModelSelection? {
        ActiveModel.selection(
            picked: chosenModel, messages: lastState?.messages ?? [], session: entry?.session,
            catalog: models)
    }
    /// Where a carry brief from this chat says it came from: the session, the model and effort
    /// it is actually running, and the machine's name.
    var carryOrigin: ConversationBrief.Origin {
        guard let entry else { return .empty }
        return ConversationBrief.Origin(
            session: entry.session, selection: activeSelection, effort: displayedEffort(),
            machine: entry.profileName)
    }
    /// The model or effort in the composer changed by a pick rather than by the transcript.
    var onModelChanged: (() -> Void)?
    /// The effort a send from this composer would carry, surviving what the model actually offers.
    var activeEffort: String? { ModelEffort.surviving(chosenEffort, options: effortOptions()) }
    /// The level the dial shows right now, and the levels the model it shows takes: what the
    /// brain's heads wear for a turn whose own messages recorded no effort, so a head and the
    /// pill never say two things.
    var shownEffort: String? { displayedEffort() }
    var shownEffortOptions: [String] { effortOptions() }
    /// The used-up windows on this server's account, for marking a model spent where it is picked.
    var quotasForModels: (() -> [UsageQuota])?

    var completionMatches: [SlashMatch] = []
    var completionCursor = 0
    /// Opens the browsable catalog — the chat owner owns the window chrome.
    var onBrowseCommands: (() -> Void)?
    /// Opens the line that finds a command, or anything the app does, by its name.
    var onCommandLine: (([PillsRow.MenuRow], NSView) -> Void)?
    private var ultracodeInFlight = false

    /// Whether the powers are visibly on. The transcript reads it too: while the aura burns around
    /// the prompt box, the stream cascade leads with the same rainbow rather than the accent, so
    /// ultracode is legible in the writing and not only in the chrome.
    var auraActive: Bool {
        editor.auraActive(effort: chosenEffort, inFlight: ultracodeInFlight)
    }

    /// The hub hears the flip so the presence orb wears the same rainbow the moment the word is
    /// typed — a 10-second listing poll is no clock for a power turning on under the caret.
    var onAuraChanged: (() -> Void)?
    private var auraWasActive = false
    func refreshAura() {
        let active = auraActive
        editor.wearAura(PowerTier.read(effort: displayedEffort(), summoned: active))
        if active != auraWasActive {
            auraWasActive = active
            onAuraChanged?()
        }
    }

    static var sendOnReturn: Bool { PromptEditor.sendOnReturn }

    init() {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        configureEditor()
        configureLayout()
        wirePills()
        registerForDraggedTypes([.fileURL, .png, .tiff])
        setAccessibilityRole(.group)
        setAccessibilityLabel(editor.placeholder)
        updateVimUI()
        followSteering()
        NotificationCenter.default.addObserver(
            self, selector: #selector(appDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(appResignedActive),
            name: NSApplication.willResignActiveNotification, object: nil)
    }

    /// Redraws what the steering gate decides here when Pro or the week changes: the lock beside Send and the
    /// sentence in the empty box.
    private func followSteering() {
        refreshSteering()
        NotificationCenter.default.addObserver(
            self, selector: #selector(refreshSteering), name: ProAccess.didChange, object: nil)
    }

    /// The lock on Send and the sentence in the empty box: that watching is free on a copy whose sending is part of Pro,
    /// the end of its Pro week while that runs, otherwise the ordinary prompt.
    @objc func refreshSteering() {
        let gated = SteerGate.showsLock
        let locked = gated && holdsWords
        sendButton.image =
            locked ? NSImage(systemSymbolName: SendFace.locked.symbol, accessibilityDescription: nil) : nil
        sendButton.imagePosition = locked ? .imageLeading : .noImage
        sendButton.setAccessibilityLabel(locked ? SendFace.locked.spoken : nil)
        if gated {
            editor.placeholder = ProSteering.lockedHint
        } else if let used = ProAccess.shared.proWeekDaysUsed {
            editor.placeholder = ProWeek.progressText(used: used)
        } else if let asked = entry?.session.askedBy {
            editor.placeholder = PeerReading.seenBy(asked)
        } else if entry?.profileID == DeviceChat.profileID {
            editor.placeholder = DeviceChatWords.message
        } else {
            editor.placeholder = Localized.text("Message… (/ for commands)")
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var promptEditor: PromptEditor { editor }
    var editorHasFocus: Bool { editor.hasFocus }
    var onFocusChanged: ((Bool) -> Void)? {
        get { editor.onFocusChanged }
        set { editor.onFocusChanged = newValue }
    }
    var editorIsComposing: Bool { editor.isComposing }

    var completionVisible: Bool { completion.isShowing }

    func takeFocus() {
        editor.focus()
    }

    /// Settings changed underneath a live composer: a vim toggle must move the caret, the badge
    /// and the border to the truth right now — leaving normal mode when the engine is switched
    /// off, so no draft ends up where letters do not type — and a new height ceiling re-measures
    /// the field.
    func applyPreferences() {
        editor.applyPreferences()
        pills.restyle()
        updateVimUI()
        if keepsPickersReady { readyPickers() }
    }

    /// Half-typed prompts follow their conversation, not the window: switching chats stashes
    /// what was in the composer and restores whatever was stashed for the chat being opened —
    /// along with that chat's own model choice, effort, commands and attachments-in-waiting.
    func prepare(for entry: SessionEntry, backend: any CodingAgentBackend) {
        dictation.stopKeepingShown()
        stashDraft()
        resetPrediction()
        self.entry = entry
        self.backend = backend
        lastState = nil
        running = false
        pillObservedModel = nil
        pillObservedEffort = nil
        attachments = []
        pastes = []
        pastedImageCount = 0
        carry = CarryShelf.brief(profileID: entry.profileID, sessionID: entry.session.id)
        syncChips()
        let key = Self.preferenceKey(entry)
        chosenModel = ModelPreferenceStore.initialModel(
            sessionKey: key, contextID: entry.profileID, sessionModel: entry.session.model,
            sessionModelProviderID: entry.session.modelProviderID)
        chosenEffort = EffortPreferenceStore.initialEffort(
            sessionKey: key, contextID: entry.profileID,
            sessionEffort: entry.session.reasoningEffort)
        ultracodeInFlight = false
        refreshAura()
        models = modelsByProfile[entry.profileID] ?? []
        commands = commandsBySession[entry.session.id] ?? []
        completion.hasProject = entry.session.directory != nil
        dismissCompletion()
        sendButton.title = Localized.text("Send")
        pills.setStopShown(false)
        restoreDraft(for: entry)
        refreshSteering()
        refreshPills()
        loadSessionExtras(entry: entry, backend: backend)
    }

    /// Send means Queue, and Stop is there, for as long as a turn runs that this pane can stop.
    private func refreshTurnPresses() {
        sendButton.title = canStop ? Localized.text("Queue") : Localized.text("Send")
        pills.setStopShown(canStop)
    }

    /// The same chat, served now where it was only read: what the server offers is asked for, and what
    /// is in the box stays as it is.
    func takeServer(_ entry: SessionEntry, backend: any CodingAgentBackend) {
        self.entry = entry
        self.backend = backend
        refreshTurnPresses()
        refreshSteering()
        refreshPills()
        loadSessionExtras(entry: entry, backend: backend)
    }

    /// The listing says something new about this chat — the name a server gave it, or the model
    /// and level a turn from another machine ran. This device's own pick still wins, but the
    /// fallback behind it is the listing's, so a chat driven elsewhere keeps one face here.
    func adopt(_ entry: SessionEntry) {
        self.entry = entry
        let key = Self.preferenceKey(entry)
        chosenModel = ModelPreferenceStore.initialModel(
            sessionKey: key, contextID: entry.profileID, sessionModel: entry.session.model,
            sessionModelProviderID: entry.session.modelProviderID)
        chosenEffort = EffortPreferenceStore.initialEffort(
            sessionKey: key, contextID: entry.profileID,
            sessionEffort: entry.session.reasoningEffort)
        refreshPills()
        refreshAura()
    }

    /// Every state the stream delivers, echoed here so the pills can tell the truth the
    /// transcript already knows: which model actually answered last, and whether a turn is
    /// running — which is when Send means Queue and Stop appears at all. A state is delivered per
    /// token, and only the running flag, the answer's model and its level can move anything the
    /// row draws, so anything else is a comparison and no refresh.
    func noteState(_ state: ConversationState) {
        lastState = state
        followNewestTurn()
        let wasRunning = running
        running = state.status == .running || state.compaction?.isRunning == true
        if wasRunning, !running { runningEffort.turnEnded() }
        if running != wasRunning {
            refreshTurnPresses()
        }
        let model = observedModelID()
        let effort = observedEffort()
        if running != wasRunning || model != pillObservedModel || effort != pillObservedEffort {
            pillObservedModel = model
            pillObservedEffort = effort
            refreshPills()
        }
        if ultracodeInFlight, !running, state.hasLoadedTranscript {
            ultracodeInFlight = false
            refreshAura()
        }
        if Ultracode.turnInvoked(state), !ultracodeInFlight {
            ultracodeInFlight = true
            refreshAura()
        }
        refreshPrediction()
    }

    var predictionBoxEmpty: Bool {
        !holdsWords && attachments.isEmpty && !dictation.isOpen && isEditingQueued?() != true
    }

    func refreshPrediction() {
        guard !ComposerPrediction.isMuted else { return }
        guard let entry else { return }
        let sessionID = entry.session.id
        predictionDesk.show(session: sessionID)
        guard NSApp.isActive, window != nil, !isHidden else {
            cancelPredictionTask()
            predictionDesk.cancelAsk()
            return
        }
        guard let state = lastState, let turn = ComposerPrediction.settledTurn(in: state) else {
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
            predictionTask = Task { @MainActor [weak self] in
                let raw = try? await backend.composerPrediction(sessionID: session)
                guard !Task.isCancelled, let self, self.entry?.session.id == session else { return }
                _ = self.predictionDesk.receive(raw, assistant: turn.assistant, token: token)
                self.editor.showSuggestion(self.predictionDesk.suggestion)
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
        fill(with: words)
        editor.restartVim()
        updateVimUI()
        takeFocus()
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

    func predictionResignedActive() {
        cancelPredictionTask()
        predictionDesk.cancelAsk()
    }

    private func cancelPredictionTask() {
        predictionTask?.cancel()
        predictionTask = nil
    }

    @objc func appDidBecomeActive() {
        refreshPrediction()
    }

    @objc func appResignedActive() {
        predictionResignedActive()
    }

    /// Emptying the box is how a message being rewritten is taken back, so a send with nothing in
    /// it is a real action while one is open, and nothing at all otherwise.
    private func hasSomethingToSend(text: String, attachments: [PendingAttachment]) -> Bool {
        !text.isEmpty || !attachments.isEmpty || isEditingQueued?() == true
    }

    /// The send path: trim, keep nothing the draft store would resurrect, let a typed slash
    /// command go where the palette would send it, and only then hand the prompt out. The
    /// attachments ride only with a real prompt — a slash command consumes none of them.
    func sendNow() {
        let text = composedText
        let commandText = PasteFold.inline(peerWords, pastes: pastes)
        let outgoing = attachments
        guard hasSomethingToSend(text: text, attachments: outgoing), peersAllowSend(),
            maySteer(draftText, { [weak self] in self?.sendNow() })
        else {
            outgoingPeers = []
            return
        }
        clearPredictionForSend()
        if !pastes.isEmpty {
            pastes = []
            syncChips()
        }
        setEditorText("", caretAtEnd: true)
        editor.settleAfterSend(duration: SendMotion.duration, curve: SendMotion.curve)
        if let draftScope { DraftStore.clear(draftScope) }
        editor.restartVim()
        updateVimUI()
        dismissCompletion()
        if isEditingQueued?() != true, handleSlashCommand(commandText) {
            outgoingPeers = []
            return
        }
        let words = carry?.wrapped(with: text) ?? text
        attachments = []
        carry = nil
        syncChips()
        let effort = ModelEffort.surviving(chosenEffort, options: effortOptions())
        if Ultracode.invokes(text) || effort == Ultracode.effortLevel {
            ultracodeInFlight = true
        }
        refreshAura()
        onSubmitPrompt?(words, chosenModel, effort, outgoing.map(\.prompt))
    }

    /// What is in the box, for a caller deciding whether a key means something else.
    var currentText: String { editor.text }

    /// What the box would send: the words, then each fold beside them as its block.
    var composedText: String {
        PasteFold.wrap(peerWords.trimmingCharacters(in: .whitespacesAndNewlines), pastes: pastes)
    }

    /// What the box would send, where that is words and nothing else.
    var plainMessage: String? {
        attachments.isEmpty && carry == nil && editorChips.isEmpty ? composedText : nil
    }

    /// What the box is kept as between visits: the keystrokes, then each fold as its block.
    var draftText: String { PeerMark.keep(peerWords, pastes: pastes, chips: editorChips) }

    /// Whether anything is waiting to be sent: typed words, or a fold beside an empty box.
    var holdsWords: Bool {
        !pastes.isEmpty || !editor.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Puts a message's text in the box: its words where they are typed, each fold it carried back
    /// beside it as a chip, and a brief it rode with as the carry chip, never their tags.
    func fill(with text: String) {
        var text = text
        if let carried = CarryMark.split(text) {
            text = carried.rest
            if carry == nil {
                carry = ConversationBrief(
                    source: carried.reading.source, body: carried.reading.brief,
                    kept: carried.reading.kept, total: carried.reading.total,
                    pictures: carried.reading.pictures)
            }
        }
        openKept(text)
    }

    func takeBackQueued() -> Bool { onTakeBackQueued?() ?? false }

    /// Takes a waiting message into the box to be rewritten. Refuses while something is half
    /// typed: a rewrite may not throw away a sentence somebody is in the middle of.
    func adoptForEditing(_ send: QueuedSend) -> Bool {
        guard !holdsWords else { return false }
        fill(with: send.text)
        editor.focus()
        attachments = send.attachments.map(PendingAttachment.init)
        syncChips()
        return true
    }

    /// Words handed to the composer from the transcript — the one action a turn that said
    /// nothing offers — sent the ordinary way. Anything half-typed keeps the box: a retry may
    /// not throw away a sentence somebody is in the middle of.
    ///
    /// - Parameter guests: the models the words were spoken to, which hear them again.
    func sendAgain(_ words: String, to guests: [ChatSpeaker] = []) -> Bool {
        guard !holdsWords else { return false }
        if guests.isEmpty {
            fill(with: words)
        } else {
            let servers = peerCatalogs()
            openKept(PeerMark.draft(words, chips: guests.map { PeerChip(guest: $0, servers: servers) }))
        }
        sendNow()
        return true
    }

    func insertText(_ text: String) {
        editor.insertAtCaret(text)
        takeFocus()
    }

    /// What an undone message offers the box: its own words, ready to edit, but never over a
    /// sentence somebody is already in the middle of. Returns whether it landed, so a caller can
    /// remember exactly what it put there.
    @discardableResult
    func fillIfEmpty(_ text: String) -> Bool {
        guard !holdsWords else { return false }
        fill(with: text)
        return true
    }

    /// Takes back words this composer offered, but only if they are still exactly what was put
    /// there: a person who kept typing after the offer landed keeps every word they added. The
    /// offer is compared as the box keeps it, folds and all.
    func clearIfUnchanged(from text: String) {
        guard draftText == text else { return }
        if !pastes.isEmpty {
            pastes = []
            syncChips()
        }
        setEditorText("", caretAtEnd: true)
    }

    /// The completion panel is a sibling of the composer rather than a child — it hangs above the
    /// prompt box in the transcript's own container — so hiding the composer would otherwise leave
    /// a list of slash commands floating over a pane with nothing to type into.
    override func viewDidHide() {
        super.viewDidHide()
        dismissCompletion()
        dismissMention()
    }

    func openCommandPalette() {
        guard !isHidden else { return }
        onCommandLine?(commandMenuRows(), pills.commandAnchor)
    }

    func openAttachMenu() {
        guard !isHidden else { return }
        pills.popUpAttachMenu()
    }

    /// Which conversation the words in the box belong to. A draft follows its chat rather than the
    /// pane it was typed in, and the same session id on two servers is two different chats.
    var draftScope: DraftScope? {
        entry.map { DraftScope.chat(profileID: $0.profileID, sessionID: $0.session.id) }
    }

    /// Writes what is in the box out now rather than on the store's next quiet moment: this is
    /// called where the composer is about to stop being asked — a chat switch, a closing pane, a
    /// quit — and the coalescing window is longer than any of them. Every keystroke already
    /// records, so there is a draft to contribute only when this box has moved since; a pane
    /// sitting on text another pane has since edited leaves the newer draft alone and merely
    /// puts it on disk.
    func stashDraft() {
        let text = draftText
        if let draftScope, text != lastRecordedDraft {
            DraftStore.record(text, for: draftScope)
            lastRecordedDraft = text
        }
        DraftStore.flush()
    }

    /// A closing pane stops asking its server for models. The watch retries for as long as the
    /// server is down, so a pane closed on an unreachable machine would otherwise keep knocking
    /// every thirty seconds for the rest of the session.
    func stopWatching() {
        catalogWatch?.cancel()
        catalogWatch = nil
        resetPrediction()
    }

    /// The pane's word on whether the call's control is drawn, and how.
    func setCallEntry(_ entry: CallEntry?) {
        pills.setCall(entry)
    }

    /// A pane hidden from the reader stops the pill's rainbow and the aura's laps.
    func setParked(_ parked: Bool) {
        pills.setParked(parked)
        editor.setAuraParked(parked)
    }

    func moveCompletion(by delta: Int) {
        let count = completionMatches.count
        guard count > 0 else { return }
        completionCursor = ((completionCursor + delta) % count + count) % count
        completion.renderCompletion(
            .naming(matches: completionMatches), cursor: completionCursor)
    }

    func acceptCompletion() {
        if let command = completion.selectedCommand {
            accept(command)
            return
        }
        acceptCompletion(at: completionCursor)
    }

    func dismissCompletion() {
        completionMatches = []
        completionCursor = 0
        completion.hide()
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        abilities.attachments ? .copy : []
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        abilities.attachments ? .copy : []
    }

    /// Dropping files on the prompt box attaches them, which is how a file gets from Finder into
    /// a conversation without a dialog in between; an image dragged out of another app arrives
    /// as a pasted picture.
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard abilities.attachments else { return false }
        let pasteboard = sender.draggingPasteboard
        if let urls = pasteboard.readObjects(
            forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
            !urls.isEmpty
        {
            attach(paths: urls.map(\.path))
            return true
        }
        return PasteboardPicture.read(from: pasteboard) { [weak self] in self?.takePicture($0) }
    }
}

/// The conversations new chats were carried from, held by the chat they will ride in. A chat is
/// opened in a pane that shows another chat's composer a moment later and again on every switch,
/// so the brief waits here rather than on a composer, and leaves when it is sent or put aside.
@MainActor
enum CarryShelf {
    private static var held: [String: ConversationBrief] = [:]

    private static func key(_ profileID: String, _ sessionID: String) -> String {
        "\(profileID)/\(sessionID)"
    }

    static func hold(_ brief: ConversationBrief?, profileID: String, sessionID: String) {
        held[key(profileID, sessionID)] = brief
    }

    static func brief(profileID: String, sessionID: String) -> ConversationBrief? {
        held[key(profileID, sessionID)]
    }
}

extension ComposerView: MacDictationHost {
    var dictationEditor: PromptEditor { editor }

    var dictationSendControl: NSView { sendButton }

    var dictationKey: String { "pane-\(ObjectIdentifier(self).hashValue)" }

    var dictationChord: String? { Self.dictationChordWords }

    /// The keys the microphone answers to now, as they are written.
    static var dictationChordWords: String? { KeyLayer.shared.keyWords(for: "composer.dictate") }

    /// The words this chat knows, read from the tail of what it holds when the microphone opens.
    func dictationVocabulary() -> DictationVocabulary {
        let project = entry?.session.directory.map { ($0 as NSString).lastPathComponent }
        return DictationVocabulary.read(
            messages: lastState?.messages ?? [], project: project, commands: commands.map(\.name),
            models: [chosenModel?.modelID].compactMap { $0 })
    }

    func dictationSend() { sendNow() }
}
