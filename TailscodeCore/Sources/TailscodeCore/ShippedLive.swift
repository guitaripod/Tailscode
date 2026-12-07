import CodingAgentKit
import Foundation

/// The Shipped section of one search box, kept current while the person types.
///
/// The ledgers are held on the device, so matching a word costs nothing and the rows follow the
/// typing once it pauses (`Pace.match`). A model reading the rows costs a model's time, so it is
/// asked only once the typing has settled (`Pace.read`), never twice for the same words over the
/// same commits (`ShippedDesk.kept`), and a keystroke while it reads takes the question back: the
/// request is cancelled and the next pause asks about the words that are there now. The device's
/// own model rests between picks as long as its policy says, and a pause during its rest is asked
/// when the rest is over rather than dropped.
///
/// A client hands each keystroke to `type`, Return to `submit`, and draws every `Face` it is
/// given while `isCurrent` says it is the newest. Nothing here touches a main thread: the client's
/// `deliver` hops to its own.
public final class ShippedLive: @unchecked Sendable {
    /// How long the typing must rest before each step is taken.
    public struct Pace: Sendable, Equatable {
        /// Before the rows are matched again: long enough that a word typed at speed moves the
        /// rows once, not once a letter.
        public var match: Duration
        /// Before a model is asked, counted from the last keystroke: about the pause between
        /// finishing a word and reading what it found.
        public var read: Duration

        public init(match: Duration, read: Duration) {
            self.match = match
            self.read = read
        }

        public static let typing = Pace(match: .milliseconds(140), read: .milliseconds(520))
        public static let submitted = Pace(match: .zero, read: .zero)
    }

    /// What the section shows.
    public struct Face: Sendable, Equatable {
        public let serial: Int
        public let query: String
        /// Nil while nothing is known yet, and when the words are too short to search.
        public let board: ShippedDesk.Board?
        /// Who is reading the rows this moment.
        public let reading: String?
        /// A model already running on one of the person's machines, offered once.
        public let offer: YourModelCandidate?
        /// Nobody could read the rows: the person is asked whether to set up a model of their own.
        public let invites: Bool

        public init(
            serial: Int, query: String, board: ShippedDesk.Board?, reading: String? = nil,
            offer: YourModelCandidate? = nil, invites: Bool = false
        ) {
            self.serial = serial
            self.query = query
            self.board = board
            self.reading = reading
            self.offer = offer
            self.invites = invites
        }

        /// The rows a surface draws: none where no server can say what shipped or nothing matched.
        public var rows: [ShippedSearch.Row] {
            guard let board, board.answers else { return [] }
            return board.rows
        }

        public var shows: Bool { !rows.isEmpty }

        /// The line beside the heading: who is reading, or who read them.
        public var note: String? {
            if let reading { return ShippedWords.reading(reading) }
            if case .ranked(let writer, let place)? = board?.ranking {
                return ShippedWords.ranked(by: writer, place: place)
            }
            return nil
        }

        public var isReading: Bool { reading != nil }

        public var isRanked: Bool {
            if case .ranked? = board?.ranking { return true }
            return false
        }
    }

    private let desk: ShippedDesk
    private let sources: @Sendable () async -> [ShippedSearch.Source]
    private let places: @Sendable () async -> [YourModelSurvey.Place]
    private let deliver: @Sendable (Face) -> Void
    private let lock = NSLock()
    private var serial = 0
    private var task: Task<Void, Never>?
    private var warming: Task<Void, Never>?
    private var shown: Face?
    private var looked: YourModelCandidate??

    public init(
        desk: ShippedDesk = .shared,
        sources: @escaping @Sendable () async -> [ShippedSearch.Source],
        places: @escaping @Sendable () async -> [YourModelSurvey.Place],
        deliver: @escaping @Sendable (Face) -> Void
    ) {
        self.desk = desk
        self.sources = sources
        self.places = places
        self.deliver = deliver
    }

    deinit {
        task?.cancel()
        warming?.cancel()
    }

    /// The face drawn last.
    public var face: Face? { lock.withLock { shown } }

    /// Whether a face is the newest: one that arrives after the next keystroke is not.
    public func isCurrent(_ face: Face) -> Bool { lock.withLock { face.serial == serial } }

    /// The box was entered: the ledgers are read now, so the first word typed matches at once.
    public func warm() {
        lock.withLock {
            guard warming == nil else { return }
            warming = Task { [desk, sources] in _ = await desk.index(sources: await sources()) }
        }
    }

    /// The words in the box changed.
    public func type(_ text: String) {
        run(text, pace: .typing)
    }

    /// Return was pressed: the rows and their reading are wanted now, with no pause.
    public func submit(_ text: String) {
        run(text, pace: .submitted)
    }

