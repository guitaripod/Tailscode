import CRaidMix
import Foundation

/// Which play of an effect to stop, answered by `RaidMixer.play`.
public struct RaidVoice: Sendable, Hashable {
    let id: UInt32
    /// The answer for a sound that was never begun.
    public static let unheard = RaidVoice(id: 0)
}

/// Everything the raid sounds like, on every platform: the score, read ahead on a thread of its own
/// and round its loop to the sample, the effects over it, and the clock the fight keeps time by. A
/// client gives it somewhere to play (`render`, called on the audio thread) and tells it when the
/// raid opens (`wake`) and closes (`rest`); the game only ever says what happens and when.
///
/// Every call but `render` may be made from any thread and returns at once. `render` takes no lock
/// and asks for no memory; it is a single call into C.
public final class RaidMixer: @unchecked Sendable {
    /// Frames a second, of every file and of what is mixed.
    public static let rate = 48_000.0

    public let clock: RaidClock

    private let kernel: RaidMixKernel
    let now: @Sendable () -> Double
    private let live: Bool
    private let pieces: [RaidTrack: RaidPiece]

    private let lock = NSLock()
    private let bell = DispatchSemaphore(value: 0)
    private let gone = DispatchSemaphore(value: 0)
    private var awake = false
    private var working = false
    private var clips: [RaidCue: [RaidClip]] = [:]
    private var wanted: [RaidCue] = []
    /// The bosses that are fought now and next, and where the mix was when each before them was done with.
    private var cast: [RaidFamily] = []
    private var left: [RaidFamily: Double] = [:]
    private var heads: [RaidTrack: RaidHead] = [:]
    private var decks: [RaidDeck] = []
    private var standing: RaidEntrance?
    private var wokeAt = 0.0
    private var hasSounded = false
    private var lastTake: [RaidCue: Int] = [:]
    private var starts: [RaidCue: [Double]] = [:]
    private var nextID: UInt32 = 1
    private var dice: UInt64 = 0x9E37_79B9_7F4A_7C15
    private var volumes: (score: Float, effects: Float) = (1, 1)
    private var givesWay = false
    private var listener: (@Sendable (RaidSoundCall) -> Void)?
    /// What the worker reads a piece of a track into before it goes where the audio thread takes it from.
    private var sheet = [Float](repeating: 0, count: RaidMixer.piece * 2)

    /// The most frames of a track read in one go.
    private static let piece = 8192
    /// How far ahead of the mix something is asked to begin at the least, so the audio thread cannot
    /// have passed it by the time it is told.
    private static let lead = 1024.0
    /// A mix that is this far behind the clock has no sink, and its time is let pass instead.
    private static let unheard = 9600.0
    /// How long the first track waits for a sink that is still being opened.
    private static let firstWait = 0.65
    /// How much has to have been mixed since a boss was done with before nothing of it can still be sounding.
    private static let lingers = 30 * rate

    public convenience init() {
        self.init(pieces: RaidScore.pieces, live: true, now: RaidClock.hostNow)
    }

    /// `live` false has no thread of its own: whoever drives it calls `keepUp` between buffers, which
    /// is how a film's sound is made faster than it plays.
    init(pieces: [RaidTrack: RaidPiece], live: Bool, now: @escaping @Sendable () -> Double) {
        self.pieces = pieces
        self.live = live
        self.now = now
        kernel = RaidMixKernel()
        clock = RaidClock(kernel: kernel)
    }

    deinit {
        lock.withLock { awake = false }
        bell.signal()
    }

