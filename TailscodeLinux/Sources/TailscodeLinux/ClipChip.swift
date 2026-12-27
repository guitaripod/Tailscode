import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// A video or a large file waiting beside the box: a video's first frame, its name, how long it is
/// and what it weighs, and a line along its foot that fills while it goes to the server. The
/// frame and the length come from `MediaDeck`, which reads a video in a message the same way. Main
/// thread only; the composer that shows it holds it, and it goes quiet when it is let go.
final class ClipChip: @unchecked Sendable {
    let widget: UnsafeMutablePointer<GtkWidget>

    private static let side: Int32 = 26
    private let attachment: PendingAttachment
    private let key: String
    private let frame = gtk_overlay_new()!
    private let detail: UnsafeMutablePointer<GtkWidget>
    private let bar = gtk_progress_bar_new()!
    private var watching: NSObjectProtocol?
    private var listening: Int?
    private var hasFrame = false

    init(_ attachment: PendingAttachment, backend: (any CodingAgentBackend)?, onRemove: @escaping @Sendable () -> Void) {
        self.attachment = attachment
        key = "chip|\(attachment.carried?.id ?? attachment.id.uuidString)"
        widget = gtk_overlay_new()!
        detail = Gtk.label("", css: "paste-glimpse", selectable: false)
        gtk_widget_set_valign(widget, GTK_ALIGN_CENTER)
        gtk_widget_set_margin_end(widget, 6)

        let row = Gtk.box(GTK_ORIENTATION_HORIZONTAL, spacing: 6)
        Gtk.addClass(row, "carry-chip")
        Gtk.addClass(row, "clip-chip")
        let mark = Gtk.label(attachment.isVideo ? "▶" : "🗎", css: "clip-chip-mark", selectable: false)
        gtk_widget_set_size_request(mark, Self.side, Self.side)
        gtk_overlay_set_child(op(frame), mark)
        gtk_widget_set_valign(frame, GTK_ALIGN_CENTER)
        gtk_widget_set_overflow(frame, GTK_OVERFLOW_HIDDEN)
        Gtk.addClass(frame, "clip-chip-frame")
        let name = Gtk.label(attachment.name, css: "carry-chip-text", selectable: false)
        gtk_label_set_ellipsize(op(name), PANGO_ELLIPSIZE_MIDDLE)
        gtk_label_set_max_width_chars(op(name), 26)
        gtk_widget_set_valign(name, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(detail, GTK_ALIGN_CENTER)
        let remove = Localized.text("Remove %@", attachment.name)
        let clear = Gtk.button("✕", css: ["flat", "carry-chip-clear"]) { Gtk.onMain { onRemove() } }
        gtk_widget_set_valign(clear, GTK_ALIGN_CENTER)
        Tip.set(clear, remove)
        tailscode_set_accessible_label(clear, remove)
        for part in [frame, name, detail, clear] { gtk_box_append(ptr(row), part) }

        gtk_overlay_set_child(op(widget), row)
        Gtk.addClass(bar, "clip-chip-bar")
        gtk_widget_set_valign(bar, GTK_ALIGN_END)
        gtk_widget_set_can_target(bar, 0)
        gtk_overlay_add_overlay(op(widget), bar)
        watch(backend)
        refresh()
    }

    deinit {
        if let watching { NotificationCenter.default.removeObserver(watching) }
        if let listening { Gtk.onMain { MediaDeck.shared.stopListening(listening) } }
    }

    /// What the chip says after the file's name.
    var reading: String {
        UploadReading.detail(of: attachment, seconds: ready?.duration)
    }

    private var reference: FileReference {
        FileReference(mime: attachment.mime, url: attachment.prompt.url, filename: attachment.name)
    }

    private var ready: MediaDeck.Ready? {
        guard case .ready(let ready)? = MediaDeck.shared.state(key, url: reference.url) else { return nil }
        return ready
    }

    private func watch(_ backend: (any CodingAgentBackend)?) {
        guard let file = attachment.carried else { return }
        watching = NotificationCenter.default.addObserver(
            forName: UploadDesk.didChange, object: nil, queue: nil
        ) { [weak self] note in
            guard note.userInfo?["id"] as? String == file.id else { return }
            Gtk.onMain { [weak self] in self?.refresh() }
        }
        guard attachment.isVideo else { return }
        let key = key
        listening = MediaDeck.shared.listen { [weak self] changed in
            guard changed == key else { return }
            Gtk.onMain { [weak self] in self?.refresh() }
        }
        MediaDeck.shared.read(reference, key: key, backend: backend)
    }

    private func refresh() {
        gtk_label_set_text(op(detail), reading)
        let fraction = UploadReading.ring(of: attachment)
        gtk_widget_set_visible(bar, fraction == nil ? 0 : 1)
        gtk_progress_bar_set_fraction(op(bar), max(0.02, fraction ?? 0))
        Tip.set(widget, UploadReading.refusal(of: attachment) ?? "\(attachment.name) · \(reading)")
        showFrame()
    }

    private func showFrame() {
        guard !hasFrame else { return }
        let bits = PictureStore.shared.texture(forKey: MediaDeck.posterKey(key))
        guard let texture = OpaquePointer(bitPattern: Int(bitPattern: bits)) else { return }
        hasFrame = true
        let picture = tailscode_picture_for_texture_sized(texture, Self.side, Self.side)!
        gtk_picture_set_content_fit(op(picture), GTK_CONTENT_FIT_COVER)
        gtk_widget_set_size_request(picture, Self.side, Self.side)
        gtk_overlay_set_child(op(frame), picture)
        let mark = Gtk.label("▶", css: "clip-chip-mark", selectable: false)
        gtk_widget_set_halign(mark, GTK_ALIGN_CENTER)
        gtk_widget_set_valign(mark, GTK_ALIGN_CENTER)
        gtk_overlay_add_overlay(op(frame), mark)
    }
}

/// The sound of a video for `ClipListener`, taken out by the ffmpeg this desktop has. A desktop
/// without one sends its videos with nothing written down of what is said in them.
enum ClipSound {
    @Sendable static func read(_ file: URL, upTo longest: TimeInterval) async -> [Int16] {
        guard let tool = tool else { return [] }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async { continuation.resume(returning: run(tool, file, longest)) }
        }
    }

    private static let tool: String? = (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin")
        .split(separator: ":").map { "\($0)/ffmpeg" }
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    private static func run(_ tool: String, _ file: URL, _ longest: TimeInterval) -> [Int16] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = [
            "-v", "error", "-nostdin", "-t", "\(Int(longest))", "-i", file.path, "-vn", "-ac", "1",
            "-ar", "\(SpeechStretches.rate)", "-f", "s16le", "-",
        ]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return data.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }
    }
}
