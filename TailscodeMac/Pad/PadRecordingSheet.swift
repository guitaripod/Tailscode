import AppKit
import TailscodeCore

/// The sheet that waits for the button something is to have, and asks before it takes one from something else.
@MainActor
final class PadRecordingSheet: NSObject {
    private let window: NSWindow
    private let map: PadMap
    private let kind: PadKind
    private var done: (([String: PadMapFile.Change]?) -> Void)?
    private var recording: PadRecording?
    private var link: CADisplayLink?
    private var taking: [String: PadMapFile.Change]?

    private let detail = NSTextField(wrappingLabelWithString: PadWords.recordingDetail)
    private let keys = NSStackView()
    private let left = NSProgressIndicator()
    private let take = NSButton(title: PadWords.takeIt, target: nil, action: nil)
    private let cancel = NSButton(title: Localized.text("Cancel"), target: nil, action: nil)

    init(_ recording: PadRecording, in map: PadMap, on kind: PadKind, done: @escaping ([String: PadMapFile.Change]?) -> Void) {
        self.recording = recording
        self.map = map
        self.kind = kind
        self.done = done
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 220), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        let heading = NSTextField(wrappingLabelWithString: PadWords.recording(PadRegistry.definition(recording.id)?.title ?? recording.id))
        heading.font = MacTheme.Ramp.font(.cardTitle)
        heading.alignment = .center
        detail.font = MacTheme.Ramp.font(.panelLabel)
        detail.textColor = MacTheme.Color.secondaryLabel
        detail.alignment = .center
        keys.heightAnchor.constraint(equalToConstant: 44).isActive = true
        left.style = .bar
        left.isIndeterminate = false
        left.minValue = 0
        left.maxValue = 1
        left.doubleValue = 1
        cancel.keyEquivalent = "\u{1b}"
        cancel.target = self
        cancel.action = #selector(givenUp)
        take.target = self
        take.action = #selector(finish)
        take.keyEquivalent = "\r"
        take.isHidden = true
        let buttons = NSStackView(views: [cancel, take])
        buttons.spacing = MacTheme.Spacing.m
        let column = NSStackView(views: [heading, detail, keys, left, buttons])
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 22, right: 28)
        left.widthAnchor.constraint(equalToConstant: 260).isActive = true
        for text in [heading, detail] { text.widthAnchor.constraint(equalToConstant: 364).isActive = true }
        window.contentView = column
        say(nil)
    }

    func begin(on parent: NSWindow) {
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
        parent.beginSheet(window) { [weak self] _ in
            guard let self else { return }
            stop()
            done?(taking)
            done = nil
        }
        let link = window.contentView?.displayLink(target: self, selector: #selector(beat))
        link?.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 60, preferred: 30)
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    private func stop() {
        link?.invalidate()
        link = nil
        recording = nil
    }

    @objc private func beat() {
        switch recording?.step(in: map) {
        case .waiting(let press, let share):
            if let press { say(press) }
            left.doubleValue = share
        case .refused(let why):
            detail.stringValue = why
            detail.textColor = MacTheme.Color.warning
            say(nil)
            PadHub.shared.rumble(.refuse)
        case .offered(.free(let press, let changes)):
            say(press)
            taking = changes
            finish()
        case .offered(.taken(let press, let owners, let changes)):
            say(press)
            stop()
            taking = changes
            detail.stringValue = PadWords.has(owners.map(\.title))
            detail.textColor = MacTheme.Color.label
            left.isHidden = true
            take.isHidden = false
            window.layoutIfNeeded()
            PadDriver.shared.stand(on: take)
            NSAccessibility.post(element: detail, notification: .layoutChanged)
        case .offered(.refused), nil: break
        case .lapsed: givenUp()
        }
    }

    @objc private func givenUp() {
        taking = nil
        window.sheetParent?.endSheet(window)
    }

    @objc private func finish() {
        guard taking != nil else { return }
        PadHub.shared.rumble(.settled)
        window.sheetParent?.endSheet(window)
    }

    private func say(_ press: PadPress?) {
        for view in keys.arrangedSubviews { view.removeFromSuperview() }
        keys.addArrangedSubview(PadKeysView(press.map { [$0] } ?? [], on: kind, none: "…", size: 30))
    }
}
