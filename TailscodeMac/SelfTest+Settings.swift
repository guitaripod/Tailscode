import AppKit
import TailscodeCore

extension SelfTest {
    /// Every page of Settings at its narrowest, at the size it opens at and across a wide window: each
    /// line of words has the height it wraps to, none stands a few letters wide, and nothing runs past
    /// the page. Your model is checked again once a model has answered, which is when its lines change.
    /// The drag over the screen is held to the pixels it covers.
    static func checkSettingsPages() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            checks += 1
            if !condition { throw SelfTestFailure("settings: \(label)") }
        }
        let preferences = PreferencesWindow(onComposerChanged: {}, onTranscriptChanged: {}, onReloadShortcuts: {})
        let servers = ServersWindow {}
        preferences.actions.serversPane = { servers.view }
        let asked = PreferencesWindow.Pane.allCases.count - 2
        preferences.install(selecting: asked)
        guard let window = preferences.window, let content = window.contentView else {
            throw SelfTestFailure("settings: no window")
        }
        settle(content)
        try expect(preferences.shownPage == asked, "the page asked for is the one that opens")
        guard let list = pageList(in: content) else { throw SelfTestFailure("settings: no list of pages") }
        try expect(faultyLines(in: list).isEmpty, "the list of pages: \(faultyLines(in: list).joined(separator: " · "))")
        picture(MacShot.png(of: list, over: .windowBackgroundColor), named: "list")
        for size in [NSSize(width: 700, height: 900), NSSize(width: 900, height: 1500), NSSize(width: 1500, height: 1000)] {
            window.setContentSize(size)
            for pane in PreferencesWindow.Pane.allCases {
                let name = String(describing: pane)
                preferences.select(pageNamed: name)
                try expect(window.title == pane.title, "the window is named after \(name)")
                settle(content)
                let faults = faultyLines(in: content)
                try expect(faults.isEmpty, "\(name) at \(Int(size.width)): \(faults.joined(separator: " · "))")
                picture(MacShot.png(of: content, over: .windowBackgroundColor), named: "\(name)-\(Int(size.width))")
            }
        }
        try checkColosseumRows(preferences, in: content, expect)
        window.close()
        for width in [CGFloat(480), 680, 1300] {
            let page = yourModelAnswered(at: width)
            let faults = faultyLines(in: page)
            try expect(faults.isEmpty, "your model answered at \(Int(width)): \(faults.joined(separator: " · "))")
            picture(MacShot.png(of: page, over: .windowBackgroundColor), named: "answered-\(Int(width))")
        }
        checks += try checkScreenGrab()
        return checks
    }

    /// The page about how the app looks has a row for everything there is to choose about the Colosseum, and a choice
    /// made there is the one that is kept.
    private static func checkColosseumRows(
        _ preferences: PreferencesWindow, in content: NSView, _ expect: (Bool, String) throws -> Void
    ) throws {
        let kept = UserDefaults.standard.string(forKey: ColosseumStyleStore.key)
        defer { UserDefaults.standard.set(kept, forKey: ColosseumStyleStore.key) }
        preferences.select(pageNamed: "appearance")
        settle(content)
        func control(_ setting: ColosseumSetting, in view: NSView) -> NSControl? {
            if let control = view as? NSControl, control.accessibilityIdentifier() == "settings.colosseum." + setting.id { return control }
            return view.subviews.lazy.compactMap { control(setting, in: $0) }.first
        }
        for setting in ColosseumSetting.allCases {
            try expect(control(setting, in: content) != nil, "\(setting.title) has its row on the page about looks")
        }
        guard let scene = control(.room, in: content) as? NSPopUpButton else { throw SelfTestFailure("settings: the scene is a list") }
        for room in [ColosseumRoom.board, .raid, .hunt] {
            scene.selectItem(withTitle: room.title)
            scene.sendAction(scene.action, to: scene.target)
            try expect(ColosseumStyleStore.current.room == room, "the \(room) chosen in Settings is what the Colosseum opens on")
        }
    }

    /// The list of pages. It stands on glass, which no picture of the window holds, so it is drawn alone.
    private static func pageList(in view: NSView) -> NSTableView? {
        if let table = view as? NSTableView, table.style == .sourceList { return table }
        return view.subviews.lazy.compactMap(pageList).first
    }

    private static func settle(_ view: NSView) {
        for _ in 0..<4 {
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    private static func yourModelAnswered(at width: CGFloat) -> NSView {
        let machine = "studio-tower.tailnet.example"
        let address = "http://100.64.0.7:8081"
        let models = ["Optimus Crime", "Gemma4 26B A4B", "A model with a very long name that a pop-up has to cut somewhere"]
            .enumerated().map { index, name in
                YourModelCandidate(
                    address: address, model: "model-\(index)", name: name, running: index == 0, pinned: index == 0,
                    software: "llama-swap", machine: machine)
            }
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.m
        let land = YourModelPane.fill(
            column,
            staged: YourModelPane.Staged(
                filed: models[0].helper(chosenByHand: false),
                servers: [YourModelServer(address: address, software: "llama-swap", machine: machine, models: models)],
                line: "First word in 167 ms · 444 tokens a second",
                quote: "“" + String(repeating: "The water lay still beneath a sky paling from indigo to rose. ", count: 4) + "”"))
        let page = MacDialogs.scrollColumn(
            holding: SettingsColumnsView(sections: SettingsColumnsView.sections(of: column, folding: nil)))
        objc_setAssociatedObject(page, &heldKey, column, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 1100))
        host.addSubview(page)
        NSLayoutConstraint.activate([
            page.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            page.topAnchor.constraint(equalTo: host.topAnchor),
            page.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        settle(host)
        land()
        settle(host)
        return host
    }

    nonisolated(unsafe) private static var heldKey: UInt8 = 0

    /// The lines of words in `root` that are cut, a few letters wide, or past its edge.
    private static func faultyLines(in root: NSView) -> [String] {
        var faults: [String] = []
        func walk(_ view: NSView) {
            guard !view.isHidden else { return }
            if let label = view as? NSTextField, !label.isEditable, !label.stringValue.isEmpty, let cell = label.cell {
                let words = String(label.stringValue.prefix(40))
                let frame = label.convert(label.bounds, to: root)
                if cell.wraps {
                    let whole = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: frame.width, height: 10_000)).height
                    let line = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: 10_000, height: 10_000)).height
                    if label.maximumNumberOfLines == 0, frame.height < whole - 1 { faults.append("“\(words)” is cut") }
                    if frame.width < 100, whole > line * 2.5 { faults.append("“\(words)” is \(Int(frame.width)) wide") }
                }
                if frame.maxX > root.bounds.width + 1 || frame.minX < -3 { faults.append("“\(words)” is past the edge") }
            }
            view.subviews.forEach(walk)
        }
        walk(root)
        return faults
    }

    private static func checkScreenGrab() throws -> Int {
        guard
            let context = CGContext(
                data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let image = context.makeImage()
        else { throw SelfTestFailure("settings: no picture to drag over") }
        let view = ScreenGrabView(image: image)
        view.frame = NSRect(x: 0, y: 0, width: 200, height: 100)
        var answers: [CGImage?] = []
        view.onEnd = { answers.append($0) }
        func drag(_ from: NSPoint, _ to: NSPoint) {
            view.press(at: from)
            view.drag(to: to)
            view.release()
        }
        drag(NSPoint(x: 60, y: 70), NSPoint(x: 10, y: 20))
        drag(NSPoint(x: 150, y: 50), NSPoint(x: 900, y: 900))
        drag(NSPoint(x: 50, y: 50), NSPoint(x: 51, y: 51))
        let sizes = answers.map { $0.map { [$0.width, $0.height] } }
        guard sizes == [[100, 100], [100, 100], nil] else {
            throw SelfTestFailure("settings: a drag over the screen gave \(sizes)")
        }
        let part = ScreenGrabView.pixels(
            under: NSRect(x: 10, y: 20, width: 50, height: 50), of: view.frame.size, in: CGSize(width: 400, height: 200))
        guard part == CGRect(x: 20, y: 40, width: 100, height: 100) else {
            throw SelfTestFailure("settings: the drag is \(part) of the picture")
        }
        return 4
    }
}
