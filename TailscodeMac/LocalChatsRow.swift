import AppKit
import TailscodeCore

/// This Mac's own chats where its servers are managed: the switch that shows them, and while they are
/// on show, setting the Mac up to answer them and choosing their folder again.
///
/// A Mac where Claude Code was never used has no such row, and neither has one whose server lists the
/// same chats already.
@MainActor
final class LocalChatsRow: FillingStack {
    private let toggle = NSSwitch()
    private let title = NSTextField(labelWithString: MacLocalChats.reading.switchTitle)
    private let detail = MacDialogs.detailLabel("", wraps: true)
    private let verbs = NSStackView()
    private lazy var setUp = RowKit.ActionButton(title: MacLocalChats.reading.setUpToAnswer) { [weak self] in
        LocalAnswerDesk.shared.ask(.nothing, over: self?.window)
    }
    private lazy var choose = RowKit.ActionButton(title: MacLocalChats.reading.chooseFolder) { [weak self] in
        self?.show()
    }

    init() {
        super.init(topDown: false, stretches: true)
        spacing = MacTheme.Spacing.s
        toggle.controlSize = .small
        toggle.target = self
        toggle.action = #selector(flipped)
        toggle.setAccessibilityLabel(title.stringValue)
        let words = NSStackView(views: [title, detail])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        let line = NSStackView(views: [words, RowKit.spacer(), toggle])
        line.orientation = .horizontal
        line.spacing = MacTheme.Spacing.s
        verbs.orientation = .horizontal
        verbs.spacing = MacTheme.Spacing.s
        verbs.setViews([setUp, choose, RowKit.spacer()], in: .leading)
        addArrangedSubview(line)
        addArrangedSubview(verbs)
        isHidden = true
        applyTheme()
    }

    func applyTheme() {
        title.font = MacTheme.Ramp.font(.panelLabel)
        title.textColor = MacTheme.Color.label
        detail.font = MacTheme.Ramp.font(.panelFootnote)
        detail.textColor = MacTheme.Color.secondaryLabel
    }

    func refresh() {
        let reading = MacLocalChats.reading
        let isShown = MacLocalChats.current != nil
        let isLost = isShown && ServerDirectory.shared.hasLostLocalChats
        toggle.state = isShown ? .on : .off
        detail.stringValue = isLost ? reading.goneDetail : isShown ? reading.machineDetail : reading.offerDetail(count: nil)
        verbs.isHidden = !isShown
        choose.isHidden = !isLost
        guard isShown || MacLocalChats.isKept else {
            isHidden = true
            return
        }
        guard !isShown else {
            isHidden = false
            return
        }
        let connected = ServerDirectory.shared.servers
        Task {
            let isServed = await LocalChats.isServed(by: connected)
            guard MacLocalChats.current == nil else { return }
            isHidden = isServed
        }
    }

    @objc private func flipped() {
        guard toggle.state == .off else { return show() }
        LocalAnswerDesk.shared.hub?.stopLocalChats()
        refresh()
    }

    /// A panel put away with nothing chosen leaves the switch where it was.
    private func show() {
        LocalAnswerDesk.shared.hub?.showLocalChats(over: window) { [weak self] in self?.refresh() }
    }
}
