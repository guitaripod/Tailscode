#if canImport(AVFoundation) && (os(iOS) || os(macOS))
    import Foundation
    import os

    /// A loudness any thread can write and any thread can read, that falls back to zero by itself when
    /// nothing has refreshed it, so a stopped stream never leaves the last word glowing.
    final class AppleVoiceMeter: Sendable {
        private let state = OSAllocatedUnfairLock(initialState: VoiceLoudness())

        var value: Double {
            let now = ProcessInfo.processInfo.systemUptime
            return state.withLock { $0.value(at: now) }
        }

        func set(_ value: Double, holdingFor seconds: TimeInterval) {
            hear([value], holdingFor: seconds - VoiceLoudness.slice)
        }

        /// Plays `levels`, a loudness for each slice of what was just heard, from this moment on.
        func hear(_ levels: [Double], holdingFor seconds: TimeInterval) {
            let run = VoiceLoudness(levels: levels, from: ProcessInfo.processInfo.systemUptime, hold: seconds)
            state.withLock { $0 = run }
        }

        func clear() {
            state.withLock { $0 = VoiceLoudness() }
        }
    }
#endif
