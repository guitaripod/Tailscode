import AppKit
import TailscodeCore

/// The way an avatar is put on, in one place: a pack is part of Pro on the copy that sells it (`AvatarGate`), so a
/// press on one that this copy may not wear opens Pro, and the avatar goes on once Pro is open.
@MainActor
enum AvatarDoor {
    private static var proWindow: ProWindowController?

    static func isOpen(_ avatar: BrandMark?) -> Bool {
        AvatarGate.allows(
            avatar, hasProAccess: ProAccess.shared.hasProAccess, sells: ProAccess.shared.sellsPro,
            demo: ServerDirectory.shared.isDemoMode)
    }

    static func wear(_ avatar: BrandMark?, _ change: @escaping @MainActor () -> Void) {
        guard !isOpen(avatar) else { return change() }
        if proWindow == nil { proWindow = ProWindowController() }
        proWindow?.present(placement: .feature, onAccess: change)
    }

    /// Power as it is drawn where nobody turned it down, for the pages that are there to show an avatar in it.
    static var power: Power { PowerBoard.dressed(in: .named(Power.current.setting.style)) }
}

/// A pack: a few of its avatars on a stage, each burning at a level of its own, the button that dresses every model
/// in it at once, and all of them by their shelf. A press on one turns the sheet to its page (`AvatarBoardView`).
@MainActor
final class AvatarPackSheet: NSObject {
    private(set) static var current: AvatarPackSheet?

    static let size = NSSize(width: 640, height: 760)

    let sheet: NSWindow
    private let pack: AvatarPack
    private let catalog: MarkCatalog
    private let back = NSButton(title: "", target: nil, action: nil)
    private let titleLabel = RowKit.label("", font: MacTheme.Ramp.font(.panelTitle), color: MacTheme.Color.label)
    private let under = MacDialogs.detailLabel("")
    private let done = NSButton(title: Localized.text("Done"), target: nil, action: nil)
    private let wear = NSButton(title: "", target: nil, action: nil)
    private let promise = MacDialogs.detailLabel("", wraps: true)
    private let body = NSView()
    private(set) var shelves = AvatarShelvesView(cell: NSSize(width: 90, height: 112), mark: 62)
    private(set) var board: AvatarBoardView?
    private lazy var front = MacDialogs.scrollColumn(holding: makeFront())

    static func present(_ pack: AvatarPack, catalog: MarkCatalog, over host: NSWindow) {
        current?.close()
        let made = AvatarPackSheet(pack, catalog: catalog)
        current = made
        host.beginSheet(made.sheet) { _ in if current === made { current = nil } }
    }

