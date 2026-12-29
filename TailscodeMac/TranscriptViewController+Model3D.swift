import AppKit
import CodingAgentKit
import MidgarCore
import TailscodeCore

/// The transcript's side of the models in it: the frame each row shows one in, and where an open one
/// stands.
extension TranscriptViewController: Model3DHosting {
    func wireModels() {
        context.requestModel = { [weak self] file, again in
            Model3DShelf.shared.read(file, backend: self?.backend, again: again)
        }
        context.modelFrame = { [weak self] file, held, key in
            guard let self else { return nil }
            let frame = self.modelDesk.frame(for: file, held: held, row: key, spare: nil)
            frame.onLeave = { [weak self] in self?.modelDesk.left($0) }
            frame.onMenu = { [weak self, weak frame] in
                guard let self, let frame else { return nil }
                return self.modelMenu(for: file, on: frame)
            }
            return frame
        }
        context.modelDrag = { [weak self] in self?.modelInHand($0) }
        modelRoom.onShare = { [weak self] change in self?.keepingEnd(change) }
    }

    /// Gives the chat a page of another size. Somebody reading its end stays there, over the box.
    private func keepingEnd(_ change: () -> Void) {
        let isAtEnd = followsBottom
        change()
        view.layoutSubtreeIfNeeded()
        guard isAtEnd else { return }
        setFollowing(true)
        pinToBottom()
    }

    var modelBackend: (any CodingAgentBackend)? { backend }
    var modelDraft: String { composer.currentText }

    var modelFiles: [FileReference] {
        lastFullRows.compactMap { row in
            guard case .file(let file, let mine, _) = row.kind, !mine, MediaKind.of(file) == .model else { return nil }
            return file
        }
    }

    func putInDraft(part: String) {
        let text = composer.editor.textView
        let caret = min(text.selectedRange().location, (text.string as NSString).length)
        let before = (text.string as NSString).substring(to: caret).last
        composer.insertText(Model3DMention.insertion(of: part, after: before))
    }

    func takeFromDraft(part: String) {
        let text = composer.editor.textView.string
        guard let range = Model3DMention.range(of: part, in: text) else { return }
        composer.editor.deleteRange(NSRange(range, in: text))
    }

    /// The rows that show a model the shelf has learned of are drawn again, once for each thing it is.
    func modelSettled(_ key: String) {
        guard isViewLoaded else { return }
        replaceRows { row in
            guard case .file(let file, let mine, _) = row.kind, !mine, MediaKind.of(file) == .model else { return false }
            return Model3DShelf.key(file) == key
        }
    }
}

/// Where an open model stands.
extension TranscriptViewController {
    func stand(_ frame: Model3DFrameView, file: FileReference, held: Model3DShelf.Held) {
        let panel = Model3DPanelView(frame)
        panel.onClose = { [weak self] in self?.modelDesk.close() }
        panel.onDrag = { [weak self, weak frame] in frame?.surface.file.flatMap { self?.modelInHand($0) } }
        panel.blenderTitle = { [weak self, weak frame] in frame?.surface.file.flatMap { self?.blenderTitle(for: $0) } }
        panel.onBlender = { [weak self, weak frame] in
            guard let file = frame?.surface.file else { return }
            self?.openInBlender(file)
        }
        let menu: () -> NSMenu? = { [weak self, weak frame] in
            guard let self, let frame, let file = frame.surface.file else { return nil }
            return self.modelMenu(for: file, on: frame)
        }
        panel.onMenu = menu
        frame.onMenu = menu
        panel.relabel()
        modelRoom.stand(panel)
    }

    func standing(became file: FileReference, held: Model3DShelf.Held) { modelRoom.panel?.relabel() }

    func putAwayModel() { modelRoom.clear() }

    /// Escape, once nobody is writing: the open model goes. Whether there was one.
    func closeModel() -> Bool {
        guard modelDesk.open != nil else { return false }
        modelDesk.close()
        return true
    }
}

