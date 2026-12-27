import CGtkShim
import Foundation
import TailscodeCore

/// Brings a picture, or a frame of a clip, from anywhere in the app to the Studio.
///
/// The bytes are given a file of the Studio's own off the main loop, a frame is read by a headless
/// libmpv on this desk so the clip never travels, and then the Studio comes up on the lane the errand
/// names. Nothing is sent to the machine that renders until its own button is pressed. What could not
/// be read is said where it was asked for, and nothing is opened.
enum StudioCourier {
    /// Told on the main loop how it went: nil once the Studio holds the picture, or why it does not.
    typealias Done = @Sendable (String?) -> Void

    /// How long a clip has to give up a frame. One over the network is read from its last key frame.
    private static let patience = 20.0

    /// Takes a picture's own bytes to the lane of `errand`.
    static func carry(_ data: Data, named name: String, for errand: StudioErrand, done: @escaping Done) {
        guard let lane = errand.lane else { return }
        _ = ImageStudio.shared
        Task.detached {
            let parcel = StudioParcel.pack(data, named: name, for: lane)
            Gtk.onMain { hand(parcel, or: StudioParcelWords.unreadable, done: done) }
        }
    }

    /// Takes one frame of a clip: the one shown at `seconds`, or where the clip ends when it is nil.
    /// libmpv refuses to start in a locale that writes its decimals with a comma, and the first clip of a
    /// run may be this one, so the numbers are set right here, on the main loop, before it is asked.
    static func carry(
        clip source: String, named name: String, at seconds: Double? = nil, for errand: StudioErrand,
        done: @escaping Done
    ) {
        guard let lane = errand.lane else { return }
        _ = ImageStudio.shared
        tailscode_mpv_numeric_locale()
        AppLog.write(.ui, "studio errand=\(errand.rawValue) clip=\(name) at=\(seconds.map { String(format: "%.3f", $0) } ?? "end")")
        Task.detached {
            let parcel = still(of: source, at: seconds).flatMap {
                StudioParcel.pack($0, named: ClipFrames.name(of: name, at: seconds), for: lane)
            }
            Gtk.onMain { hand(parcel, or: StudioParcelWords.noFrame, done: done) }
        }
    }

    /// Takes a file that is attached and not sent yet, picture or clip. A clip is read from a file, so the
    /// one a frame is being taken out of is given one, and the one before it goes.
    static func carry(attached file: PendingAttachment, for errand: StudioErrand, done: @escaping Done) {
        guard StudioErrand.clip.contains(errand) else {
            let data = file.file.flatMap { try? Data(contentsOf: $0) } ?? file.data
            return carry(data, named: file.name, for: errand, done: done)
        }
        Task.detached {
            let kept = file.file?.path ?? keep(file)
            Gtk.onMain {
                guard let kept else { return done(StudioParcelWords.noFrame) }
                guard errand == .frame else { return carry(clip: kept, named: file.name, for: errand, done: done) }
                StudioSheet.shared?.comeForward()
                ClipSheet.present(
                    name: file.name, source: kept, duration: nil, playhead: "clip|" + kept, isChoosing: true,
                    failed: { done(StudioParcelWords.noFrame) }, notice: { done($0) })
            }
        }
    }

    /// Has a right click on a waiting file's chip offer the Studio, when the file is one it can take. The
    /// file stays with the message.
    static func offer(
        _ file: PendingAttachment, on chip: UnsafeMutablePointer<GtkWidget>, say: @escaping @Sendable (String) -> Void
    ) {
        let errands = StudioErrand.offered(mime: file.mime)
        guard !errands.isEmpty else { return }
        let bits = UInt(bitPattern: chip)
        Gtk.onRightClickCapture(chip) { x, y in
            Gtk.onMain {
                guard let raw = UnsafeMutableRawPointer(bitPattern: bits) else { return }
                let rows = rows(errands) { errand in
                    carry(attached: file, for: errand) { refusal in refusal.map(say) }
                }
                Gtk.contextMenu(on: ptr(raw), x: x, y: y, rows: rows)
            }
        }
    }

    private static func keep(_ file: PendingAttachment) -> String? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-studio-clip", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let kept = folder.appendingPathComponent((file.name as NSString).lastPathComponent)
        guard (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
            (try? file.data.write(to: kept)) != nil
        else { return nil }
        return kept.path
    }

    /// One frame of a clip as a PNG. Blocking.
    static func still(of source: String, at seconds: Double?) -> Data? {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-frame-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: file) }
        guard tailscode_mpv_frame(source, seconds ?? -1, file.path, patience) == 0 else { return nil }
        return try? Data(contentsOf: file)
    }

    private static func hand(_ parcel: StudioParcel?, or reason: String, done: Done) {
        guard let parcel, let sheet = StudioSheet.shared else { return done(reason) }
        AppLog.write(.ui, "studio parcel lane=\(parcel.lane.rawValue) file=\((parcel.path as NSString).lastPathComponent)")
        sheet.take(parcel)
        sheet.comeForward()
        done(nil)
    }

    /// The rows a picture's menu ends with, for a surface whose menu is not made of `PictureVerb`s.
    static func rows(
        _ errands: [StudioErrand], act: @escaping @Sendable (StudioErrand) -> Void
    ) -> [(title: String, detail: String?, action: @Sendable () -> Void)] {
        errands.map { errand in
            (title: errand.title, detail: errand.hint, action: { Gtk.onMain { act(errand) } })
        }
    }
}