    init(_ pack: AvatarPack, catalog: MarkCatalog) {
        self.pack = pack
        self.catalog = catalog
        sheet = NSWindow(
            contentRect: NSRect(origin: .zero, size: Self.size), styleMask: [.titled, .resizable], backing: .buffered,
            defer: false)
        sheet.isReleasedWhenClosed = false
        sheet.title = "\(pack.title), \(MarkLookWords.pageTitle)"
        sheet.contentMinSize = NSSize(width: 600, height: 480)
        sheet.appearance = MacTheme.Chrome.appearance
        super.init()
        build()
        for name in [MarkLookStore.didChange, ProAccess.didChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(looksChanged), name: name, object: nil)
        }
        showPack()
    }

    private func build() {
        let content = NSView()
        sheet.contentView = content
        back.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: nil)
        back.setAccessibilityLabel(Localized.text("Back"))
        back.imagePosition = .imageOnly
        let words = NSStackView(views: [titleLabel, under])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        for button in [back, done] {
            button.bezelStyle = .rounded
            button.target = self
            button.setContentHuggingPriority(.required, for: .horizontal)
        }
        back.action = #selector(backPressed)
        done.action = #selector(donePressed)
        done.keyEquivalent = "\u{1b}"
        let head = NSStackView(views: [back, words, NSView(), done])
        head.orientation = .horizontal
        head.spacing = MacTheme.Spacing.m
        let edge = MacTheme.Spacing.l
        for view in [head, body] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            head.topAnchor.constraint(equalTo: content.topAnchor, constant: edge),
            head.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: edge),
            head.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -edge),
            body.topAnchor.constraint(equalTo: head.bottomAnchor, constant: MacTheme.Spacing.m),
            body.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
    }

    private func makeFront() -> NSView {
        let detail = RowKit.wrapping(pack.detail, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        for label in [detail, promise] { label.alignment = .center }
        wear.bezelStyle = .rounded
        wear.controlSize = .large
        wear.target = self
        wear.action = #selector(wearPressed)
        shelves.onPick = { [weak self] pick in if case .mark(let avatar) = pick { self?.open(avatar) } }
        shelves.show(
            pack.shelves.map { shelf in
                (title: String?.some(shelf.title), faces: shelf.avatars.map {
                    AvatarCell.Face(pick: .mark($0), words: $0.character, mark: $0)
                })
            })
        shelves.translatesAutoresizingMaskIntoConstraints = false
        let podium = AvatarPodiumView(pack.podium)
        let column = NSStackView(views: [podium, detail, wear, promise, shelves])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(top: 4, left: MacTheme.Spacing.l, bottom: MacTheme.Spacing.l, right: MacTheme.Spacing.l)
        for wide in [podium, shelves] {
            wide.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -2 * MacTheme.Spacing.l).isActive = true
        }
        for label in [detail, promise] {
            label.widthAnchor.constraint(lessThanOrEqualToConstant: 440 * MacTheme.UIScale.factor).isActive = true
        }
        return column
    }

    private func turn(to page: NSView, title: String, under line: String) {
        body.subviews.forEach { $0.removeFromSuperview() }
        page.translatesAutoresizingMaskIntoConstraints = false
        body.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: body.topAnchor), page.bottomAnchor.constraint(equalTo: body.bottomAnchor),
            page.leadingAnchor.constraint(equalTo: body.leadingAnchor), page.trailingAnchor.constraint(equalTo: body.trailingAnchor),
        ])
        titleLabel.stringValue = title
        under.stringValue = line
        back.isHidden = board == nil
        refresh()
    }

    func showPack() {
        board = nil
        turn(to: front, title: pack.title, under: MarkLookWords.pageTitle)
    }

    /// Turns the sheet to an avatar's page.
    func open(_ avatar: BrandMark) {
        let made = AvatarBoardView(avatar, catalog: catalog)
        board = made
        turn(to: MacDialogs.scrollColumn(holding: made), title: avatar.character, under: pack.title)
    }

    @objc private func backPressed() { showPack() }
    @objc private func donePressed() { close() }
    @objc private func wearPressed() { wearSet() }

    /// Every model wears the pack, or none does where it was worn already. Taking it off is never asked for Pro.
    func wearSet() {
        let pack = self.pack
        guard !pack.isWorn() else { return MarkLookStore.update { $0.pack = nil } }
        AvatarDoor.wear(pack.avatars.first) { MarkLookStore.update { $0.pack = pack } }
    }

    @objc private nonisolated func looksChanged() {
        DispatchQueue.main.async { [weak self] in MainThread.call { self?.refresh() } }
    }

    func refresh() {
        let looks = MarkLooks.current
        let isWorn = pack.isWorn(in: looks)
        let isLocked = !isWorn && !AvatarDoor.isOpen(pack.avatars.first)
        wear.title = isWorn ? AvatarWords.takeOff : AvatarWords.wearSet
        wear.bezelColor = isWorn ? nil : MacTheme.Color.accent
        wear.image = isLocked ? NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) : nil
        wear.imagePosition = isLocked ? .imageLeading : .noImage
        promise.stringValue = isLocked ? AvatarGate.requirement : AvatarWords.setDetail
        for cell in shelves.cells {
            cell.detail = cell.face.mark.flatMap { AvatarWearers.summary(of: $0, in: catalog, looks: looks) }
        }
        board?.refresh()
    }

    func close() {
        if let host = sheet.sheetParent { host.endSheet(sheet) }
        sheet.orderOut(nil)
        if Self.current === self { Self.current = nil }
    }
}

/// The ground an avatar burns on: a raised plate, lit from below by the accent.
@MainActor
class AvatarStagePlate: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: 18, yRadius: 18)
        MacTheme.Color.label.withAlphaComponent(0.05).setFill()
        shape.fill()
        NSGraphicsContext.saveGraphicsState()
        shape.addClip()
        let accent = MacTheme.Color.accent
        NSGradient(starting: accent.withAlphaComponent(0.2), ending: accent.withAlphaComponent(0))?.draw(
            fromCenter: NSPoint(x: bounds.midX, y: 0), radius: 0, toCenter: NSPoint(x: bounds.midX, y: 0),
            radius: bounds.width * 0.45, options: [])
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// The stage of a pack: a few of its avatars side by side, each burning at its own level.
@MainActor
private final class AvatarPodiumView: AvatarStagePlate {
    private static let tallest: CGFloat = 118

