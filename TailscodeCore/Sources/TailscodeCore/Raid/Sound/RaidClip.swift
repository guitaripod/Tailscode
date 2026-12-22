import CRaidMix
import CVorbis
import Foundation

/// One take of an effect, decoded and held in memory for as long as the raid is open.
final class RaidClip: @unchecked Sendable {
    let pcm: UnsafeMutablePointer<Int16>
    /// How loud each stretch of it is, 0 to 255, which is what the mixer decides by when it is full.
    let hull: UnsafeMutablePointer<UInt8>
    let frames: Int
    let channels: Int

    var bytes: Int { frames * channels * 2 + hullSteps }
    var seconds: Double { Double(frames) / RaidMixer.rate }
    private var hullSteps: Int { (frames + Int(TS_MIX_HULL) - 1) / Int(TS_MIX_HULL) }

    /// Decodes a file and cuts it into the takes laid end to end in it, each let go of where it has
    /// died away. Empty when it is not 48 kHz Vorbis.
    static func takes(of file: RaidArtBytes, count: Int) -> [RaidClip] {
        guard let reader = ts_vorbis_open(file.raw.bindMemory(to: UInt8.self).baseAddress, file.raw.count) else {
            return []
        }
        defer { ts_vorbis_close(reader) }
        let channels = Int(ts_vorbis_channels(reader))
        let length = Int(ts_vorbis_frames(reader))
        guard ts_vorbis_rate(reader) == Int32(rate), length >= count, count > 0, (1...2).contains(channels) else {
            return []
        }
        let room = UnsafeMutablePointer<Float>.allocate(capacity: length * channels)
        defer { room.deallocate() }
        let read = Int(ts_vorbis_read(reader, room, UInt32(channels), UInt32(length)))
        let share = read / count
        guard share > 0 else { return [] }
        return (0..<count).map { RaidClip(room + $0 * share * channels, frames: share, channels: channels) }
    }

    private static let rate = RaidMixer.rate
    /// Under this a sound has ended: 72 dB below full.
    private static let quiet: Float = 0.00025

    private init(_ room: UnsafePointer<Float>, frames whole: Int, channels: Int) {
        var last = whole * channels
        while last > channels, abs(room[last - 1]) < Self.quiet { last -= 1 }
        let kept = (last + channels - 1) / channels
        self.channels = channels
        frames = kept
        pcm = .allocate(capacity: kept * channels)
        for sample in 0..<kept * channels {
            pcm[sample] = Int16(max(-32767, min(32767, (room[sample] * 32767).rounded())))
        }
        let step = Int(TS_MIX_HULL)
        let steps = (kept + step - 1) / step
        hull = .allocate(capacity: steps)
        for index in 0..<steps {
            let first = index * step * channels
            let last = min(kept * channels, first + step * channels)
            var sum: Float = 0
            for sample in first..<last { sum += room[sample] * room[sample] }
            hull[index] = UInt8(min(255, (sum / Float(last - first)).squareRoot() * 2 * 255))
        }
    }

    deinit {
        pcm.deallocate()
        hull.deallocate()
    }

    var forMix: TSMixClip {
        TSMixClip(pcm: UnsafePointer(pcm), hull: UnsafePointer(hull), frames: UInt32(frames), channels: UInt32(channels))
    }
}

/// A track being read a piece at a time, round its loop for as long as it is asked.
final class RaidStream {
    private let file: RaidArtBytes
    private let reader: OpaquePointer
    let piece: RaidPiece
    private var at: Int

    init?(_ file: RaidArtBytes, piece: RaidPiece) {
        guard let reader = ts_vorbis_open(file.raw.bindMemory(to: UInt8.self).baseAddress, file.raw.count) else {
            return nil
        }
        guard ts_vorbis_rate(reader) == Int32(RaidMixer.rate) else {
            ts_vorbis_close(reader)
            return nil
        }
        self.file = file
        self.reader = reader
        self.piece = piece
        at = 0
    }

    deinit { ts_vorbis_close(reader) }

    /// Moves to the frame that is `played` frames into the track, counted through every round.
    func seek(played: Int64) {
        let frame = Int(piece.fold(Double(played)).frame)
        if frame != at, ts_vorbis_seek(reader, UInt32(frame)) { at = frame }
    }

    /// Writes the next `frames` frames of interleaved stereo, silence where the file has none.
    func read(into room: UnsafeMutablePointer<Float>, frames: Int) {
        var done = 0
        var empty = 0
        while done < frames {
            if at >= piece.loopEnd {
                guard ts_vorbis_seek(reader, UInt32(piece.loopStart)) else { break }
                at = piece.loopStart
            }
            let want = min(frames - done, piece.loopEnd - at)
            let got = Int(ts_vorbis_read(reader, room + done * 2, 2, UInt32(want)))
            done += got
            at += got
            empty = got == 0 ? empty + 1 : 0
            if got == 0 { at = piece.loopEnd }
            if empty > 1 { break }
        }
        if done < frames { (room + done * 2).update(repeating: 0, count: (frames - done) * 2) }
    }
}
