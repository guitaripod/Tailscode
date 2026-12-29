import AppKit
import MidgarCore
import TailscodeCore

/// The guide on the Mac: a help button on a feature's own window opens what the feature is for and
/// what it cannot do beside the button, and Settings holds every part on one page.
@MainActor
enum MacGuide {
    /// What a page offers under its words, where the way past a limit is a press.
    struct Offer {
        let title: String
        let action: @MainActor () -> Void
    }

    static var distribution: ParityDistribution {
        #if TAILSCODE_MAS
            return .appStore
        #else
            return .direct
        #endif
    }

    /// The parts this copy has, group by group.
    static var groups: [(title: String, areas: [FeatureArea])] {
        FeatureArea.Group.allCases.map { group in
            (
                group.title,
                FeatureGuide.areas(in: group, distribution: distribution, evidence: ParityManifest.evidence(for:))
                    .filter { $0 != .deviceChat || DeviceChatDesk.shared.isExplained }
            )
        }.filter { !$0.areas.isEmpty }
    }

    /// The system's own round help button in the window's title bar, there for as long as the window is.
    /// - Parameter area: asked at the press, for a window whose page changes under one bar.
    static func install(in window: NSWindow, area: @escaping @MainActor () -> FeatureArea?) {
        let holder = NSTitlebarAccessoryViewController()
        holder.layoutAttribute = .trailing
        let button = GuideButton { button in
            guard let area = area() else { return open() }
            show(area, beside: button)
        }
        let frame = NSView(frame: NSRect(x: 0, y: 0, width: 36, height: 28))
        button.translatesAutoresizingMaskIntoConstraints = false
        frame.addSubview(button)
        NSLayoutConstraint.activate([
            button.centerYAnchor.constraint(equalTo: frame.centerYAnchor),
            button.trailingAnchor.constraint(equalTo: frame.trailingAnchor, constant: -MacTheme.Spacing.s),
        ])
        holder.view = frame
        window.addTitlebarAccessoryViewController(holder)
    }

    static func show(
        _ area: FeatureArea, standing: String? = nil, offer: Offer? = nil, answers: [FirstPictureAnswer] = [],
        beside anchor: NSView
    ) {
        MidgarLog.info("guide: opened \(area.rawValue)", category: .ui)
        let popover = NSPopover()
        popover.behavior = .transient
        let page = GuidePageView(area: area, standing: standing, offer: offer, answers: answers) { [weak popover] in popover?.close() }
        let controller = NSViewController()
        controller.view = page
        popover.contentViewController = controller
        popover.contentSize = page.fittingSize
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
    }

    /// Every part at once, on its page in Settings.
    static func open() {
        (NSApp.delegate as? AppDelegate)?.main?.presentPreferences(page: PreferencesWindow.page(named: "guide"))
    }

    /// The page in Settings: each group a section, each part its name, its reason and its limits.
    static func fill(_ column: NSStackView, gap: () -> Void) {
        for group in groups {
            gap()
            column.addArrangedSubview(MacDialogs.sectionHeader(group.title))
            for area in group.areas {
                let words = GuideWordsView(area: area, showsTitle: true)
                column.addArrangedSubview(words)
                words.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -48).isActive = true
            }
        }
    }
}

/// The round question mark the system uses for help.
@MainActor
final class GuideButton: NSButton {
    private let pressed: @MainActor (NSView) -> Void