/// The two halves of a pane while a model is open: the chat, and the model at its side or, in a slim
/// pane, over it. Without a model it is the chat alone, edge to edge.
@MainActor
final class Model3DRoomView: DropForwardingView {
    let chat: NSView
    /// Runs a change of how the room is shared.
    var onShare: ((() -> Void) -> Void)?
    private(set) var panel: Model3DPanelView?
    private let edge = Model3DEdgeView()
    private var placed: [NSLayoutConstraint] = []
    private var isBeside = true
    /// The narrowest pane a chat and a model stand side by side in; in a slimmer one the model stands
    /// over the chat.
    private static let sharedWidth: CGFloat = 760
    private static let gap: CGFloat = 10
    /// The model's part of the room, beside the chat and over it, as it was last left.
    private static var shares: (beside: CGFloat, over: CGFloat) = (0.48, 0.44)

    init(chat: NSView) {
        self.chat = chat
        super.init(frame: .zero)
        wantsLayer = true
        chat.translatesAutoresizingMaskIntoConstraints = false
        addSubview(chat)
        edge.onDrag = { [weak self] in self?.moveEdge($0) }
        place()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func stand(_ panel: Model3DPanelView) {
        self.panel?.removeFromSuperview()
        self.panel = panel
        isBeside = bounds.width >= Self.sharedWidth
        share {
            addSubview(panel)
            addSubview(edge)
            place()
        }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        panel.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            panel.animator().alphaValue = 1
        }
    }

    func clear() {
        share {
            panel?.removeFromSuperview()
            edge.removeFromSuperview()
            panel = nil
            place()
        }
    }

    private func share(_ change: () -> Void) {
        if let onShare { onShare(change) } else { change() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard panel != nil, isBeside != (newSize.width >= Self.sharedWidth) else { return }
        isBeside.toggle()
        needsUpdateConstraints = true
    }

    override func updateConstraints() {
        if panel != nil, isBeside != edge.isUpright { place() }
        super.updateConstraints()
    }

    fileprivate func moveEdge(_ step: CGSize) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if isBeside {
            Self.shares.beside = min(0.68, max(0.3, Self.shares.beside - step.width / bounds.width))
        } else {
            Self.shares.over = min(0.65, max(0.25, Self.shares.over + step.height / bounds.height))
        }
        share { place() }
    }

    private func place() {
        NSLayoutConstraint.deactivate(placed)
        defer { NSLayoutConstraint.activate(placed) }
        placed = [chat.leadingAnchor.constraint(equalTo: leadingAnchor), chat.bottomAnchor.constraint(equalTo: bottomAnchor)]
        guard let panel else {
            placed += [chat.trailingAnchor.constraint(equalTo: trailingAnchor), chat.topAnchor.constraint(equalTo: topAnchor)]
            return
        }
        let head = panel.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: MacTheme.Spacing.s)
        let side = panel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -MacTheme.Spacing.m)
        edge.isUpright = isBeside
        if isBeside {
            placed += [
                chat.topAnchor.constraint(equalTo: topAnchor),
                chat.trailingAnchor.constraint(equalTo: panel.leadingAnchor),
                panel.widthAnchor.constraint(equalTo: widthAnchor, multiplier: Self.shares.beside),
                panel.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -MacTheme.Spacing.m), head, side,
                edge.trailingAnchor.constraint(equalTo: panel.leadingAnchor),
                edge.widthAnchor.constraint(equalToConstant: Self.gap),
                edge.topAnchor.constraint(equalTo: panel.topAnchor), edge.bottomAnchor.constraint(equalTo: panel.bottomAnchor),
            ]
        } else {
            placed += [
                panel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: MacTheme.Spacing.m), head, side,
                panel.heightAnchor.constraint(equalTo: heightAnchor, multiplier: Self.shares.over),
                chat.topAnchor.constraint(equalTo: panel.bottomAnchor, constant: Self.gap),
                chat.trailingAnchor.constraint(equalTo: trailingAnchor),
                edge.topAnchor.constraint(equalTo: panel.bottomAnchor),
                edge.heightAnchor.constraint(equalToConstant: Self.gap),
                edge.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
                edge.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
            ]
        }
    }
}

