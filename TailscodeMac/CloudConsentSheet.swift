import AppKit
import TailscodeCore

/// What leaves the network with a cloud picture, asked once before the first one does. The words are Core's and
/// belong to a version of the agreement. No key agrees: only a press on the button does.
@MainActor
final class CloudConsentSheet: CloudSheet {
    private let agreed: @MainActor () -> Void
    private lazy var agree = Self.button(CloudWords.agree, prominent: true) { [weak self] in self?.agreePressed() }
    private lazy var later = Self.button(CloudWords.notNow) { [weak self] in self?.cancel() }
    private lazy var trouble = Self.words("", .panelFootnote, MacTheme.Color.danger)

    /// - Parameter agreed: what goes on once the sheet has gone.
    static func present(over host: NSWindow?, agreed: @escaping @MainActor () -> Void) {
        CloudConsentSheet(agreed: agreed).rise(over: host)
    }

    private init(agreed: @escaping @MainActor () -> Void) {
        self.agreed = agreed
        super.init(title: CloudWords.consentTitle)
    }

    override func fill() {
        add(Self.headline(CloudWords.consentTitle), gap: MacTheme.Spacing.xs)
        add(Self.words(CloudWords.consentBody, .panelDetail, MacTheme.Color.secondaryLabel), gap: 20)
        for fact in CloudWords.consentFacts { add(row(fact), gap: MacTheme.Spacing.l) }
        trouble.isHidden = true
        foot.addArrangedSubview(trouble)
        agree.setAccessibilityIdentifier("cloud.agree")
        addButtons([later, agree], beside: nil)
        foot.addArrangedSubview(Self.links)
    }

    private func row(_ fact: CloudWords.Fact) -> NSView {
        let room = Self.inside - 24 - MacTheme.Spacing.m
        let words = Self.stack(
            [
                Self.words(fact.title, .rowTitleStrong, width: room),
                Self.words(fact.detail, .panelDetail, MacTheme.Color.secondaryLabel, width: room),
            ], spacing: 2)
        let row = Self.stack([Self.mark(fact.symbol), words], spacing: MacTheme.Spacing.m, across: true)
        row.alignment = .top
        return row
    }

    private func agreePressed() {
        guard !isHeld else { return }
        hold(true)
        trouble.isHidden = true
        settle()
        Task { [weak self] in
            do {
                try await CloudDesk.shared.agree()
                guard let self else { return }
                self.hold(false)
                self.close(then: self.agreed)
            } catch {
                guard let self else { return }
                self.hold(false)
                self.trouble.stringValue = (error as? CloudRefusal ?? CloudRefusal(.silent)).title
                self.trouble.isHidden = false
                self.settle()
                NSAccessibility.post(
                    element: self.window, notification: .announcementRequested,
                    userInfo: [.announcement: self.trouble.stringValue])
            }
        }
    }

    private func hold(_ isHeld: Bool) {
        self.isHeld = isHeld
        agree.isEnabled = !isHeld
        later.isEnabled = !isHeld
    }
}