    /// The box was left or emptied: nothing is asked and nothing is shown.
    public func stop() {
        let serial = next()
        lock.withLock { warming = nil }
        publish(Face(serial: serial, query: "", board: nil))
    }

    /// The offered model is filed as the person's, and reads the rows already up.
    public func accept() {
        guard let face = face, let offer = face.offer, let board = face.board else { return }
        desk.accept(offer)
        lock.withLock { looked = .some(nil) }
        let serial = next()
        publish(Face(serial: serial, query: face.query, board: board, reading: offer.label))
        start(serial) { [desk] in
            let ranked = await desk.ranked(board)
            guard !Task.isCancelled else { return }
            self.publish(Face(serial: serial, query: face.query, board: ranked ?? board))
        }
    }

    public func decline() {
        ShippedSetting.declineOffer()
        lock.withLock { looked = .some(nil) }
        redraw { Face(serial: $0, query: $1.query, board: $1.board, reading: $1.reading) }
    }

    public func declineInvite() {
        ShippedSetting.declineInvite()
        redraw { Face(serial: $0, query: $1.query, board: $1.board, reading: $1.reading, offer: $1.offer) }
    }

    /// The fewest letters typing is matched on: one or two letters are in nearly every commit, so
    /// rows for them would be noise that moves with every key. Return searches any word.
    public static let fewestLetters = 3

    private func run(_ text: String, pace: Pace) {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let enough = pace == .submitted || query.count >= Self.fewestLetters
        guard enough, TranscriptSearch.isSearchable(query) else {
            publish(Face(serial: next(), query: query, board: nil))
            return
        }
        if pace == .typing, let shown = face, shown.query == query, shown.board != nil { return }
        let serial = next()
        start(serial) { [desk, sources] in
            if pace.match > .zero { try? await Task.sleep(for: pace.match) }
            guard !Task.isCancelled else { return }
            let began = ContinuousClock.now
            let board = await desk.board(query: query, sources: await sources())
            guard !Task.isCancelled else { return }
            if let kept = desk.kept(board) {
                self.publish(Face(serial: serial, query: query, board: kept))
                return
            }
            self.publish(Face(serial: serial, query: query, board: board))
            guard board.answers, board.rows.count > 1 else { return }
            if desk.hasReader {
                let settle = pace.read - pace.match - (ContinuousClock.now - began)
                if settle > .zero { try? await Task.sleep(for: settle) }
                guard !Task.isCancelled else { return }
                await self.read(board, serial: serial)
                return
            }
            await self.encourage(board, serial: serial)
        }
    }

    /// Asks whoever may read, after the device's own model has rested, with the line beside the
    /// heading saying who is reading only while someone actually is.
    private func read(_ board: ShippedDesk.Board, serial: Int) async {
        guard let reader = await desk.reader(), !Task.isCancelled else {
            await encourage(board, serial: serial)
            return
        }
        if reader.isDevice {
            let rest = desk.deviceRest
            if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
            guard !Task.isCancelled else { return }
        }
        publish(Face(serial: serial, query: board.query, board: board, reading: reader.name))
        let ranked = await desk.ranked(board, by: reader)
        guard !Task.isCancelled else { return }
        publish(Face(serial: serial, query: board.query, board: ranked ?? board))
    }

    /// Nobody can read the rows: a model already running on one of the person's machines is
    /// offered, looked for once per box, and failing that they are asked whether to set one up.
    private func encourage(_ board: ShippedDesk.Board, serial: Int) async {
        let offer: YourModelCandidate?
        if let held = lock.withLock({ looked }) {
            offer = held
        } else {
            let found = await desk.offer(places: await places())
            guard !Task.isCancelled else { return }
            lock.withLock { looked = .some(found) }
            offer = found
        }
        let invites = offer == nil && desk.invites
        guard offer != nil || invites else { return }
        publish(Face(serial: serial, query: board.query, board: board, offer: offer, invites: invites))
    }

    private func next() -> Int {
        lock.withLock {
            serial += 1
            task?.cancel()
            task = nil
            return serial
        }
    }

    private func start(_ serial: Int, _ work: @escaping @Sendable () async -> Void) {
        lock.withLock {
            guard self.serial == serial else { return }
            task = Task { await work() }
        }
    }

    private func redraw(_ make: (Int, Face) -> Face) {
        guard let face = face else { return }
        publish(make(face.serial, face))
    }

    private func publish(_ face: Face) {
        let current = lock.withLock { () -> Bool in
            guard face.serial == serial else { return false }
            shown = face
            return true
        }
        if current { deliver(face) }
    }
}
