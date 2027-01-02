#if DEBUG
    import AppKit
    import CoreSpotlight
    import Darwin
    import Foundation
    import TailscodeCore

    /// `TAILSCODE_DRIVE="2000:stall=4000;9000:level;12000:flight=8;13000:kill"` — the seatbelts'
    /// verbs on a timer from launch, in the same `delay:verb=argument` shape the Linux harness
    /// reads, so a run over ssh can prove a stall is recorded and shed without anyone at the Mac.
    ///
    /// - `stall=<ms>` blocks the main thread (the watchdog's record, then level 4 on resume)
    /// - `spin=<ms>` keeps the main thread busy instead, so the record says it was running
    /// - `pressure=<nominal|strained|critical|auto>` replaces what the kernel says
    /// - `shed=<0…4|auto>` pins the level
    /// - `level` prints the level and why; `flight[=n]` prints the newest records of the ring
    /// - `split=<n>` opens the first chats as one tiling (`mainstack=<n>` as main and stack);
    ///   `tile=<verb>[,args]` runs a canvas verb (zoom, next, promote, rotate, arrange, pin, park,
    ///   equal, wider, focus,n, size,w,h, sidebar); `tiles` prints the panes' faces; `restore` prints
    ///   what the safe restore holds; `resume=all|one` presses the banner's buttons
    /// - `sopen[=state]` raises the Studio; `skey=<cmd-return|esc|cmd-e|cmd-shift-e|cmd-shift-r|cmd-1|
    ///   cmd-2|cmd-s|cmd-w|cmd-n|left|right|space>` presses that key through the real event path into
    ///   the Studio's window; `sheet` prints the sheet's state, frame against Core's and layout
    ///   passes; `sheetat=<0…1>[,closing]` holds the sheet at that point of its motion for a picture;
    ///   `viewer[=pictures|loading|clip]` raises the media viewer on a demo set, `vtile=<n>` clicks the n-th
    ///   picture the transcript shows, `vopen` is the Video lane's Open full size, `vstate` prints the
    ///   viewer's state, depth, frame against Core's, scrim and page, `viewerat=<0…1>[,closing]` holds it
    ///   at that point of its motion, `viewerclose` presses its Done and `viewerscrim` sends a real press
    ///   beside its sheet; `skey` also takes `home|end|plus|minus|zero|one|cmd-c` for the viewer's keys
    ///   `media[=press|open]` presses the first named video's tile, or double-presses it, and prints
    ///   whether it is playing, where it stands and whether a frame is drawn;
    ///   `sheetclose` presses Done; `sheetscrim` sends a real press at a point of the scrim;
    ///   `sheetmenu` prints which menu items are enabled; `sstate` prints what the Studio is holding; `sanimate` presses Animate this
    ///   on the picture on the Image lane's stage; `smachineshot=<path>` writes the Video lane's
    ///   machine sheet to a PNG, since a popover is not part of the window's own picture; `sdemo=<state>` stages a Video lane state while the
    ///   Studio is up, so a render landing can be watched; `sfocus` gives the stage the keyboard, which is
    ///   where Space plays a clip and the arrows walk the shelf
    /// - `press=<title>`, `field=<n>:<text>`, `buttons`, `views=<type>` and `windows=<folder>` are a person's hands
    ///   and eyes on the front window or sheet (`WindowHands`); `setupat=<host>,<host>` opens the model setup
    ///   looking on those hosts alone, for the pages a person's own machines never lead to
    /// - `settingspage=power` then `power=<move>` works the Power page as a hand would: `send`, `hear`,
    ///   `pick:max`, `style:<id>`, `lists:off`, `lists:1.6` (`PowerPane.drive`)
    /// - `keys=<text>`, `hints`, `caps`, `keyaudit`, `keystate` and `keysheet` work the app by its keys and say
    ///   what their layer made of it, and `snap=<path>` photographs a live run (`KeyDrive`)
    /// - `quit` quits the ordinary way; `kill` sends this process SIGKILL, the crash a ring must survive
    @MainActor
    enum DriveHooks {
        private static weak var main: MainWindowController?

        /// How many verbs of the script have not run yet, so a photograph taken from inside the
        /// process waits for the last of them instead of for a clock that a busy machine outruns.
        private(set) static var pending = 0

        static func install(
            main: MainWindowController?,
            script: String? = ProcessInfo.processInfo.environment["TAILSCODE_DRIVE"]
        ) {
            if let path = ProcessInfo.processInfo.environment["TAILSCODE_DRIVE_FILE"] {
                self.main = main
                watch(path)
            }
            guard let script else { return }
            self.main = main
            for step in script.split(separator: ";") {
                let parts = step.split(separator: ":", maxSplits: 1)
                guard parts.count == 2, let delay = Int(parts[0]) else { continue }
                let action = String(parts[1])
                pending += 1
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(delay)) {
                    MainThread.call {
                        perform(action, at: delay)
                        pending -= 1
                    }
                }
            }
        }

        /// The pane verbs as the menu bar lists them: each submenu of the View menu that Core's
        /// groups name, its items with the keys they wear and whether they are enabled now.
        private static func paneMenuReport() -> String {
            let names = Set(SplitMenu.groups.map(\.title))
            guard
                let view = NSApp.mainMenu?.items.first(where: { $0.submenu?.title == "View" })?
                    .submenu
            else { return "MENU no View menu" }
            view.update()
            let groups = view.items.compactMap { holder -> String? in
                guard let menu = holder.submenu, names.contains(menu.title) else { return nil }
                menu.update()
                let rows = menu.items.filter { !$0.isSeparatorItem }.map { item in
                    let text =
                        item.attributedTitle?.string.replacingOccurrences(of: "\t", with: " ")
                        ?? item.title
                    return "\(text)\(item.state == .on ? " *" : "")\(item.isEnabled ? "" : " (off)")"
                }
                return "\(menu.title): " + rows.joined(separator: " | ")
            }
            return "MENU " + groups.joined(separator: " || ")
        }

        private static func say(_ line: String) {
            FileHandle.standardOutput.write(Data((line + "\n").utf8))
        }

        private final class ReadSoFar: @unchecked Sendable {
            var value = 0
        }

        /// `TAILSCODE_DRIVE_FILE=<path>`: every line appended to the file runs as one verb the
        /// moment it is seen, the way the Linux harness steers the app it already has, so a walk
        /// through a flow is one launch rather than a launch per step.
        private static func watch(_ path: String) {
            let offset = ReadSoFar()
            offset.value = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
            Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true) { _ in
                MainThread.call {
                    guard let data = FileManager.default.contents(atPath: path), data.count > offset.value else { return }
                    let fresh = data.suffix(from: offset.value)
                    offset.value = data.count
                    for line in String(decoding: fresh, as: UTF8.self).split(separator: "\n") {
                        let action = line.trimmingCharacters(in: .whitespaces)
                        if !action.isEmpty { perform(action, at: 0) }
                    }
                }
            }
        }

        static func perform(_ action: String, at delay: Int) {
            say("DRIVE \(delay) \(action)")
            LiveKeys.settle()
            let pieces = action.split(separator: "=", maxSplits: 1)
            let verb = String(pieces.first ?? "")
            let argument = pieces.count > 1 ? String(pieces[1]) : ""
            let seatbelts = Seatbelts.shared
            switch verb {
            case "stall":
                Thread.sleep(forTimeInterval: Double(Int(argument) ?? 4000) / 1000)
            case "spin":
                let until = MachClock.now() + Double(Int(argument) ?? 4000) / 1000
                while MachClock.now() < until {}
            case "pressure":
                let named = HostPressure.allCases.first {
                    $0.code == argument || String(describing: $0) == argument
                }
                seatbelts.pressure.inject(named)
                seatbelts.sample()
            case "shed":
                seatbelts.force(Int(argument).flatMap(ShedLevel.init(rawValue:)))
            case "level":
                let reasons = seatbelts.decision?.reasons.map(\.code).joined(separator: ",") ?? ""
                say(
                    "LEVEL \(seatbelts.level.rawValue) \(seatbelts.level.code) reasons=\(reasons) "
                        + "cascade=\(MotionBudget.cascadeAllowed) animation=\(MotionBudget.animationAllowed)")
            case "flight":
                seatbelts.writer?.drain()
                let records = seatbelts.writer.map { FlightRing.read(url: $0.url, last: Int(argument) ?? 10) } ?? []
                say(FlightFormatter.format(records))
            case "split":
                main?.driveSplit(Int(argument) ?? 5)
            case "term":
                say(main?.driveTerminal(argument) ?? "TERM no window")
            case "chord":
                say(main?.driveChord(argument) ?? "CHORD no window")
            case "order":
                say(main?.splitPanes.driveOrder("ORDER") ?? "ORDER no window")
            case "geom":
                say(main?.splitPanes.driveGeometry() ?? "GEOM no window")
            case "divinfo":
                say(main?.splitPanes.driveDividers() ?? "DIVIDERS no window")
            case "divkey":
                let fields = argument.split(separator: ",").map(String.init)
                let index = Int(fields.first ?? "") ?? 0
                let word = fields.count > 1 ? fields[1] : "right"
                let key: DividerKey =
                    switch word {
                    case "left", "up": .back(large: false)
                    case "shift+left", "shift+up": .back(large: true)
                    case "right", "down": .forward(large: false)
                    case "shift+right", "shift+down": .forward(large: true)
                    case "home": .lowest
                    default: .highest
                    }
                let moved = main?.splitPanes.driveDivider(index, key: key) ?? false
                say("DIVKEY \(index) \(word) moved=\(moved)")
            case "menu":
                say(paneMenuReport())
            case "pdrag":
                let fields = argument.split(separator: ",").map(String.init)
                let target = Int(fields.first ?? "") ?? 0
                let u = Double(fields.count > 1 ? fields[1] : "0.5") ?? 0.5
                let v = Double(fields.count > 2 ? fields[2] : "0.5") ?? 0.5
                let source = Int(fields.count > 3 ? fields[3] : "0") ?? 0
                say(
                    main?.splitPanes.drivePaneHover(target: target, u: u, v: v, source: source)
                        ?? "PDRAG no window")
            case "pdrop":
                let fields = argument.split(separator: ",").map(String.init)
                let target = Int(fields.first ?? "") ?? 0
                let u = Double(fields.count > 1 ? fields[1] : "0.5") ?? 0.5
                let v = Double(fields.count > 2 ? fields[2] : "0.5") ?? 0.5
                let source = Int(fields.count > 3 ? fields[3] : "0") ?? 0
                say(
                    main?.splitPanes.drivePaneDrop(target: target, u: u, v: v, source: source)
                        ?? "PDROP no window")
            case "settingspage":
                main?.selectSettingsPage(named: argument)
            case "power":
                PowerPaneView.open?.drive(argument)
            case "sopen":
                main?.openSurface(named: argument.isEmpty ? "studio" : "studio:\(argument)")
            case "skey":
                say(StudioDrive.press(argument))
            case "sstate":
                say(StudioDrive.state())
            case "snotices":
                say("SNOTICES " + MacStudioNotices.shared.summary)
            case "stoolbar":
                say(StudioDrive.toolbar())
            case "sdemo":
                StudioVideoDemo.apply(argument)
            case "sfocus":
                if let window = StudioWindowController.shared.sheet?.host,
                    let stage = StudioWindowController.shared.activeLane?.stage
                {
                    window.makeFirstResponder(stage)
                }
            case "sheet":
                say(StudioDrive.sheet() + " mainWindowVisible=\(main?.window?.isVisible ?? false)")
            case "sheetat":
                let fields = argument.split(separator: ",").map(String.init)
                StudioDrive.hold(
                    at: Double(fields.first ?? "") ?? 0.5, closing: fields.dropFirst().first == "closing")
                say(StudioDrive.sheet())
            case "viewer":
                MediaViewerDemo.open(argument, in: main?.window)
            case "viewerat":
                let fields = argument.split(separator: ",").map(String.init)
                MediaViewer.shared.hold(at: Double(fields.first ?? "") ?? 0.5, closing: fields.dropFirst().first == "closing")
                say(StudioDrive.viewer())
            case "vstate":
                say(StudioDrive.viewer())
            case "media":
                say(main?.transcript.inlineVideo(argument) ?? "MEDIA no window")
            case "model3d":
                say(main?.transcript.driveModel(argument) ?? "MODEL3D no window")
            case "viewerclose":
                (MediaViewer.shared.surface?.toolbar.trailing.last as? NSButton)?.performClick(nil)
            case "viewerscrim":
                say(StudioDrive.pressViewerScrim())
            case "vopen":
                StudioWindowController.shared.video.openFullSize()
            case "vtile":
                main?.transcript.stageViewer(Int(argument) ?? 0)
            case "sheetclose":
                StudioWindowController.shared.sheet?.toolbar.done.performClick(nil)
            case "sheetscrim":
                say(StudioDrive.pressScrim())
            case "sactivate":
                NSApp.activate()
                main?.window?.makeKeyAndOrderFront(nil)
                say("SACTIVATE keyWindow=\(NSApp.keyWindow != nil)")
            case "sheetmenu":
                say(StudioDrive.menu())
            case "sanimate":
                let lane = StudioWindowController.shared.image
                if let exhibit = lane.studio.desk.exhibit { lane.animate(exhibit) }
            case "smachine":
                if let sheet = StudioWindowController.shared.sheet {
                    let lane = StudioWindowController.shared.activeLane
                    if let pictures = lane as? ImageLane {
                        pictures.presentComputer(from: sheet.toolbar.pill)
                    } else {
                        lane?.presentMachine(from: sheet.toolbar.pill)
                    }
                }
            case "sdraw":
                say(StudioDrive.draws(main))
            case "mainstack":
                main?.driveSplit(Int(argument) ?? 5, as: .mainStack)
            case "tile":
                main?.driveTile(argument)
            case "advance":
                main?.transcript.driveAdvance(every: Int(argument) ?? 600)
            case "tiles":
                say(main?.driveTilesReport() ?? "TILES no window")
            case "restore":
                say(main?.driveRestoreReport() ?? "RESTORE no window")
            case "resume":
                main?.driveResume(argument)
            case "stream":
                StreamDemo.start(main?.transcript, hz: Int(argument) ?? 20)
            case "streamidle":
                StreamDemo.start(main?.transcript, hz: Int(argument) ?? 20, idleAfter: 8)
            case "brain":
                say(BrainDrive.perform(argument, main: main))
            case "press":
                say(WindowHands.press(argument))
            case "field":
                say(WindowHands.field(argument))
            case "buttons":
                say(WindowHands.buttons())
            case "views":
                say(WindowHands.views(argument))
            case "windows":
                say(WindowHands.photograph(argument))
            case "setupat":
                YourModelSetupSheet.present(on: main?.window, lookingOnlyAt: argument.split(separator: ",").map(String.init))
                say("SETUPAT \(argument)")
            case "quit":
                NSApp.terminate(nil)
            case "kill":
                kill(getpid(), SIGKILL)
            case "mark":
                FrameWalk.shared.mark(argument.isEmpty ? "unnamed" : argument)
            case "scroll":
                let fields = argument.split(separator: ",").map(String.init)
                say(
                    WalkDrive.scroll(
                        fields.first ?? "transcript",
                        seconds: fields.count > 1 ? Double(fields[1]) ?? 8 : 8, main: main))
            case "resize":
                say(WalkDrive.resize(main, seconds: Double(argument) ?? 3))
            case "zoom":
                main?.window?.performZoom(nil)
                say("ZOOM")
            case "theme":
                say(WalkDrive.theme(argument))
            case "open":
                say(WalkDrive.open(argument, main: main))
            case "colosseum":
                say(main?.driveColosseum(argument) ?? "COLOSSEUM no window")
            case "closewindows":
                say(WalkDrive.closeSecondary())
            case "single":
                main?.unsplit(keeping: nil)
                say("SINGLE")
            case "cycle":
                say(WalkDrive.cycle(Int(argument) ?? 8, main: main))
            case "type":
                say(WalkDrive.type(argument, main: main))
            case "draftclear":
                main?.transcript.composer.fill(with: "")
                say("DRAFTCLEAR")
            case "find":
                main?.sidebar.driveFind(argument)
                say("FIND \(argument)")
            case "shipped":
                let state = ShippedDemo.State(rawValue: argument) ?? .plain
                main?.sidebar.stageShipped(state)
                say("SHIPPED \(state.rawValue) rows=\(main?.sidebar.shippedBoard?.rows.count ?? 0)")
            case "shippedflip":
                main?.sidebar.driveShippedFlip(Int(argument) ?? 12)
                say("SHIPPEDFLIP \(argument)")
            case "spotlightcheck":
                let word = argument.isEmpty ? "the" : argument
                Task { @MainActor in
                    _ = await ShippedDesk.shared.index(sources: ShippedSearch.Source.fleet())
                    CommitSpotlight.forget()
                    CommitSpotlight.tell()
                    try? await Task.sleep(for: .seconds(6))
                    CommitSpotlight.verify(word: word)
                }
                say("SPOTLIGHTCHECK \(word)")
            case "spotlightclear":
                CommitSpotlight.forget()
                CSSearchableIndex.default().deleteSearchableItems(
                    withDomainIdentifiers: [ShippedSpotlight.domain]) { _ in }
                say("SPOTLIGHTCLEAR")
            case "shippedaccept":
                main?.sidebar.acceptShippedOffer()
                say("SHIPPEDACCEPT")
            case "peek":
                let state = ShippedDemo.State(rawValue: argument) ?? .plain
                main?.sidebar.stagePeek(state)
                say("PEEK \(state.rawValue)")
            case "peektype":
                ShippedDesk.shared.place(ShippedDemo.index())
                main?.sidebar.driveType(argument)
                say("PEEKTYPE \(argument)")
            case "peeksay":
                let face = main?.sidebar.shippedLive.face
                let rows = face?.rows.prefix(3).map(\.commit.short).joined(separator: ",") ?? ""
                say(
                    "PEEKSAY shown=\(main?.sidebar.shippedPeek.isShown == true ? 1 : 0) query=\(face?.query ?? "") rows=\(rows) note=\(face?.note ?? "-") invites=\(face?.invites == true ? 1 : 0) asked=\(ShippedDesk.shared.requests) said=\(main?.sidebar.shippedPeek.said.joined(separator: " | ") ?? "")")
            case "shippedsay":
                say(main?.sidebar.shippedSaid ?? "SHIPPED nothing")
            default:
                guard !KeyDrive.run(verb, argument, main: main) else { return }
                say("DRIVE unknown verb \(verb)")
            }
        }
    }

    /// The Studio's keys, pressed the way a hand presses them: a real key event handed to the
    /// application, so it passes the Studio's key monitor and the menu bar exactly as typing would.
    @MainActor
    enum StudioDrive {
        private static let keys: [String: (code: UInt16, characters: String, flags: NSEvent.ModifierFlags)] = [
            "cmd-return": (36, "\r", [.command]),
            "esc": (53, "\u{1B}", []),
            "cmd-e": (14, "e", [.command]),
            "cmd-shift-e": (14, "E", [.command, .shift]),
            "cmd-shift-r": (15, "R", [.command, .shift]),
            "cmd-1": (18, "1", [.command]),
            "cmd-2": (19, "2", [.command]),
            "cmd-s": (1, "s", [.command]),
            "cmd-w": (13, "w", [.command]),
            "cmd-n": (45, "n", [.command]),
            "left": (123, "\u{F702}", [.function]),
            "right": (124, "\u{F703}", [.function]),
            "space": (49, " ", []),
            "home": (115, "\u{F729}", [.function]),
            "end": (119, "\u{F72B}", [.function]),
            "plus": (24, "+", [.shift]),
            "minus": (27, "-", []),
            "zero": (29, "0", []),
            "one": (18, "1", []),
            "cmd-c": (8, "c", [.command]),
        ]

        static func press(_ name: String) -> String {
            guard let window = StudioWindowController.shared.sheet?.host ?? NSApp.keyWindow ?? NSApp.mainWindow
                ?? NSApp.windows.first(where: { $0.windowController is MainWindowController }),
                let key = keys[name]
            else {
                return "SKEY \(name) no window or no such key"
            }
            guard
                let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: key.flags, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: key.characters,
                    charactersIgnoringModifiers: key.characters, isARepeat: false, keyCode: key.code)
            else { return "SKEY \(name) could not be made" }
            NSApp.sendEvent(event)
            return "SKEY \(name) sent"
        }

        /// Where the sheet's toolbar items stand, in the sheet's own coordinates, with the pill's words.
        static func toolbar() -> String {
            guard let toolbar = StudioWindowController.shared.sheet?.toolbar else { return "STOOLBAR no sheet" }
            toolbar.layoutSubtreeIfNeeded()
            let rows = [
                ("lane", toolbar.lanes as NSView), ("machine", toolbar.pill), ("queue", toolbar.queue),
                ("done", toolbar.done),
            ].map { name, view in
                String(
                    format: "%@ x=%.0f y=%.0f w=%.0f h=%.0f", name, view.frame.minX, view.frame.minY,
                    view.frame.width, view.frame.height)
            }
            let machine = StudioWindowController.shared.activeLane?.machine
            return "STOOLBAR sheet=\(Int(toolbar.frame.width))x\(Int(toolbar.frame.height)) " + rows.joined(separator: " | ")
                + " machine=[\(machine?.spoken ?? "-")] tone=\(String(describing: machine?.tone))"
        }

        /// The sheet as it stands: Core's state, the frame it has against the frame Core gives this
        /// window, the title-bar clearance, how present it is and how many layout passes the
        /// workspace has run — two reads with a motion between them show the motion lays nothing out.
        static func sheet() -> String {
            let controller = StudioWindowController.shared
            guard let sheet = controller.sheet, let host = sheet.host else {
                return "SHEET state=\(controller.state) not installed"
            }
            let expected = sheet.expectedFrame
            let actual = sheet.sheetFrame
            return String(
                format:
                    "SHEET state=%@ window=%.0fx%.0f titlebar=%.1f frame=(%.1f,%.1f %.1f×%.1f) core=(%.1f,%.1f %.1f×%.1f) "
                    + "presence=%.3f moving=%@ layoutPasses=%d keys=%@ folded=%@ conversationChords=%@",
                String(describing: controller.state), host.frame.width, host.frame.height,
                StudioSheetView.titlebarClearance(in: host), actual.minX, actual.minY, actual.width,
                actual.height, expected.x, expected.y, expected.width, expected.height, sheet.currentPresence,
                String(sheet.isMoving), sheet.workspace.layoutPasses, String(controller.isKey),
                String(sheet.workspace.folded), String(controller.state.conversationChordsEnabled))
        }

        /// Holds the sheet at `progress` of its motion with no animation, opening or closing, so a
        /// frame in the middle of the move can be photographed.
        static func hold(at progress: Double, closing: Bool) {
            let controller = StudioWindowController.shared
            if controller.state == .closed { controller.show() }
            controller.hold(at: progress, closing: closing)
        }

        /// A real left-button press, handed to the application at a point of the scrim above the sheet.
        static func pressScrim() -> String {
            guard let sheet = StudioWindowController.shared.sheet, let host = sheet.host,
                let point = sheet.scrimPointInWindow
            else { return "SSCRIM no sheet" }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard
                    let event = NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                else { return "SSCRIM could not be made" }
                NSApp.sendEvent(event)
            }
            return "SSCRIM pressed at \(Int(point.x)),\(Int(point.y)) state=\(StudioWindowController.shared.state)"
        }

        /// The viewer as it stands: Core's state, its depth, the frame it has against the frame Core gives
        /// this window at that depth, the part of the window its scrim darkens, the page and the zoom, and how
        /// many layout passes its content has run — two reads with a motion between them show the motion lays
        /// nothing out.
        static func viewer() -> String {
            let viewer = MediaViewer.shared
            let sheet = viewer.sheet
            guard let host = sheet.host else { return "SVIEWER state=\(viewer.state) not installed" }
            let expected = sheet.expectedFrame
            let actual = sheet.sheetFrame
            let dim = sheet.dimFrame
            var page = "-"
            if let gallery = viewer.surface as? PictureGalleryView {
                page =
                    "gallery \(gallery.pager.index + 1)/\(gallery.items.count) zoom=\(gallery.zoom.mode) "
                    + String(format: "magnification=%.3f", gallery.magnification) + " passes=\(gallery.layoutPasses)"
            } else if let clip = viewer.surface as? ClipPlayerView {
                page =
                    "clip playing=\(clip.isPlaying) controls=\(clip.hasControls) ready=\(clip.isReadyForDisplay) "
                    + "video=\(Int(clip.videoBounds.width))×\(Int(clip.videoBounds.height)) passes=\(clip.layoutPasses)"
            }
            return String(
                format:
                    "SVIEWER state=%@ depth=%d window=%.0fx%.0f frame=(%.1f,%.1f %.1f×%.1f) core=(%.1f,%.1f %.1f×%.1f) "
                    + "dim=(%.1f,%.1f %.1f×%.1f) presence=%.3f moving=%@ keys=%@ stack=%d conversationChords=%@ studio=%@ page=%@",
                String(describing: viewer.state), sheet.depth, host.frame.width, host.frame.height, actual.minX, actual.minY,
                actual.width, actual.height, expected.x, expected.y, expected.width, expected.height, dim.minX, dim.minY,
                dim.width, dim.height, sheet.currentPresence, String(sheet.isMoving), String(viewer.presenter.ownsKeys),
                SheetStack.shared.presenters.count, String(SheetStack.shared.conversationChordsEnabled),
                String(describing: StudioWindowController.shared.state), page)
        }

        /// A real left-button press at a point of the viewer's scrim, outside its sheet.
        static func pressViewerScrim() -> String {
            let viewer = MediaViewer.shared
            guard let host = viewer.sheet.host, let point = viewer.sheet.scrimPointInWindow
            else { return "SVSCRIM no viewer" }
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard
                    let event = NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                        windowNumber: host.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
                else { return "SVSCRIM could not be made" }
                NSApp.sendEvent(event)
            }
            return "SVSCRIM pressed at \(Int(point.x)),\(Int(point.y)) viewer=\(viewer.state) studio=\(StudioWindowController.shared.state)"
        }

        /// Which menu items are enabled and which are not after validation, so the allow-list can be
        /// read straight off the menu bar.
        static func menu() -> String {
            guard let main = NSApp.mainMenu else { return "SMENU no menu bar" }
            var on: [String] = []
            var off: [String] = []
            for holder in main.items {
                guard let submenu = holder.submenu else { continue }
                submenu.update()
                for item in submenu.items where !item.isSeparatorItem && !item.hasSubmenu {
                    let name = "\(submenu.title)/\(item.title.split(separator: " ").prefix(3).joined(separator: " "))"
                    if item.isEnabled { on.append(name) } else { off.append(name) }
                }
            }
            return "SMENU state=\(StudioWindowController.shared.state) ENABLED \(on.joined(separator: ", ")) || DISABLED \(off.joined(separator: ", "))"
        }

        /// A layout that held a draw slot, written and read back and rebuilt: which panes paint, on
        /// which machine, before and after the round trip a relaunch makes.
        static func draws(_ main: MainWindowController?) -> String {
            guard let main else { return "SDRAW no window" }
            let snapshot = main.splitPanes.snapshot()
            let before = main.splitPanes.panes.values.compactMap { $0.drawEndpoint?.address }
            guard let encoded = snapshot.encoded, let decoded = SplitSnapshot.decode(encoded) else {
                return "SDRAW snapshot did not round-trip"
            }
            _ = main.splitPanes.restore(decoded)
            let after = main.splitPanes.panes.values.compactMap { $0.drawEndpoint?.address }
            return "SDRAW draws=\(snapshot.draws.count) before=\(before) restored=\(after)"
        }

        static func state() -> String {
            let controller = StudioWindowController.shared
            if controller.current == .video { return "SSTATE lane=video " + controller.video.driveState }
            let studio = controller.image.studio
            let stage = StudioStageState.read(studio.desk)
            let shelf = controller.image.shelf
            return
                "SSTATE lane=\(controller.current) stage=\(stage) out=\(studio.desk.out.count) "
                + "tiles=\(shelf.count) selected=\(controller.image.selectedTile ?? "-") "
                + "pictures=\(studio.slot.pictures.count) words=\(studio.slot.promptDraft.prefix(24))"
        }
    }
#endif