    /// Opens the raid's sound: the clock starts, the effects every fight needs are made ready and
    /// what was set for the volumes stands. Does nothing when it is awake already.
    public func wake() {
        let starting = lock.withLock { () -> Bool in
            guard !awake else { return false }
            wokeAt = now()
            guard ts_mix_wake(kernel.raw, wokeAt) else { return false }
            awake = true
            hasSounded = false
            clock.restart()
            wanted = (cast.first.map(RaidCue.of) ?? []) + RaidCue.common + cast.dropFirst().flatMap(RaidCue.of)
            order { ts_mix_volumes(kernel.raw, givesWay ? 0 : volumes.score, volumes.effects, 0) }
            guard live else { return false }
            working = true
            return true
        }
        guard starting else { return }
        let thread = Thread { [weak self, bell, gone] in
            while let wait = self?.keepUp() { _ = bell.wait(timeout: .now() + wait) }
            gone.signal()
        }
        thread.name = "tailscode.raid.sound"
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    /// Closes it: nothing is left running and nothing decoded is kept. A sink stops before it calls
    /// this. The volumes stay as they were set.
    public func rest() {
        let ending = lock.withLock { () -> Bool in
            guard awake else { return false }
            awake = false
            return working
        }
        if ending {
            bell.signal()
            gone.wait()
        }
        lock.withLock {
            guard !awake else { return }
            working = false
            ts_mix_sleep(kernel.raw)
            decks = []
            standing = nil
            clips = [:]
            heads = [:]
            wanted = []
            left = [:]
            starts = [:]
        }
    }

    public var isAwake: Bool { lock.withLock { awake } }

    /// Sounds `cue` at host time `at`, to the sample, or at once. `gain` is on top of the effect's own
    /// loudness, `pan` runs from -1 at the left to 1 at the right, `pitch` 2 is an octave up. Nothing
    /// is kept for later when nobody is listening.
    @discardableResult
    public func play(_ cue: RaidCue, at host: Double? = nil, gain: Float = 1, pan: Float = 0, pitch: Float = 1) -> RaidVoice {
        lock.withLock {
            report(.play(cue, at: host ?? now(), gain: gain, pan: pan, pitch: pitch))
            guard awake, volumes.effects > 0, gain > 0 else { return .unheard }
            guard let takes = clips[cue] else {
                if !wanted.contains(cue) {
                    wanted.append(cue)
                    bell.signal()
                }
                return .unheard
            }
            guard !takes.isEmpty else { return .unheard }
            let mapping = ts_mix_clock(kernel.raw)
            guard mapping.sounding else { return .unheard }
            let start = host.map { clock.frame(at: $0) } ?? 0
            guard admits(cue, at: max(start, Double(mapping.next))) else { return .unheard }
            let id = nextID
            nextID = nextID == .max ? 1 : nextID + 1
            let bend = cue.isTuned ? clock.last.piece.tuning : 1 + cue.wander * (2 * roll() - 1)
            var voice = TSMixVoice(
                clip: takes[take(of: cue, among: takes.count)].forMix, start: Int64(start.rounded()), id: id, gain: gain,
                pan: pan, pitch: pitch * bend)
            return ts_mix_play(kernel.raw, &voice) ? RaidVoice(id: id) : .unheard
        }
    }

    /// Fades one sound out, or lets go of it before it began.
    public func stop(_ voice: RaidVoice, fade: Double = 0.06) {
        guard voice != .unheard else { return }
        lock.withLock { order { ts_mix_stop(kernel.raw, voice.id, UInt32(max(0.002, fade) * Self.rate)) } }
    }

    /// Has the score go to `track`, or to silence, at once or on the next beat or bar of what is
    /// playing. The one that leaves fades over `fade` seconds; the one that arrives opens on its own
    /// first note, or at its loop when `skipIntro` says the opening has been heard. Asking for the
    /// track that is already on is nothing.
    public func score(_ track: RaidTrack?, entry: RaidEntry = .nextBar, fade: Double = 0.6, skipIntro: Bool = false) {
        lock.withLock {
            report(.score(track, at: now(), entry: entry, fade: fade, skipIntro: skipIntro))
            guard awake, clock.last.track != track else { return }
            let mapping = ts_mix_clock(kernel.raw)
            let soonest = max(clock.frame(at: now()), mapping.sounding ? Double(mapping.next) + Self.lead : 0)
            let origin = clock.entry(entry, after: soonest).rounded(.up)
            let falling = UInt32(max(0.005, fade) * Self.rate)
            for deck in decks where !deck.leaving {
                order { ts_mix_deck_end(kernel.raw, Int32(deck.index), Int64(origin), falling) }
                deck.leaving = true
            }
            guard let track, let piece = pieces[track] else {
                standing = nil
                clock.begin(nil, .still(bpm: clock.last.piece.bpm), at: origin, skipping: 0)
                return
            }
            let skipped = skipIntro ? piece.loopStart : 0
            clock.begin(track, piece, at: origin, skipping: Double(skipped))
            standing = RaidEntrance(track: track, piece: piece, origin: origin, skipped: skipped)
            seatWhoStands()
        }
        bell.signal()
    }

    /// Has the score step back by `decibels` for a blow, a break or a word, and come forward again.
    public func duck(_ decibels: Double = 6, attack: Double = 0.02, hold: Double = 0.2, release: Double = 0.45) {
        lock.withLock {
            report(.duck(decibels, at: now(), attack: attack, hold: hold, release: release))
            order {
                ts_mix_duck(
                    kernel.raw, Float(decibels), UInt32(max(0, attack) * Self.rate), UInt32(max(0, hold) * Self.rate),
                    UInt32(max(0, release) * Self.rate))
            }
        }
    }

    /// Puts the score behind a wall, 0 not at all and 1 wholly: a hero in crystal, the raid paused.
    public func muffle(_ amount: Double, over seconds: Double = 0.4) {
        lock.withLock {
            report(.muffle(amount, at: now(), over: seconds))
            order { ts_mix_muffle(kernel.raw, Float(amount), UInt32(max(0, seconds) * Self.rate)) }
        }
    }

    /// The first moment after `host` that falls on a beat of what is heard, or on a share of one.
    public func nextBeat(after host: Double, division: Int = 1) -> Double {
        clock.nextBeat(after: host, division: division)
    }

    /// Who is fought now and next, whose own sounds are then ready before they are called for, however often the raid
    /// is closed and opened. What is held of those before them is let go of once it cannot be heard any more.
    public func cast(_ families: [RaidFamily]) {
        lock.withLock {
            let before = cast
            cast = families
            guard awake else { return }
            let mixed = Double(ts_mix_clock(kernel.raw).next)
            for family in before { left[family] = mixed }
            for family in families { left[family] = nil }
            for (family, since) in left where mixed - since > Self.lingers {
                for cue in RaidCue.of(family) { clips[cue] = nil }
                left[family] = nil
            }
        }
        families.forEach(prepare)
    }

    /// Makes a boss's own sounds ready, which takes a few hundredths of a second off this thread. One
    /// asked for before it is ready is missed the first time.
    public func prepare(_ family: RaidFamily) {
        lock.withLock {
            guard awake else { return }
            wanted.append(contentsOf: RaidCue.of(family).filter { clips[$0] == nil && !wanted.contains($0) })
        }
        bell.signal()
    }

    public func set(_ setting: RaidSoundSetting) {
        set(score: Float(setting.scoreGain), effects: Float(setting.effectsGain))
    }

    func set(score: Float, effects: Float) {
        lock.withLock {
            volumes = (score, effects)
            applyVolumes()
        }
        bell.signal()
    }

    /// Whether the score holds its tongue because another app is playing the person's own music. The
    /// effects go on, and so does the beat.
    public func giveWay(_ silent: Bool) {
        lock.withLock {
            guard givesWay != silent else { return }
            givesWay = silent
            applyVolumes(over: 0.6)
        }
        bell.signal()
    }

    private var isWanted: Bool { volumes.effects > 0 || (volumes.score > 0 && !givesWay) }

    /// Whether there is anything a sink would be needed for.
    public var isAudible: Bool { lock.withLock { isWanted } }

    /// Every call the game makes from now on, with the moment it was made, for a film that has to
    /// carry the same sound. It is told inside the call, so it keeps what it hears and calls nothing
    /// back.
    public func listen(_ listener: (@Sendable (RaidSoundCall) -> Void)?) { lock.withLock { self.listener = listener } }

    /// Mixes `frames` frames into two channels whose first is heard at `host`, the sink's delay
    /// included, or NaN when the sink cannot say.
    public func render(left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>, frames: Int, at host: Double) {
        ts_mix_render(kernel.raw, left, right, 1, UInt32(frames), host)
    }

    /// The same, interleaved.
    public func render(into both: UnsafeMutablePointer<Float>, frames: Int, at host: Double) {
        ts_mix_render(kernel.raw, both, both + 1, 2, UInt32(frames), host)
    }

    /// What it is doing, for a log and a test.
    public struct Reading: Sendable, Equatable {
        public var voices: Int
        /// Effects that gave way to louder ones.
        public var givenUp: Int
        /// Buffers the score had nothing decoded for.
        public var starved: Int
        /// Times the sink fell so far behind that the score skipped.
        public var skipped: Int
        /// How loud the score and the effects are, 0 to 1.
        public var score: Float
        public var effects: Float
        /// What the decoded effects take, in bytes.
        public var held: Int
        public var isSounding: Bool
    }

    public var reading: Reading {
        let state = ts_mix_state(kernel.raw)
        let held = lock.withLock { clips.values.reduce(0) { $0 + $1.reduce(0) { $0 + $1.bytes } } }
        return Reading(
            voices: Int(state.voices), givenUp: Int(state.given_up), starved: Int(state.starved),
            skipped: Int(state.skipped), score: state.score, effects: state.effects, held: held,
            isSounding: ts_mix_clock(kernel.raw).sounding)
    }

    /// Whether every effect asked for so far has been made ready, or none is to be heard.
    public var isReady: Bool { lock.withLock { awake && (wanted.isEmpty || volumes.effects == 0) } }
}

/// The opening of a track, decoded ahead so that one asked for now starts now.
private struct RaidHead {
    let pcm: [Float]
    static let frames = 12_288
}

/// A track on its way in: which, from where in it, and the frame of the mix it begins on.
private struct RaidEntrance {
    let track: RaidTrack
    let piece: RaidPiece
    let origin: Double
    let skipped: Int
}

/// A track in one of the mix's decks. Its stream is the worker's alone.
private final class RaidDeck: @unchecked Sendable {
    let index: Int
    let track: RaidTrack
    let piece: RaidPiece
    let skipped: Int
    var leaving = false
    var isGoing = false
    var stream: RaidStream?
    var isBroken = false

