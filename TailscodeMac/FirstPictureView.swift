import AppKit
import MidgarCore
import TailscodeCore

/// The one `FirstPictureDesk` this process holds, over the setup desk every checklist shares.
@MainActor
enum FirstPictureGate {
    static let desk = FirstPictureDesk(setups: MacSetupGate.desk)
}

/// The picture coming out of its noise, as a card.
@MainActor
private final class PictureBirthView: NSView {
    private let painter = PictureBirthPainter()
    private var occlusion: NSObjectProtocol?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 22
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        layer?.addSublayer(painter.layer)
        setAccessibilityElement(false)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(look), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit { occlusion.map(NotificationCenter.default.removeObserver) }

    override func layout() {
        super.layout()
        painter.fit(bounds)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        occlusion.map(NotificationCenter.default.removeObserver)
        occlusion = window.map { window in
            NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main
            ) { [weak self] _ in MainThread.call { self?.look() } }
        }
        look()
    }

    func develop(to progress: Double, stirring: Bool) {
        painter.develop(to: progress, stirring: stirring)
    }

    @objc private func look() {
        painter.isStill = !StudioTheme.motionAllowed
        painter.isSeen = window?.occlusionState.contains(.visible) == true
    }
}

/// How far the install has come, as one line that fills.
@MainActor
final class FirstPictureBar: NSView {
    private let fill = CALayer()
    private var fraction = 0.0

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 3
        fill.cornerRadius = 3
        layer?.addSublayer(fill)
        setAccessibilityElement(false)
        restyle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        restyle()
    }

    func restyle() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = MacTheme.Color.label.withAlphaComponent(0.12).cgColor
            fill.backgroundColor = MacTheme.Color.accent.cgColor
        }
    }

    func show(_ next: Double) {
        fraction = next
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let width = max(6, bounds.width * fraction)
        fill.frame = NSRect(
            x: userInterfaceLayoutDirection == .rightToLeft ? bounds.width - width : 0, y: 0, width: width, height: bounds.height)
        CATransaction.commit()
    }
}

/// A button whose action is a closure.
@MainActor
private final class FirstPictureButton: NSButton {
    var onPress: (() -> Void)?

    init(bezel: NSButton.BezelStyle, size: NSControl.ControlSize) {
        super.init(frame: .zero)
        setButtonType(.momentaryPushIn)
        bezelStyle = bezel
        controlSize = size
        target = self
        action = #selector(fire)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    @objc private func fire() { onPress?() }
}

/// The Studio for somebody whose computer cannot make a picture yet: what it is, what it takes and one
/// button, with a picture coming out of its noise beside it as the computer is set up.
///
/// Every word is Core's (`FirstPicture`). The picture stands beside the words, or over them where a
/// pane is narrower than it is tall.
@MainActor
final class FirstPictureView: NSView {
    /// A face put on by hand, for a screen that is photographed or checked with no machine.
    static var staged: FirstPicture?

    var onOwn: ((NSView) -> Void)?
    var onReady: ((ForgeEndpoint) -> Void)?
    var onAsk: ((FirstPictureAsk?) -> Void)?
    /// Words still being written as the machine answered, which ask for nothing yet.
    var onUnfinished: ((String) -> Void)?
    var onServers: (() -> Void)?
    /// Has the first picture painted in the cloud, now.
    /// Has somebody else paint it than a computer.
    var onPainter: ((PaintSource) -> Void)?
    /// Shows what it takes to paint on a computer, on a page the cloud led.
    var onComputer: (() -> Void)?
    /// Whether a computer was asked for by name, so the page does not lead with the cloud.
    var wantsComputer: Bool {
        didSet { if wantsComputer != oldValue { readAgain() } }
    }

    private let art = PictureBirthView()
    private let title = StudioTheme.label(.panelTitle, lines: 0)
    private let body = StudioTheme.label(.panelDetail, color: MacTheme.Color.secondaryLabel, lines: 0)
    private var facts: [(mark: NSImageView, words: NSTextField)] = []
    private let machines = NSPopUpButton(frame: .zero, pullsDown: false)
    private let bar = FirstPictureBar()
    private let measure = StudioTheme.label(.panelDetail, lines: 0)
    private let startersTitle = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel, lines: 0)
    private var starters: [FirstPictureButton] = []
    private let ownLine = NSTextField()
    private let button = FirstPictureButton(bezel: .rounded, size: .extraLarge)
    private let second = DetailButton()
    private let note = StudioTheme.label(.panelFootnote, color: MacTheme.Color.secondaryLabel, lines: 0)
    private let quiet = FirstPictureButton(bezel: .inline, size: .regular)
    private let explain = FirstPictureButton(bezel: .inline, size: .regular)
    private let life = PaneLifetime()
    private var face: FirstPicture?
    /// The face as the desk told it, before it was read by whoever is looking.
    private(set) var heardFace: FirstPicture
    private var asked: FirstPictureAsk?

