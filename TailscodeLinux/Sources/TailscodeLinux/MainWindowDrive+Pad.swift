import CGtkShim
import Foundation
import TailscodeCore

/// Drives the window with a controller nobody holds, for a machine that has none.
///
/// `pad=down a wait:0.4 shot:chat` plays a line as `PadScript` reads it, `padkind=playStation` says which
/// family plays it, and `padstate` writes what the ring is on, where that is and what the buttons do there.
extension MainWindow {
    func drivePad(_ verb: String, _ argument: String) {
        switch verb {
        case "padkind": PadHand.shared.kind = PadKind(rawValue: argument) ?? .xbox
        case "padstate": Self.say(PadDriver.shared.report)
        default:
            switch PadScript.parse(argument) {
            case .failure(let unread): Self.say("PAD UNREAD \(unread.word)")
            case .success(let script): PadHand.shared.play(script)
            }
        }
    }

    fileprivate static func say(_ line: String) { FileHandle.standardOutput.write(Data((line + "\n").utf8)) }
}

/// The hand that is not there.
private final class PadHand: @unchecked Sendable {
    static let shared = PadHand()
    var kind = PadKind.xbox
    /// How long the hand rests where a picture is taken of it.
    private static let pose: TimeInterval = 1.4
    private let hand = DispatchQueue(label: "tailscode.pad.hand", qos: .userInteractive)

    func play(_ script: PadScript) {
        let pad = PadScript.pad(kind)
        hand.async {
            if PadHub.shared.pad?.id != pad.id || PadHub.shared.pad?.kind != pad.kind { PadHub.shared.arrive(pad) }
            var player = PadPlayer(script), rests = 0.0
            while let reading = player.next(isResting: ProcessInfo.processInfo.systemUptime < rests) {
                PadHub.shared.feed(reading, from: pad.id)
                if PadHub.shared.wantsTicks { PadHub.shared.tick(at: reading.time) }
                if let name = player.mark() {
                    rests = ProcessInfo.processInfo.systemUptime + Self.pose
                    Gtk.after(UInt32(Self.pose * 300)) { Gtk.onMain { MainWindow.say("PAD SHOT \(name) \(PadDriver.shared.report)") } }
                }
                Thread.sleep(forTimeInterval: 0.004)
            }
            Gtk.onMain { MainWindow.say("PAD DONE \(PadDriver.shared.report)") }
        }
    }
}

extension PadDriver {
    /// What the ring is on and what the buttons do there, in one line.
    var report: String {
        guard isShown else { return "PADSTATE away" }
        let on = standing.map { thing -> String in
            let frame = sight?.index(thing.name).flatMap { sight?.look.spots[$0].frame } ?? SplitRect(x: 0, y: 0, width: 0, height: 0)
            return String(format: "\"%@\" %.0f,%.0f %.0fx%.0f", Self.words(of: thing) ?? "", frame.x, frame.y, frame.width, frame.height)
        }
        let hints = PadHint.line(for: moment, map: flight.pilot.map, taken: hub.taken.buttons)
            .map { hint in hint.presses.map(\.spec).joined(separator: "/") + (hint.isHeld ? " held " : " ") + hint.words }
        return "PADSTATE \(moment.context.rawValue) on \(on ?? "nothing") of \(sight?.things.count ?? 0): \(hints.joined(separator: ", "))"
    }
}
