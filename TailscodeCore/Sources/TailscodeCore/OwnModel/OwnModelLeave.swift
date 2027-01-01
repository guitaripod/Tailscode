#if os(Linux)
    import Foundation

    /// Whether the model on this computer may be put to work this moment. A telling is never worth a dropped frame
    /// in a game or the last of a battery: it waits, and the turn shows its outline meanwhile.
    enum OwnModelLeave {
        struct Reading: Equatable {
            var isPlaying = false
            var savesPower = false
            /// The battery's charge in percent while it is being used up, nil on the mains.
            var battery: Int?
        }

        static let lowBattery = 25

        static func mayWork(_ reading: Reading) -> Bool {
            !reading.isPlaying && !reading.savesPower && (reading.battery ?? 100) > lowBattery
        }

        private static let lock = NSLock()
        nonisolated(unsafe) private static var held: (may: Bool, at: Date)?
        /// Reading it walks every process, so an answer stands for a few seconds.
        private static let holds: TimeInterval = 10

        static var mayWork: Bool {
            let now = Date()
            if let held = lock.withLock({ held }), now.timeIntervalSince(held.at) < holds { return held.may }
            let may = mayWork(read())
            lock.withLock { held = (may, now) }
            return may
        }

        static func read(
            processes: String = "/proc", power: String = "/sys/class/power_supply",
            profile: String = "/sys/firmware/acpi/platform_profile"
        ) -> Reading {
            Reading(
                isPlaying: isPlaying(processes),
                savesPower: text(profile) == "low-power",
                battery: battery(power))
        }

        /// Whether a game runs: one Steam started, which it always does through its own `reaper`, or one that asked
        /// for the whole machine through GameMode or Gamescope.
        private static func isPlaying(_ folder: String) -> Bool {
            let entries = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            return entries.contains { entry in
                guard entry.first?.isNumber == true else { return false }
                let name = text("\(folder)/\(entry)/comm")
                if name == "gamescope-wl" || name == "gamescope" { return true }
                guard name == "reaper" else { return false }
                return text("\(folder)/\(entry)/cmdline")?.contains("SteamLaunch") == true
            }
        }

        private static func battery(_ folder: String) -> Int? {
            let supplies = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            return supplies.filter { text("\(folder)/\($0)/type") == "Battery" && text("\(folder)/\($0)/scope") != "Device" }
                .compactMap { supply -> Int? in
                    guard text("\(folder)/\(supply)/status") == "Discharging" else { return nil }
                    return text("\(folder)/\(supply)/capacity").flatMap(Int.init)
                }.min()
        }

        private static func text(_ path: String) -> String? {
            guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
            defer { try? handle.close() }
            return ((try? handle.read(upToCount: 4_096)) ?? nil).map {
                String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
    }
#endif