    init(index: Int, track: RaidTrack, piece: RaidPiece, skipped: Int) {
        self.index = index
        self.track = track
        self.piece = piece
        self.skipped = skipped
    }
}

/// The mixer's own housekeeping, most of it on the worker's thread.
extension RaidMixer {
    /// Gives one order to the audio thread. A full queue means nobody has listened for seconds, and
    /// the order goes with the rest.
    private func order(_ give: () -> Bool) { _ = give() }

    private func report(_ call: @autoclosure () -> RaidSoundCall) {
        if let listener { listener(call()) }
    }

    private func applyVolumes(over seconds: Double = 0.05) {
        guard awake else { return }
        order { ts_mix_volumes(kernel.raw, givesWay ? 0 : volumes.score, volumes.effects, UInt32(seconds * Self.rate)) }
    }

    /// A number from 0 to 1, the same ones in the same order every time a mixer is made.
    private func roll() -> Float {
        dice ^= dice << 13
        dice ^= dice >> 7
        dice ^= dice << 17
        return Float(dice >> 40) / Float(1 << 24)
    }

    private func take(of cue: RaidCue, among count: Int) -> Int {
        guard count > 1 else { return 0 }
        let step = 1 + min(count - 2, Int(roll() * Float(count - 1)))
        let next = ((lastTake[cue] ?? count - 1) + step) % count
        lastTake[cue] = next
        return next
    }

