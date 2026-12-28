import AppKit
import TailscodeCore

/// The one shape a line of Settings has: what it is and what it does on the left, and whatever sets it
/// on the right, level with the middle of the words. The words wrap in the room the control leaves, so
/// no page is wider in one line than in the next.
@MainActor
enum SettingsRow {
    /// The widest a pop-up grows, whatever its longest choice is.
    static let widestPopUp: CGFloat = 260
    static let sliderWidth: CGFloat = 180

    static func make(title: String, detail: String? = nil, trailing: [NSView] = []) -> NSStackView {
        make(title: heading(title), detail: detail.map { MacDialogs.detailLabel($0, wraps: true) }, trailing: trailing)
    }

    /// A row around labels the page keeps hold of, because what they say changes while it is open.
    static func make(title: NSTextField, detail: NSTextField?, trailing: [NSView] = []) -> NSStackView {
        let words = NSStackView(views: [title] + [detail].compactMap { $0 })
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        words.setContentHuggingPriority(.init(1), for: .horizontal)
        for label in words.arrangedSubviews {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            label.widthAnchor.constraint(equalTo: words.widthAnchor).isActive = true
        }
        for control in trailing {
            control.setContentHuggingPriority(.required, for: .horizontal)
            control.setContentCompressionResistancePriority(MacTheme.Layout.belowWindowSize, for: .horizontal)
        }
        let row = NSStackView(views: [words] + trailing)
        row.orientation = .horizontal
        row.alignment = .centerY
        row.distribution = .fill
        row.spacing = MacTheme.Spacing.m
        return row
    }

    static func heading(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = MacTheme.Ramp.font(.panelLabel)
        label.isSelectable = false
        return label
    }

    static func toggle(_ title: String, isOn: Bool = false, target: AnyObject?, action: Selector) -> NSSwitch {
        let toggle = NSSwitch()
        toggle.controlSize = .small
        toggle.state = isOn ? .on : .off
        toggle.target = target
        toggle.action = action
        toggle.setAccessibilityLabel(title)
        return toggle
    }
}
