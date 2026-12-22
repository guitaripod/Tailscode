import Foundation
import TailscodeCore

extension SelfTest {
    /// What the raid's sound promises without a sound card: every track and effect it can name is in
    /// the app, a raid with its sound off opens no stream and still keeps its beat, and nothing is
    /// left awake once it is closed. With `TAILSCODE_SELFTEST_AUDIO` naming a null sink's monitor and
    /// the sink, the score and a blow are also played into it and heard at the other end.
    static func checkRaidSound() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("raid sound: \(label)") }
            checks += 1
        }
        let speaker = RaidSpeaker()
        for track in RaidTrack.allCases {
            try expect(RaidArt.bytes(track.file) != nil, "the \(track.rawValue) score is in the app")
        }
        for cue in RaidCue.all {
            try expect(RaidArt.bytes(cue.file) != nil, "the sound of \(cue.name) is in the app")
        }
        var quiet = RaidSoundSetting.standard
        quiet.enabled = false
        speaker.open(quiet)
        speaker.mixer.score(.battle, entry: .now)
        let before = speaker.mixer.clock.beat(at: RaidClock.hostNow() + 0.5)
        let after = speaker.mixer.clock.beat(at: RaidClock.hostNow() + 1.5)
        let expected = RaidScore.piece(.battle).bpm / 60
        try expect(!speaker.isRunning, "a raid with its sound off opens no stream")
        try expect(before.track == .battle && abs(after.count - before.count - expected) < 0.2, "and its beat goes on")
        speaker.close()
        try await settled(within: 2) { !speaker.mixer.isAwake }
        try expect(!speaker.mixer.isAwake, "closed, nothing of it is left awake")
        if ProcessInfo.processInfo.environment["TAILSCODE_SELFTEST_AUDIO"] != nil {
            checks += try await checkRaidSoundLoop()
        }
        return checks
    }

    private static func settled(within seconds: Double, _ condition: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !condition(), Date() < end { try await Task.sleep(nanoseconds: 20_000_000) }
    }

    private static func checkRaidSoundLoop() async throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("raid sound loop: \(label)") }
            checks += 1
        }
        let ear = try PulseStream(
            direction: .record, device: ProcessInfo.processInfo.environment["PULSE_SOURCE"], name: "Raid check")
        defer { ear.free() }
        var heard = [UInt8](repeating: 0, count: PulseVoiceIO.chunkBytes)
        let speaker = RaidSpeaker()
        speaker.open(.standard)
        try await settled(within: 5) { speaker.mixer.isReady }
        func loudest(for seconds: Double) -> Double {
            var top = 0.0
            let end = Date().addingTimeInterval(seconds)
            while Date() < end, heard.withUnsafeMutableBytes({ ear.read(into: $0) }) == nil {
                top = max(top, VoicePCM.linearRMS(of: Data(heard)))
            }
            return top
        }
        speaker.mixer.score(.battle, entry: .now, fade: 0, skipIntro: true)
        let score = loudest(for: 2)
        try expect(score > 0.02, "the score is heard at the other end (\(score))")
        let wait = speaker.mixer.clock.latency
        try expect(wait > 0.005 && wait < 0.12, "what is mixed is heard within an eighth of a second (\(Int(wait * 1000)) ms)")
        let first = speaker.mixer.clock.beat(at: RaidClock.hostNow())
        let left = RaidClock.hostNow()
        _ = loudest(for: 2)
        let second = speaker.mixer.clock.beat(at: RaidClock.hostNow())
        let beats = (RaidClock.hostNow() - left) * RaidScore.piece(.battle).bpm / 60
        try expect(abs(second.count - first.count - beats) < 0.12, "the beat keeps the machine's time (\(second.count - first.count) for \(beats))")
        speaker.mixer.score(nil, entry: .now, fade: 0.1)
        _ = loudest(for: 0.8)
        let rest = loudest(for: 0.5)
        try expect(rest < 0.002, "a score that is taken off goes quiet (\(rest))")
        speaker.mixer.play(.hitCritical)
        let blow = loudest(for: 0.8)
        try expect(blow > 0.02, "a blow is heard (\(blow))")
        speaker.mixer.score(.battle, entry: .now, fade: 0, skipIntro: true)
        var microphone: OpenMicrophone? = .hold()
        _ = loudest(for: 0.4)
        let held = loudest(for: 0.5)
        try expect(held < 0.002 && microphone != nil && !speaker.isRunning, "an open microphone has the room to itself (\(held))")
        microphone = nil
        _ = loudest(for: 0.4)
        let back = loudest(for: 0.6)
        try expect(back > 0.02, "and the score comes back after it (\(back))")
        let reading = speaker.mixer.reading
        try expect(reading.starved == 0, "the score never ran dry (\(reading.starved))")
        speaker.close()
        _ = loudest(for: 0.4)
        let closed = loudest(for: 0.4)
        try expect(closed < 0.002, "a closed raid is silent (\(closed))")
        return checks
    }
}
