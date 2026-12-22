import AppKit
import ObjectiveC
import TailscodeCore

/// The controller page of Settings: the pad that is connected as a live picture, how it is read, and what every
/// button does, each changed by pressing the button it is to have.
@MainActor
final class ControllerPane: NSObject {
    private static var key: UInt8 = 0

    private let picture = PadPictureView()
    private let name = NSTextField(labelWithString: "")
    private let state = MacDialogs.detailLabel("", wraps: true)
    private let uses = NSSwitch()
    private let swaps = NSSwitch()
    private let rumbles = NSSwitch()
    private let reach = NSSegmentedControl(labels: PadReach.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil)
    private let restore = NSButton(title: PadWords.restoreAll, target: nil, action: nil)
    private var rows: [PadBindingRow] = []
    private var hidden: [NSView] = []
    private var map = PadMapFile.load()
    private var pad = PadHub.shared.pad
    private var ear: PadHub.Listening?
    private var recorder: PadRecordingSheet?
    private weak var column: NSStackView?

    /// Fills `column` with the page and ties this pane's life to it.
    static func fill(_ column: NSStackView) {
        let pane = ControllerPane()
        objc_setAssociatedObject(column, &key, pane, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        pane.build(into: column)
    }

    private func build(into column: NSStackView) {
        self.column = column
        func wide(_ view: NSView, isPartOfUse: Bool = true) {
            column.addArrangedSubview(view)
            view.identifier = SettingsColumnsView.stretchID
            if isPartOfUse { hidden.append(view) }
        }
        column.addArrangedSubview(MacDialogs.sectionHeader(PadWords.title))
        wide(picture, isPartOfUse: false)
        name.font = MacTheme.Ramp.font(.cardTitle)
        name.alignment = .center
        state.alignment = .center
        wide(name, isPartOfUse: false)
        wide(state, isPartOfUse: false)
        column.setCustomSpacing(18, after: state)
        wide(row(PadWords.switchTitle, PadWords.switchDetail, uses, #selector(usesChanged)), isPartOfUse: false)
        wide(row(PadWords.swapsTitle, PadWords.swapsDetail, swaps, #selector(swapsChanged)))
        wide(row(PadWords.reachTitle, PadWords.reachDetail, reach, #selector(reachChanged)))
        wide(row(PadWords.rumblesTitle, PadWords.rumblesDetail, rumbles, #selector(rumblesChanged)))
        for section in PadMapEditor.sections() {
            let header = MacDialogs.sectionHeader(section.group.title)
            column.setCustomSpacing(18, after: column.arrangedSubviews.last ?? column)
            column.addArrangedSubview(header)
            hidden.append(header)
            for definition in section.definitions {
                let row = PadBindingRow(id: definition.id, title: definition.title)
                row.onPress = { [weak self] in self?.record(definition.id, keeps: false) }
                row.offers = { [weak self] in self?.menu(of: definition.id) }
                rows.append(row)
                wide(row)
            }
        }
        column.setCustomSpacing(18, after: column.arrangedSubviews.last ?? column)
        restore.target = self
        restore.action = #selector(restoreAll)
        column.addArrangedSubview(restore)
        hidden.append(restore)
        wide(MacDialogs.detailLabel(PadWords.file, wraps: true))
        ear = PadHub.shared.listen { [weak self] event in
            switch event.kind {
            case .arrived, .left: DispatchQueue.main.async { self?.render() }
            default: break
            }
        }
        render()
    }

    private func row(_ title: String, _ detail: String, _ control: NSControl, _ action: Selector) -> NSView {
        let heading = NSTextField(labelWithString: title)
        heading.font = MacTheme.Ramp.font(.panelLabel)
        let text = NSStackView(views: [heading, MacDialogs.detailLabel(detail, wraps: true)])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        text.setContentHuggingPriority(.init(1), for: .horizontal)
        control.target = self
        control.action = action
        control.setAccessibilityLabel(title)
        control.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [text, control])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        return row
    }

    private func render() {
        pad = PadHub.shared.pad
        let setting = PadPreferences.current
        picture.show(pad)
        name.stringValue = pad?.name ?? PadWords.none
        let battery = pad?.battery.map(PadWords.battery)
        state.stringValue = pad == nil ? PadWords.noneDetail
            : [battery, PadWords.pressSomething, pad?.canRumble == false ? PadWords.noRumble : nil].compactMap { $0 }.joined(separator: " · ")
        uses.state = setting.isOn ? .on : .off
        swaps.state = setting.swaps ? .on : .off
        rumbles.state = setting.rumbles ? .on : .off
        reach.selectedSegment = PadReach.allCases.firstIndex(of: setting.reach) ?? 1
        for view in hidden { view.isHidden = !setting.isOn }
        for row in rows { row.show(presses(of: row.id), on: pad?.kind ?? .xbox) }
        restore.isEnabled = PadRegistry.all.contains { PadMapEditor.isCustomized($0.id, in: map) }
    }

    private func presses(of id: String) -> [PadPress] {
        var seen: Set<PadPress> = []
        return (map.specs[id] ?? []).compactMap { PadPress.parse($0)?.press }.filter { seen.insert($0).inserted }
    }

    private func change(_ setting: (inout PadSetting) -> Void) {
        var now = PadPreferences.current
        setting(&now)
        PadPreferences.current = now
        PadDriver.shared.adopt()
        render()
    }

    @objc private func usesChanged() { change { $0.isOn = uses.state == .on } }
    @objc private func swapsChanged() { change { $0.swaps = swaps.state == .on } }
    @objc private func rumblesChanged() { change { $0.rumbles = rumbles.state == .on } }

    @objc private func reachChanged() {
        guard PadReach.allCases.indices.contains(reach.selectedSegment) else { return }
        change { $0.reach = PadReach.allCases[reach.selectedSegment] }
    }

    @objc private func restoreAll() { write(Dictionary(uniqueKeysWithValues: PadRegistry.all.map { ($0.id, .restoreDefault) })) }

    private func menu(of id: String) -> NSMenu {
        let menu = NSMenu()
        menu.addItem(PadMenuItem(PadWords.change, "gamecontroller") { [weak self] in self?.record(id, keeps: false) })
        menu.addItem(PadMenuItem(PadWords.add, "plus") { [weak self] in self?.record(id, keeps: true) })
        if PadMapEditor.isCustomized(id, in: map) {
            menu.addItem(PadMenuItem(PadWords.restore, "arrow.uturn.backward") { [weak self] in self?.write([id: .restoreDefault]) })
        }
        if let changes = PadMapEditor.clearing(id, in: map) {
            menu.addItem(PadMenuItem(PadWords.clear, "minus.circle") { [weak self] in self?.write(changes) })
        }
        return menu
    }

    private func record(_ id: String, keeps: Bool) {
        guard let window = column?.window, window.attachedSheet == nil else { return }
        recorder = PadRecordingSheet(PadRecording(for: id, keeps: keeps), in: map, on: pad?.kind ?? .xbox) { [weak self] changes in
            if let changes { self?.write(changes) }
            self?.recorder = nil
        }
        recorder?.begin(on: window)
    }

    private func write(_ changes: [String: PadMapFile.Change]) {
        do {
            try PadMapFile.write(changes)
        } catch {
            let alert = NSAlert()
            alert.messageText = PadWords.notSaved
            alert.informativeText = error.localizedDescription
            if let window = column?.window { alert.beginSheetModal(for: window) }
            return
        }
        map = PadMapFile.load()
        PadDriver.shared.adopt()
        render()
    }
}

/// An entry of a menu that knows what it does.
private final class PadMenuItem: NSMenuItem {
    private let does: () -> Void

    init(_ title: String, _ symbol: String, _ does: @escaping () -> Void) {
        self.does = does
        super.init(title: title, action: #selector(chosen), keyEquivalent: "")
        target = self
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    @objc private func chosen() { does() }
}

/// One thing a button can do, with the buttons that do it. A click asks for another.
@MainActor
private final class PadBindingRow: NSView {
    let id: String
    var onPress: (() -> Void)?
    var offers: (() -> NSMenu?)?
    private let title: String
    private let line = NSStackView()
    private var keys: PadKeysView?
    private var isHovered = false { didSet { needsDisplay = true } }

    init(id: String, title: String) {
        self.id = id
        self.title = title
        super.init(frame: .zero)
        let label = NSTextField(labelWithString: title)
        label.font = MacTheme.Ramp.font(.panelLabel)
        label.lineBreakMode = .byTruncatingTail
        label.setContentHuggingPriority(.init(1), for: .horizontal)
        line.orientation = .horizontal
        line.alignment = .centerY
        line.addArrangedSubview(label)
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8), line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            line.topAnchor.constraint(equalTo: topAnchor, constant: 6), line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 32),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ presses: [PadPress], on kind: PadKind) {
        keys?.removeFromSuperview()
        let keys = PadKeysView(presses, on: kind, none: PadWords.unbound, size: 17)
        line.addArrangedSubview(keys)
        self.keys = keys
        setAccessibilityValue(PadKeysView.spoken(presses, on: kind))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
    override func mouseDown(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onPress?() }
    }

    override func menu(for event: NSEvent) -> NSMenu? { offers?() }

    override func accessibilityPerformPress() -> Bool {
        onPress?()
        return true
    }

    override func draw(_ dirty: NSRect) {
        guard isHovered else { return }
        MacTheme.Color.label.withAlphaComponent(0.06).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 8, yRadius: 8).fill()
    }
}