    /// Whether one more of `cue` may begin at `frame`, or enough of them already do.
    private func admits(_ cue: RaidCue, at frame: Double) -> Bool {
        var near = starts[cue, default: []]
        near.removeAll { abs($0 - frame) > 2400 && $0 < frame }
        guard near.count(where: { abs($0 - frame) <= 1200 }) < cue.crowd else { return false }
        near.append(frame)
        starts[cue] = near
        return true
    }

    /// Puts the track that was asked for in a deck, its opening already there, and has it begin where
    /// the clock says it does. With every deck taken the one that has been leaving longest goes at
    /// once and the track stands until the worker finds the deck free.
    private func seatWhoStands() {
        guard let entrance = standing else { return }
        let index = ts_mix_deck_claim(kernel.raw)
        guard index >= 0 else {
            if let oldest = decks.first(where: \.leaving), !oldest.isGoing {
                oldest.isGoing = true
                order { ts_mix_deck_end(kernel.raw, Int32(oldest.index), 0, 240) }
            }
            return
        }
        standing = nil
        if entrance.skipped == 0, let head = heads[entrance.track] {
            var room: UInt32 = 0
            if let space = ts_mix_deck_space(kernel.raw, index, &room), Int(room) >= RaidHead.frames {
                head.pcm.withUnsafeBufferPointer { space.update(from: $0.baseAddress!, count: RaidHead.frames * 2) }
                ts_mix_deck_wrote(kernel.raw, index, UInt32(RaidHead.frames))
            }
        }
        order { ts_mix_deck_begin(kernel.raw, index, Int64(entrance.origin), entrance.skipped == 0 ? 0 : 480) }
        decks.removeAll { $0.index == Int(index) }
        decks.append(
            RaidDeck(index: Int(index), track: entrance.track, piece: entrance.piece, skipped: entrance.skipped))
    }