    init(_ stands: [AvatarPack.Stand]) {
        super.init(frame: .zero)
        let faces = stands.map { stand in
            let face = AgentFaceView(size: .shown((Self.tallest * stand.share).rounded()), power: AvatarDoor.power)
            face.show(.showing(stand.avatar, at: stand.tier), icon: nil, seed: stand.avatar.rawValue)
            return face
        }
        let row = NSStackView(views: faces)
        row.orientation = .horizontal
        row.alignment = .bottom
        row.spacing = 12
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.centerXAnchor.constraint(equalTo: centerXAnchor),
            row.topAnchor.constraint(equalTo: topAnchor, constant: 38),
            row.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -26),
        ])
        setAccessibilityElement(false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}

/// One avatar: its face at the level the person presses, all five levels under it, and everything it can be given
/// to, with a check on what wears it now. It is the picker the other way round.
@MainActor
final class AvatarBoardView: NSStackView {
    /// The most rows a search draws.
    private static let most = 60

    private let avatar: BrandMark
    private let wearers: AvatarWearers
    private let face = AgentFaceView(size: .shown(128), power: AvatarDoor.power)
    private var keys: [AvatarLevelKey] = []
    private let search = HeardSearchField()
    private let list = NSStackView()
    private(set) var rows: [AvatarWearerRow] = []
    private var opened: Set<String> = []

    init(_ avatar: BrandMark, catalog: MarkCatalog) {
        self.avatar = avatar
        wearers = AvatarWearers(avatar, catalog: catalog)
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = MacTheme.Spacing.m
        let edge = MacTheme.Spacing.l
        edgeInsets = NSEdgeInsets(top: 4, left: edge, bottom: edge, right: edge)
        search.placeholderString = AvatarWords.searchWearers
        search.setAccessibilityLabel(AvatarWords.searchWearers)
        search.onWords = { [weak self] in self?.draw() }
        list.orientation = .vertical
        list.alignment = .leading
        list.spacing = 2
        for part in [makeStage(), MacDialogs.detailLabel(AvatarWords.giveTo, wraps: true), search, list] {
            addArrangedSubview(part)
            part.widthAnchor.constraint(equalTo: widthAnchor, constant: -2 * edge).isActive = true
        }
        climb(to: .top)
        draw()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func makeStage() -> NSView {
        let stage = AvatarStagePlate()
        let words = AvatarDoor.power.setting.style(of: .names)
        keys = PowerTier.lit.map { tier in
            AvatarLevelKey(avatar, tier: tier, title: words.title(tier) ?? "") { [weak self] in self?.climb(to: tier) }
        }
        let row = NSStackView(views: keys)
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.spacing = 6
        for part in [face, row] {
            part.translatesAutoresizingMaskIntoConstraints = false
            stage.addSubview(part)
        }
        NSLayoutConstraint.activate([
            face.topAnchor.constraint(equalTo: stage.topAnchor, constant: 40),
            face.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            row.topAnchor.constraint(equalTo: face.bottomAnchor, constant: 22),
            row.leadingAnchor.constraint(equalTo: stage.leadingAnchor, constant: 18),
            row.trailingAnchor.constraint(equalTo: stage.trailingAnchor, constant: -18),
            row.bottomAnchor.constraint(equalTo: stage.bottomAnchor, constant: -18),
        ])
        return stage
    }

    /// The face takes the level, transforming where it is a climb.
    func climb(to tier: PowerTier) {
        face.show(.showing(avatar, at: tier), icon: nil, seed: avatar.rawValue)
        for key in keys { key.isLit = key.tier == tier }
    }

    func find(_ words: String) {
        search.stringValue = words
        draw()
    }

    private func draw() {
        list.arrangedSubviews.forEach { $0.removeFromSuperview() }
        rows = []
        let query = search.stringValue
        let isSearching = !query.trimmingCharacters(in: .whitespaces).isEmpty
        var left = isSearching ? Self.most : .max
        for section in wearers.sections(query) where left > 0 {
            if section.id.hasPrefix("models:"), !isSearching {
                let isOpen = opened.contains(section.id)
                add(
                    AvatarFoldRow(title: section.title, count: section.subjects.count, isOpen: isOpen) { [weak self] in
                        self?.fold(section.id)
                    })
                if isOpen { section.subjects.forEach(addRow) }
                continue
            }
            let title = MacDialogs.sectionHeader(section.title)
            title.identifier = nil
            if let last = list.arrangedSubviews.last { list.setCustomSpacing(MacTheme.Spacing.l, after: last) }
            list.addArrangedSubview(title)
            section.subjects.prefix(left).forEach(addRow)
            left -= section.subjects.count
            if let last = list.arrangedSubviews.last { list.setCustomSpacing(MacTheme.Spacing.l, after: last) }
        }
    }

    private func add(_ view: NSView) {
        list.addArrangedSubview(view)
        view.widthAnchor.constraint(equalTo: list.widthAnchor).isActive = true
    }

    private func addRow(_ subject: MarkSubject) {
        let row = AvatarWearerRow(subject, wearers: wearers) { [weak self] in self?.toggle(subject) }
        rows.append(row)
        add(row)
    }

    private func fold(_ id: String) {
        if opened.remove(id) == nil { opened.insert(id) }
        draw()
    }

    /// Gives the avatar to `subject`, or takes back the one the person gave it, which never asks for Pro.
    func toggle(_ subject: MarkSubject) {
        let wearers = self.wearers
        let change: @MainActor () -> Void = { MarkLookStore.update { wearers.toggle(subject, in: &$0) } }
        if wearers.standing(subject) == .chosen { change() } else { AvatarDoor.wear(avatar, change) }
    }

    /// The choices changed: each row says what it wears now, where it stands, so nothing moves under the pointer.
    func refresh() { rows.forEach { $0.dress() } }
}

/// One thing an avatar can be given to: what it wears now, and a check where that is this avatar.
@MainActor
final class AvatarWearerRow: AvatarRow {
    let subject: MarkSubject
    private let wearers: AvatarWearers
    private let mark: MarkLookView
    private let detail = MacDialogs.detailLabel("")
    private let check = AvatarRow.symbol("checkmark")
    private(set) var standing = AvatarWearers.Standing.no