    init(staged: FirstPicture? = nil, asked: FirstPictureAsk? = nil, wantsComputer: Bool = false) {
        self.asked = asked
        self.wantsComputer = wantsComputer
        heardFace = staged ?? .looking
        super.init(frame: .zero)
        wantsLayer = true
        build()
        readAgain()
        NotificationCenter.default.addObserver(
            self, selector: #selector(readAgain), name: CloudDesk.didChange, object: nil)
        guard staged == nil else { return }
        FirstPictureGate.desk.follow(lifetime: life) { [weak self] face in
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.heard(face) }
            }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    isolated deinit { life.cancelAll() }

    override var isFlipped: Bool { true }

    private func build() {
        title.font = .systemFont(ofSize: 26 * MacTheme.UIScale.factor, weight: .bold)
        starters = FirstPictureIdea.all.enumerated().map { index, idea in
            let starter = FirstPictureButton(bezel: .rounded, size: .large)
            starter.title = idea.title
            starter.imagePosition = .imageLeading
            starter.onPress = { [weak self] in self?.pick(index) }
            return starter
        }
        button.keyEquivalent = "\r"
        button.bezelColor = MacTheme.Color.accent
        button.tintProminence = .primary
        button.onPress = { [weak self] in self?.pressed() }
        quiet.isBordered = false
        second.onPress = { [weak self] in self?.face?.second.map { self?.take($0.act) } }
        quiet.onPress = { [weak self] in
            guard let self else { return }
            if self.face?.phase == .working {
                self.confirmStop()
            } else if let aside = self.face?.aside {
                self.take(aside.act)
            } else {
                self.onOwn?(self.quiet)
            }
        }
        explain.isBordered = false
        explain.onPress = { [weak self] in
            guard let self else { return }
            MacGuide.show(.studio, answers: FirstPictureAnswer.all(for: .here()), beside: self.explain)
        }
        ownLine.placeholderString = FirstPictureWords.ownWords
        ownLine.setAccessibilityLabel(FirstPictureWords.ownWords)
        ownLine.bezelStyle = .roundedBezel
        ownLine.controlSize = .large
        ownLine.font = MacTheme.Ramp.font(.panelDetail)
        ownLine.lineBreakMode = .byTruncatingTail
        ownLine.cell?.sendsActionOnEndEditing = true
        ownLine.stringValue = asked?.own ?? ""
        ownLine.target = self
        ownLine.action = #selector(ownLineEnded)
        machines.target = self
        machines.action = #selector(machineChosen)
        machines.setAccessibilityLabel(Localized.text("Computer"))
        let views: [NSView] = [art, title, body, machines, bar, measure, startersTitle] + starters + [ownLine, button, second, note, explain, quiet]
        views.forEach(addSubview)
    }

    private var reader: FirstPicture.Reader { .here(asks: asked, wantsComputer: wantsComputer) }

    /// Draws the page again as it now stands: the cloud was heard of, or it was asked for without it.
    @objc private func readAgain() { show(heardFace.read(by: reader)) }

    private func heard(_ next: FirstPicture) {
        heardFace = next
        guard next.phase == .ready, let endpoint = next.endpoint else { return readAgain() }
        life.cancelAll()
        takeUnfinished()
        FirstPictureSteps.begin()
        readAgain()
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            self?.onReady?(endpoint)
        }
    }

