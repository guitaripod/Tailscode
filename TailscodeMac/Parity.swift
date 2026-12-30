import TailscodeCore

/// The Mac's answer to every capability in `CapabilityRegistry`. The switch is exhaustive on
/// purpose: a capability added to the registry refuses to compile this client until someone
/// decides what the Mac does about it. One case per line, no `default` — `scripts/parity.sh`
/// parses this file and greps every anchor against `TailscodeMac/`.
///
/// This client ships two ways, so it answers twice. `declared(for:)` is always compiled whole and
/// states both truths side by side; `evidence(for:)` is the one this copy happens to be. The `#if`
/// deciding which copy is running lives in exactly one place in this file — put one inside a case
/// body and the manifest would state only the half that was compiled, which is precisely the half
/// no reader of the file, and no static reader of the matrix, could ever see.
enum ParityManifest {
    static let client = ParityClient.mac

    #if TAILSCODE_MAS
        static let distribution = ParityDistribution.appStore
    #else
        static let distribution = ParityDistribution.direct
    #endif

    static func evidence(for capability: AppCapability) -> ParityEvidence {
        declared(for: capability).resolved(for: distribution)
    }

    static func declared(for capability: AppCapability) -> ParityEvidence {
        switch capability {
        case .transcriptNotes: return .implemented("noteLine")
        case .providerRetry: return .implemented("providerRetry")
        case .conversationRevert: return .implemented("revertBanner")
        case .sessionSections: return .implemented("groupIntoListSections")
        case .homeBoard: return .gap("the sidebar already draws the same sections through groupIntoSections, but nothing on this desk writes the sentence or holds a band to HomeBandLimits: the Mac has no Home place beside its chat list, so the board is the sidebar. HomeStatus and ChatRowNews are Core, and the port is a header line over the sidebar and a news line in its rows")
        case .sessionRowStatus: return .implemented("observedPresence")
        case .activityIconography: return .implemented("ActivityBadgeView")
        case .backgroundWork: return .implemented("inBackground")
        case .backgroundStop: return .implemented("stopBackgroundWork")
        case .pendingWork: return .implemented("HourglassView")
        case .stopTurnFromList: return .gap("the phone has it first; the chat's own stop control is the way to end a turn here until the row menu offers it")
        case .sessionPinning: return .implemented("menuTogglePinned")
        case .unreadTracking: return .implemented("model.columnMark")
        case .markAllRead: return .gap("the sidebar reads every chat it is asked to, but only through Select All and Mark as read: no single command sweeps the unread chats and the notices together. ReadSweep decides what it reads and SessionSeenStore.markSeen takes the whole list, both Core; the port is one menu command over them")
        case .savedChats: return .implemented("SavedChatStore")
        case .savedChatSync: return .implemented("SessionMarkSync")
        case .sessionMarks: return .implemented("SessionMarks")
        case .archivedChats: return .implemented("ArchivedChatStore")
        case .pullRequestReview: return .implemented("menuOpenPullRequest")
        case .deleteSession: return .implemented("deleteSession")
        case .bulkSelection: return .implemented("SidebarBulkBar")
        case .bulkRangeSelection: return .implemented("rangeSelect")
        case .bulkSplit: return .implemented("openMarkedSplit")
        case .splitTabs: return .implemented("goToSplitMember")
        case .renameSession: return .implemented("renameSession")
        case .forkSession: return .implemented("forkSession")
        case .transcriptSearch: return .implemented("runTranscriptSearch")
        case .shippedSearch: return .implemented("runShippedSearch")
        case .systemSearch: return .implemented("CommitSpotlight")
        case .listFilter: return .implemented("ChatListNarrowing.apply")
        case .listFacets: return .implemented("toggleFilterPanel")
        case .listViews: return .implemented("pressView")
        case .listRowDensity: return .implemented("chatListPane")
        case .chatCalendar: return .implemented("SidebarCalendarPanel")
        case .listSpoken: return .implemented("spokenFacts")
        case .autoOpenLastSession: return .implemented("lastSession")
        case .chatTrail: return .implemented("takesTrailButton")
        case .liveListUpdates: return .implemented("SessionListStreaming")
        case .rowContextActions: return .implemented("rowMenu")
        case .rowSnippet: return .implemented("ChatRowNews.reading")
        case .rowAgentFace: return .implemented("AgentFaceView(size: .list)")
        case .chatHeaderFace: return .implemented("wearHeaderFace")
        case .chatHeaderFaceMenu: return .implemented("headerFace.menu")
        case .rowQuotedAnswer: return .implemented("ChatRowInk.newsLines(said.voice")
        case .rowFacets: return .implemented("detailText")
        case .modelIdentityTint: return .implemented("chipText")
        case .usageGauges: return .implemented("usageFooter")
        case .quotaExhaustion: return .implemented("quotaNotice")
        case .quotaScoping: return .implemented("quotasForModels")
        case .markdownRendering: return .implemented("MacMarkdown")
        case .tableRendering: return .implemented("MacTableView")
        case .transcriptLinks: return .implemented("extractBareLinks")
        case .syntaxHighlighting: return .implemented("RowKit.code")
        case .streamingGrowth: return .implemented("applyRows")
        case .streamCascade: return .implemented("CascadePainter")
        case .toolRows: return .implemented("ToolRowView")
        case .toolDiffs: return .implemented("ToolDiff")
        case .compactActivity: return .implemented("ToolRowView.makeRun")
        case .imageParts: return .implemented("ImageStore")
        case .mediaByPath: return .implemented("InlineVideoStage")
        case .models3D: return .implemented("Model3DRowView")
        case .imageViewer: return .implemented("MediaViewer")
        case .pictureFlight: return .implemented("FlightPictureView")
        case .pictureActions: return .implemented("PictureDesk.menu")
        case .latestPictures: return .implemented("TurnPictures.read")
        case .pictureFeed: return .implemented("PictureFeedSheet")
        case .pictureStory: return .implemented("PictureStoryPageView")
        case .viewerFilmstrip: return .implemented("ViewerStrip")
        case .webPictures: return .implemented("WebPicture.rowKey")
        case .promptFold: return .implemented("PromptFold.read")
        case .subagentCards: return .implemented("SubagentRowView")
        case .workflowCard: return .implemented("WorkflowCardView")
        case .taskBoard: return .implemented("TaskBoardView")
        case .questionCells: return .implemented("PendingCards")
        case .compactionSeam: return .implemented("Compaction")
        case .permissionCards: return .implemented("PendingCards")
        case .failureSurface: return .implemented("StatusBandView")
        case .answerlessTurn: return .implemented("answerless")
        case .interruptedTurn: return .implemented("interruptedTurn")
        case .authBanner: return .implemented("authBanner")
        case .followBottom: return .implemented("jumpChip")
        case .readingRoom: return .notApplicable("a Mac window is as tall as the person drags it and is scrolled by a pointer that reaches for the toolbar and the box mid-read; chrome that slides away under a trackpad is a phone's answer to a screen that cannot grow")
        case .transcriptFind: return .implemented("FindBar")
        case .userEcho: return .implemented("PendingSendRowView")
        case .sendWhenBack: return .implemented("armSendWait")
        case .freshCanvas: return .implemented("riseFreshCanvas")
        case .chooserBriefing: return .implemented("BriefingPanelViewController")
        case .delegateBoard: return .implemented("DelegateWindowController")
        case .delegateComposer: return .implemented("DelegateComposerSheet")
        case .delegateRun: return .implemented("DelegateRunView")
        case .delegateApproval: return .implemented("respondToApproval")
        case .betaMark: return .implemented("BetaBadge")
        case .delegateClassDefaults: return .implemented("renderLegend")
        case .delegateNextSteps: return .implemented("perform(_ kind: DelegateRunAction.Kind")
        case .delegateSetup: return .implemented("copySetupCommand")
        case .delegateNotices: return .implemented("watchNotices")
        case .delegateReview: return .implemented("DelegateApplyCheck.cautions")
        case .delegateHandoff: return .implemented("DelegateHandoff(")
        case .delegateRehearsal: return .implemented("rebuildRehearsal(")
        case .delegateProGate:
            return .varies(
                direct: .notApplicable("a build somebody installed themselves sells nothing, so the dispatcher's window simply opens"),
                appStore: .implemented("MacDelegateGate"),
                because: "delegation is the door Pro is sold through, and only the store copy has a receipt to sell")
        case .vimComposer: return .implemented("VimEngine")
        case .slashCompletion: return .implemented("renderCompletion")
        case .slashDispatch: return .implemented("SlashDispatch.decide")
        case .commandCatalog: return .implemented("CommandCatalogWindow")
        case .attachments: return .implemented("AttachmentIntake")
        case .videoMessages: return .implemented("ClipChip")
        case .handedFromOtherApps:
            return .gap("files dropped on the Dock icon, Open With and a Share menu extension are not built for the Mac yet; a file reaches a chat by dragging it onto the composer")
        case .foldedPaste: return .implemented("PasteChipView")
        case .composerRoom: return .notApplicable("a desk's box already grows to as many lines as the person set, up to twenty, beside a transcript that keeps its own room; the handle exists because a phone's box has six")
        case .draftInk: return .gap("the box draws every word in one ink: a command, a file's path, backticked code and the power word are not told apart while they are written")
        case .fileMention: return .gap("an @ is only a letter here; nothing lists the project's files or completes a path in the composer")
        case .sendFace: return .partial("sendButton.title = canStop", missing: "the button says Send or Queue beside a Stop of its own, but while a waiting message is open for rewriting it does not say that a press saves the rewrite or takes the message back")
        case .draftVerbs: return .notApplicable("a desk has the backtick and the quote mark under a finger; the verbs exist because a touch keyboard keeps them three keys deep")
        case .promptRecall: return .gap("the up arrow in an empty box takes back only a message that is still waiting; the last prompt sent is not offered back")
        case .composerPrediction: return .implemented("acceptPrediction")
        case .composerBar: return .gap("the phone has it first: this desk's band over the box is one line of text segments, not pills that can be moved, so ComposerBar has nothing to stand on here yet; the same verbs are in the menus and on keys")
        case .composerDoors: return .notApplicable("the slash and the @ are one keystroke on a desk's keyboard; the keys exist because a touch keyboard hides both")
        case .peerMentions: return .implemented("PeerMentionPopover")
        case .peerRuns: return .implemented("PeerCardView")
        case .chatGuests: return .implemented("ChatVoiceView")
        case .chatLinks: return .implemented("pasteLinksChat")
        case .chatNudges: return .implemented("ChatNudgeRun.send")
        case .drafts: return .implemented("DraftStore")
        case .sendQueue: return .implemented("editQueued")
        case .sharedQueue: return .implemented("resumeQueue")
        case .queuedEffort: return .implemented("QueuedLevelChip")
        case .modelEffortPicker: return .implemented("PillsRow")
        case .modelEffortDial: return .implemented("ModelDialPopover")
        case .effortCostPrices: return .implemented("EffortCostTipAlert")
        case .modelPresets: return .implemented("ModelPresetCycle.step")
        case .unifiedModelChooser: return .implemented("MachineChip")
        case .modelEffortDisplay: return .implemented("ModelBadge")
        case .modelCapabilitySurfacing: return .implemented("dropUnsendableAttachments")
        case .modelParty: return .implemented("PartyPopover")
        case .partyHold: return .partial("routesMenu", missing: "a recent model is put in the party from its own menu, not dragged onto a slot, and the model's id is copied from the chooser's pane, not from the card's menu")
        case .modelRoutes: return .implemented("routesMenu")
        case .chooserInspector: return .implemented("ModelInspectorPane")
        case .modelNews: return .implemented("PartyNewsView")
        case .modelIntel: return .implemented("ModelIntelBoardController")
        case .modelNewsAlert: return .implemented("raiseModelNews")
        case .partySpoken: return .gap("macOS has App Intents too, but TailscodeMac declares no App Shortcuts yet; a PartySlotEntity over the same ModelParty would serve it")
        case .colosseum: return .implemented("ColosseumWindowController")
        case .colosseumPassage: return .implemented("ColosseumDoor")
        case .colosseumGlimpse: return .gap("the sidebar's card says in words what the agents do and opens the Colosseum; ColosseumMetalView already draws a small window on the Mac, and no place in the window holds one yet")
        case .colosseumStyle: return .implemented("ColosseumStylePane")
        case .hunt: return .implemented("ColosseumRoom")
        case .raid: return .implemented("RaidLedger")
        case .raidSound: return .implemented("RaidSoundRows")
        case .agentPeek: return .implemented("AgentPeekViewController")
        case .agentsLocalWords: return .gap("The rules word every line here; a model of the person's own rewording the few they cannot read is Linux's so far")
        case .yourModel: return .implemented("YourModelPane")
        case .modelSeam: return .implemented("FlatNoteLineView")
        case .chapters: return .implemented("ChaptersPanelViewController")
        case .carryChat: return .implemented("CarryShelf")
        case .responseStats: return .implemented("responseStats")
        case .cleanMode: return .implemented("CleanPane")
        case .ultracodeAura: return .implemented("ComposerAura")
        case .effortTransformation: return .implemented("TransformationStage")
        case .newChatArrival: return .implemented("up.begins")
        case .effortShift: return .implemented("Power.current.shift")
        case .effortKeys: return .notApplicable("a Mac is typed on with keys of its own, so there is no keyboard on its screen to put the levels on; the pill, its rail, the wheel and the chords choose one from the same hand")
        case .powerLevels: return .implemented("PowerPane")
        case .runningEffort: return .implemented("sendRunningEffort")
        case .transformationSounds: return .implemented("MacAuraSpeaker")
        case .stopTurn: return .implemented("cancelCurrentTurn")
        case .statusBand: return .implemented("StatusBandView")
        case .usagePanel: return .implemented("UsagePanel")
        case .liveMeters: return .implemented("MeterSurface")
        case .usageAnalytics: return .implemented("ShareCardPanel")
        case .deepseekBalance:
            return .varies(
                direct: .partial(
                    "DeepSeekBalance",
                    missing:
                        "The key is held in the same Keychain the profiles use, the fetch is local and throttled, and the balance is drawn as money — no bar, no invented cap — in the sidebar strip, the quota panel and the settings row. What it does not yet reach is the model chooser's walls: those read the quota list MainWindowController.collectQuotas gathers from the servers, which no DeepSeek reading is folded into, so an empty balance greys no DeepSeek row."),
                appStore: .notApplicable("a copy from the App Store takes no key bought from an AI provider (App Review 3.1.1)"),
                because: "ProviderKeys.areTaken is false inside the sandbox, so the store copy neither asks for the key nor reads one")
        case .ollamaCloudUsage:
            return .varies(
                direct: .partial(
                    "OllamaUsage",
                    missing:
                        "The key is held in the same Keychain the profiles use, the fetch is local and throttled, and the plan's session and weekly windows are drawn as ordinary gauges — with the plan's cost, no invented reset — in the sidebar strip, the quota panel and the settings row. What it does not yet reach is the model chooser's walls: those read the quota list MainWindowController.collectQuotas gathers, which the Ollama reading is folded into only at the usage surfaces, not into the chooser's own copy."),
                appStore: .notApplicable("a copy from the App Store takes no key bought from an AI provider (App Review 3.1.1)"),
                because: "ProviderKeys.areTaken is false inside the sandbox, so the store copy neither asks for the key nor reads one")
        case .openRouterBalance: return .implemented("collectQuotas")
        case .sessionSpend: return .implemented("SpendPanelViewController")
        case .contextWindow: return .implemented("RangePanelViewController")
        case .range: return .implemented("RangePanelViewController")
        case .toasts: return .implemented("ToastPresenter")
        case .serverManagement: return .implemented("ServersWindow")
        case .tailnetDiscovery:
            return .varies(
                direct: .implemented("DiscoveryPanel"),
                appStore: .implemented("MacTailnetList"),
                because:
                    "The scan is the tailnet asked for its own peers. The direct build runs the Tailscale command line. A container may neither spawn that binary nor reach the socket behind it, so the store copy asks Tailscale's API with a token — the phone's road — and keeps the machines last seen when the token is missing or refused.")
        case .connectDiagnosis: return .implemented("MacConnectFix")
        case .reachHelp: return .implemented("deskHint")
        case .serverAccess: return .implemented("ServerAccessReading")
        case .firstRunPlan: return .implemented("FirstRunFlow")
        case .firstRunOneCommand: return .implemented("FirstRunAgentMarks")
        case .pairingLink: return .implemented("ConnectLink")
        case .pairingScan: return .notApplicable("a Mac has no camera to point at a terminal, so the code the install prints is read where a Mac can read it: the link beside it is pasted into the setup window, offered from the clipboard when it is already there, or opened (tailscode:// is registered for both builds)")
        case .serverSignIn: return .implemented("SignInSheet")
        case .machinePermissions: return .implemented("MachinePermissionsView")
        case .machineCores: return .implemented("MachineCoresView")
        case .serverSelfUpdate: return .implemented("UpdatePress")
        case .serverRestart: return .implemented("restartTapped")
        case .serverRestartAll: return .implemented("restartEverything")
        case .machineAgents: return .implemented("MachineAgentsSection")
        case .oneServerMove: return .implemented("MachineNewsView")
        case .movingDay: return .implemented("MovingDaySheet")
        case .machineSchedules: return .implemented("ScheduledWindow")
        case .masters: return .implemented("MastersWindow")
        case .serverAutoUpdate: return .implemented("renderAutomation")
        case .newChat: return .implemented("NewChatSheet")
        case .newChatPathCompletion: return .implemented("NewChatSheet")
        case .serverFolderBrowser: return .implemented("FolderBrowserSheet")
        case .newChatDefaults: return .implemented("chooseModelFromCatalog")
        case .newChatFailure: return .implemented("NewChatStatusView")
        case .keyboardShortcuts:
            return .varies(
                direct: .implemented("ShortcutSet"),
                appStore: .implemented(
                    "keepShortcutsWhereTheContainerCanReachThem"),
                because:
                    "Every key resolves through the same registry either way, but the file they are rebound in is not the same file: ~/.config/tailscode is outside the container, so the store copy keeps keybindings.json in the Application Support folder it does hold, and reveals it in Finder rather than opening it in whatever a person edits text with — a door the container does not have.")
        case .shortcutCheatsheet: return .implemented("KeySheetPanel")
        case .shortcutEditor: return .implemented("ShortcutCaptureSheet")
        case .keyLetters: return .implemented("KeyHints(")
        case .keysOnControls: return .implemented("showCaps")
        case .keyContinuations: return .implemented("KeyCardView")
        case .commandLine: return .implemented("KeySheetPanel")
        case .keyboardOnly: return .implemented("KeyWalk")
        case .gitState:
            return .varies(
                direct: .implemented("GitPanelViewController"),
                appStore: .partial(
                    "GitPanelViewController", missing: "a tailscode-server conversation reads its repository exactly as it always did, over GET /git; an opencode one does not, because that road runs git on this Mac through LocalGit.Shell and a container may not spawn it — so on those chats the chip and the panel go quiet, which the git doctrine already reads as this server cannot say rather than as a clean tree"),
                because:
                    "The Kit is a package and cannot be told which copy of the app it was linked into, so the local shell is compiled either way; inside the sandbox it simply comes back with nothing, which is the one degradation this surface was written to survive.")
        case .controller: return .implemented("PadDriver")
        case .fileDownloads:
            return .gap(
                "a file named in a chat is saved to Downloads or shared from its menu in one go, with no size said first, no progress and nothing to pause; the rules, the pieces and the words are Core's and wait for a desk to carry them")
        case .fileBrowser:
            return .notApplicable(
                "the inspector is gone: a tree of the server's files beside a conversation is a second way to say something the composer already says better with @, and nobody reached for it on either desk")
        case .terminalPane: return .implemented("TerminalPane")
        case .splitFromTerminal: return .implemented("splitAtTerminal")
        case .listBesideConversation: return .implemented("NSSplitViewItem(sidebarWithViewController")
        case .sidebarEdge: return .notApplicable("AppKit's sidebar is the system's leading column; the trailing system pane is an inspector with different glass, collapse and toolbar behavior, so a Mac window has no sidebar edge to choose")
        case .twoThumbReach: return .notApplicable("a Mac is not held in the hands; the pointer reaches every edge of a window alike")
        case .narrowWindowSidebar: return .notApplicable("a Mac window keeps its sidebar at every width it can be made")
        case .paneDensity: return .implemented("GlanceTileView")
        case .paneArrangements: return .implemented("PaneMenu")
        case .paneOverflow: return .implemented("OverflowStripView")
        case .paneResizeByKey: return .implemented("moveDivider")
        case .paneRearrange: return .implemented("receivePaneDrop")
        case .safeRestore: return .implemented("RestoreBannerView")
        case .flightRecorder: return .implemented("FlightWriter")
        case .resourceGuard: return .partial("MemoryPressure", missing: "macOS has no cgroups; the governor, memory-pressure response and the critical-level banner are the whole mechanism")
        case .splitPanes: return .implemented("TileHost")
        case .videoSlot:
            return .varies(
                direct: .implemented("VideoSlotView"),
                appStore: .notApplicable(
                    "the slot type is not compiled at all, so no pane can become one and a layout snapshot that held a stream restores an empty pane — though the pane chooser still draws Core's Watch something… row, which in this copy opens nothing and owes a hide"),
                because:
                    "Playing a page means resolving it to a stream with yt-dlp first, another program on this Mac the container has no way to reach, so the store copy cannot get as far as the frames AVKit would draw.")
        case .watchDirectory:
            return .varies(
                direct: .implemented("WatchBoardView"),
                appStore: .gap(
                    "the board is not compiled, and the one part of it that lived outside a slot — the chooser row's summary of who is live — is never fetched here, so that row is left saying what it always said"),
                because:
                    "The board only ever appears inside an empty video slot, so it went out with the slot it lives in. Its own sources are plain requests a container is free to make, which is what makes this work owed rather than work refused.")
        case .watchAccounts:
            return .varies(
                direct: .implemented("WatchSignInSheet"),
                appStore: .gap(
                    "the sheet is not compiled and the settings section that states each site as a fact is absent, so there is nowhere in this copy to sign in, to sign out, or to read that an account is held"),
                because:
                    "Nothing in the device flow needs a subprocess — it is a request, a short code confirmed in the person's own browser, and the Keychain — so signing in left with the board it feeds rather than with anything the sandbox forbids.")
        case .browserSlot:
            return .varies(
                direct: .implemented("WebSlotView"),
                appStore: .notApplicable(
                    "no chooser row offers a page, no layout restores one, and there is no other way in, so nobody can open a browser in this copy; the slot's code is still compiled into it and nothing calls it"),
                because:
                    "WebTarget takes any address, a bare host, or words to look up, which is the whole of what the age rating means by unrestricted web access — and the person who asked for this build says he has never opened a page in a pane on either desktop. A feature nobody uses is not worth re-rating a shared record over, so the store copy simply does not have one.")
        case .imageGenSlot:
            return .partial(
                "DrawSlotView",
                missing:
                    "A pane becomes a draw slot from the chooser's Make an image row and is the Studio's Image lane at pane size — the same stage, dock and shelf strip over a studio of its own — and the layout snapshot restores that the pane was one and which machine it painted on. What the snapshot does not carry is the words last typed there, because the draw record it shares with the other desks is the machine's address alone.")
        case .deviceImageGen: return .gap("the device engine ships on iPhone and iPad first; a Mac paints through a machine's ComfyUI")
        case .livePreview: return .implemented("PreviewSlotView")
        case .previewLenses: return .gap("the Mac pane draws the picture and its chips only; the Compare, Inspect, Quality, Matrix and Rewind lenses are not built here yet")
        case .previewTouch: return .gap("the Mac pane shows the picture but does not send the host a touch, a scroll or a key yet; the host and PreviewTouchReading in Core already support it")
        case .imageLane:
            return .partial(
                "StudioWindowController",
                missing:
                    "The lane is on the composer's switch exactly when a machine that can paint is known, arrives and leaves with the door without a restart, wears the machine's own line, and opens the Studio on the Image lane with the words typed in the box as the brief — the Studio is a sheet that rises inside the window over the conversation, and closing it never stops a render. What the Mac does not draw is the lane as a standing mode of the box: its pills row is a row of doors, so there are no image chips under the composer and no Render send word, because the chips live on the Studio's dock where the picture is.")
        case .imageLibrary: return .implemented("ImageLibrary")
        case .studioGallery: return .gap("a window from 960 points wide has the shelf as a column of many rows beside the stage; under that it is a strip that only scrolls sideways, and nothing pulls it open")
        case .imagePromptHelper: return .implemented("StudioEnhanceControl")
        case .imageLivePreview: return .implemented("sketchLayer")
        case .imageQueue: return .implemented("openSeveral")
        case .imageNotices: return .implemented("MacStudioNotices")
        case .renderOutside: return .implemented("DockProgress")
        case .photoMarkup: return .gap("the Studio on the Mac has no pen of its own; a photo is marked up in Preview, or a sketch drawn on a nearby iPhone or iPad from the start slot's menu, before it is handed in")
        case .studioSheet: return .implemented("StudioSheetView")
        case .newPaneChooser: return .implemented("showChooser")
        case .chatDragToPane: return .implemented("onChatDropped")
        case .clickToActivate: return .implemented("pressLanded")
        case .pointerFeedback: return .implemented("PointerSweep")
        case .uiScale: return .implemented("TypeSettingsView")
        case .typeRamp: return .implemented("MacTheme.Ramp")
        case .themePicker: return .implemented("MacTheme.Chrome")
        case .modelIcons: return .implemented("AvatarsPane")
        case .themeScenery: return .implemented("SkyView")
        case .welcomeLook: return .implemented("WelcomeLookRow")
        case .welcomeAvatars: return .implemented("WelcomeAvatarTable")
        case .settingsSurface: return .implemented("PreferencesWindow")
        case .goalControl: return .implemented("setGoal")
        case .firstRunSetup:
            return .varies(
                direct: .implemented("FirstRunWindow"),
                appStore: .partial(
                    "FirstRunWindow", missing: "the half of the checklist that proves the typed address still runs whole — probeCandidates is a request and this copy has the network — and a tunnel that is up is read off the interface, so that step can tick. What it still cannot do is tell signed-out from not-installed, because those words live in the command line's JSON"),
                because:
                    "A checklist proves what it is allowed to run, and an address is a request while a machine's own tailnet presence is a program.")
        case .emptyWelcome: return .implemented("EmptyWelcomeView")
        case .localChats: return .implemented("showLocalChats")
        case .addAnotherMachine: return .implemented("FirstRunWindow")
        case .tailscaleReadiness:
            return .varies(
                direct: .implemented("TailnetRemedyView"),
                appStore: .partial(
                    "TailnetRemedyView", missing: "a tunnel that is up is read off the interface, so the step can tick; what this copy cannot tell is signed out from not installed, and the door it offers is the Tailscale app or the download page rather than tailscale up run where the person is already looking"),
                because:
                    "All four of the other states are read out of the command line's own JSON, which a container may not run, so the store copy has exactly the one state that was written for it and none of the ones that need a subprocess.")
        case .demoMode: return .implemented("enterDemoMode")
        case .activityNotifications: return .implemented("MacNotifier")
        case .noticeRules: return .implemented("MacNotifier.setRules")
        case .chatMute: return .implemented("MacNotifier.toggleMute")
        case .deskQuiet: return .implemented("MacDeskSense")
        case .hapticFeedback: return .partial("MacHaptics", missing: "the trackpad cannot compose: three canned patterns stand in for the recipes, so strength gates which beats survive but never how hard one lands, and a cue is felt only while a hand is on the trackpad")
        case .missedActivity: return .implemented("ActivityInbox.unsaid")
        case .liveActivity: return .notApplicable("ActivityKit is the iPhone's: a Mac app has no Lock Screen card or Dynamic Island to publish into, and a turn ending on this desk is said by the notifier and the status band")
        case .turnEndWhileAway:
            return .notApplicable(
                "a running Mac app is never suspended by the OS the way iOS suspends a backgrounded one — sandboxing (the App Store copy) narrows what the process may touch, not whether the process keeps running, so both copies keep their sockets and their event loop open and MacNotifier already says a turn ended the moment it does; only quitting stops that, and a quit process has nothing a background wait could wake, which is the same fact liveActivity answers and the reason .varies is not warranted here")
        case .usageWidgets:
            return .varies(
                direct: .partial(
                    "publishWidgetSnapshot", missing: "the snapshot is written to the shared container on every quota refresh and the widget draws WidgetGlance from it, but the theme mirror is never written on this desk — ThemeSelection.mirrorSuiteName is assigned only in the phone's own AppPreferences — so a Mac widget wears the fallback palette rather than the theme the app it opens is wearing"),
                appStore: .gap(
                    "this target carries no widget extension and no app group, so there is nothing outside the app to read at all: publishWidgetSnapshot compiles to a no-op and the quotas are readable only by opening the window"),
                because:
                    "A widget is a second bundle and a container both copies would have to share, and the store target ships neither yet. The missing theme mirror is the older debt of the two and belongs to both.")
        case .homeQuickActions: return .notApplicable("macOS has no Home screen to long-press; the Dock is the OS's own launcher, and the destinations the phone's quick actions reach are one click inside the app's window")
        case .presenceOrb: return .implemented("PresenceOrbView")
        case .auroraStream: return .gap("the iOS renderer takes its glyphs from the text system's own drawing, out of a TextKit 1 layout manager, and the Mac sets its prose in RowKit.ProseLabel, a text field that keeps no layout manager of its own and offers no renderer choice; moving the Mac's prose onto text views comes first, and until then every answer on this desk is written by the settled renderer, which is the whole product's floor and loses no meaning")
        case .gameCenter:
            return .partial(
                "MacGameCenter",
                missing:
                    "the trophy case renders and reports through the same coordinator as iOS, but neither copy of this app can authenticate GKLocalPlayer: the dogfood build is ad-hoc signed without the com.apple.developer.game-center entitlement, and the store target leaves that entitlement deliberately out of the first submission; the surface states the unavailability instead of hiding")
        case .projectBoard: return .implemented("toggleProjectScope")
        case .quickAsk: return .implemented("QuickAskPanel")
        case .quickAskClipboard: return .implemented("copiedHeader")
        case .quickAskActions: return .implemented("QuickAskActionSheet")
        case .quickAskParty: return .implemented("mintParty")
        case .quickAskLater: return .implemented("askDueLater")
        case .quickAskTerminal: return .implemented("QuickAskTerminalDrawer")
        case .quickAskScreen:
            return .varies(
                direct: .implemented("MacScreenGrab"),
                appStore: .implemented("dragOurselves"),
                because:
                    "The direct build runs the system's screencapture tool. Its interactive drag registers a service the sandbox refuses, so the store copy photographs the displays with ScreenCaptureKit and draws the drag over the picture itself.")
        case .summonAnywhere: return .implemented("MacSummon")
        case .spokenAsk: return .gap("macOS has App Intents, Siri, Shortcuts and Vocal Shortcuts too, but TailscodeMac declares no App Shortcuts yet; QuickAskPanel would take a question the way the phone's Home box does")
        case .carMode: return .notApplicable("a Mac is not carried in a car or propped on a dashboard; the phone is the device on the road, and a CarPlay scene would come from the phone")
        case .updateCenter:
            return .varies(
                direct: .partial(
                    "UpdateWindowController", missing: "every server is asked, classified by Core and installed end to end through its own restart, and the app's own row reads the checkout it was built from — but nothing here installs the app itself: rebuilding the .app takes xcodegen and a multi-minute xcodebuild whose product is the very bundle the process is executing out of, so the row states that obstacle and hands over the exact build command instead, and Update everything covers the servers only"),
                appStore: .implemented("UpdateWindowController"),
                because:
                    "The whole of the debt on a self-built copy is that nothing here can replace the app. A copy the App Store installed is a copy the App Store replaces, so that job is not this window's to owe: the servers are handled identically, and the app's own row states what this copy is rather than a version it has no store record to check.")
        case .designBoards: return .implemented("DesignBoardWindowController")
        case .linkEmbeds: return .implemented("LinkRailLine")
        case .chatDensity: return .implemented("ChatLayout")
        case .neuralTrace: return .implemented("BrainRowView")
        case .ironwitInShort: return .implemented("AccountGistView")
        case .ironwitPanels: return .implemented("BrainPanelView")
        case .receipts: return .implemented("AccountWords.claims")
        case .inShortOnDevice: return .implemented("DeviceTeller")
        case .shippedOnDevice: return .implemented("DeviceTeller")
        case .yourModelSetup: return .implemented("YourModelSetupSheet")
        case .localCurrency: return .implemented("currencyChanged")
        case .quotaUnit: return .implemented("QuotaUnitRows")
        case .proInvitation:
            return .varies(
                direct: .notApplicable("the direct build is unlocked and sells nothing"),
                appStore: .implemented("ProInvitationCardView"),
                because: "only the store build has a receipt to sell")
        case .proSteering:
            return .varies(
                direct: .notApplicable("the direct build is unlocked and sells nothing, so steering is never gated"),
                appStore: .implemented("SteerGate"),
                because: "only the App Store build sells Pro")
        case .proPlans:
            return .varies(
                direct: .notApplicable("the direct build is unlocked and sells nothing, so it has no plan to show"),
                appStore: .implemented("addPlans"),
                because: "only the App Store build sells Pro")
        case .proWeek:
            return .varies(
                direct: .notApplicable("the direct build is unlocked and sells nothing, so it has no week to offer"),
                appStore: .implemented("makeRestingRow"),
                because: "the week is offered by the window that sells Pro, which only the store build has")
        case .proUnlock:
            return .varies(
                direct: .notApplicable(
                    "a build somebody installed themselves has no receipt and never will, so this copy sells nothing and gates nothing"),
                appStore: .implemented("ProAccess"),
                because:
                    "The unlock is a purchase, and a purchase is a receipt from the App Store — only one of the two Mac builds has any relationship with it. The store copy asks for the same product the phone does, so whoever holds Pro on the phone holds it here; the direct copy is simply open.")
        case .videoForge: return .implemented("VideoLane")
        case .forgeEntry: return .implemented("StudioMarkButton")
        case .studioErrands: return .implemented("StudioCourier")
        case .forgeSetup: return .implemented("ForgeSetupSheet")
        case .mediaReadiness: return .implemented("MediaSetupGate")
        case .firstPicture: return .implemented("FirstPictureView")
        case .cloudPictures:
            return .varies(
                direct: .notApplicable("a build somebody installed themselves has no store to buy pictures from and no Midgar ID to keep them, so its Studio paints on a computer of the person's own"),
                appStore: .implemented("CloudDesk"),
                because: "cloud pictures are counted and sold through the App Store, and only the store copy can do either")
        case .autoResume: return .implemented("armResume")
        case .forgeHistory: return .implemented("StudioClipShelf")
        case .videoLane: return .implemented("laneControl")
        case .videoPromptHelper: return .implemented("ForgeRewriteContext")
        case .videoLivePreview: return .implemented("StudioProgressLine")
        case .videoFirstFrame: return .implemented("fillStartMenu")
        case .videoSound: return .implemented("hear")
        case .videoEstimate: return .implemented("expecting")
        case .videoLight: return .implemented("ForgeRingView")
        case .voiceCall: return .implemented("CallStripView")
        case .dictation: return .implemented("MacDictationController")
        case .dictationServer: return .implemented("DictationEarsSheet")
        case .ultracodeSwitch: return .implemented("setEffort")
        case .dictationServer: return .implemented("DictationEarsSheet")
        case .setupChecklist: return .implemented("SetupChecklistViewController")
        case .serverCapabilities: return .implemented("SetupCapabilitiesView")
        case .reviewPrompt: return .implemented("MacReviewPrompt")
        case .featureGuide: return .implemented("MacGuide")
        case .deviceChat: return .implemented("DeviceStandingView")
        case .journal: return .implemented("JournalWindowController")
        case .siriChats: return .implemented("answerIntents")
        case .rateAndShare:
            return .varies(
                direct: .notApplicable("a copy the store never sold has no review to write; its Help menu still shares the listing and hands over the phone app"),
                appStore: .implemented("MacStoreDoors"),
                because: "the review form belongs to the copy the store sold, and Rate is held back from the one it never did")
        case .phoneHandoff: return .implemented("PhoneOfferCard")
        case .midgarPortal: return .implemented("MidgarEntryView")
        case .usageCounts:
            return .varies(
                direct: .notApplicable("a build somebody installed themselves configures no Midgar services, so it counts nothing and has nothing to switch off"),
                appStore: .implemented("openUsageCounts"),
                because: "only the store copy sends usage counts")
        case .bugBoard:
            return .varies(
                direct: .notApplicable("a build somebody installed themselves configures no Midgar services, so no answer could come back to it: it shows no card, and the Help menu opens the app's issues on GitHub"),
                appStore: .implemented("MidgarFeedbackView"),
                because: "the board answers to the Midgar ID that only the store copy has")
        case .worldClock: return .implemented("ClockChipView")
        }
    }
}

