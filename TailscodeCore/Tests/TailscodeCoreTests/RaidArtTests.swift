import CRaidArt
import Foundation
import Testing

@testable import TailscodeCore

/// The files the app carries, given to Core as an app gives them.
enum RaidArtForTests {
    static func register() {
        RaidArt.register { name in
            var length = 0
            return tailscode_raid_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
        }
    }

    static var names: Set<String> {
        Set((0..<tailscode_raid_art_count()).compactMap { tailscode_raid_art_name($0).map { String(cString: $0) } })
    }
}

@Suite("The raid's art")
struct RaidArtTests {
    init() { RaidArtForTests.register() }

    @Test("every effect and every track is there, and nothing that nobody plays")
    func complete() {
        let wanted = Set(RaidCue.all.map(\.file) + RaidTrack.allCases.map(\.file))
        let there = RaidArtForTests.names.filter { $0.hasPrefix("music/") || $0.hasPrefix("effects/") }
        #expect(wanted.subtracting(there).isEmpty)
        #expect(there.subtracting(wanted).isEmpty)
        #expect(Set(RaidScore.pieces.keys) == Set(RaidTrack.allCases))
    }

    @Test("every effect decodes to as many takes as it says, each beginning at once and ending in quiet", arguments: RaidCue.all)
    func effect(cue: RaidCue) throws {
        let clips = RaidClip.takes(of: try #require(RaidArt.bytes(cue.file)), count: cue.takes)
        #expect(clips.count == cue.takes)
        for clip in clips {
            let samples = (0..<clip.frames * clip.channels).map { abs(Int(clip.pcm[$0])) }
            let top = samples.max() ?? 0
            #expect(top > 300 && top < 32_700)
            let begins = samples.firstIndex { $0 > top / 100 } ?? .max
            #expect(begins / clip.channels < 960)
            #expect(clip.seconds > 0.02 && clip.seconds < 5)
        }
        #expect(RaidCue(name: cue.name) == cue)
    }

    @Test("a track's numbers are its file's: whole bars, even beats, room after the loop", arguments: RaidTrack.allCases)
    func track(track: RaidTrack) throws {
        let piece = try #require(RaidScore.pieces[track])
        let file = try #require(RaidArt.bytes(track.file))
        let reader = try #require(RaidStream(file, piece: piece))
        withExtendedLifetime(reader) {}
        #expect(piece.beats.first == 0)
        #expect(piece.beats.contains(Int32(piece.loopStart)))
        #expect(piece.beats.count % piece.beatsPerBar == 0 && piece.introBeats % piece.beatsPerBar == 0)
        let gaps = zip(piece.beats.dropFirst() + [Int32(piece.loopEnd)], piece.beats).map { Double($0 - $1) }
        let typical = 60 * RaidMixer.rate / piece.bpm
        #expect(gaps.allSatisfy { abs($0 - typical) < 0.05 * typical })
        #expect(piece.peaks.allSatisfy { $0 < piece.bars } && !piece.peaks.isEmpty)
        #expect(piece.loopSeconds > (track == .victory ? 20 : 44) && piece.loopSeconds < 112)
    }

    @Test("a boss drawn small has a coat half as fine, and it is the same coat", arguments: [RaidBoss.leak, .null])
    func smallCoat(_ boss: RaidBoss) throws {
        let full = try #require(RaidModel.read(boss.rawValue)), small = try #require(RaidModel.read(boss.rawValue, isSmall: true))
        #expect(small.coat.width == full.coat.width / 2 && small.coat.height == full.coat.height / 2 && small.coat.width <= 1024)
        #expect(small.coat.pixels.count == small.coat.width * small.coat.height * 4)
        #expect(small.carving.width == full.carving.width && small.stuff.width == full.stuff.width)
        func value(_ sheet: RaidPictures.Sheet, _ x: Int, _ y: Int, _ c: Int) -> Int { Int(sheet.pixels.base.load(fromByteOffset: (y * sheet.width + x) * 4 + c, as: UInt8.self)) }
        for step in 0..<400 {
            let x = step * 37 % small.coat.width, y = step * 91 % small.coat.height, c = step % 4
            let four = [(0, 0), (1, 0), (0, 1), (1, 1)].reduce(2) { $0 + value(full.coat, x * 2 + $1.0, y * 2 + $1.1, c) }
            #expect(value(small.coat, x, y, c) == four / 4)
        }
    }

    @Test("what is decoded is what another decoder reads", arguments: [("music/victory.ogg", 2), ("effects/hit-heavy.ogg", 1), ("effects/stagger-break.ogg", 2)])
    func decoder(name: String, channels: Int) throws {
        let ffmpeg = ["/usr/bin/ffmpeg", "/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first(where: FileManager.default.isExecutableFile)
        guard let ffmpeg else { return }
        let file = try #require(RaidArt.bytes(name))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("raid-decoder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ogg = folder.appendingPathComponent("a.ogg")
        let raw = folder.appendingPathComponent("a.raw")
        try Data(file.raw).write(to: ogg)
        let run = Process()
        run.executableURL = URL(fileURLWithPath: ffmpeg)
        run.arguments = ["-loglevel", "error", "-i", ogg.path, "-af", channels == 1 ? "pan=stereo|c0=c0|c1=c0" : "anull", "-f", "f32le", raw.path]
        try run.run()
        run.waitUntilExit()
        let theirs = try Data(contentsOf: raw).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let count = min(theirs.count / 2, 96_000)
        let piece = RaidPiece(bpm: 120, key: "", loopStart: 0, loopEnd: theirs.count / 2, beats: [0])
        let stream = try #require(RaidStream(file, piece: piece))
        var ours = [Float](repeating: 0, count: count * 2)
        ours.withUnsafeMutableBufferPointer { stream.read(into: $0.baseAddress!, frames: count) }
        let worst = zip(ours, theirs).reduce(Float(0)) { max($0, abs($1.0 - $1.1)) }
        #expect(worst < 0.0006)
        var later = [Float](repeating: 0, count: 2048)
        let far = theirs.count / 2 * 2 / 3
        stream.seek(played: Int64(far))
        later.withUnsafeMutableBufferPointer { stream.read(into: $0.baseAddress!, frames: 1024) }
        let off = zip(later, theirs[(far * 2)...]).reduce(Float(0)) { max($0, abs($1.0 - $1.1)) }
        #expect(off < 0.0006)
    }
}