    init(_ pressed: @escaping @MainActor (NSView) -> Void) {
        self.pressed = pressed
        super.init(frame: .zero)
        bezelStyle = .helpButton
        title = ""
        controlSize = .small
        target = self
        action = #selector(press)
        toolTip = FeatureGuide.title
        setAccessibilityLabel(FeatureGuide.title)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func press() { pressed(self) }
}

/// A part's reason and limits as lines that wrap to the width they are given.
@MainActor
final class GuideWordsView: NSStackView {
    init(area: FeatureArea, showsTitle: Bool, wrapsAt width: CGFloat? = nil) {
        super.init(frame: .zero)
        let guide = area.guide
        orientation = .vertical
        alignment = .leading
        spacing = MacTheme.Spacing.s
        translatesAutoresizingMaskIntoConstraints = false
        if showsTitle {
            let title = Self.label(guide.title, font: MacTheme.Font.emphasis(), color: MacTheme.Color.label, width: width)
            title.setAccessibilityRole(.staticText)
            addArrangedSubview(title)
            if let standing = area.standing {
                addArrangedSubview(
                    Self.label(standing, font: MacTheme.Font.body(), color: MacTheme.Color.warning, width: width))
            }
        }
        let purpose = Self.label(
            guide.purpose, font: MacTheme.Font.body(), color: MacTheme.Color.label, width: width)
        addArrangedSubview(purpose)
        setCustomSpacing(MacTheme.Spacing.m, after: purpose)
        for limit in guide.limits { addArrangedSubview(Self.limit(limit, width: width)) }
        edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: MacTheme.Spacing.m, right: 0)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private static func limit(_ words: String, width: CGFloat?) -> NSView {
        let mark = NSTextField(labelWithString: "–")
        mark.font = MacTheme.Font.body()
        mark.textColor = MacTheme.Color.tertiaryLabel
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setAccessibilityElement(false)
        let row = NSStackView(views: [
            mark, label(words, font: MacTheme.Font.body(), color: MacTheme.Color.secondaryLabel, width: width.map { $0 - 20 }),
        ])
        row.alignment = .firstBaseline
        row.spacing = MacTheme.Spacing.s
        return row
    }

    static func label(_ words: String, font: NSFont, color: NSColor, width: CGFloat?) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: words)
        label.font = font
        label.textColor = color
        label.isSelectable = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let width {
            label.preferredMaxLayoutWidth = width
            label.widthAnchor.constraint(lessThanOrEqualToConstant: width).isActive = true
        }
        return label
    }
}

/// One part's page, as the help button opens it.
@MainActor
final class GuidePageView: NSStackView {
    private static let width: CGFloat = 340

    /// - Parameter answers: what somebody new to the part would ask before they begin. A page that has them is about
    ///   them, and the limits stay on the part's own page.
    init(
        area: FeatureArea, standing: String?, offer: MacGuide.Offer?, answers: [FirstPictureAnswer] = [],
        close: @escaping @MainActor () -> Void
    ) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = MacTheme.Spacing.m
        edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        let title = NSTextField(labelWithString: area.guide.title)
        title.font = MacTheme.Ramp.font(.cardTitle)
        title.textColor = MacTheme.Color.label
        let head = NSStackView(views: [title])
        head.orientation = .vertical
        head.alignment = .leading
        head.spacing = 2
        if let standing = standing ?? area.standing {
            head.addArrangedSubview(
                GuideWordsView.label(
                    standing, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel,
                    width: Self.width))
        }
        addArrangedSubview(head)
        for answer in answers { addArrangedSubview(Self.block(answer)) }
        if answers.isEmpty { addArrangedSubview(GuideWordsView(area: area, showsTitle: false, wrapsAt: Self.width)) }
        let all = RowKit.ActionButton(title: Localized.text("Every part of Tailscode")) {
            close()
            MacGuide.open()
        }
        var buttons: [NSView] = [all]
        if let offer {
            buttons.append(RowKit.spacer())
            buttons.append(
                RowKit.ActionButton(title: offer.title) {
                    close()
                    offer.action()
                })
        }
        let row = NSStackView(views: buttons)
        row.orientation = .horizontal
        addArrangedSubview(row)
        row.widthAnchor.constraint(equalToConstant: Self.width).isActive = true
    }

    private static func block(_ answer: FirstPictureAnswer) -> NSView {
        let question = GuideWordsView.label(
            answer.question, font: MacTheme.Font.emphasis(), color: MacTheme.Color.label, width: width)
        let words = GuideWordsView.label(
            answer.answer, font: MacTheme.Font.body(), color: MacTheme.Color.secondaryLabel, width: width)
        let stack = NSStackView(views: [question, words])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        return stack
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}
