import AppKit
import TailscodeCore
import UniformTypeIdentifiers

/// What both lanes do with a file the machine wrote: offer it to a save panel under a name, say where
/// it went, and point at it. It is always the machine's own bytes, never a re-encode of what a stage
/// drew.
@MainActor
enum StudioFiles {
    static func save(
        file: URL, name: String, window: NSWindow?,
        report: @escaping @MainActor (String, StudioOffer?) -> Void
    ) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        if let type = UTType(filenameExtension: (name as NSString).pathExtension) {
            panel.allowedContentTypes = [type]
        }
        panel.canCreateDirectories = true
        let write: (NSApplication.ModalResponse) -> Void = { response in
            MainThread.call {
                guard response == .OK, let url = panel.url else { return }
                Task {
                    guard await copy(file, to: url) else {
                        return report(Localized.text("Could not write %@", url.path), nil)
                    }
                    report(
                        ImageGenWords.savedNotice(path: url.path),
                        StudioOffer(title: Localized.text("Show in Finder")) { reveal(url) })
                }
            }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: write)
        } else {
            write(panel.runModal())
        }
    }

    /// Writes a copy of a file where a person or another app asked for it, in place of whatever has
    /// that name there. Away from the main thread: the other end may be a network drive.
    static func copy(_ file: URL, to destination: URL) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return false }
            return (try? data.write(to: destination, options: .atomic)) != nil
        }.value
    }

    static func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }

    /// Hands a file to the system's share picker, anchored near the foot of the view that holds what
    /// is being shared.
    static func share(_ url: URL, from anchor: NSView) {
        let picker = NSSharingServicePicker(items: [url])
        let rect = NSRect(x: anchor.bounds.midX - 1, y: anchor.bounds.maxY - 80, width: 2, height: 2)
        picker.show(relativeTo: rect, of: anchor, preferredEdge: .minY)
    }
}