    func show(_ next: FirstPicture) {
        guard next != face else { return }
        let isNews = face != nil && face?.phase != next.phase
        face = next
        art.develop(to: next.develops, stirring: next.stirs)
        write(next)
        needsLayout = true
        guard isNews, window != nil else { return }
        NSAccessibility.post(
            element: self, notification: .announcementRequested,
            userInfo: [.announcement: next.spoken, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }

    private func write(_ face: FirstPicture) {
        title.stringValue = face.title
        body.stringValue = face.body
        writeFacts(face)
        bar.isHidden = face.fraction == nil
        face.fraction.map(bar.show)
        set(measure, face.measure)
        startersTitle.isHidden = face.phase != .working
        startersTitle.stringValue =
            asked == nil ? FirstPictureWords.chooseFirst : FirstPictureWords.chosenFirst(paints: !SteerGate.showsLock)
        for (index, starter) in starters.enumerated() {
            starter.isHidden = face.phase != .working
            let idea = FirstPictureIdea.all[index]
            let symbol = idea == asked?.idea ? "checkmark.circle.fill" : idea.symbol
            starter.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        ownLine.isHidden = face.phase != .working
        button.isHidden = face.button == nil
        button.title = face.button?.title ?? ""
        second.isHidden = face.second == nil
        face.second.map { second.say($0.title, detail: face.secondNote) }
        set(note, face.note)
        let isWorking = face.phase == .working
        explain.isHidden = face.phase == .ready || face.phase == .looking
        quiet.isHidden = explain.isHidden || (isWorking && !face.canStop)
        for (button, words) in [
            (explain, FirstPictureWords.howItWorks), (quiet, isWorking ? FirstPictureWords.stop : face.aside?.title ?? FirstPictureWords.ownRenderer)
        ] {
            button.attributedTitle = NSAttributedString(
                string: words,
                attributes: [.font: MacTheme.Ramp.font(.panelDetail), .foregroundColor: MacTheme.Color.secondaryLabel])
        }
    }

    private func set(_ field: NSTextField, _ words: String?) {
        field.isHidden = words == nil
        field.stringValue = words ?? ""
    }

    private func writeFacts(_ face: FirstPicture) {
        for fact in facts {
            fact.mark.removeFromSuperview()
            fact.words.removeFromSuperview()
        }
        let shown = face.choices.isEmpty ? face.facts : Array(face.facts.dropFirst())
        facts = shown.map { fact in
            let mark = NSImageView()
            mark.image = StudioTheme.symbol(fact.symbol, size: MacTheme.Ramp.font(.panelDetail).pointSize, weight: .medium)
            mark.contentTintColor = MacTheme.Color.accent
            mark.setAccessibilityElement(false)
            let words = StudioTheme.label(.panelDetail, lines: 0)
            words.stringValue = fact.words
            addSubview(mark)
            addSubview(words)
            return (mark, words)
        }
        machines.isHidden = face.choices.isEmpty
        guard !face.choices.isEmpty else { return }
        machines.removeAllItems()
        for choice in face.choices {
            machines.addItem(withTitle: [choice.name, choice.card].compactMap { $0 }.joined(separator: " · "))
            if choice.chosen { machines.selectItem(at: machines.numberOfItems - 1) }
        }
    }

    /// Asks for an idea, or takes it back when it is the one already asked for.
    private func pick(_ index: Int) {
        let idea = FirstPictureIdea.all[index]
        ownLine.abortEditing()
        ownLine.stringValue = ""
        ask(for: asked?.idea == idea ? nil : .idea(idea))
    }

    private func ask(for next: FirstPictureAsk?) {
        asked = next
        face.map(write)
        readAgain()
        needsLayout = true
        onAsk?(next)
    }

    /// An empty line takes back only what was written in it, never an idea.
    @objc private func ownLineEnded() {
        let next = FirstPictureAsk.reading(ownLine.stringValue)
        guard next != asked, next != nil || asked?.own != nil else { return }
        ask(for: next)
    }

    /// A line half written when the machine answers waits in the box for its own press.
    private func takeUnfinished() {
        guard ownLine.currentEditor() != nil else { return }
        let words = ownLine.stringValue
        ownLine.abortEditing()
        guard FirstPictureAsk.reading(words) != asked, FirstPictureAsk.reading(words) != nil else { return }
        asked = nil
        onAsk?(nil)
        onUnfinished?(words)
    }

    @objc private func machineChosen() {
        guard let face, face.choices.indices.contains(machines.indexOfSelectedItem) else { return }
        let id = face.choices[machines.indexOfSelectedItem].id
        Task { await FirstPictureGate.desk.choose(id) }
    }

    private func pressed() {
        guard let act = face?.button?.act else { return }
        take(act)
    }

    private func take(_ act: FirstPicture.Act) {
        switch act {
        case .setUp, .lookAgain: Task { await FirstPictureGate.desk.act(act) }
        case .addServer, .openServer: onServers?()
        case .cloud: onPainter?(.cloud)
        case .device: onPainter?(.device)
        case .computer: onComputer?()
        case .setUpDevice, .removeDevice: break
        }
    }

    private func confirmStop() {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = FirstPictureWords.stopTitle
        alert.informativeText = FirstPictureWords.stopBody
        alert.addButton(withTitle: FirstPictureWords.goOn)
        alert.addButton(withTitle: FirstPictureWords.stop).hasDestructiveAction = true
        alert.beginSheetModal(for: window) { answer in
            guard answer == .alertSecondButtonReturn else { return }
            Task { await FirstPictureGate.desk.stop() }
        }
    }

    override func layout() {
        super.layout()
        let margin: CGFloat = bounds.width < 560 ? 16 : 32
        let room = bounds.insetBy(dx: margin, dy: margin)
        guard room.width > 0, room.height > 0 else { return }
        let gap: CGFloat = 36
        if bounds.width >= 720 {
            let width = min(400, (room.width - gap) * 0.46)
            let height = min(room.height, 620)
            let artWidth = min(room.width - gap - width, height * 1.25)
            let start = room.minX + (room.width - artWidth - gap - width) / 2
            let isMirrored = userInterfaceLayoutDirection == .rightToLeft
            art.isHidden = false
            art.frame = NSRect(
                x: isMirrored ? start + width + gap : start, y: room.midY - height / 2, width: artWidth, height: height).integral
            let left = isMirrored ? start : start + artWidth + gap
            let tall = place(at: NSPoint(x: left, y: 0), width: width, moving: false)
            place(at: NSPoint(x: left, y: max(room.minY, room.midY - tall / 2)), width: width, moving: true)
        } else {
            let width = min(room.width, 440)
            let left = room.midX - width / 2
            let tall = place(at: .zero, width: width, moving: false)
            let spare = room.height - tall - 20
            art.isHidden = spare < 90
            let height = art.isHidden ? 0 : min(spare, width * 0.9)
            let top = max(room.minY, room.midY - (tall + 20 + height) / 2)
            art.frame = NSRect(x: left, y: top, width: width, height: height).integral
            place(at: NSPoint(x: left, y: art.isHidden ? top : art.frame.maxY + 20), width: width, moving: true)
        }
    }

    /// Stacks the words from `origin` down and says how tall they came out.
    @discardableResult
    private func place(at origin: NSPoint, width: CGFloat, moving: Bool) -> CGFloat {
        var y = origin.y
        func put(_ view: NSView, x: CGFloat = 0, width: CGFloat, height: CGFloat, after: CGFloat) {
            guard !view.isHidden else { return }
            if moving { view.frame = NSRect(x: origin.x + x, y: y, width: width, height: height).integral }
            y += height + after
        }
        func text(_ field: NSTextField, x: CGFloat = 0, after: CGFloat) {
            put(field, x: x, width: width - x, height: tall(field, width - x), after: after)
        }
        text(title, after: 8)
        text(body, after: 18)
        put(machines, width: width, height: ceil(machines.fittingSize.height), after: 10)
        for fact in facts {
            let line = StudioTheme.height(of: .panelDetail)
            if moving { fact.mark.frame = NSRect(x: origin.x, y: y, width: 22, height: line + 2).integral }
            text(fact.words, x: 30, after: 8)
        }
        put(bar, width: width, height: 6, after: 8)
        text(measure, after: 20)
        text(startersTitle, after: 8)
        let half = (width - 8) / 2
        for (index, starter) in starters.enumerated() where !starter.isHidden {
            let isLeft = index.isMultiple(of: 2)
            let height = ceil(starter.fittingSize.height)
            put(starter, x: isLeft ? 0 : half + 8, width: half, height: height, after: isLeft ? -height : 8)
        }
        if !ownLine.isHidden { y += 4 }
        put(ownLine, width: width, height: ceil(ownLine.fittingSize.height), after: 12)
        if button.isHidden == false { y += 12 }
        put(button, width: width, height: max(36, ceil(button.fittingSize.height)), after: 10)
        put(second, width: width, height: second.intrinsicContentSize.height, after: 10)
        text(note, after: 10)
        let lead = ceil(explain.fittingSize.width)
        let trail = ceil(quiet.fittingSize.width)
        let isOneLine = quiet.isHidden || lead + 16 + trail <= width
        let line = ceil(explain.fittingSize.height)
        put(explain, width: lead, height: line, after: isOneLine && !quiet.isHidden ? -line : 6)
        put(quiet, x: isOneLine ? lead + 16 : 0, width: min(trail, width), height: ceil(quiet.fittingSize.height), after: 0)
        return y - origin.y
    }

    private func tall(_ field: NSTextField, _ width: CGFloat) -> CGFloat {
        ceil(field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height ?? 0)
    }
}
