#if DEBUG
    import Foundation
    import MidgarCore
    import TailscodeCore

    /// Plays a pad from a line of text in a build nobody ships, for a simulator and for a Mac without a pad.
    ///
    /// `TAILSCODE_PAD` is the line, as `PadScript` reads it; `TAILSCODE_PAD_KIND` the family it stands in for;
    /// `TAILSCODE_PAD_AFTER` how many seconds after the launch it begins. Each `shot:` in it is printed as
    /// `PAD SHOT name`, for whoever takes the pictures. The hand rests for `TAILSCODE_PAD_POSE` seconds there, and
    /// then until a file named after the picture's number is in the folder `TAILSCODE_PAD_SEEN`, where one is given.
    enum PadRig {
        @MainActor
        static func runIfAsked() {
            let given = ProcessInfo.processInfo.environment
            guard let line = given["TAILSCODE_PAD"] else { return }
            let after = given["TAILSCODE_PAD_AFTER"].flatMap(Double.init) ?? 3
            let pose = given["TAILSCODE_PAD_POSE"].flatMap(Double.init) ?? 0
            switch PadScript.parse(line) {
            case .failure(let unread): say("PAD UNREAD \(unread.word)")
            case .success(let script):
                let pad = PadScript.pad(given["TAILSCODE_PAD_KIND"].flatMap(PadKind.init) ?? .xbox)
                play(script, on: pad, after, pose, seen: given["TAILSCODE_PAD_SEEN"])
            }
        }

        private static func play(_ script: PadScript, on pad: PadIdentity, _ after: TimeInterval, _ pose: TimeInterval, seen: String?) {
            Thread.detachNewThread {
                Thread.sleep(forTimeInterval: after)
                PadHub.shared.arrive(pad)
                var began = PadClock.now
                var marks = script.marks[...]
                while PadClock.now - began < script.lasts + 0.05 {
                    let now = PadClock.now
                    PadSource.shared.feed(script.reading(at: now - began, clock: now), from: pad.id)
                    while let mark = marks.first, mark.at <= now - began {
                        say("PAD SHOT \(mark.name)")
                        marks = marks.dropFirst()
                        let stopped = PadClock.now
                        Thread.sleep(forTimeInterval: pose)
                        if let seen { wait(for: "\(seen)/\(script.marks.count - marks.count)") }
                        began += PadClock.now - stopped
                    }
                    Thread.sleep(forTimeInterval: 0.004)
                }
                say("PAD DONE")
            }
        }

        private static func wait(for file: String) {
            let end = PadClock.now + 40
            while PadClock.now < end, !FileManager.default.fileExists(atPath: file) { Thread.sleep(forTimeInterval: 0.05) }
        }

        private static func say(_ line: String) {
            print(line)
            fflush(stdout)
            MidgarLog.info(line, category: .ui)
        }
    }
#endif
