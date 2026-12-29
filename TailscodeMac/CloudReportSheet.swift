import AppKit
import MidgarBoard
import MidgarBoardUI
import MidgarCore
import TailscodeCore

/// Says that a cloud picture is wrong, through the board that Report a Bug has, where the answer comes too.
@MainActor
final class CloudReportSheet: CloudSheet {
    private let picture: ImageGenPicture
    private let image: CGImage?
    private let sent: @MainActor () -> Void
    private var reason: CloudReport.Reason?
    private var rows: [NSButton] = []
    private let withPicture = NSButton(checkboxWithTitle: CloudWords.reportPicture, target: nil, action: nil)
    private lazy var send = Self.button(CloudWords.reportSend, prominent: true) { [weak self] in self?.sendPressed() }
    private lazy var later = Self.button(Localized.text("Cancel")) { [weak self] in self?.cancel() }
    private lazy var trouble = Self.words("", .panelFootnote, MacTheme.Color.danger)

    /// Whether there is anybody to send it to.
    static var isPossible: Bool { MidgarBugBoard.model != nil }

    /// - Parameter sent: runs once it has left and the sheet has gone.
    static func present(_ picture: ImageGenPicture, over host: NSWindow?, sent: @escaping @MainActor () -> Void) {
        Task { [weak host] in
            let image = await Task.detached(priority: .userInitiated) {
                FileManager.default.contents(atPath: picture.path).flatMap { ImageLibrary.downsample($0, longestSide: 180) }
            }.value
            CloudReportSheet(picture, image: image, sent: sent).rise(over: host)
        }
    }

    private init(_ picture: ImageGenPicture, image: CGImage?, sent: @escaping @MainActor () -> Void) {
        self.picture = picture
        self.image = image
        self.sent = sent
        super.init(title: CloudWords.reportTitle)
    }

    override func fill() {
        add(Self.headline(CloudWords.reportTitle), gap: MacTheme.Spacing.xs)
        add(Self.words(CloudWords.reportQuestion, .panelDetail, MacTheme.Color.secondaryLabel), gap: 14)
        rows = CloudReport.Reason.allCases.map { reason in
            let row = NSButton(radioButtonWithTitle: reason.title, target: self, action: #selector(chosen(_:)))
            row.font = MacTheme.Ramp.font(.panelLabel)
            row.identifier = NSUserInterfaceItemIdentifier(reason.rawValue)
            return row
        }
        let list = Self.stack(rows, spacing: 10)
        add(list, gap: 18)
        add(pictureRow)
        trouble.isHidden = true
        foot.addArrangedSubview(trouble)
        send.keyEquivalent = "\r"
        send.isEnabled = false
        send.setAccessibilityIdentifier("cloud.report.send")
        addButtons([later, send])
        foot.addArrangedSubview(Self.words(CloudWords.reportNote, .panelFootnote, MacTheme.Color.secondaryLabel))
    }

    private var pictureRow: NSView {
        withPicture.state = .on
        withPicture.font = MacTheme.Ramp.font(.panelLabel)
        withPicture.setAccessibilityHelp(CloudWords.reportPictureNote)
        let side: CGFloat = 48
        let room = CloudCard.inside - (image == nil ? 0 : side + MacTheme.Spacing.m)
        let words = Self.stack(
            [withPicture, Self.words(CloudWords.reportPictureNote, .panelFootnote, MacTheme.Color.secondaryLabel, width: room)],
            spacing: 2)
        guard let image else { return CloudCard([words]) }
        let small = NSView()
        small.wantsLayer = true
        small.layer?.contents = image
        small.layer?.contentsGravity = .resizeAspectFill
        small.layer?.cornerRadius = 8
        small.layer?.cornerCurve = .continuous
        small.layer?.masksToBounds = true
        small.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            small.widthAnchor.constraint(equalToConstant: side), small.heightAnchor.constraint(equalToConstant: side),
        ])
        return CloudCard([Self.stack([small, words], spacing: MacTheme.Spacing.m, across: true)])
    }

    @objc private func chosen(_ row: NSButton) {
        reason = row.identifier.flatMap { CloudReport.Reason(rawValue: $0.rawValue) }
        send.isEnabled = reason != nil
    }

    private func sendPressed() {
        guard let reason, let board = MidgarBugBoard.model, !isHeld else { return }
        hold(true)
        trouble.isHidden = true
        settle()
        let picture = self.picture
        let takesPicture = withPicture.state == .on
        Task { [weak self] in
            var pictures: [MidgarBoardPicture] = []
            if takesPicture {
                let data = await Task.detached { FileManager.default.contents(atPath: picture.path) }.value
                if let data, let added = await board.add(data) { pictures.append(added) }
            }
            let ticket = board.send(
                MidgarBoardDraft(text: CloudReport.text(reason, of: picture), pictures: pictures), through: .menu)
            guard let self else { return }
            self.hold(false)
            guard ticket != nil else {
                self.trouble.stringValue = CloudWords.reportFailed
                self.trouble.isHidden = false
                return self.settle()
            }
            MidgarLog.info("cloud: a picture was reported: \(reason.rawValue)", category: .ui)
            self.close(then: self.sent)
        }
    }

    private func hold(_ isHeld: Bool) {
        self.isHeld = isHeld
        for control in rows + [withPicture, later, send] { control.isEnabled = !isHeld }
    }
}
