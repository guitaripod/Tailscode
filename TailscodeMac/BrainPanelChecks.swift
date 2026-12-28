import AppKit
import CodingAgentKit
import TailscodeCore

/// Ironwit's panels held to their setup on real views: each stands in the rectangle Core gives it
/// at the size it was given, one that was taken away is gone and comes back where it was, the
/// column changes sides, and all of it happens to a row that is already open.
@MainActor
enum BrainPanelChecks {
    typealias Expect = (Bool, String) throws -> Void

    /// `TAILSCODE_SELFTEST_ONLY=ironwit`. `TAILSCODE_IRONWIT_SHOTS=<folder>` also draws what each
    /// setup looks like, the page of Settings among them, for a look at them without a window.
    static func runAlone() throws -> Int {
        var checks = 0
        let was = (DisplayGate.assumesVisible, BrainPictures.rendersSynchronously, NeuralGistDesk.shared.isMuted)
        DisplayGate.assumesVisible = true
        BrainPictures.rendersSynchronously = true
        NeuralGistDesk.shared.isMuted = true
        defer {
            DisplayGate.assumesVisible = was.0
            BrainPictures.rendersSynchronously = was.1
            NeuralGistDesk.shared.isMuted = was.2
        }
        if let folder = ProcessInfo.processInfo.environment["TAILSCODE_IRONWIT_SHOTS"] { try shoot(into: folder) }
        guard MacBrain.isEnabled else { return 0 }
        checks += try run { condition, label in
            guard condition else { throw SelfTestFailure("ironwit's panels: \(label)") }
        }
        return checks
    }

    private static let setups: [(name: String, panels: NeuralPanels)] = [
        ("standard", .standard),
        ("large", every(1.5)),
        ("small", every(0.8)),
        ("large story", NeuralPanels(scales: [.story: 1.6, .detail: 1.3])),
        ("large steps", NeuralPanels(scales: [.steps: 1.5, .controls: 1.4])),
        ("large card", NeuralPanels(scales: [.card: 1.8])),
        ("no head", NeuralPanels(hidden: [.head])),
        ("no steps", NeuralPanels(hidden: [.steps])),
        ("no detail", NeuralPanels(hidden: [.detail])),
        ("no controls", NeuralPanels(hidden: [.controls])),
        ("story alone", NeuralPanels(scales: [.story: 1.3], hidden: [.head, .steps, .detail, .controls])),
        ("right", NeuralPanels(columnSide: .right)),
        ("large right", NeuralPanels(scales: [.head: 1.3, .steps: 1.3, .story: 1.2], columnSide: .right)),
    ]

    private static func every(_ scale: Double) -> NeuralPanels {
        NeuralPanels(scales: Dictionary(uniqueKeysWithValues: NeuralPanel.allCases.map { ($0, scale) }))
    }

    static func run(_ expect: Expect) throws -> Int {
        var checks = 0
        func check(_ condition: Bool, _ label: String) throws {
            try expect(condition, label)
            checks += 1
        }
        let was = BrainPanels.override
        defer { BrainPanels.override = was }
        for width in [1420, 760] as [CGFloat] {
            BrainPanels.override = .standard
            let fixture = BrainFixture(width: width)
            defer { fixture.tearDown() }
            guard let view = fixture.open(1) else {
                try check(false, "a turn opens at \(Int(width))")
                continue
            }
            for (name, panels) in setups + setups.reversed() {
                BrainPanels.override = panels
                view.panelsChanged()
                settle(fixture)
                try check(view.phase == .open, "\(name) at \(Int(width)): the turn stays open")
                try stands(view, "\(name) at \(Int(width))", check)
            }
        }
        try reopens(check)
        try replaysWithoutAHead(check)
        return checks
    }

    private static func settle(_ fixture: BrainFixture) {
        fixture.finishMoves()
        fixture.root.layoutSubtreeIfNeeded()
        fixture.root.layoutSubtreeIfNeeded()
    }

    /// Every part of an open row where Core puts it, at the size it has, and none that was taken away.
    private static func stands(_ view: BrainRowView, _ name: String, _ check: Expect) throws {
        let m = view.currentMetrics
        let panels = m.panels
        func near(_ part: NSView?, _ rect: NeuralRect) -> Bool {
            guard let part else { return false }
            let at = view.convert(part.bounds, from: part)
            return abs(at.minX - rect.x) < 1 && abs(at.minY - rect.y) < 1 && abs(at.width - rect.width) < 1
                && abs(at.height - rect.height) < 1
        }
        try check(abs(view.frame.height - CGFloat(m.openHeight)) < 1.5, "\(name): the row is as tall as Core says")
        try check(
            panels.shows(.head) ? near(view.stage, m.stage) : view.stage == nil, "\(name): the head is there or gone")
        if panels.shows(.steps) {
            try check(near(view.chips, m.filterChips ?? .zero), "\(name): the chips stand where Core puts them")
            try check(
                m.arrangement == .accordion ? view.list?.isHidden == true : near(view.list, m.list),
                "\(name): the list stands where Core puts it")
            try check(
                m.arrangement == .accordion
                    || abs((view.listPlace?.zoom ?? 0) - CGFloat(panels.scale(.steps))) < 0.001,
                "\(name): the list is at its size")
        } else {
            try check(view.list == nil && view.chips == nil, "\(name): the steps are gone")
        }
        try check(
            panels.shows(.controls)
                ? near(view.footer, m.footer.offsetBy(dy: m.narrowExtra)) : view.footer == nil,
            "\(name): the controls are there or gone")
        guard let account = view.account else { return try check(false, "\(name): the story is there") }
        let story = m.arrangement == .split
            ? m.readout : NeuralRect(x: 0, y: m.list.y, width: m.width, height: m.narrowAccountHeight)
        try check(near(account, story), "\(name): the story stands where Core puts it")
        try check(account.isTwoColumns == (m.accountLayout == .split), "\(name): the detail has its column or none")
    }

