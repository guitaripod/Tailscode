import Foundation
import TailscodeCore

/// Asks whoever keeps a picture of power (a ring, a face held still) to take it again once the
/// person has changed how it shows. A face that moves reads the setting on every frame and needs no
/// asking, so this waits for the hand to rest: a slider dragged on the Power page changes the page's
/// own stage as it goes and the rest of the app once, when it stops. A watch lasts for as long as
/// whoever made it holds on to it, and all of it happens on the GTK thread.
final class PowerWatch: @unchecked Sendable {
    private final class Weak {
        weak var watch: PowerWatch?
        init(_ watch: PowerWatch) { self.watch = watch }
    }

    private nonisolated(unsafe) static var live: [ObjectIdentifier: Weak] = [:]
    private nonisolated(unsafe) static var changes = 0

    /// How long the setting has to hold still before anything is drawn again, in milliseconds.
    private static let rest: UInt32 = 120

    private let work: @Sendable () -> Void

    init(_ work: @escaping @Sendable () -> Void) {
        self.work = work
        Self.live[ObjectIdentifier(self)] = Weak(self)
    }

    deinit {
        Self.live[ObjectIdentifier(self)] = nil
    }

    /// Listens for the setting for as long as the app runs, and for the icons the agents that show it
    /// wear, and keeps both in the settings file.
    static func begin() {
        for name in [PowerStore.didChange, MarkLookStore.didChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { _ in
                SettingsFile.capture()
                Gtk.onMain { changed() }
            }
        }
    }

    private static func changed() {
        changes += 1
        let mine = changes
        Gtk.after(rest) {
            guard mine == changes else { return }
            PowerStylesheet.settle()
            for entry in live.values { entry.watch?.work() }
        }
    }
}
