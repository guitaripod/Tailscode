#if DEBUG
    import Foundation
    import MidgarCore
    import TailscodeCore

    /// Plays a pad from a line of text in a build nobody ships, for a simulator and for a Mac without a pad.
    ///
    /// `TAILSCODE_PAD` is the line, as `PadScript` reads it; `TAILSCODE_PAD_KIND` the family it stands in for;
    /// `TAILSCODE_PAD_AFTER` how many seconds after the launch it begins. Each `shot:` in it is printed as
    /// `PAD SHOT name` with what the ring is on and what the buttons do there, for whoever takes the pictures. The
    /// hand rests for `TAILSCODE_PAD_POSE` seconds there, and then until a file named after the picture's number is
    /// in the folder `TAILSCODE_PAD_SEEN`, where one is given.
    enum PadRig {
        @MainActor
        static func runIfAsked(_ report: @escaping @MainActor () -> String) {
            let given = ProcessInfo.processInfo.environment
            guard let line = given["TAILSCODE_PAD"] else { return }
            let after = given["TAILSCODE_PAD_AFTER"].flatMap(Double.init) ?? 3
            let pose = given["TAILSCODE_PAD_POSE"].flatMap(Double.init) ?? 0
            switch PadScript.parse(line) {
            case .failure(let unread): say("PAD UNREAD \(unread.word)")
            case .success(let script):
                let pad = PadScript.pad(given["TAILSCODE_PAD_KIND"].flatMap(PadKind.init) ?? .xbox)
                play(script, on: pad, after, pose, seen: given["TAILSCODE_PAD_SEEN"], report)
            }
        }

        private static func play(
            _ script: PadScript, on pad: PadIdentity, _ after: TimeInterval, _ pose: TimeInterval, seen: String?,
            _ report: @escaping @MainActor () -> String
        ) {
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: after)
                PadHub.shared.arrive(pad)
                var player = PadPlayer(script), taken = 0, until: TimeInterval = 0, isPosing = false, untold: String?
                while let reading = player.next(isResting: isPosing) {
                    PadSource.shared.feed(reading, from: pad.id)
                    Thread.sleep(forTimeInterval: 0.004)
                    let now = ProcessInfo.processInfo.systemUptime
                    if let name = untold {
                        guard now >= until else { continue }
                        untold = nil
                        until = now + pose / 2
                        DispatchQueue.main.async { say("PAD SHOT \(name) \(report())") }
                    } else if isPosing {
                        isPosing = now < until || (now < until + patience && seen.map { !FileManager.default.fileExists(atPath: "\($0)/\(taken)") } == true)
                    } else if let name = player.mark() {
                        taken += 1
                        isPosing = true
                        untold = name
                        until = now + pose / 2
                    }
                }
                say("PAD DONE")
            }
        }

        /// What the ring is on and what the buttons do there, in one line.
        @MainActor
        static func report(_ moment: PadScene, on words: String?, at frame: SplitRect?, of count: Int, map: PadMap) -> String {
            let place = frame.map { String(format: "%.0f,%.0f %.0fx%.0f", $0.x, $0.y, $0.width, $0.height) } ?? ""
            let hints = PadHint.line(for: moment, map: map, taken: PadHub.shared.taken.buttons)
                .map { hint in hint.presses.map(\.spec).joined(separator: "/") + (hint.isHeld ? " held " : " ") + hint.words }
            let on = frame == nil ? "nothing" : "\"\(words ?? "")\""
            return "\(moment.context.rawValue) on \(on) \(place) of \(count): \(hints.joined(separator: ", "))"
        }

        /// How long a picture is waited for at most.
        private static let patience: TimeInterval = 40

        private static func say(_ line: String) {
            print(line)
            fflush(stdout)
            MidgarLog.info(line, category: .ui)
        }
    }
#endif
