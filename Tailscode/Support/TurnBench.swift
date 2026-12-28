#if DEBUG
    import Darwin
    import MidgarCore
    import UIKit

    /// What a turn of the phone costs the main thread: the longest pass of its run loop between a
    /// turn being asked for and ``span`` seconds later, which is what the system calls a hang once
    /// it passes a quarter of a second, and all the work of that time. Both are said in instructions
    /// too, which a report of a hang from a phone also gives, and which a machine busy with other
    /// work does not change as it does the time. `TAILSCODE_TURNS` starts one for each turn it
    /// makes, and `TURN_BENCH` in the `performance` log is the reading.
    @MainActor
    final class TurnBench {
        private static let span: TimeInterval = 1.4
        private static var current: TurnBench?

        private let name: String
        private let began = Reading.now()
        private var observer: CFRunLoopObserver?
        private var woke: Reading?
        private var longest = Reading()

        static func start(_ name: String) {
            current?.stop()
            let bench = TurnBench(name)
            current = bench
            DispatchQueue.main.asyncAfter(deadline: .now() + span) { [weak bench] in bench?.stop() }
        }

        private init(_ name: String) {
            self.name = name
            woke = began
            let activities: CFRunLoopActivity = [.afterWaiting, .beforeTimers, .beforeWaiting]
            observer = CFRunLoopObserverCreateWithHandler(nil, activities.rawValue, true, .max) { [weak self] _, activity in
                MainActor.assumeIsolated { self?.note(activity) }
            }
            CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
        }

        private func note(_ activity: CFRunLoopActivity) {
            let now = Reading.now()
            if let woke {
                let pass = now.since(woke)
                if pass.cpu > longest.cpu { longest = pass }
            }
            woke = activity == .beforeWaiting ? nil : now
        }

        private func stop() {
            guard let observer else { return }
            CFRunLoopRemoveObserver(CFRunLoopGetMain(), observer, .commonModes)
            self.observer = nil
            let total = Reading.now().since(began)
            MidgarLog.info("TURN_BENCH \(name) longest \(longest) total \(total)", category: .performance)
        }

        /// The main thread's clocks at one moment, or what passed between two.
        private struct Reading: CustomStringConvertible {
            var wall: CFTimeInterval = 0
            var cpu: TimeInterval = 0
            var instructions: UInt64 = 0

            @MainActor static func now() -> Reading {
                Reading(wall: CACurrentMediaTime(), cpu: BoardBench.cpuTime(), instructions: retired())
            }

            func since(_ other: Reading) -> Reading {
                Reading(
                    wall: wall - other.wall, cpu: cpu - other.cpu, instructions: instructions &- other.instructions)
            }

            var description: String {
                String(format: "%.0fM %.1fms wall %.1fms", Double(instructions) / 1e6, cpu * 1000, wall * 1000)
            }

            /// The instructions this thread has run, or 0 where the system does not count them.
            private static func retired() -> UInt64 {
                typealias Counts = @convention(c) (Int32, UnsafeMutableRawPointer, Int) -> Int32
                guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "thread_selfcounts") else { return 0 }
                var counts: [UInt64] = [0, 0]
                let read = unsafeBitCast(symbol, to: Counts.self)
                return read(1, &counts, MemoryLayout<UInt64>.stride * 2) == 0 ? counts[0] : 0
            }
        }
    }
#endif