/// The chat's half of a pane, which measures its own chrome whenever it is laid out: what floats over
/// the transcript can grow without the pane around it changing.
@MainActor
final class ChatSideView: NSView {
    var onLayout: (() -> Void)?

    override func layout() {
        super.layout()
        onLayout?()
    }
}

/// What can be done with a model's file.
extension TranscriptViewController {
    private func modelMenu(for file: FileReference, on frame: Model3DFrameView) -> NSMenu {
        let menu = NSMenu()
        if !frame.isLarge {
            menu.addItem(ClosureMenuItem(title: Model3DReading.openTitle) { [weak frame] in frame?.onOpen?() })
        }
        if frame.surface.isMoved {
            menu.addItem(ClosureMenuItem(title: Model3DReading.homeTitle) { [weak frame] in frame?.surface.goHome() })
        }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        if let title = blenderTitle(for: file) {
            menu.addItem(ClosureMenuItem(title: title) { [weak self] in self?.openInBlender(file) })
        }
        menu.addItem(ClosureMenuItem(title: Localized.text("Save to Downloads")) { [weak self] in self?.saveModel(file) })
        menu.addItem(ClosureMenuItem(title: Localized.text("Share…")) { [weak self, weak frame] in
            guard let frame else { return }
            self?.shareModel(file, from: frame)
        })
        menu.addItem(ClosureMenuItem(title: Localized.text("Copy path")) { [weak self] in
            RowKit.copyToClipboard(ServerFile.path(of: file) ?? file.path ?? "")
            self?.onToast?(Localized.text("Path copied."))
        })
        return menu
    }

    /// The file where it lies on this Mac, for a server that is this Mac. The store's copy of the app is
    /// kept to its own folders, so there it is always a copy.
    private func localModel(_ file: FileReference) -> URL? {
        #if TAILSCODE_MAS
            return nil
        #else
            guard let entry else { return nil }
            return MediaSourcing.localPath(of: file, on: MachineDesk.shared.profile(entry.profileID))
                .map { URL(fileURLWithPath: $0) }
        #endif
    }

    /// What a drag of the file carries: the file itself when it is on this Mac, and otherwise a promise
    /// to fetch it where it is dropped.
    private func modelInHand(_ file: FileReference) -> (any NSPasteboardWriting)? {
        if let local = localModel(file) { return local as NSURL }
        return backend.map { Model3DPromise.shared.provider(for: file, backend: $0) }
    }