    init(_ subject: MarkSubject, wearers: AvatarWearers, onPress: @escaping () -> Void) {
        self.subject = subject
        self.wearers = wearers
        mark = MarkLookView(nil, side: 30 * MacTheme.UIScale.factor)
        super.init(onPress: onPress)
        mark.setContentHuggingPriority(.required, for: .horizontal)
        for axis in [NSLayoutConstraint.Orientation.horizontal, .vertical] {
            mark.setContentCompressionResistancePriority(.required, for: axis)
        }
        check.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 13 * MacTheme.UIScale.factor, weight: .bold)
        let title = RowKit.label(subject.title, font: MacTheme.Ramp.font(.panelLabel), color: MacTheme.Color.label)
        let words = NSStackView(views: [title, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        hold([mark, words, NSView(), check])
        dress()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func dress() {
        let looks = MarkLooks.current
        standing = wearers.standing(subject, looks: looks)
        mark.look = subject.look(in: looks)
        detail.stringValue = AvatarWords.standing(standing, subject, looks: looks)
        check.alphaValue = standing == .no ? 0 : 1
        check.contentTintColor = standing == .chosen ? MacTheme.Color.accent : MacTheme.Color.tertiaryLabel
        setAccessibilityLabel("\(subject.title), \(detail.stringValue)")
        setAccessibilityValue(standing == .no ? nil : NSNumber(value: true))
    }
}

/// One level of an avatar's page: the avatar small, burning at it, and what the level is called.
@MainActor
final class AvatarLevelKey: AvatarRow {
    let tier: PowerTier
    private let name: NSTextField
    var isLit = false {
        didSet {
            name.textColor = isLit ? MacTheme.Color.label : MacTheme.Color.secondaryLabel
            setAccessibilityValue(isLit ? NSNumber(value: true) : nil)
            needsDisplay = true
        }
    }

    init(_ avatar: BrandMark, tier: PowerTier, title: String, onPress: @escaping () -> Void) {
        self.tier = tier
        name = RowKit.label(title, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        super.init(onPress: onPress)
        let face = AgentFaceView(size: .shown(40), power: AvatarDoor.power)
        face.show(.showing(avatar, at: tier), icon: nil, seed: "\(avatar.rawValue)\(tier.rawValue)")
        for part in [face, name] {
            part.translatesAutoresizingMaskIntoConstraints = false
            addSubview(part)
        }
        NSLayoutConstraint.activate([
            face.topAnchor.constraint(equalTo: topAnchor, constant: 16),
            face.centerXAnchor.constraint(equalTo: centerXAnchor),
            name.topAnchor.constraint(equalTo: face.bottomAnchor, constant: 8),
            name.centerXAnchor.constraint(equalTo: centerXAnchor),
            name.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
        ])
        setAccessibilityLabel(title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        guard isLit else { return }
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 12, yRadius: 12)
        MacTheme.Color.accent.withAlphaComponent(0.14).setFill()
        shape.fill()
        shape.lineWidth = 2
        MacTheme.Color.accent.setStroke()
        shape.stroke()
    }
}
