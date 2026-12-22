import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// What can be done with a picture's own bytes on this desk, in one place: the viewer and a tile's
/// menu hand a picture to the clipboard and to Downloads the same way and say the same words.
enum PictureDesk {
    /// Puts the picture on the clipboard as a picture and returns the words that say so.
    static func copy(_ data: Data) -> String {
        data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            tailscode_clipboard_set_image_png(base, gsize(data.count))
        }
        return ImageGenWords.copiedNotice
    }

    /// Writes the picture into Downloads under its own name, numbered when one of that name is there,
    /// and returns the words that say where it went, or that it could not be written.
    static func save(_ data: Data, named name: String) -> String {
        let (target, wrote) = put(data, named: name)
        return wrote
            ? Localized.text("Saved %@", target.path)
            : Localized.text("Could not write %@", target.path)
    }

    /// The same for somebody who has a use for the file: where it went, and whether it got there.
    static func put(_ data: Data, named name: String) -> (target: URL, wrote: Bool) {
        let downloads = DesktopGuard.downloads
        try? FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        let target = ImageBytes.freeURL(
            for: ImageBytes.exportFilename(name, data: data), in: downloads)
        return (target, (try? data.write(to: target)) != nil)
    }

    /// Shows the file in the desktop's own file manager, picked out among the others where the
    /// desktop can do that and with its folder merely open where it cannot.
    static func reveal(_ path: String, from window: UnsafeMutablePointer<GtkWidget>?) {
        guard let file = g_file_new_for_path(path), let launcher = gtk_file_launcher_new(file) else {
            return
        }
        gtk_file_launcher_open_containing_folder(
            launcher, window.map { ptr(UnsafeMutableRawPointer($0)) }, nil, nil, nil)
        g_object_unref(UnsafeMutableRawPointer(launcher))
        g_object_unref(UnsafeMutableRawPointer(file))
    }

    /// What is said when a picture's bytes are not on this device yet.
    static var stillLoading: String { Localized.text("Still loading — try again in a moment.") }
}
