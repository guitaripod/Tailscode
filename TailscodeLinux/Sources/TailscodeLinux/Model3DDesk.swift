import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The 3D models of one chat pane: a card for each in the transcript, and the one that is open
/// beside it.
///
/// One card is live at a time. Its view is kept here and handed to the row whenever the row is built
/// again, so a streamed word never puts a turned model back. The one beside the chat stays while the
/// agent works, and a new version takes its place without moving the eye.
final class Model3DDesk: @unchecked Sendable {
    static let cardWidth: Int32 = 440

    /// The pane was split another way and has not been laid out so yet: the split is set once more
    /// when it has, because a pane shares its old length out until then.
    var owesShare = false

    private weak var pane: ChatPane?
    private var live: (key: String, view: Model3DView)?
    private var beside: Model3DBeside?
    private var following: Model3DFollowing?
    private var files: [FileReference] = []
    private var named: Set<String> = []
    private var observer: NSObjectProtocol?

    init(_ pane: ChatPane) {
        self.pane = pane
        observer = NotificationCenter.default.addObserver(
            forName: Model3DShelf.didChange, object: nil, queue: nil
        ) { [weak self] note in
            guard let key = note.userInfo?[Model3DShelf.keyInfo] as? String else { return }
            Gtk.onMain { [weak self] in self?.settled(key) }
        }
    }

    deinit { observer.map { NotificationCenter.default.removeObserver($0) } }

    /// The one a check speaks to: the one beside the chat, or the live card.
    var standing: Model3DView? { beside?.view ?? live?.view }

    private func settled(_ key: String) {
        pane?.modelSettled(key)
        openNewer()
    }

    func card(_ file: FileReference, key: String) -> UnsafeMutablePointer<GtkWidget> {
        let name = MediaTileReading.name(of: file)
        switch Model3DShelf.shared.state(for: file) {
        case nil:
            Model3DShelf.shared.read(file, backend: pane?.backend)
            return Self.waiting(name)
        case .reading:
            return Self.waiting(name)
        case .failed(let failure):
            return failed(failure, name: name, file: file)
        case .ready(let held):
            return card(file, held: held, key: key)
        }
    }

