/// Where a capability's reason and limits are told. The switch has no `default` on purpose: a
/// capability nobody can place is one nobody has said what it is for.
extension AppCapability {
    public var guideArea: FeatureArea {
        switch self {
        case .deviceChat:
            .deviceChat
        case .journal:
            .journal
        case .sessionSections, .homeBoard, .sessionRowStatus, .activityIconography, .backgroundWork,
            .backgroundStop, .pendingWork, .stopTurnFromList, .sessionPinning, .unreadTracking, .markAllRead, .savedChats,
            .savedChatSync, .sessionMarks, .archivedChats, .deleteSession, .bulkSelection, .bulkRangeSelection,
            .bulkSplit, .splitTabs, .renameSession, .forkSession, .listFilter, .listFacets, .listViews,
            .listRowDensity, .chatLookOffer, .chatCalendar, .listSpoken, .autoOpenLastSession, .chatTrail, .liveListUpdates,
            .rowContextActions, .rowSnippet, .rowAgentFace, .chatHeaderFace, .chatHeaderFaceMenu,
            .rowQuotedAnswer, .rowFacets, .modelIdentityTint, .projectBoard, .chatNudges, .chatDensity,
            .newChat, .newChatDefaults, .newChatFailure, .newChatPathCompletion, .serverFolderBrowser,
            .newChatArrival:
            .chats
        case .markdownRendering, .tableRendering, .transcriptLinks, .syntaxHighlighting, .streamingGrowth,
            .streamCascade, .toolRows, .toolDiffs, .compactActivity, .imageParts, .mediaByPath, .models3D,
            .imageViewer, .pictureFlight, .pictureActions, .latestPictures, .pictureFeed, .pictureStory, .viewerFilmstrip, .webPictures,
            .promptFold, .subagentCards, .workflowCard, .taskBoard, .compactionSeam, .chapters, .failureSurface,
            .answerlessTurn, .interruptedTurn, .transcriptNotes, .providerRetry, .conversationRevert,
            .authBanner, .followBottom, .readingRoom, .transcriptFind, .userEcho, .freshCanvas, .linkEmbeds,
            .designBoards, .responseStats, .statusBand, .contextWindow, .toasts, .auroraStream, .goalControl:
            .reading
        case .permissionCards, .questionCells, .pullRequestReview:
            .approvals
        case .neuralTrace, .ironwitInShort, .ironwitPanels, .receipts, .inShortOnDevice:
            .ironwit
        case .cleanMode:
            .clean
        case .transcriptSearch, .shippedSearch, .shippedOnDevice, .systemSearch:
            .search
        case .localChats:
            .localChats
        case .sendWhenBack, .vimComposer, .slashCompletion, .slashDispatch, .commandCatalog, .attachments, .videoMessages,
            .handedFromOtherApps, .foldedPaste, .composerRoom, .draftInk, .fileMention, .sendFace, .draftVerbs,
            .promptRecall, .composerPrediction, .composerDoors, .composerBar, .peerMentions, .peerRuns, .chatGuests, .chatLinks, .drafts, .sendQueue,
            .sharedQueue, .queuedEffort, .stopTurn, .autoResume:
            .composer
        case .modelEffortPicker, .modelEffortDial, .effortCostPrices, .modelPresets, .unifiedModelChooser,
            .modelEffortDisplay, .modelCapabilitySurfacing, .modelParty, .partyHold, .modelRoutes,
            .chooserInspector, .chooserBriefing, .modelNews, .modelNewsAlert, .modelIntel, .partySpoken,
            .modelSeam, .carryChat, .runningEffort, .effortKeys, .ultracodeSwitch:
            .models
        case .yourModel, .yourModelSetup, .agentsLocalWords:
            .yourModel
        case .quickAsk, .quickAskClipboard, .quickAskActions, .quickAskParty, .quickAskScreen,
            .quickAskTerminal, .summonAnywhere, .spokenAsk:
            .quickAsk
        case .voiceCall, .dictation, .dictationServer:
            .voice
        case .machineSchedules, .quickAskLater:
            .schedules
        case .serverManagement, .tailnetDiscovery, .connectDiagnosis, .reachHelp, .serverAccess, .firstRunPlan,
            .firstRunOneCommand, .pairingLink, .pairingScan, .computerCall, .setupReminder, .serverSignIn, .machinePermissions,
            .machineCores,
            .machineAgents, .oneServerMove, .movingDay, .firstRunSetup, .emptyWelcome, .addAnotherMachine,
            .tailscaleReadiness, .setupChecklist, .serverCapabilities, .serverRestart, .serverRestartAll:
            .machines
        case .updateCenter, .serverSelfUpdate, .serverAutoUpdate:
            .updates
        case .fileBrowser, .fileDownloads, .documentReader, .gitState:
            .files
        case .terminalPane, .splitFromTerminal:
            .terminal
        case .masters:
            .masters
        case .delegateBoard, .delegateComposer, .delegateRun, .delegateApproval, .delegateProGate,
            .delegateClassDefaults, .delegateNextSteps, .delegateSetup, .delegateNotices, .delegateReview,
            .delegateHandoff, .delegateRehearsal:
            .delegate
        case .colosseum, .colosseumPassage, .colosseumGlimpse, .colosseumStyle, .hunt, .raid, .raidSound, .agentPeek,
            .presenceOrb:
            .colosseum
        case .activityNotifications, .noticeRules, .chatMute, .deskQuiet, .missedActivity, .liveActivity,
            .turnEndWhileAway:
            .notifications
        case .usageWidgets:
            .widgets
        case .usageGauges, .quotaExhaustion, .quotaScoping, .usagePanel, .liveMeters, .usageAnalytics,
            .deepseekBalance, .ollamaCloudUsage, .openRouterBalance, .sessionSpend, .range,
            .localCurrency, .quotaUnit:
            .usage
        case .carMode:
            .carMode
        case .livePreview, .previewLenses, .previewTouch:
            .livePreview
        case .firstPicture, .cloudPictures, .imageGenSlot, .deviceImageGen, .imageLane, .imageLibrary, .studioGallery, .imagePromptHelper, .imageLivePreview, .imageQueue,
            .imageNotices, .renderOutside, .photoMarkup, .studioSheet, .studioErrands, .videoForge, .forgeEntry,
            .forgeSetup, .mediaReadiness, .forgeHistory, .videoLane,
            .videoPromptHelper, .videoLivePreview, .videoFirstFrame, .videoSound, .videoEstimate, .videoLight:
            .studio
        case .listBesideConversation, .sidebarEdge, .narrowWindowSidebar, .splitPanes, .newPaneChooser,
            .chatDragToPane, .clickToActivate, .paneDensity, .paneArrangements, .paneOverflow, .paneResizeByKey,
            .paneRearrange, .safeRestore, .flightRecorder, .resourceGuard, .videoSlot, .watchDirectory,
            .watchAccounts, .browserSlot:
            .panes
        case .keyboardShortcuts, .shortcutCheatsheet, .shortcutEditor, .keyLetters, .keysOnControls,
            .keyContinuations, .commandLine, .keyboardOnly, .controller, .twoThumbReach:
            .keyboard
        case .pointerFeedback, .uiScale, .typeRamp, .themePicker, .modelIcons, .themeScenery, .welcomeLook, .welcomeAvatars,
            .settingsSurface, .hapticFeedback, .powerLevels, .effortTransformation, .effortShift,
            .transformationSounds, .ultracodeAura:
            .look
        case .homeQuickActions, .phoneHandoff, .siriChats:
            .systemDoors
        case .demoMode:
            .demo
        case .proUnlock, .proInvitation, .proWeek, .proSteering, .proPlans, .midgarPortal:
            .pro
        case .usageCounts, .bugBoard, .reviewPrompt, .rateAndShare, .betaMark, .featureGuide:
            .feedback
        case .gameCenter, .worldClock:
            .extras
        }
    }
}
