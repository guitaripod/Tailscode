import CoreHaptics
import Foundation
import GameController
import MidgarCore
import TailscodeCore

/// Has a controller play the named rumbles, through its own motors, or through the phone it is clasped round
/// when it has none.
final class PadHaptics {
    private let engine: CHHapticEngine
    private var players: [PadRumble: any CHHapticPatternPlayer] = [:]
    private var isRunning = false

    /// How finely a beat that swells or dies away is cut up.
    private static let slice: TimeInterval = 0.04

    init?(_ controller: GCController, on queue: DispatchQueue) {
        if let own = controller.haptics?.createEngine(withLocality: .default) {
            engine = own
        } else {
            guard controller.isAttachedToDevice, CHHapticEngine.capabilitiesForHardware().supportsHaptics,
                let phone = try? CHHapticEngine()
            else { return nil }
            engine = phone
        }
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = true
        nonisolated(unsafe) let me = Weak(self)
        engine.stoppedHandler = { _ in queue.async { me.value?.isRunning = false } }
        engine.resetHandler = {
            queue.async {
                me.value?.isRunning = false
                me.value?.players = [:]
            }
        }
    }

    private final class Weak {
        weak var value: PadHaptics?
        init(_ value: PadHaptics) { self.value = value }
    }

    func play(_ pattern: PadRumble, strength: Double) {
        do {
            if !isRunning {
                try engine.start()
                isRunning = true
            }
            let player = try players[pattern] ?? engine.makePlayer(with: Self.pattern(pattern))
            players[pattern] = player
            try player.sendParameters(
                [CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: Float(strength), relativeTime: 0)],
                atTime: CHHapticTimeImmediate)
            try player.start(atTime: CHHapticTimeImmediate)
        } catch {
            isRunning = false
            players = [:]
            MidgarLog.debug("rumble failed: \(error.localizedDescription)", category: .ui)
        }
    }

    func stop() { engine.stop() }

    static func pattern(_ rumble: PadRumble) throws -> CHHapticPattern {
        var events: [CHHapticEvent] = []
        for beat in rumble.beats {
            let slices = beat.ends == 1 ? 1 : max(1, Int((beat.lasts / slice).rounded(.up)))
            let long = beat.lasts / Double(slices)
            for index in 0..<slices {
                let share = 1 + (beat.ends - 1) * (Double(index) + 0.5) / Double(slices)
                for (force, sharpness) in [(beat.deep, 0.1), (beat.sharp, 0.9)] where force * share > 0.01 {
                    events.append(
                        CHHapticEvent(
                            eventType: .hapticContinuous,
                            parameters: [
                                CHHapticEventParameter(parameterID: .hapticIntensity, value: Float(min(1, force * share))),
                                CHHapticEventParameter(parameterID: .hapticSharpness, value: Float(sharpness)),
                            ],
                            relativeTime: beat.at + Double(index) * long, duration: long))
                }
            }
        }
        return try CHHapticPattern(events: events, parameters: [])
    }
}
