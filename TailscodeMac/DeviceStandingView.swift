import AppKit
import TailscodeCore

/// What the model inside this Mac cannot do, over the box of every chat with it for good: nothing
/// puts it away. Its help button opens the model's page of the guide, and the button at its end
/// takes the conversation to an agent.
@MainActor
final class DeviceStandingView: NSStackView {
    var onAgent: (@MainActor () -> Void)?
    private let detail = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .centerY
        spacing = MacTheme.Spacing.s
        edgeInsets = NSEdgeInsets(
            top: MacTheme.Spacing.s, left: MacTheme.Spacing.m, bottom: MacTheme.Spacing.s, right: MacTheme.Spacing.m)
        translatesAutoresizingMaskIntoConstraints = false
        let title = NSTextField(labelWithString: DeviceChatWords.headline)
        title.font = MacTheme.Font.emphasis()
        title.textColor = MacTheme.Color.label
        title.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
        detail.font = MacTheme.Ramp.font(.panelFootnote)
        detail.textColor = MacTheme.Color.secondaryLabel
        detail.lineBreakMode = .byTruncatingTail
        detail.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let words = NSStackView(views: [title, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 1
        let help = GuideButton { [weak self] button in
            guard let self else { return }
            MacGuide.show(
                .deviceChat, standing: self.detail.stringValue,
                offer: MacGuide.Offer(title: DeviceChatWords.continueWithAgent) { [weak self] in self?.onAgent?() },
                beside: button)
        }
        let agent = RowKit.ActionButton(title: DeviceChatWords.toAgent) { [weak self] in self?.onAgent?() }
        agent.setAccessibilityLabel(DeviceChatWords.continueWithAgent)
        for view in [help, words, RowKit.spacer(), agent] { addArrangedSubview(view) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Says how much of the model's memory the chat has used, or why the model cannot answer now.
    func show(used: Int?) {
        let words = DeviceChatWords.standing(used: used)
        guard detail.stringValue != words else { return }
        detail.stringValue = words
        detail.toolTip = words
    }
}