    /// A turn opens and closes under every setup, and is a card again after it.
    private static func reopens(_ check: Expect) throws {
        for (name, panels) in setups {
            BrainPanels.override = panels
            let fixture = BrainFixture(width: 1420)
            defer { fixture.tearDown() }
            guard let view = fixture.open(1) else {
                try check(false, "\(name): a turn opens")
                continue
            }
            settle(fixture)
            try stands(view, "\(name), opened", check)
            fixture.store.setOpen(false, turnID: view.turnID)
            settle(fixture)
            let m = view.currentMetrics
            try check(
                view.phase == .closed && view.stage == nil && view.account == nil && !view.card.isHidden,
                "\(name): it closes to its card")
            try check(abs(view.frame.height - CGFloat(m.cardHeight)) < 1.5, "\(name): and the card is as tall as Core says")
            try check(
                view.picture.hasImage && !view.picture.container.isHidden && view.picture.container.opacity == 1,
                "\(name): and wears its picture")
            let shown = view.picture.container.frame
            try check(
                abs(shown.width * (view.carrier.layer?.sublayerTransform.m11 ?? 1) - CGFloat(m.card.picture.width)) < 1,
                "\(name): at the size the card has for it (\(shown.width))")
            let at = view.convert(view.card.bounds, from: view.card)
            try check(abs(at.width - view.bounds.width) < 1, "\(name): and as wide as the row")
        }
    }

    private static func replaysWithoutAHead(_ check: Expect) throws {
        BrainPanels.override = NeuralPanels(hidden: [.head, .controls])
        let fixture = BrainFixture(width: 1420)
        defer { fixture.tearDown() }
        guard let view = fixture.open(1) else { return try check(false, "a turn opens without a head") }
        for _ in 0..<8 where view.phase == .open { view.browse(.key(.escape), grabFocus: false) }
        settle(fixture)
        try check(view.phase == .closed, "Esc closes a turn that has neither head nor buttons")
        fixture.open(1)
        view.toggleReplay()
        try check(view.model.isReplaying, "a turn without a head replays")
        view.toggleReplay()
        try check(!view.model.isReplaying, "and stops")
        let all = view.model.browseState.list.visibleRows.count
        guard let zone = view.model.steps.first?.zone else { return }
        view.dive(into: zone)
        try check(
            view.model.browseState.list.isFiltered && view.model.browseState.list.visibleRows.count <= all,
            "and a zone narrows its steps where there is no head to dive into")
    }

    private static func shoot(into folder: String) throws {
        let was = BrainPanels.override
        defer { BrainPanels.override = was }
        func write(_ data: Data?, _ name: String) throws {
            let path = "\(folder)/\(name.replacingOccurrences(of: " ", with: "-")).png"
            try data?.write(to: URL(fileURLWithPath: path))
        }
        for (name, panels) in setups {
            BrainPanels.override = panels
            let fixture = BrainFixture(width: 1420)
            defer { fixture.tearDown() }
            fixture.root.wantsLayer = true
            guard let view = fixture.open(1), let account = view.account else { continue }
            account.refresh(immediate: true)
            for _ in 0..<4 {
                account.realize()
                account.settleReveal()
            }
            settle(fixture)
            fixture.root.setFrameSize(NSSize(width: 1420, height: fixture.column.fittingSize.height + 20))
            fixture.root.layoutSubtreeIfNeeded()
            try write(MacShot.png(of: fixture.root, scale: 1.5, over: MacTheme.Color.canvas), "row-\(name)")
        }
        let window = PreferencesWindow(onComposerChanged: {}, onTranscriptChanged: {}, onReloadShortcuts: {})
        window.install(selecting: PreferencesWindow.page(named: "ironwit"))
        guard let content = window.window?.contentView else { return }
        for size in [NSSize(width: 740, height: 1150), NSSize(width: 1280, height: 900)] {
            window.window?.setContentSize(size)
            for _ in 0..<4 {
                content.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            try write(MacShot.png(of: content, over: .windowBackgroundColor), "settings-\(Int(size.width))")
        }
    }
}
