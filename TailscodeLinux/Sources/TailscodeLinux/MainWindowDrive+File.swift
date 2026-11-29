import CAdw
import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension MainWindow {
    /// `TAILSCODE_DRIVE_FILE=<path>`: every line appended to the file is run as one drive verb the
    /// moment it is seen, so a headless session can steer the app it already has — `brain=hover=4`,
    /// then a shot — instead of restarting it with a longer script.
    func watchDriveFile(_ path: String) {
        let offset = DriveFileOffset()
        offset.value = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
        lookAtDriveFile(path, offset)
    }

    func lookAtDriveFile(_ path: String, _ offset: DriveFileOffset) {
        Gtk.after(150) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                if let data = FileManager.default.contents(atPath: path), data.count > offset.value {
                    let fresh = data.suffix(from: offset.value)
                    offset.value = data.count
                    for line in String(decoding: fresh, as: UTF8.self).split(separator: "\n") {
                        let action = line.trimmingCharacters(in: .whitespaces)
                        if !action.isEmpty { self.drive(action: action, delay: 0) }
                    }
                }
                self.lookAtDriveFile(path, offset)
            }
        }
    }

    final class DriveFileOffset: @unchecked Sendable {
        var value = 0
    }
}