    private static var blender: URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.blenderfoundation.blender")
    }

    /// What the way into Blender is called for this file, or nil when this Mac has none or the file is
    /// not Blender's own.
    private func blenderTitle(for file: FileReference) -> String? {
        guard MediaTileReading.name(of: file).lowercased().hasSuffix(".blend"), Self.blender != nil else { return nil }
        return localModel(file) == nil ? Model3DReading.blenderCopyTitle : Model3DReading.blenderTitle
    }

    private func openInBlender(_ file: FileReference) {
        guard let blender = Self.blender else { return }
        let open: @MainActor (URL) -> Void = { url in
            NSWorkspace.shared.open([url], withApplicationAt: blender, configuration: NSWorkspace.OpenConfiguration())
        }
        if let local = localModel(file) { return open(local) }
        fetchModel(file, to: .downloadsDirectory, open)
    }

    private func saveModel(_ file: FileReference) {
        fetchModel(file, to: .downloadsDirectory) { [weak self] in
            self?.onToast?(Localized.text("Saved %@", $0.path))
        }
    }

    private func shareModel(_ file: FileReference, from view: NSView) {
        if let local = localModel(file) { return StudioFiles.share(local, from: view) }
        fetchModel(file, to: nil) { [weak view] in
            guard let view else { return }
            StudioFiles.share($0, from: view)
        }
    }

    /// The file from its server, under its own name in a folder of this Mac: a new name when that one is
    /// taken, and a scratch folder when `folder` is nil.
    private func fetchModel(
        _ file: FileReference, to folder: FileManager.SearchPathDirectory?, _ done: @escaping @MainActor (URL) -> Void
    ) {
        guard let backend else { return }
        let name = MediaTileReading.name(of: file)
        Task { [weak self] in
            do {
                let files = FileManager.default
                let place = try folder.map {
                    try files.url(for: $0, in: .userDomainMask, appropriateFor: nil, create: true)
                } ?? files.temporaryDirectory.appendingPathComponent("named-media-share/\(UUID().uuidString)", isDirectory: true)
                try files.createDirectory(at: place, withIntermediateDirectories: true)
                let target = Self.freeName(name, in: place)
                try await backend.fetchFile(file, to: target)
                done(target)
            } catch {
                MidgarLog.error("could not fetch \(name): \(error)", category: .ui)
                self?.onToast?(Model3DReading.words(Model3DFailure(error), name: name))
            }
        }
    }
}

#if DEBUG
    extension TranscriptViewController {
        /// `model3d=<what>` in ``DriveHooks``: `open=N` stands the Nth model of the transcript in the pane,
        /// `close` puts it away, `live=N` wakes its card, `turn=X,Y` turns the standing one by that share of
        /// its frame, `home` turns it back, `press=NAME` presses a part of it, `play` starts or stops it,
        /// `hover=X,Y` rests a pointer there, and anything else says what stands.
        func driveModel(_ words: String) -> String {
            let parts = words.split(separator: "=", maxSplits: 1).map(String.init)
            let value = parts.count > 1 ? parts[1] : ""
            let numbers = value.split(separator: ",").compactMap { Double($0) }
            let standing = modelDesk.open ?? modelCards.first { $0.surface.isLive || $0.surface.isWaking }
            switch parts.first ?? "" {
            case "open":
                let files = modelFiles
                guard let number = Int(value), files.indices.contains(number) else { return "MODEL3D no such model" }
                modelDesk.open(files[number])
            case "close": _ = closeModel()
            case "live":
                guard let number = Int(value), modelCards.indices.contains(number) else { return "MODEL3D no such card" }
                modelCards[number].surface.wake()
            case "turn" where numbers.count == 2: standing?.surface.nudge(across: numbers[0], down: numbers[1])
            case "hover" where numbers.count == 2:
                standing.map { $0.surface.hover(at: CGPoint(x: numbers[0] * $0.bounds.width, y: numbers[1] * $0.bounds.height)) }
            case "edge" where numbers.count == 2: modelRoom.moveEdge(CGSize(width: numbers[0], height: numbers[1]))
            case "home": standing?.surface.goHome()
            case "press": modelDesk.press(value)
            case "play": standing.map { $0.surface.play(!$0.surface.isPlaying) }
            default: break
            }
            let surface = standing?.surface
            return "MODEL3D \(surface?.file.map(MediaTileReading.name) ?? "none") live=\(surface?.isLive ?? false) "
                + "frames=\(surface?.framesDrawn ?? 0) size=\(surface.map { "\(Int($0.bounds.width))x\(Int($0.bounds.height))" } ?? "-") "
                + "cards=\(modelCards.count) draft=\(composer.currentText) parts=\(surface?.partNames.joined(separator: ", ") ?? "-")"
        }

        private var modelCards: [Model3DFrameView] {
            func found(in view: NSView) -> [Model3DFrameView] {
                (view as? Model3DFrameView).map { [$0] } ?? view.subviews.flatMap(found)
            }
            return rowViews.flatMap(found)
        }
    }
#endif