    /// A card: the model's frame over the line that says what it is. It is as wide as its column up
    /// to ``cardWidth``, keeps the frame's shape on the way down, and never widens the column.
    private static func card(
        of frame: UnsafeMutablePointer<GtkWidget>, over foot: UnsafeMutablePointer<GtkWidget>
    ) -> UnsafeMutablePointer<GtkWidget> {
        gtk_widget_set_hexpand(frame, 1)
        gtk_widget_set_vexpand(frame, 1)
        let shelf = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_box_append(ptr(shelf), frame)
        let aspect = tailscode_aspect_new(Model3DOrbit.frame, cardWidth)!
        tailscode_aspect_set_child(aspect, shelf)
        let column = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 4)
        gtk_widget_set_halign(column, GTK_ALIGN_START)
        gtk_box_append(ptr(column), aspect)
        gtk_box_append(ptr(column), foot)
        return column
    }

    /// The line under a card. It asks for no width of its own, so a long name is cut to the card.
    private static func caption(_ words: String) -> UnsafeMutablePointer<GtkWidget> {
        let caption = Gtk.label(words, css: "row-detail", selectable: false)
        gtk_label_set_ellipsize(op(caption), PANGO_ELLIPSIZE_MIDDLE)
        gtk_label_set_max_width_chars(op(caption), 1)
        gtk_widget_set_hexpand(caption, 1)
        return caption
    }

    static func waiting(_ name: String) -> UnsafeMutablePointer<GtkWidget> {
        let frame = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        Gtk.addClass(frame, "model-frame")
        let label = Gtk.label(Model3DReading.preparing, css: "dim", selectable: false)
        gtk_widget_set_halign(label, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(label, GTK_ALIGN_CENTER)
        gtk_widget_set_vexpand(label, 1)
        gtk_box_append(ptr(frame), label)
        return card(of: frame, over: caption(Model3DReading.caption(name: name, facts: nil)))
    }

    /// The quiet line a model stands as when it could not be had. One that may come on a second try is
    /// a press that tries.
    private func failed(
        _ failure: Model3DFailure, name: String, file: FileReference
    ) -> UnsafeMutablePointer<GtkWidget> {
        let words = Gtk.label(Model3DReading.words(failure, name: name), css: "media-missing", selectable: false)
        guard failure.isRetryable else { return words }
        let button = gtk_button_new()!
        Gtk.addClass(button, "flat")
        gtk_widget_set_halign(button, GTK_ALIGN_START)
        gtk_button_set_child(ptr(button), words)
        Gtk.connect(UnsafeMutableRawPointer(button), "clicked") { [weak self] in
            Gtk.onMain { [weak self] in Model3DShelf.shared.read(file, backend: self?.pane?.backend, again: true) }
        }
        return button
    }

    private func card(
        _ file: FileReference, held: Model3DShelf.Held, key: String
    ) -> UnsafeMutablePointer<GtkWidget> {
        let view: Model3DView
        if let live, live.key == key, Model3DShelf.key(live.view.file) == Model3DShelf.key(file) {
            view = live.view
            Self.lift(view.root)
        } else {
            view = made(file, held: held, isLarge: false)
            view.onWake = { [weak self, weak view] in
                guard let self, let view else { return }
                if let live = self.live, live.view !== view { live.view.sleep() }
                self.live = (key, view)
            }
        }
        let foot = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        gtk_box_append(
            ptr(foot),
            Self.caption(Model3DReading.caption(name: MediaTileReading.name(of: file), facts: held.facts)))
        if view.canPlay { gtk_box_append(ptr(foot), Self.playButton(for: view)) }
        gtk_box_append(
            ptr(foot),
            Self.button("⤢", Model3DReading.openTitle) { [weak self] in self?.open(file) })
        let card = Self.card(of: view.root, over: foot)
        view.live(asLongAs: card)
        return card
    }

    /// A view that knows this pane: what a press on a part does, what its menu offers.
    private func made(_ file: FileReference, held: Model3DShelf.Held, isLarge: Bool) -> Model3DView {
        let view = Model3DView(file: file, held: held, isLarge: isLarge)
        view.backend = pane?.backend
        view.name(named)
        view.onLive = { [weak self] in self?.pane.map { self?.draftMoved($0.composerText()) } }
        view.onTap = { [weak self, weak view] part in
            Gtk.onMain { [weak self, weak view] in
                guard let self, let view else { return }
                self.press(part, in: view)
            }
        }
        let bits = UInt(bitPattern: view.root)
        Gtk.onRightClickCapture(view.root) { [weak self, weak view] x, y in
            Gtk.onMain { [weak self, weak view] in
                guard let self, let view, let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
                self.menu(for: view, on: ptr(raw), x: x, y: y, isLarge: isLarge)
            }
        }
        return view
    }

    static func button(
        _ glyph: String, _ title: String, _ act: @escaping @Sendable () -> Void
    ) -> UnsafeMutablePointer<GtkWidget> {
        let button = Gtk.button(glyph, css: ["flat", "model-button"], onClick: { Gtk.onMain(act) })
        Tip.set(button, title)
        tailscode_set_accessible_label(button, title)
        gtk_widget_set_focus_on_click(button, 0)
        gtk_widget_set_valign(button, GTK_ALIGN_CENTER)
        return button
    }

    static func playButton(for view: Model3DView) -> UnsafeMutablePointer<GtkWidget> {
        let button = button(view.isPlaying ? "⏸" : "▶", Model3DReading.playTitle) { [weak view] in
            guard let view else { return }
            view.play(!view.isPlaying)
        }
        let hold = Gtk.WeakWidget(button)
        view.onPlaying = { [weak view] in
            guard let view, let button = hold.widget else { return }
            gtk_button_set_label(ptr(button), view.isPlaying ? "⏸" : "▶")
            let title = view.isPlaying ? Model3DReading.pauseTitle : Model3DReading.playTitle
            Tip.set(button, title)
            tailscode_set_accessible_label(button, title)
        }
        return button
    }

    /// Takes a view out of the row it was in, for the row that takes its place.
    static func lift(_ widget: UnsafeMutablePointer<GtkWidget>) {
        guard let parent = gtk_widget_get_parent(widget) else { return }
        gtk_box_remove(ptr(parent), widget)
    }

    private func press(_ part: String, in view: Model3DView) {
        guard let pane else { return }
        let wasIn = Model3DMention.isIn(pane.composerText(), part)
        if wasIn { pane.takeFromComposer(part) } else { pane.putInComposer(part) }
        view.say(wasIn ? Model3DReading.removed(part) : Model3DReading.added(part), for: 1600)
    }

    /// The words in the box changed: the parts they name stay lit.
    func draftMoved(_ words: String) {
        let names = Set([live?.view, beside?.view].compactMap { $0 }.flatMap(\.partNames))
        let found = words.contains("`") ? names.filter { Model3DMention.isIn(words, $0) } : Set<String>()
        named = found
        live?.view.name(found)
        beside?.view.name(found)
    }

    func open(_ file: FileReference) {
        guard let pane, let held = Model3DShelf.shared.held(for: file) else { return }
        files = Self.models(in: pane.lastFullRows)
        following = Model3DFollowing(file, among: files)
        if let beside {
            beside.show(file, held: held)
            return
        }
        let view = made(file, held: held, isLarge: true)
        let beside = Model3DBeside(view) { [weak self] in self?.close() }
        beside.onBlender = { [weak self, weak view] in
            guard let self, let view else { return }
            self.openInBlender(view.file)
        }
        view.onResize = { [weak pane] in pane?.turnTranscriptPaned() }
        self.beside = beside
        pane.stand(beside.root)
        live?.view.sleep()
        view.wake()
    }

    func close() {
        guard let beside else { return }
        self.beside = nil
        following = nil
        beside.view.sleep()
        pane?.stand(nil)
    }

    /// The conversation moved: an open model gives way to a newer version of itself.
    func transcriptMoved(_ rows: [TranscriptRow]) {
        guard beside != nil else { return }
        files = Self.models(in: rows)
        openNewer()
    }

    private static func models(in rows: [TranscriptRow]) -> [FileReference] {
        rows.compactMap { row in
            guard case .file(let file, let mine) = row.kind, !mine, MediaKind.of(file) == .model else { return nil }
            return file
        }
    }

    private func openNewer() {
        guard let beside, let newer = following?.newer(in: files) else { return }
        guard let held = Model3DShelf.shared.held(for: newer) else {
            return Model3DShelf.shared.read(newer, backend: pane?.backend)
        }
        following?.move(to: newer)
        beside.show(newer, held: held)
    }

    /// The pane let go of its conversation.
    func leave() {
        close()
        live?.view.sleep()
        live = nil
        files = []
        named = []
    }

    private func menu(
        for view: Model3DView, on widget: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double, isLarge: Bool
    ) {
        typealias Row = (title: String, detail: String?, action: @Sendable () -> Void)
        func row(_ title: String, _ act: @escaping @Sendable (Model3DDesk, Model3DView) -> Void) -> Row {
            (title: title, detail: nil, action: { [weak self, weak view] in
                Gtk.onMain { [weak self, weak view] in
                    guard let self, let view else { return }
                    act(self, view)
                }
            })
        }
        var looks: [Row] = []
        if !isLarge { looks.append(row(Model3DReading.openTitle) { $0.open($1.file) }) }
        if view.isMoved { looks.append(row(Model3DReading.homeTitle) { $1.goHome() }) }
        var file: [Row] = []
        if let title = blenderTitle(view.file) { file.append(row(title) { $0.openInBlender($1.file) }) }
        file.append(row(Localized.text("Save to Downloads")) { $0.save($1.file) })
        file.append(row(Localized.text("Copy path")) { $0.copyPath(of: $1.file) })
        Gtk.contextMenu(on: widget, x: x, y: y, sections: [looks, file])
    }

    /// What the way into Blender is called for this file, or nil when this computer has none or the
    /// file is not Blender's own.
    func blenderTitle(_ file: FileReference) -> String? {
        guard Self.blender != nil, Self.isBlenders(file) else { return nil }
        return local(file) == nil ? Model3DReading.blenderCopyTitle : Model3DReading.blenderTitle
    }

    private func local(_ file: FileReference) -> String? { MediaSourcing.localPath(of: file, on: pane?.mediaServer) }

    private static func isBlenders(_ file: FileReference) -> Bool {
        (ServerFile.path(of: file) ?? "").lowercased().hasSuffix(".blend")
    }

    /// The Blender of this computer: on the path, or a Flatpak.
    static let blender: String? = {
        let environment = ProcessInfo.processInfo.environment
        let folders = (environment["PATH"] ?? "/usr/bin").split(separator: ":").map { "\($0)/blender" }
        let flatpaks = ["/var/lib/flatpak", (environment["HOME"] ?? "") + "/.local/share/flatpak"]
            .map { $0 + "/exports/bin/org.blender.Blender" }
        return (folders + flatpaks).first { FileManager.default.isExecutableFile(atPath: $0) }
    }()

    func openInBlender(_ file: FileReference) {
        guard let blender = Self.blender else { return }
        let start: @Sendable (String) -> Void = { path in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: blender)
            process.arguments = [path]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try? process.run()
        }
        if let local = local(file) { return start(local) }
        fetch(file) { start($0.path) }
    }

    private func save(_ file: FileReference) {
        fetch(file) { [weak self] target in
            Gtk.onMain { [weak self] in self?.pane?.host?.toast(Localized.text("Saved %@", target.path)) }
        }
    }

    private func fetch(_ file: FileReference, _ done: @escaping @Sendable (URL) -> Void) {
        guard let backend = pane?.backend else { return }
        let name = MediaTileReading.name(of: file)
        let target = DesktopGuard.downloads.appendingPathComponent(ClipSheet.freeName(name))
        Task.detached(priority: .userInitiated) { [weak self] in
            do {
                try FileManager.default.createDirectory(
                    at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try await backend.fetchFile(file, to: target)
                done(target)
            } catch {
                let words = Model3DReading.words(Model3DFailure(error), name: name)
                Gtk.onMain { [weak self] in self?.pane?.host?.toast(words) }
            }
        }
    }

    private func copyPath(of file: FileReference) {
        guard let path = ServerFile.path(of: file) ?? file.path else { return }
        Gtk.copyToClipboard(path)
        pane?.host?.toast(Localized.text("Path copied."))
    }
}

