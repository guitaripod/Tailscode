import AppKit
import TailscodeCore

/// The level a waiting message goes with, drawn under its words as a quiet chip that opens the
/// model's ladder. A pick changes that message alone; the row redraws with the new word at once,
/// before the server holding it has answered.
@MainActor
final class QueuedLevelChip: NSButton {
    private let face: QueueLevelFace
    private let pick: (String?) -> Void

    init(face: QueueLevelFace, pick: @escaping (String?) -> Void) {
        self.face = face
        self.pick = pick
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .inline
        setButtonType(.momentaryChange)
        translatesAutoresizingMaskIntoConstraints = false
        attributedTitle = Self.title(face.label)
        target = self
        action = #selector(open)
        toolTip = QueueReading.effortMenuTitle
        setAccessibilityLabel(face.spoken)
        setAccessibilityHelp(QueueReading.effortMenuTitle)
        setContentHuggingPriority(.required, for: .horizontal)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .pointingHand)
    }

    private static func title(_ label: String) -> NSAttributedString {
        let font = MacTheme.Ramp.font(.hint)
        let ink = MacTheme.Color.secondaryLabel
        let line = NSMutableAttributedString(
            attributedString: RowKit.symbolText("slider.horizontal.3", label, font: font, color: ink))
        line.append(
            NSAttributedString(string: " ⌄", attributes: [.font: font, .foregroundColor: ink]))
        return line
    }

    @objc private func open() {
        let menu = NSMenu(title: QueueReading.effortMenuTitle)
        menu.autoenablesItems = false
        let header = NSMenuItem(title: QueueReading.effortMenuTitle, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        var held: NSMenuItem?
        for item in face.rungs {
            let level = item.rung.level
            let entry = ClosureMenuItem(title: item.rung.title) { [pick] in
                guard !item.held else { return }
                MacHaptics.shared.play(.selection)
                pick(level)
            }
            entry.state = item.held ? .on : .off
            entry.toolTip = item.rung.caption
            if item.held { held = entry }
            menu.addItem(entry)
        }
        menu.popUp(positioning: held, at: NSPoint(x: 0, y: bounds.height + 2), in: self)
    }
}
