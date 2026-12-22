import Foundation

/// One track as the fight needs to know it: where every beat of it falls, measured in the finished
/// file rather than worked out from a tempo, and where it goes round. The file opens on the first
/// beat of a bar, plays what comes before `loopStart` once, and from `loopEnd` goes back to
/// `loopStart` for as long as it is wanted.
public struct RaidPiece: Sendable, Equatable {
    public let bpm: Double
    public let key: String
    public let beatsPerBar: Int
    /// Frames of 48 kHz from the start of the file.
    public let loopStart: Int
    public let loopEnd: Int
    /// Every beat up to the loop's end, in the same frames. The first is 0, and one of them is the
    /// loop's start.
    public let beats: [Int32]
    /// The bars where it is at its largest, counted from 0 at the start of the file.
    public let peaks: [Int]
    /// How many beats there are before the loop.
    public let introBeats: Int
    /// The pitch a sound made of C, G and D is played at to lie in this track's key.
    let tuning: Float

    public init(
        bpm: Double, key: String, beatsPerBar: Int = 4, loopStart: Int, loopEnd: Int, beats: [Int32], peaks: [Int] = []
    ) {
        self.bpm = bpm
        self.key = key
        self.beatsPerBar = beatsPerBar
        self.loopStart = loopStart
        self.loopEnd = loopEnd
        self.beats = beats
        self.peaks = peaks
        introBeats = beats.firstIndex { Int($0) >= loopStart } ?? 0
        tuning = Self.tuning(for: key)
    }

    /// The smallest step, none or a semitone either way, that puts a note, its fifth and its second
    /// all inside `key` ("A minor"). There always is one.
    static func tuning(for key: String) -> Float {
        let words = key.split(separator: " ")
        let names = ["C": 0, "C#": 1, "Db": 1, "D": 2, "D#": 3, "Eb": 3, "E": 4, "F": 5, "F#": 6, "Gb": 6, "G": 7, "G#": 8, "Ab": 8, "A": 9, "A#": 10, "Bb": 10, "B": 11]
        guard words.count == 2, let tonic = names[String(words[0])] else { return 1 }
        let scale: Set<Int> = words[1] == "major" ? [0, 2, 4, 5, 7, 9, 11] : [0, 2, 3, 5, 7, 8, 10]
        let step = [0, -1, 1].first { step in
            [0, 2, 7].allSatisfy { scale.contains((step + $0 - tonic + 24) % 12) }
        }
        return Float(exp2(Double(step ?? 0) / 12))
    }

    /// Evenly spaced beats with nothing to hear, for the time between two tracks.
    static func still(bpm: Double) -> RaidPiece {
        let beat = 60 * RaidMixer.rate / bpm
        return RaidPiece(
            bpm: bpm, key: "", loopStart: 0, loopEnd: Int((beat * 4).rounded()),
            beats: (0..<4).map { Int32((Double($0) * beat).rounded()) })
    }

    public var loopBeats: Int { beats.count - introBeats }
    public var bars: Int { beats.count / beatsPerBar }
    public var introBars: Int { introBeats / beatsPerBar }
    public var introSeconds: Double { Double(loopStart) / RaidMixer.rate }
    public var loopSeconds: Double { Double(loopEnd - loopStart) / RaidMixer.rate }

    /// The frame of the file that is `played` frames into the track, and how often it has gone round.
    func fold(_ played: Double) -> (frame: Double, rounds: Int) {
        guard played >= Double(loopEnd), loopEnd > loopStart else { return (max(0, played), 0) }
        let length = Double(loopEnd - loopStart)
        let rounds = Int((played - Double(loopStart)) / length)
        return (played - Double(rounds) * length, rounds)
    }

    /// Seconds from the track's start to beat `index`, counted through every round.
    public func moment(beat index: Int) -> Double { played(beat: index) / RaidMixer.rate }

    /// The frame, counted from the track's start and through every round, on which beat `index`
    /// falls.
    func played(beat index: Int) -> Double {
        guard index >= beats.count, loopBeats > 0 else { return Double(beats[max(0, min(index, beats.count - 1))]) }
        let past = index - introBeats
        let rounds = past / loopBeats
        return Double(beats[introBeats + past % loopBeats]) + Double(rounds) * Double(loopEnd - loopStart)
    }

    /// The beat that is sounding `played` frames in, counted through every round, and how far
    /// through it that is.
    func beat(at played: Double) -> (index: Int, share: Double) {
        let (frame, rounds) = fold(played)
        var low = 0
        var high = beats.count
        while high - low > 1 {
            let middle = (low + high) / 2
            if Double(beats[middle]) <= frame { low = middle } else { high = middle }
        }
        let start = Double(beats[low])
        let end = low + 1 < beats.count ? Double(beats[low + 1]) : Double(loopEnd)
        let share = end > start ? (frame - start) / (end - start) : 0
        return (low + rounds * loopBeats, min(max(0, share), 1.0.nextDown))
    }
}