/// A model open beside its chat: its name and size, the model as large as there is room for, and the
/// way out.
final class Model3DBeside: @unchecked Sendable {
    let root: UnsafeMutablePointer<GtkWidget>
    let view: Model3DView
    var onBlender: (@Sendable () -> Void)?
    private let title: UnsafeMutablePointer<GtkWidget>
    private let detail: UnsafeMutablePointer<GtkWidget>
    private let play: UnsafeMutablePointer<GtkWidget>
    private let home: UnsafeMutablePointer<GtkWidget>

    init(_ view: Model3DView, close: @escaping @Sendable () -> Void) {
        self.view = view
        root = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        g_object_ref_sink(UnsafeMutableRawPointer(root))
        title = Gtk.label("", css: "model-title", selectable: false)
        detail = Gtk.label("", css: "row-detail", selectable: false)
        play = Model3DDesk.playButton(for: view)
        home = Model3DDesk.button("↺", Model3DReading.homeTitle) { [weak view] in view?.goHome() }
        Gtk.addClass(root, "model-beside")
        let head = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 4)
        Gtk.addClass(head, "model-head")
        let words = Gtk.box(GTK_ORIENTATION_VERTICAL, spacing: 0)
        gtk_widget_set_hexpand(words, 1)
        for label in [title, detail] {
            gtk_label_set_ellipsize(op(label), PANGO_ELLIPSIZE_MIDDLE)
            gtk_label_set_xalign(op(label), 0)
            gtk_box_append(ptr(words), label)
        }
        gtk_box_append(ptr(head), words)
        gtk_box_append(ptr(head), play)
        gtk_box_append(ptr(head), home)
        gtk_box_append(ptr(head), Model3DDesk.button("✕", Localized.text("Close"), close))
        gtk_box_append(ptr(root), head)
        gtk_widget_set_hexpand(view.root, 1)
        gtk_widget_set_vexpand(view.root, 1)
        gtk_widget_set_size_request(view.root, 220, 180)
        Gtk.addClass(view.root, "large")
        gtk_box_append(ptr(root), view.root)
        Gtk.onKey(root) { key, _ in
            guard key == 0xFF1B else { return false }
            Gtk.onMain(close)
            return true
        }
        let back = Gtk.WeakWidget(home)
        view.onMoved = { [weak view] in
            guard let view, let home = back.widget else { return }
            gtk_widget_set_visible(home, view.isMoved ? 1 : 0)
        }
        relabel()
    }

    deinit {
        let bits = UInt(bitPattern: root)
        Gtk.onMain { if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) } }
    }

    func show(_ file: FileReference, held: Model3DShelf.Held) {
        guard Model3DShelf.key(file) != Model3DShelf.key(view.file) else { return }
        view.become(file, held: held)
        relabel()
    }

    private func relabel() {
        gtk_label_set_text(op(title), MediaTileReading.name(of: view.file))
        gtk_label_set_text(op(detail), Model3DReading.detail(view.held.facts))
        gtk_widget_set_visible(play, view.canPlay ? 1 : 0)
        gtk_widget_set_visible(home, view.isMoved ? 1 : 0)
    }
}
