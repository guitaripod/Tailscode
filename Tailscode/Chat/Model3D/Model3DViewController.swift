import ARKit
import CodingAgentKit
import QuickLook
import TailscodeCore
import UIKit

/// A model at full size, over the chat or beside it: turned with one finger, moved with two, its parts
/// named into the message, and stood in the room.
///
/// Beside a chat it stays while the agent works, and the next version takes its place.
final class Model3DViewController: UIViewController {
    let model: Model3DFrameView
    var backend: (any CodingAgentBackend)?
    var onClose: (() -> Void)?
    var onShare: ((FileReference, UIView) -> Void)?
    /// It left the screen by a swipe or a gesture nobody here answered.
    var onGone: (() -> Void)?

    private let titleLabel = UILabel()
    private let detailLabel = UILabel()
    private let play = Model3DViewController.button()
    private let home = Model3DViewController.button()
    private let room = Model3DViewController.button()
    private let close = Model3DViewController.button()
    private let more = Model3DViewController.button()
    private let foot = UIStackView()
    private let isPanel: Bool
    private var standing: Task<Void, Never>?
    private var roomFile: URL?

    /// `isPanel` is the page beside a chat, which lies outside the chat's safe area and has no use for
    /// what of it reaches in here.
    init(_ model: Model3DFrameView, isPanel: Bool) {
        self.model = model
        self.isPanel = isPanel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A round button in the ink of the page: before Liquid Glass the shared look is the accent on grey,
    /// which is hard to read over a picture.
    private static func button() -> UIButton {
        var look = Theme.Glass.buttonConfiguration()
        if #unavailable(iOS 26.0) { look.baseForegroundColor = Theme.Color.label }
        return UIButton(configuration: look)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        if isPanel {
            viewRespectsSystemMinimumLayoutMargins = false
            view.insetsLayoutMarginsFromSafeArea = false
            view.directionalLayoutMargins = .zero
        }
        view.backgroundColor = Theme.Color.groupedBackground
        model.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(model)
        titleLabel.font = Theme.Ramp.font(.rowTitleStrong)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        detailLabel.font = Theme.Ramp.font(.panelFootnote)
        layHead()
        layFoot()
        let room = isPanel ? view.layoutMarginsGuide : view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            model.topAnchor.constraint(equalTo: view.topAnchor),
            model.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            model.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            model.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            foot.centerXAnchor.constraint(equalTo: room.centerXAnchor),
            foot.bottomAnchor.constraint(equalTo: room.bottomAnchor, constant: -Theme.Spacing.m),
            foot.widthAnchor.constraint(lessThanOrEqualTo: room.widthAnchor, constant: -2 * Theme.Spacing.m),
        ])
        model.onChange = { [weak self] in self?.sync() }
        relabel()
    }

    /// What it is called between the way out and what can be done with its file.
    private func layHead() {
        close.configuration?.image = UIImage(systemName: "xmark")
        close.accessibilityLabel = String(localized: "Close")
        close.addAction(UIAction { [weak self] _ in
            Theme.Haptics.tap()
            self?.onClose?()
        }, for: .primaryActionTriggered)
        more.configuration?.image = UIImage(systemName: "ellipsis")
        more.accessibilityLabel = String(localized: "More")
        more.showsMenuAsPrimaryAction = true
        more.menu = UIMenu(children: [
            UIDeferredMenuElement.offered { [weak self] give in give(self?.verbs() ?? []) }
        ])
        titleLabel.textAlignment = .center
        detailLabel.textAlignment = .center
        let words = UIStackView(arrangedSubviews: [titleLabel, detailLabel])
        words.axis = .vertical
        words.isUserInteractionEnabled = false
        for part in [close, words, more] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        let room = isPanel ? view.layoutMarginsGuide : view.safeAreaLayoutGuide
        let edge = isPanel ? Theme.Spacing.m : Theme.Spacing.l
        for button in [close, more] {
            NSLayoutConstraint.activate([
                button.widthAnchor.constraint(equalToConstant: 44),
                button.heightAnchor.constraint(equalToConstant: 44),
                button.topAnchor.constraint(equalTo: room.topAnchor, constant: isPanel ? edge : Theme.Spacing.xs),
            ])
            button.isPointerInteractionEnabled = true
        }
        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: room.leadingAnchor, constant: edge),
            more.trailingAnchor.constraint(equalTo: room.trailingAnchor, constant: -edge),
            words.centerYAnchor.constraint(equalTo: close.centerYAnchor),
            words.leadingAnchor.constraint(equalTo: close.trailingAnchor, constant: Theme.Spacing.s),
            words.trailingAnchor.constraint(equalTo: more.leadingAnchor, constant: -Theme.Spacing.s),
        ])
    }

    private func layFoot() {
        room.configuration?.title = Model3DReading.roomTitle
        room.configuration?.image = UIImage(systemName: "arkit")
        room.configuration?.imagePadding = Theme.Spacing.s
        room.configuration?.titleLineBreakMode = .byTruncatingTail
        room.setContentCompressionResistancePriority(.required - 1, for: .horizontal)
        home.configuration?.image = UIImage(systemName: "arrow.counterclockwise")
        home.accessibilityLabel = Model3DReading.homeTitle
        room.addAction(UIAction { [weak self] _ in self?.standInRoom() }, for: .primaryActionTriggered)
        home.addAction(UIAction { [weak self] _ in
            Theme.Haptics.tap()
            self?.model.surface.goHome()
        }, for: .primaryActionTriggered)
        play.addAction(UIAction { [weak self] _ in
            guard let surface = self?.model.surface else { return }
            Theme.Haptics.tap()
            surface.play(!surface.isPlaying)
        }, for: .primaryActionTriggered)
        [play, room, home].forEach(foot.addArrangedSubview)
        foot.spacing = Theme.Spacing.s
        foot.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(foot)
        for button in [play, room, home] {
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
            button.isPointerInteractionEnabled = true
        }
        for button in [play, home] { button.widthAnchor.constraint(equalToConstant: 48).isActive = true }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let wanted = view.bounds.maxY - foot.frame.minY + Theme.Spacing.s
        if abs(model.chipLift - wanted) > 0.5 { model.chipLift = wanted }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed { onGone?() }
    }

    func relabel() {
        guard isViewLoaded, let file = model.surface.file, let facts = model.surface.held?.facts else { return }
        titleLabel.text = MediaTileReading.name(of: file)
        detailLabel.text = Model3DReading.detail(facts)
        detailLabel.isHidden = detailLabel.text?.isEmpty != false
        let backdrop = facts.isClear ? nil : facts.backdrop
        overrideUserInterfaceStyle = Self.style(over: backdrop)
        let ink = backdrop == nil ? Theme.Color.label : .label
        titleLabel.textColor = ink
        detailLabel.textColor = ink.withAlphaComponent(0.8)
        model.relabel()
        sync()
    }

    /// Dark words over a light backdrop and light ones over a dark one, whatever the app wears. They are the
    /// system's own black and white there: a theme's ink is made for its own page.
    private static func style(over backdrop: SIMD3<Double>?) -> UIUserInterfaceStyle {
        guard let backdrop else { return .unspecified }
        let light = (0..<3).map { pow(max(0, backdrop[$0]), 2.2) }
        return light[0] * 0.2126 + light[1] * 0.7152 + light[2] * 0.0722 > 0.18 ? .light : .dark
    }

    private func sync() {
        let surface = model.surface
        play.isHidden = !surface.canPlay
        play.configuration?.image = UIImage(systemName: surface.isPlaying ? "pause.fill" : "play.fill")
        play.accessibilityLabel = surface.isPlaying ? Model3DReading.pauseTitle : Model3DReading.playTitle
        home.isHidden = !surface.isMoved
    }

    private func verbs() -> [UIMenuElement] {
        guard let file = model.surface.file else { return [] }
        return Model3DMenu.file(file) { [weak self] in
            guard let self else { return }
            self.onShare?(file, self.more)
        }
    }

    /// The model at its real size on the floor or the table, in Apple's own viewer.
    func standInRoom() {
        guard standing == nil, let file = model.surface.file else { return }
        Theme.Haptics.tap()
        room.configuration?.showsActivityIndicator = true
        let backend = backend
        standing = Task { [weak self] in
            defer {
                self?.standing = nil
                self?.room.configuration?.showsActivityIndicator = false
            }
            do {
                let copy = try await Model3DShelf.shared.room(for: file, backend: backend)
                guard let self, !Task.isCancelled, self.view.window != nil else { return }
                self.roomFile = try Model3DRoom.named(copy, as: MediaTileReading.name(of: file))
                let viewer = QLPreviewController()
                viewer.dataSource = self
                self.present(viewer, animated: true)
            } catch {
                self?.model.say(Model3DReading.words(Model3DFailure(error), name: MediaTileReading.name(of: file)), isDone: false)
            }
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(closeByKey)),
            UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(turnByKey(_:))),
            UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(turnByKey(_:))),
            UIKeyCommand(input: UIKeyCommand.inputUpArrow, modifierFlags: [], action: #selector(turnByKey(_:))),
            UIKeyCommand(input: UIKeyCommand.inputDownArrow, modifierFlags: [], action: #selector(turnByKey(_:))),
            UIKeyCommand(input: "+", modifierFlags: [], action: #selector(turnByKey(_:))),
            UIKeyCommand(input: "-", modifierFlags: [], action: #selector(turnByKey(_:))),
        ]
    }

    @objc private func closeByKey() { onClose?() }

    @objc private func turnByKey(_ key: UIKeyCommand) {
        let step = 0.08
        switch key.input {
        case UIKeyCommand.inputLeftArrow: model.surface.nudge(across: step, down: 0)
        case UIKeyCommand.inputRightArrow: model.surface.nudge(across: -step, down: 0)
        case UIKeyCommand.inputUpArrow: model.surface.nudge(across: 0, down: step)
        case UIKeyCommand.inputDownArrow: model.surface.nudge(across: 0, down: -step)
        case "+": model.surface.zoom(by: 1.2)
        default: model.surface.zoom(by: 1 / 1.2)
        }
    }
}

extension Model3DViewController: QLPreviewControllerDataSource {
    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { roomFile == nil ? 0 : 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        ARQuickLookPreviewItem(fileAt: roomFile ?? URL(fileURLWithPath: "/"))
    }
}

/// The copy of a model that goes into a room, under the model's own name: Apple's viewer shows the
/// name of the file it is given.
enum Model3DRoom {
    static func named(_ copy: URL, as name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("model-room", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let bare = (name as NSString).deletingPathExtension
        let target = folder.appendingPathComponent(bare.isEmpty ? "model" : bare).appendingPathExtension("usdz")
        try FileManager.default.linkItem(at: copy, to: target)
        return target
    }
}

/// What can be done with a model's file, in the same rows wherever it is asked.
enum Model3DMenu {
    @MainActor
    static func file(_ file: FileReference, share: @escaping () -> Void) -> [UIMenuElement] {
        [
            UIAction(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up")) { _ in share() },
            UIAction(title: String(localized: "Copy path"), image: UIImage(systemName: "doc.on.doc")) { _ in
                UIPasteboard.general.string = ServerFile.path(of: file) ?? file.path
            },
        ]
    }

    @MainActor
    static func card(
        _ file: FileReference, on frame: Model3DFrameView, share: @escaping () -> Void
    ) -> UIContextMenuConfiguration {
        UIContextMenuConfiguration.offering { [weak frame] _ in
            var looks: [UIMenuElement] = [
                UIAction(
                    title: Model3DReading.openTitle, image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")
                ) { _ in frame?.onOpen?() }
            ]
            if frame?.surface.isMoved == true {
                looks.append(UIAction(
                    title: Model3DReading.homeTitle, image: UIImage(systemName: "arrow.counterclockwise")
                ) { _ in frame?.surface.goHome() })
            }
            return UIMenu(children: [
                UIMenu(options: .displayInline, children: looks), UIMenu(options: .displayInline, children: Self.file(file, share: share)),
            ])
        }
    }
}
