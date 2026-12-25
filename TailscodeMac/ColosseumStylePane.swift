import AppKit
import TailscodeCore

/// Everything there is to choose about the Colosseum, as Core words it. A choice is kept the moment it
/// is made and the world behind the pane follows it, and one made anywhere else shows here.
@MainActor
final class ColosseumStylePane: NSViewController {
    static let width: CGFloat = 340

    private(set) var controls: [ColosseumSetting: NSControl] = [:]
    private let sound = RaidSoundRows()

    init() { super.init(nibName: nil, bundle: nil) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = MacTheme.Spacing.s
        let edge = MacTheme.Spacing.l
        column.edgeInsets = NSEdgeInsets(top: edge, left: edge, bottom: edge, right: edge)
        column.translatesAutoresizingMaskIntoConstraints = false
        for group in ColosseumSetting.Group.allCases {
            if let title = group.title {
                if let last = column.arrangedSubviews.last { column.setCustomSpacing(MacTheme.Spacing.l, after: last) }
                column.addArrangedSubview(note(title))
            }
            for setting in group.settings {
                column.addArrangedSubview(row(setting))
                if let words = setting.note { column.addArrangedSubview(note(words)) }
            }
            if group == .world { addSound(to: column) }
        }
        addGuide(to: column)
        let root = NSView()
        root.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: root.leadingAnchor), column.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            column.topAnchor.constraint(equalTo: root.topAnchor), column.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            column.widthAnchor.constraint(equalToConstant: Self.width),
        ])
        view = root
        sync()
        NotificationCenter.default.addObserver(self, selector: #selector(sync), name: ColosseumStyleStore.didChange, object: nil)
    }

    /// What the Colosseum is for and what it cannot know, at the foot where every choice ends.
    private func addGuide(to column: NSStackView) {
        if let last = column.arrangedSubviews.last { column.setCustomSpacing(MacTheme.Spacing.l, after: last) }
        let words = NSTextField(labelWithString: FeatureGuide.title)
        words.font = MacTheme.Font.body()
        let row = NSStackView(views: [words, RowKit.spacer(), GuideButton { MacGuide.show(.colosseum, beside: $0) }])
        row.widthAnchor.constraint(equalToConstant: Self.width - 2 * MacTheme.Spacing.l).isActive = true
        column.addArrangedSubview(row)
    }

    /// The raid's sound, under the world it is heard in.
    private func addSound(to column: NSStackView) {
        if let last = column.arrangedSubviews.last { column.setCustomSpacing(MacTheme.Spacing.l, after: last) }
        column.addArrangedSubview(note(RaidSoundWords.title))
        for row in sound.rows() {
            row.widthAnchor.constraint(equalToConstant: Self.width - 2 * MacTheme.Spacing.l).isActive = true
            column.addArrangedSubview(row)
        }
    }

    private func note(_ words: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: words)
        label.font = MacTheme.Ramp.font(.panelFootnote)
        label.textColor = MacTheme.Color.secondaryLabel
        label.preferredMaxLayoutWidth = Self.width - 2 * MacTheme.Spacing.l
        return label
    }

    private func row(_ setting: ColosseumSetting) -> NSView {
        let label = NSTextField(labelWithString: setting.title)
        label.font = MacTheme.Ramp.font(.control)
        label.lineBreakMode = .byTruncatingTail
        label.setContentHuggingPriority(.defaultLow, for: .horizontal)
        label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        let control = setting.choices.isEmpty ? toggle(setting) : choices(setting)
        control.setAccessibilityLabel(setting.title)
        control.setAccessibilityIdentifier("colosseum.style." + setting.id)
        controls[setting] = control
        control.setContentHuggingPriority(.required, for: .horizontal)
        let row = NSStackView(views: [label, control])
        row.distribution = .fill
        row.spacing = MacTheme.Spacing.s
        row.widthAnchor.constraint(equalToConstant: Self.width - 2 * MacTheme.Spacing.l).isActive = true
        return row
    }

    private func toggle(_ setting: ColosseumSetting) -> NSControl {
        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(chosen(_:))
        return toggle
    }

    private func choices(_ setting: ColosseumSetting) -> NSControl {
        let popup = NSPopUpButton(frame: .zero, pullsDown: false)
        popup.addItems(withTitles: setting.choices)
        popup.target = self
        popup.action = #selector(chosen(_:))
        return popup
    }

    @objc private func chosen(_ sender: NSControl) {
        guard let setting = controls.first(where: { $0.value === sender })?.key else { return }
        let index = (sender as? NSPopUpButton)?.indexOfSelectedItem ?? ((sender as? NSSwitch)?.state == .on ? 1 : 0)
        ColosseumStyleStore.save(setting.choosing(index, in: ColosseumStyleStore.current))
    }

    @objc private func sync() {
        let style = ColosseumStyleStore.current
        for (setting, control) in controls {
            let index = setting.chosen(in: style)
            if let popup = control as? NSPopUpButton { popup.selectItem(at: index) } else { (control as? NSSwitch)?.state = index == 1 ? .on : .off }
        }
    }
}