    /// One look at everything that has to be kept ahead of the audio thread, and how long until the
    /// next; nil once the raid is closed.
    func keepUp() -> Double? {
        let mapping = ts_mix_clock(kernel.raw)
        let time = now()
        let (going, audible, waits) = lock.withLock {
            if mapping.sounding { hasSounded = true }
            let audible = volumes.score > 0 && !givesWay
            return (awake, audible, live && !hasSounded && isWanted && time - wokeAt < Self.firstWait)
        }
        guard going else { return nil }
        let behind = clock.frame(at: time) - Double(mapping.next)
        if live, !waits, behind > (mapping.sounding ? Self.unheard : 0) {
            ts_mix_render(kernel.raw, nil, nil, 1, UInt32(min(behind, 1e9)), .nan)
        }
        let (playing, stands) = lock.withLock {
            decks.removeAll { !ts_mix_deck_claimed(kernel.raw, Int32($0.index)) }
            seatWhoStands()
            return (decks, standing != nil)
        }
        if audible, mapping.sounding || waits || !live {
            for deck in playing where !deck.isBroken { fill(deck) }
        }
        if decodeNext() { return 0 }
        return stands ? 0.01 : mapping.sounding || !audible ? 0.25 : 0.05
    }

    /// Whether `deck` is still the one in its place, which is only true for as long as the lock is held.
    private func isSeated(_ deck: RaidDeck) -> Bool { awake && decks.contains { $0 === deck } }

    /// Decodes a track up to as far ahead as there is room for. A piece is read before the lock is taken and
    /// laid down under it, so one whose place was given to another track meanwhile never writes there.
    private func fill(_ deck: RaidDeck) {
        let index = Int32(deck.index)
        if deck.stream == nil {
            deck.stream = RaidArt.bytes(deck.track.file).flatMap { RaidStream($0, piece: deck.piece) }
            guard let stream = deck.stream else {
                deck.isBroken = true
                return
            }
            stream.seek(played: Int64(deck.skipped) + ts_mix_deck_written(kernel.raw, index))
        }
        guard let stream = deck.stream else { return }
        let ahead = lock.withLock { () -> Int64? in
            let reached = ts_mix_deck_reached(kernel.raw, index)
            guard isSeated(deck), ts_mix_deck_written(kernel.raw, index) < reached else { return nil }
            ts_mix_deck_skip(kernel.raw, index, reached + 2048)
            return reached + 2048
        }
        if let ahead { stream.seek(played: Int64(deck.skipped) + ahead) }
        for _ in 0..<64 {
            let count = lock.withLock { () -> Int in
                var room: UInt32 = 0
                guard isSeated(deck), ts_mix_deck_space(kernel.raw, index, &room) != nil else { return 0 }
                return min(Int(room), Self.piece)
            }
            guard count > 0 else { return }
            sheet.withUnsafeMutableBufferPointer { stream.read(into: $0.baseAddress!, frames: count) }
            lock.withLock {
                var room: UInt32 = 0
                guard isSeated(deck), let space = ts_mix_deck_space(kernel.raw, index, &room), Int(room) >= count else { return }
                sheet.withUnsafeBufferPointer { space.update(from: $0.baseAddress!, count: count * 2) }
                ts_mix_deck_wrote(kernel.raw, index, UInt32(count))
            }
        }
    }

    /// Makes the next thing that was asked for ready: the openings of the tracks first, then one
    /// effect. Whether there is another. What is turned all the way down waits until it is turned up.
    private func decodeNext() -> Bool {
        let (track, cue) = lock.withLock {
            (volumes.score > 0 ? RaidTrack.allCases.first { heads[$0] == nil && pieces[$0] != nil } : nil, volumes.effects > 0 ? wanted.first : nil)
        }
        if let track, let piece = pieces[track] {
            let stream = RaidArt.bytes(track.file).flatMap { RaidStream($0, piece: piece) }
            var pcm = [Float](repeating: 0, count: RaidHead.frames * 2)
            pcm.withUnsafeMutableBufferPointer { stream?.read(into: $0.baseAddress!, frames: RaidHead.frames) }
            lock.withLock { if awake { heads[track] = RaidHead(pcm: pcm) } }
            return true
        }
        guard let cue else { return false }
        let made = RaidArt.bytes(cue.file).map { RaidClip.takes(of: $0, count: cue.takes) } ?? []
        return lock.withLock {
            if awake { clips[cue] = made }
            wanted.removeAll { $0 == cue }
            return !wanted.isEmpty
        }
    }
}
