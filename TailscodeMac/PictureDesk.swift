import AppKit
import CodingAgentKit
import TailscodeCore
import UniformTypeIdentifiers

/// What can be done with a picture's own bytes on this Mac, in one place: the viewer and a tile's
/// menu hand a picture to the pasteboard and to Downloads the same way and say the same words.
@MainActor
enum PictureDesk {
    /// What is said when a picture's bytes are not on this Mac yet.
    static var stillLoading: String { Localized.text("Still loading — try again in a moment.") }

    /// Puts the picture `key` on the pasteboard, as the server's own bytes when it has them, and
    /// returns the words that say what happened.
    static func copy(key: String) -> String {
        guard let entry = ImageStore.shared.entry(forKey: key) else { return stillLoading }
        return copy(entry.data, drawn: entry.image)
    }

    /// The same for a picture's own bytes, under the type they actually are.
    static func copy(_ data: Data, drawn image: NSImage? = nil) -> String {
        let pasteboard = NSPasteboard.general
        if !data.isEmpty, let ext = ImageBytes.sniffedExtension(data),
            let type = UTType(filenameExtension: ext)
        {
            pasteboard.clearContents()
            pasteboard.setData(data, forType: NSPasteboard.PasteboardType(type.identifier))
        } else if let image = image ?? NSImage(data: data) {
            pasteboard.clearContents()
            pasteboard.writeObjects([image])
        }
        return ImageGenWords.copiedNotice
    }

    /// Writes the picture `key` into the person's Downloads under `name` and returns the words
    /// that say where it went. The folder is asked of the file manager rather than built out of a
    /// home path: inside a container the home directory is the container, and a hand-built path
    /// writes the picture where nobody will look for it under a notice naming a folder it is not in.
    static func save(key: String, named name: String) -> String {
        guard let entry = ImageStore.shared.entry(forKey: key) else { return stillLoading }
        return put(entry.data, named: name).words
    }

    /// The same for a picture's own bytes, with where the file is when it was written.
    static func put(_ data: Data, named name: String) -> (words: String, file: URL?) {
        guard let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        else { return (Localized.text("This Mac has no Downloads folder to write to."), nil) }
        let target = ImageBytes.freeURL(for: ImageBytes.exportFilename(name, data: data), in: downloads)
        guard (try? data.write(to: target)) != nil else {
            return (Localized.text("Could not write %@", target.path), nil)
        }
        return (Localized.text("Saved %@", target.path), target)
    }

    /// The menu a picture answers a right click with where it stands (`PictureVerbs`). `open`
    /// opens it in the viewer, and is nil in the viewer itself; `say` is where the words of a copy or a
    /// save go, and `window` the one the Studio comes up in.
    static func menu(
        key: String, name: String, reference: FileReference, in window: @escaping @MainActor () -> NSWindow?,
        open: (() -> Void)?, say: @escaping StudioCourier.Say
    ) -> NSMenu {
        let menu = NSMenu()
        for verb in PictureVerbs.pointer(for: reference)
        where verb.errand == nil && (verb != .open || open != nil) {
            let item = ClosureMenuItem(title: verb.title) {
                switch verb {
                case .open: open?()
                case .copy: say(copy(key: key))
                case .saveToDownloads: say(save(key: key, named: name))
                case .copyPath:
                    guard let path = reference.path else { return }
                    RowKit.copyToClipboard(path)
                    say(Localized.text("Copied"))
                case .copyLink:
                    guard let address = WebPicture.address(of: reference) else { return }
                    RowKit.copyToClipboard(address)
                    say(Localized.text("Copied"))
                case .openInBrowser:
                    guard let url = WebPicture.address(of: reference).flatMap(URL.init(string:)) else { return }
                    NSWorkspace.shared.open(url)
                case .saveToPhotos, .saveToFiles, .share, .editInStudio, .animateInStudio: break
                }
            }
            menu.addItem(item)
        }
        let errands = StudioCourier.items(PictureVerbs.studio.compactMap(\.errand)) { errand in
            StudioCourier.carry(key: key, named: name, for: errand, in: window(), say: say)
        }
        errands.forEach(menu.addItem)
        return menu
    }
}
