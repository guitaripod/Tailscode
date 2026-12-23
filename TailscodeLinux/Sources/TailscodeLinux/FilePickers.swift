import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension Gtk {
    /// The file chooser, completed back into Swift on the GLib main context. Cancel calls back
    /// with an empty list, so the caller never waits on a dialog that already closed.
    static func openFiles(
        parent: UnsafeMutablePointer<GtkWidget>?, _ handler: @escaping ([String]) -> Void
    ) {
        let box = Unmanaged.passRetained(PathListBox(handler)).toOpaque()
        let callback:
            @convention(c) (
                UnsafePointer<UnsafePointer<CChar>?>?, Int32, UnsafeMutableRawPointer?
            ) -> Void = { paths, count, raw in
                guard let raw else { return }
                let box = Unmanaged<PathListBox>.fromOpaque(raw).takeRetainedValue()
                var result: [String] = []
                if let paths {
                    for index in 0..<Int(count) {
                        if let path = paths[index] { result.append(String(cString: path)) }
                    }
                }
                box.handler(result)
            }
        let window: UnsafeMutablePointer<GtkWindow>? = parent.map {
            ptr(UnsafeMutableRawPointer($0))
        }
        tailscode_file_open(window, callback, box)
    }

    /// The desktop's own folder chooser, completed back into Swift on the GLib main context —
    /// nil when the person cancelled.
    static func selectFolder(
        parent: UnsafeMutablePointer<GtkWidget>?, initial: String? = nil,
        _ handler: @escaping (String?) -> Void
    ) {
        let box = Unmanaged.passRetained(PathBox(handler)).toOpaque()
        let callback: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = {
            path, raw in
            guard let raw else { return }
            let box = Unmanaged<PathBox>.fromOpaque(raw).takeRetainedValue()
            box.handler(path.map { String(cString: $0) })
        }
        let window: UnsafeMutablePointer<GtkWindow>? = parent.map {
            ptr(UnsafeMutableRawPointer($0))
        }
        tailscode_select_folder(window, initial, callback, box)
    }

    /// Writes bytes through the desktop's Save dialog. Calls back with the path, or nil when
    /// cancelled or the write failed.
    static func saveFile(
        parent: UnsafeMutablePointer<GtkWidget>?, suggestedName: String, data: Data,
        _ handler: @escaping (String?) -> Void
    ) {
        let box = Unmanaged.passRetained(PathBox(handler)).toOpaque()
        let callback: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = {
            path, raw in
            guard let raw else { return }
            let box = Unmanaged<PathBox>.fromOpaque(raw).takeRetainedValue()
            box.handler(path.map { String(cString: $0) })
        }
        let window: UnsafeMutablePointer<GtkWindow>? = parent.map {
            ptr(UnsafeMutableRawPointer($0))
        }
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else {
                handler(nil)
                return
            }
            tailscode_file_save(
                window, suggestedName, base, gsize(data.count), callback, box)
        }
    }

    /// The clipboard's picture in the format it was copied in, or nil when it holds no picture.
    static func readClipboardImage(_ handler: @escaping (ClipboardImage?) -> Void) {
        let box = Unmanaged.passRetained(ImageBox(handler)).toOpaque()
        let callback:
            @convention(c) (
                UnsafeRawPointer?, gsize, UnsafePointer<CChar>?, UnsafeMutableRawPointer?
            ) -> Void = { bytes, length, mime, raw in
                guard let raw else { return }
                let box = Unmanaged<ImageBox>.fromOpaque(raw).takeRetainedValue()
                guard let bytes, length > 0 else {
                    box.handler(nil)
                    return
                }
                box.handler(
                    ClipboardImage(
                        data: Data(bytes: bytes, count: Int(length)),
                        mime: mime.map { String(cString: $0) } ?? "image/png"))
            }
        tailscode_clipboard_read_image(callback, box)
    }

    /// Whether the clipboard holds something other than words to paste into a box of them: files, or a
    /// picture by itself. Cells copied out of a spreadsheet come with a picture of themselves, and a paste
    /// into words means the words.
    static var clipboardHoldsPicture: Bool {
        guard tailscode_clipboard_has_files() == 0 else { return true }
        return tailscode_clipboard_has_image() != 0 && tailscode_clipboard_has_words() == 0
    }

    /// What the clipboard is holding, in the one shape Core decides against. The formats are read
    /// first and synchronously, so only the one thing actually on the clipboard costs an async
    /// round trip and the composer never waits on a read it did not need.
    static func readClipboard(_ handler: @escaping @Sendable (ClipboardOffer) -> Void) {
        if tailscode_clipboard_has_files() != 0 {
            let box = Unmanaged.passRetained(PathListBox { paths in
                handler(ClipboardOffer(paths: paths))
            }).toOpaque()
            let callback:
                @convention(c) (
                    UnsafePointer<UnsafePointer<CChar>?>?, gsize, UnsafeMutableRawPointer?
                ) -> Void = { paths, count, raw in
                    guard let raw else { return }
                    let box = Unmanaged<PathListBox>.fromOpaque(raw).takeRetainedValue()
                    var found: [String] = []
                    if let paths {
                        for index in 0..<Int(count) {
                            guard let path = paths[index] else { continue }
                            found.append(String(cString: path))
                        }
                    }
                    box.handler(found)
                }
            tailscode_clipboard_read_files(callback, box)
            return
        }
        if tailscode_clipboard_has_image() != 0 {
            readClipboardImage { image in
                handler(ClipboardOffer(images: image.map { [$0] } ?? []))
            }
            return
        }
        readClipboardText { handler(ClipboardOffer(text: $0)) }
    }

    /// Whether what is on the clipboard is a thing to attach rather than words to write.
    static var clipboardHoldsThings: Bool {
        tailscode_clipboard_has_files() != 0 || tailscode_clipboard_has_image() != 0
    }

    /// The clipboard's words alone, nil when it holds none.
    static func readClipboardText(_ handler: @escaping @Sendable (String?) -> Void) {
        let box = Unmanaged.passRetained(TextBox(handler)).toOpaque()
        let callback: @convention(c) (UnsafePointer<CChar>?, UnsafeMutableRawPointer?) -> Void = {
            text, raw in
            guard let raw else { return }
            let box = Unmanaged<TextBox>.fromOpaque(raw).takeRetainedValue()
            box.handler(text.map { String(cString: $0) })
        }
        tailscode_clipboard_read_text(callback, box)
    }

    final class TextBox {
        let handler: (String?) -> Void
        init(_ handler: @escaping (String?) -> Void) { self.handler = handler }
    }

    final class PathListBox {
        let handler: ([String]) -> Void
        init(_ handler: @escaping ([String]) -> Void) { self.handler = handler }
    }

    final class PathBox {
        let handler: (String?) -> Void
        init(_ handler: @escaping (String?) -> Void) { self.handler = handler }
    }

    final class ImageBox {
        let handler: (ClipboardImage?) -> Void
        init(_ handler: @escaping (ClipboardImage?) -> Void) { self.handler = handler }
    }
}
