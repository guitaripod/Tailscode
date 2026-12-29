import MidgarBoard
import MidgarBoardUI
import MidgarCore
import TailscodeCore
import UIKit

/// Says that a cloud picture is wrong, through the board that Report a Bug has, where the answer comes too.
@MainActor
final class CloudReportViewController: CloudPageViewController {
    private let picture: ImageGenPicture
    private let image: UIImage?
    private let sent: @MainActor () -> Void
    private var reason: CloudReport.Reason?
    private var rows: [(reason: CloudReport.Reason, button: UIButton)] = []
    private let withPicture = UISwitch()
    private lazy var send = PrimaryButton(title: CloudWords.reportSend)
    private lazy var trouble = label(nil, .panelFootnote, Theme.Color.danger)

    private init(_ picture: ImageGenPicture, image: UIImage?, sent: @escaping @MainActor () -> Void) {
        self.picture = picture
        self.image = image
        self.sent = sent
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// - Parameter sent: runs once it has left and the sheet has gone.
    static func present(
        _ picture: ImageGenPicture, over presenter: UIViewController, sent: @escaping @MainActor () -> Void
    ) {
        Task { [weak presenter] in
            let image = await Task.detached(priority: .userInitiated) {
                FileManager.default.contents(atPath: picture.path).flatMap { ImageLibrary.downsample($0, longestSide: 180) }
            }.value
            guard let presenter else { return }
            CloudReportViewController(picture, image: image.map { UIImage(cgImage: $0) }, sent: sent)
                .rise(over: presenter)
        }
    }

    /// Whether there is anybody to send it to.
    static var isPossible: Bool { MidgarBugBoard.model != nil }

    override func fill() {
        head(CloudWords.reportTitle)
        column.addArrangedSubview(label(CloudWords.reportQuestion, .panelDetail, Theme.Color.secondaryLabel))
        let list = card([], spacing: 0)
        list.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0)
        for reason in CloudReport.Reason.allCases {
            let button = UIButton(type: .system)
            button.addAction(
                UIAction { [weak self] _ in
                    Theme.Haptics.selection()
                    self?.choose(reason)
                }, for: .touchUpInside)
            rows.append((reason, button))
            list.addArrangedSubview(button)
        }
        column.addArrangedSubview(list)
        column.setCustomSpacing(Theme.Spacing.l, after: list)
        column.addArrangedSubview(pictureRow)
        trouble.isHidden = true
        trouble.textAlignment = .center
        send.addAction(UIAction { [weak self] _ in self?.sendPressed() }, for: .touchUpInside)
        send.accessibilityIdentifier = "cloud.report.send"
        let note = label(CloudWords.reportNote, .panelFootnote, Theme.Color.secondaryLabel)
        note.textAlignment = .center
        [trouble, send, note].forEach(foot.addArrangedSubview)
        foot.setCustomSpacing(Theme.Spacing.s, after: send)
        dress()
    }

    private var pictureRow: UIView {
        let thumbnail = UIImageView(image: image)
        thumbnail.contentMode = .scaleAspectFill
        thumbnail.clipsToBounds = true
        thumbnail.layer.cornerRadius = 8
        thumbnail.layer.cornerCurve = .continuous
        thumbnail.isAccessibilityElement = false
        thumbnail.isHidden = image == nil
        NSLayoutConstraint.activate([
            thumbnail.widthAnchor.constraint(equalToConstant: 48), thumbnail.heightAnchor.constraint(equalToConstant: 48),
        ])
        let title = label(CloudWords.reportPicture, .panelLabel)
        let note = label(CloudWords.reportPictureNote, .panelFootnote, Theme.Color.secondaryLabel)
        for words in [title, note] { words.isAccessibilityElement = false }
        let words = UIStackView(arrangedSubviews: [title, note])
        words.axis = .vertical
        words.spacing = 1
        withPicture.isOn = true
        withPicture.onTintColor = Theme.Color.accent
        withPicture.accessibilityLabel = CloudWords.reportPicture
        withPicture.accessibilityHint = CloudWords.reportPictureNote
        withPicture.setContentCompressionResistancePriority(.required, for: .horizontal)
        withPicture.setContentHuggingPriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [thumbnail, words, withPicture])
        row.spacing = Theme.Spacing.m
        row.alignment = .center
        let ground = card([row])
        ground.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 16)
        return ground
    }

    private func choose(_ next: CloudReport.Reason) {
        reason = next
        dress()
    }

    private func dress() {
        for (reason, button) in rows {
            let isChosen = reason == self.reason
            var look = UIButton.Configuration.plain()
            look.title = reason.title
            look.baseForegroundColor = Theme.Color.label
            look.contentInsets = NSDirectionalEdgeInsets(top: 13, leading: 16, bottom: 13, trailing: 16)
            look.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                var next = attributes
                next.font = Theme.Ramp.font(.panelLabel)
                return next
            }
            look.image = UIImage(systemName: isChosen ? "checkmark.circle.fill" : "circle")
            look.imageColorTransformer = UIConfigurationColorTransformer { _ in
                isChosen ? Theme.Color.accent : Theme.Color.tertiaryLabel
            }
            look.imagePadding = Theme.Spacing.m
            button.configuration = look
            button.contentHorizontalAlignment = .leading
            button.accessibilityTraits = isChosen ? [.button, .selected] : .button
        }
        send.isEnabled = reason != nil
    }

    private func sendPressed() {
        guard let reason, let board = MidgarBugBoard.model else { return }
        Theme.Haptics.tap()
        send.setLoading(true)
        trouble.isHidden = true
        let picture = self.picture
        let takesPicture = withPicture.isOn
        Task { [weak self] in
            var pictures: [MidgarBoardPicture] = []
            if takesPicture {
                let data = await Task.detached { FileManager.default.contents(atPath: picture.path) }.value
                if let data, let added = await board.add(data) { pictures.append(added) }
            }
            let ticket = await board.send(
                MidgarBoardDraft(text: CloudReport.text(reason, of: picture), pictures: pictures), through: .menu)
            guard let self else { return }
            guard ticket != nil else {
                Theme.Haptics.warning()
                self.send.setLoading(false)
                self.trouble.text = CloudWords.reportFailed
                self.trouble.isHidden = false
                UIAccessibility.post(notification: .announcement, argument: CloudWords.reportFailed)
                return
            }
            MidgarLog.info("cloud: a picture was reported: \(reason.rawValue)", category: .ui)
            Theme.Haptics.success()
            let sent = self.sent
            self.dismiss(animated: true) { sent() }
        }
    }
}