/// What a two-answer manifest can get wrong that the compiler cannot catch. A `varies` that says
/// why nothing, that hides another `varies` inside a half, or whose two halves are the same answer
/// is not two truths — it is one truth wearing the shape of two, which is worse than the single
/// answer it replaced, because a reader would stop looking for the difference.
enum MacParity {
    static func audit() -> [String] {
        var problems: [String] = []
        for capability in AppCapability.allCases {
            guard
                case .varies(let direct, let appStore, let because) =
                    ParityManifest.declared(for: capability)
            else { continue }
            let name = ".\(capability.rawValue)"
            if because.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                problems.append("\(name) varies but says nothing about why")
            }
            if !direct.isSingular {
                problems.append("\(name) nests a varies inside its direct half")
            }
            if !appStore.isSingular {
                problems.append("\(name) nests a varies inside its appStore half")
            }
            if signature(direct) == signature(appStore) {
                problems.append("\(name) varies into two answers that are the same answer")
            }
        }
        return problems
    }

    /// An answer flattened to the text a reader would compare, so two halves that differ only in
    /// how they were written still count as differing, and two that read identically do not.
    private static func signature(_ evidence: ParityEvidence) -> String {
        switch evidence {
        case .implemented(let anchor): return "implemented:\(anchor)"
        case .partial(let anchor, let missing): return "partial:\(anchor):\(missing)"
        case .gap(let reason): return "gap:\(reason)"
        case .notApplicable(let reason): return "notApplicable:\(reason)"
        case .varies(let direct, let appStore, let because):
            return "varies:\(signature(direct)):\(signature(appStore)):\(because)"
        }
    }
}
