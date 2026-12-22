import Foundation
import TailscodeCore
import TailscodeMetal

extension SelfTest {
    /// What the raid's sound promises on a Mac: every track and effect it can name is in the app, a
    /// raid with its sound off starts no engine and still keeps its beat, and nothing is left awake
    /// once it is closed. With `TAILSCODE_SELFTEST_AUDIO` set it is also played, 120 dB down so that
    /// nobody hears it, to show the engine drawing on it in time.
    static func checkRaidSound() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("raid sound: \(label)") }
            checks += 1
        }
        func say(_ line: String) { FileHandle.standardOutput.write(Data("  \(line)\n".utf8)) }
        let speaker = RaidSpeaker { FileHandle.standardOutput.write(Data("  \($0)\n".utf8)) }
        for file in RaidTrack.allCases.map(\.file) + RaidCue.all.map(\.file) {
            try expect(RaidArt.bytes(file) != nil, "\(file) is in the app")
        }
        let pace = RaidScore.piece(.battle).bpm / 60
        var quiet = RaidSoundSetting.standard
        quiet.enabled = false
        speaker.open(quiet)
        speaker.mixer.score(.battle, entry: .now)
        let now = RaidClock.hostNow()
        let first = speaker.mixer.clock.beat(at: now + 0.5)
        let second = speaker.mixer.clock.beat(at: now + 1.5)
        try expect(!speaker.isRunning, "a raid with its sound off starts no engine")
        try expect(first.track == .battle && abs(second.count - first.count - pace) < 0.1, "and its beat goes on")
        if ProcessInfo.processInfo.environment["TAILSCODE_SELFTEST_AUDIO"] != nil {
            RaidSoundSetting(enabled: true, score: 0.001, effects: 0.001).announce()
            try await Task.sleep(for: .seconds(2))
            try expect(speaker.isRunning, "turned on, the engine runs")
            let wait = speaker.mixer.clock.latency
            say("mixed \(Int(wait * 1000)) ms before it is heard")
            try expect(wait > 0.001 && wait < 0.25, "and says how long after it is mixed a sound is heard")
            let left = RaidClock.hostNow()
            let from = speaker.mixer.clock.beat(at: left)
            try await Task.sleep(for: .seconds(2))
            let right = RaidClock.hostNow()
            let to = speaker.mixer.clock.beat(at: right)
            try expect(abs(to.count - from.count - (right - left) * pace) < 0.1, "the beat keeps the machine's time")
            try expect(speaker.mixer.reading.starved == 0, "the score never ran dry")
            var microphone: OpenMicrophone? = .hold()
            try expect(microphone != nil && !speaker.isRunning, "an open microphone has the room to itself")
            microphone = nil
            try expect(speaker.isRunning, "and the engine comes back after it")
        }
        speaker.close()
        try expect(!speaker.isRunning && !speaker.mixer.isAwake, "closed, nothing of it is left")
        return checks
    }
}
