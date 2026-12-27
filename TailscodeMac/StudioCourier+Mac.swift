import AppKit
import CodingAgentKit
import TailscodeCore

/// How the Studio comes up on a Mac: inside the window the picture was in, over whatever stood there.
@MainActor
extension StudioCourier {
    typealias Say = @MainActor (String) -> Void

    /// Takes the picture filed under `key`, which a menu offers before its bytes have to be here.
    static func carry(
        key: String, named name: String, for errand: StudioErrand, in window: NSWindow?, say: @escaping Say
    ) {
        guard let entry = ImageStore.shared.entry(forKey: key) else { return say(PictureDesk.stillLoading) }
        carry(entry.data, named: name, for: errand, in: window, say: say)
    }

    /// Takes a picture's bytes to the lane of `errand`. What cannot be read is said through `say`, where
    /// it was asked for, and nothing opens.
    static func carry(
        _ data: Data, named name: String, for errand: StudioErrand, in window: NSWindow?, say: @escaping Say
    ) {
        Task {
            guard let parcel = await parcel(of: data, named: name, for: errand) else {
                return say(StudioParcelWords.unreadable)
            }
            open(parcel, in: window)
        }
    }

    /// Takes a clip: its last frame at once, or the viewer standing still to choose a frame in.
    static func carry(
        clip source: URL, named name: String, at seconds: Double? = nil, for errand: StudioErrand,
        in window: NSWindow?, say: @escaping Say
    ) {
        guard errand != .frame else {
            return chooseFrame(of: source, named: name, at: seconds, in: window, say: say)
        }
        say(StudioParcelWords.fetching)
        Task {
            guard let parcel = await parcel(clip: source, named: name, at: seconds, for: errand) else {
                return say(StudioParcelWords.noFrame)
            }
            open(parcel, in: window)
        }
    }

    /// Takes a file that is attached and not sent yet, picture or clip.
    static func carry(
        attached data: Data, named name: String, mime: String, for errand: StudioErrand, in window: NSWindow?,
        say: @escaping Say
    ) {
        guard StudioErrand.clip.contains(errand) else {
            return carry(data, named: name, for: errand, in: window, say: say)
        }
        Task {
            let kept = await Task.detached(priority: .userInitiated) {
                AttachedClip.keep(data, named: name, mime: mime)
            }.value
            guard let kept else { return say(StudioParcelWords.noFrame) }
            carry(clip: kept, named: name, for: errand, in: window, say: say)
        }
    }

    /// Takes a file that waits beside a box. One the upload desk keeps is read from where it lies.
    static func carry(
        attached file: PendingAttachment, for errand: StudioErrand, in window: NSWindow?, say: @escaping Say
    ) {
        guard let kept = file.file else {
            return carry(
                attached: file.data, named: file.name, mime: file.mime, for: errand, in: window, say: say)
        }
        guard StudioErrand.clip.contains(errand) else {
            Task {
                let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: kept) }.value
                carry(data ?? Data(), named: file.name, for: errand, in: window, say: say)
            }
            return
        }
        carry(clip: kept, named: file.name, for: errand, in: window, say: say)
    }

    /// Opens a clip to choose a frame of it: the player it is always watched in, standing still.
    static func chooseFrame(
        of source: URL, named name: String, at seconds: Double? = nil, in window: NSWindow?, say: @escaping Say
    ) {
        MediaViewer.shared.play(
            clip: source, title: name, host: host(window), save: nil, share: nil, toast: say,
            playback: ClipPlayback(startAt: seconds, isChoosing: true))
    }

    /// The rows a menu offers for them, in a run of their own.
    static func items(_ errands: [StudioErrand], act: @escaping @MainActor (StudioErrand) -> Void) -> [NSMenuItem] {
        guard !errands.isEmpty else { return [] }
        return [.separator()]
            + errands.map { errand in
                let item = ClosureMenuItem(title: errand.title) { act(errand) }
                item.image = NSImage(systemSymbolName: errand.symbol, accessibilityDescription: nil)
                item.toolTip = errand.hint
                return item
            }
    }

    static func open(_ parcel: StudioParcel, in window: NSWindow?) {
        StudioWindowController.shared.take(parcel, in: host(window))
    }

    /// The window the Studio can stand in: the one asked for, or the app's own brought forward for a
    /// panel, which is too small to hold it.
    private static func host(_ window: NSWindow?) -> NSWindow? {
        if let window, window.windowController is MainWindowController { return window }
        guard let main = (NSApp.delegate as? AppDelegate)?.main else { return window }
        main.showWindow(nil)
        return main.window
    }
}
