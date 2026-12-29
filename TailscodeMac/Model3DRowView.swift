import AppKit
import CodingAgentKit
import TailscodeCore
import UniformTypeIdentifiers

/// A 3D model an agent made, under the words it came with: Blender's picture of it at a picture's
/// width, which turns under the pointer, the way to full size, and what it is under that. The small
/// icon beside its name is the file, to be dragged out. A model that could not be had is one quiet
/// line instead.
@MainActor
final class Model3DRowView: NSView {
    static let widest: CGFloat = 440

    static func make(_ file: FileReference, key: String, context: TranscriptContext) -> NSView {
        let shelf = Model3DShelf.shared
        let name = MediaTileReading.name(of: file)
        switch shelf.state(for: file) {
        case .failed(let failure)?:
            let request = context.requestModel
            return NamedMediaRowView.line(
                Model3DReading.words(failure, name: name),
                retry: failure.isRetryable ? { request?(file, true) } : nil)
        case .ready(let held)?:
            return Model3DRowView(file, name: name, frame: context.modelFrame?(file, held, key), context: context)
        case .reading?, nil:
            context.requestModel?(file, false)
            return Model3DRowView(file, name: name, frame: nil, context: context)
        }
    }

    private let play = Model3DButton("play.fill", Model3DReading.playTitle)

    private init(_ file: FileReference, name: String, frame model: Model3DFrameView?, context: TranscriptContext) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let holder = GroundView(
            cornerRadius: CGFloat(ChatChrome.Radius.control), fill: MacTheme.Color.canvasRaised)
        holder.layer?.masksToBounds = true
        let caption = RowKit.label(
            Model3DReading.caption(name: name, facts: model?.surface.held?.facts),
            font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        caption.lineBreakMode = .byTruncatingMiddle
        caption.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let icon = Model3DFileIcon(name)
        icon.onDrag = { [weak context] in context?.modelDrag?(file) }
        for view in [holder, icon, caption] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        let width = holder.widthAnchor.constraint(equalToConstant: Self.widest)
        width.priority = .init(740)
        NSLayoutConstraint.activate([
            holder.topAnchor.constraint(equalTo: topAnchor),
            holder.leadingAnchor.constraint(equalTo: leadingAnchor),
            holder.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            width,
            holder.heightAnchor.constraint(equalTo: holder.widthAnchor, multiplier: 1 / Model3DOrbit.frame),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor),
            icon.centerYAnchor.constraint(equalTo: caption.centerYAnchor),
            caption.topAnchor.constraint(equalTo: holder.bottomAnchor, constant: 5),
            caption.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 5),
            caption.trailingAnchor.constraint(lessThanOrEqualTo: holder.trailingAnchor),
            caption.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
        ])
        if let model { seat(model, in: holder) } else { wait(in: holder) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private func wait(in holder: NSView) {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)
        let words = RowKit.label(
            Model3DReading.preparing, font: MacTheme.Ramp.font(.panelFootnote), color: MacTheme.Color.secondaryLabel)
        let column = NSStackView(views: [spinner, words])
        column.orientation = .vertical
        column.spacing = MacTheme.Spacing.s
        column.translatesAutoresizingMaskIntoConstraints = false
        holder.addSubview(column)
        NSLayoutConstraint.activate([
            column.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
            column.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
            column.widthAnchor.constraint(lessThanOrEqualTo: holder.widthAnchor, constant: -MacTheme.Spacing.l * 2),
        ])
    }

    private func seat(_ model: Model3DFrameView, in holder: NSView) {
        let open = Model3DButton("arrow.up.left.and.arrow.down.right", Model3DReading.openTitle)
        open.onPress = { [weak model] in model?.onOpen?() }
        play.onPress = { [weak model] in model.map { $0.surface.play(!$0.surface.isPlaying) } }
        model.onChange = { [weak self, weak model] in
            guard let self, let model else { return }
            self.play.shows(playing: model.surface)
        }
        for view in [model, open, play] { holder.addSubview(view) }
        NSLayoutConstraint.activate([
            model.topAnchor.constraint(equalTo: holder.topAnchor),
            model.bottomAnchor.constraint(equalTo: holder.bottomAnchor),
            model.leadingAnchor.constraint(equalTo: holder.leadingAnchor),
            model.trailingAnchor.constraint(equalTo: holder.trailingAnchor),
            open.topAnchor.constraint(equalTo: holder.topAnchor, constant: 8),
            open.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -8),
            play.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -8),
            play.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -8),
        ])
        play.shows(playing: model.surface)
    }
}

/// A round button that stays readable on any picture and costs no blur.
@MainActor
final class Model3DButton: NSView {
    var onPress: (() -> Void)?
    private let button = NSButton()
    private static let side: CGFloat = 26

    init(_ symbol: String, _ title: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        let plate = GroundView(cornerRadius: Self.side / 2, fill: MacTheme.Color.canvas.withAlphaComponent(0.8))
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.contentTintColor = MacTheme.Color.label
        button.refusesFirstResponder = true
        button.target = self
        button.action = #selector(pressed)
        for view in [plate, button] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            NSLayoutConstraint.activate([
                view.topAnchor.constraint(equalTo: topAnchor), view.bottomAnchor.constraint(equalTo: bottomAnchor),
                view.leadingAnchor.constraint(equalTo: leadingAnchor),
                view.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.side), heightAnchor.constraint(equalToConstant: Self.side),
        ])
        wear(symbol, title)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func wear(_ symbol: String, _ title: String) {
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        button.setAccessibilityLabel(title)
        button.toolTip = title
    }

    func shows(playing surface: Model3DSurface) {
        isHidden = !surface.canPlay
        wear(
            surface.isPlaying ? "pause.fill" : "play.fill",
            surface.isPlaying ? Model3DReading.pauseTitle : Model3DReading.playTitle)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .arrow) }

    @objc private func pressed() { onPress?() }
}

/// A model's file as the small icon a document wears in its title bar, to be dragged to the Finder, to
/// Blender or to any app that takes a file.
@MainActor
final class Model3DFileIcon: NSImageView, NSDraggingSource {
    /// What travels in the drag.
    var onDrag: (() -> (any NSPasteboardWriting)?)?

    init(_ name: String) {
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wear(name)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 16), heightAnchor.constraint(equalToConstant: 16),
        ])
        setAccessibilityElement(false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func wear(_ name: String) {
        image = NSWorkspace.shared.icon(for: Self.kind(of: name))
        toolTip = name
    }

    static func kind(of name: String) -> UTType { UTType(filenameExtension: (name as NSString).pathExtension) ?? .data }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {
        guard let writer = onDrag?() else { return }
        let item = NSDraggingItem(pasteboardWriter: writer)
        let spot = convert(event.locationInWindow, from: nil)
        let picture = image?.copy() as? NSImage
        picture?.size = NSSize(width: 32, height: 32)
        item.setDraggingFrame(NSRect(x: spot.x - 16, y: spot.y - 16, width: 32, height: 32), contents: picture)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation { .copy }
}

/// Writes a model's file where Finder or another app asked for it. The promise is kept when the drop
/// lands, so a drag that goes nowhere fetches nothing.
@MainActor
final class Model3DPromise: NSObject, NSFilePromiseProviderDelegate {
    static let shared = Model3DPromise()

    private struct Wanted: Sendable {
        let file: FileReference
        let name: String
        let backend: any CodingAgentBackend
    }

    func provider(for file: FileReference, backend: any CodingAgentBackend) -> NSFilePromiseProvider {
        let name = MediaTileReading.name(of: file)
        let provider = NSFilePromiseProvider(fileType: Model3DFileIcon.kind(of: name).identifier, delegate: self)
        provider.userInfo = Wanted(file: file, name: name, backend: backend)
        return provider
    }

    func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        (provider.userInfo as? Wanted)?.name ?? "model"
    }

    func operationQueue(for provider: NSFilePromiseProvider) -> OperationQueue { .main }

    func filePromiseProvider(
        _ provider: NSFilePromiseProvider, writePromiseTo url: URL, completionHandler: @escaping (Error?) -> Void
    ) {
        nonisolated(unsafe) let finish = completionHandler
        guard let wanted = provider.userInfo as? Wanted else { return finish(CocoaError(.fileNoSuchFile)) }
        Task { @MainActor in
            do {
                try await wanted.backend.fetchFile(wanted.file, to: url)
                finish(nil)
            } catch {
                finish(error)
            }
        }
    }
}
