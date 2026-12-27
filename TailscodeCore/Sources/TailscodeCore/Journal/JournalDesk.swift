import CodingAgentKit
import Foundation

/// A page as it stands this moment. Each one is whole: a surface that missed the one before draws
/// the same thing.
public struct JournalReading: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        /// The servers are being asked. A page counted before may already be shown.
        case gathering
        case writing
        case written
        /// Counted, and nobody writes, or nobody writes on.
        case plain(JournalSilence)
        /// Nothing happened.
        case quiet
        /// No server answered.
        case unreachable
        case noServers
    }

    public let span: JournalSpan
    public var phase: Phase
    public var page: JournalPage?
    public var telling: JournalTelling?
    /// What is being written.
    public var pen: JournalAsk.Part?

    public init(
        span: JournalSpan, phase: Phase, page: JournalPage? = nil, telling: JournalTelling? = nil,
        pen: JournalAsk.Part? = nil
    ) {
        self.span = span
        self.phase = phase
        self.page = page
        self.telling = telling
        self.pen = pen
    }

    /// Whether nothing more comes unless the page is read again.
    public var isSettled: Bool { phase != .gathering && phase != .writing }
}

/// The app's one holder of the Journal: it has a page counted, has it written when the model in
/// this device may write, and keeps both.
///
/// The words are asked for only while somebody has the page open, one short sentence at a time, and
/// asking stops the moment the page is closed, the app goes behind, or the device is hot or saving
/// power. What was written until then is kept, and the next look goes on from there. No model on
/// another machine is ever asked: a day has every project a person works on in it. Nothing here is
/// on a main thread and nothing waits on one.
public final class JournalDesk: @unchecked Sendable {
    public static let shared = JournalDesk()
    /// Posted when the model may write again after it might not, so a page that waited goes on.
    public static let didChange = Notification.Name("tailscode.journal.didChange")

    /// Everything a page needs from outside, so a check can stand in for all of it.
    public struct Reach: Sendable {
        public var evidence: @Sendable (JournalSpan, [ShippedSearch.Source]) async -> JournalEvidence
        public var tally: @Sendable (JournalSpan, [ShippedSearch.Source]) async -> JournalTally?
        public var words: @Sendable (JournalPage.Piece, [ShippedSearch.Source]) async -> (String?, String?)

        /// Whether a page needs a server to be made from.
        var needsServers = true

        public init(
            evidence: @escaping @Sendable (JournalSpan, [ShippedSearch.Source]) async -> JournalEvidence,
            tally: @escaping @Sendable (JournalSpan, [ShippedSearch.Source]) async -> JournalTally?,
            words: @escaping @Sendable (JournalPage.Piece, [ShippedSearch.Source]) async -> (String?, String?)
        ) {
            self.evidence = evidence
            self.tally = tally
            self.words = words
        }

        public static let servers = Reach(
            evidence: { await JournalSource.evidence($0, sources: $1) },
            tally: { await JournalSource.tally($0, sources: $1) },
            words: { await JournalSource.words(of: $0, sources: $1) })
    }

    private struct Held {
        var page: JournalPage
        var at: Date
    }

    private static let pagesHeld = 24
    /// How long a counted page is believed. One that is over is believed for as long as the app runs.
    static let pageHolds: TimeInterval = 30
    /// Two asks in a row that end badly are a model that cannot be worked with now.
    static let mostFailures = 2

    private let lock = NSLock()
    private let shelf: JournalShelf
    private let reach: Reach
    private let clock: @Sendable () -> Date
    private let calendar: @Sendable () -> Calendar
    private var writer: (any JournalWriter)?
    private var held: [JournalSpan: Held] = [:]
    private var muted = false
    private var asked = 0
    private var reported: (@Sendable (String) -> Void)?

    public init(
        shelf: JournalShelf = .standard, reach: Reach = .servers,
        clock: @escaping @Sendable () -> Date = { Date() },
        calendar: @escaping @Sendable () -> Calendar = { .journal }
    ) {
        self.shelf = shelf
        self.reach = reach
        self.clock = clock
        self.calendar = calendar
    }

    /// Hands the desk the model inside this device, or takes it away.
    public func use(_ writer: (any JournalWriter)?) {
        lock.withLock { self.writer = writer }
        StoreNotice.post(Self.didChange)
    }

    /// No model is asked: a check or a bench is running, which must read the same on every
    /// machine. Muting the telling desk mutes this one too.
    public var isMuted: Bool {
        get { lock.withLock { muted } || NeuralGistDesk.shared.isMuted }
        set { lock.withLock { muted = newValue } }
    }

    /// Told what became of each page, in numbers and never in its words, for a client's log.
    public var onOutcome: (@Sendable (String) -> Void)? {
        get { lock.withLock { reported } }
        set { lock.withLock { reported = newValue } }
    }

    /// How many sentences a model was asked for, for a check.
    public var requests: Int { lock.withLock { asked } }

    /// Why nobody would write this moment.
    public var silence: JournalSilence? {
        if isMuted { return .muted }
        guard let writer = lock.withLock({ writer }) else { return .missing }
        return writer.silence
    }

    /// The page as the app last held it, without asking anyone.
    public func held(_ span: JournalSpan) -> JournalReading? {
        guard let page = lock.withLock({ held[span]?.page }) else { return nil }
        let telling = shelf.telling(span, language: language)
        return JournalReading(span: span, phase: .gathering, page: page, telling: telling)
    }

    private var language: String { lock.withLock { writer }?.language ?? "English" }

    /// The page, from the first thing known about it to its last word. Ends when nothing more
    /// comes; letting go of it stops everything it was doing.
    ///
    /// - Parameter anew: writes every sentence again, for a person who asked for that.
    public func read(
        _ span: JournalSpan, sources: [ShippedSearch.Source], anew: Bool = false
    ) -> AsyncStream<JournalReading> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let sheet = JournalSheet(JournalReading(span: span, phase: .gathering)) { continuation.yield($0) }
            let task = Task.detached(priority: .userInitiated) { [self] in
                await fill(sheet, sources: sources, anew: anew)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func fill(_ sheet: JournalSheet, sources: [ShippedSearch.Source], anew: Bool) async {
        let span = sheet.reading.span
        guard !sources.isEmpty || !reach.needsServers else {
            sheet.update { $0.phase = .noServers }
            return
        }
        let writer = isMuted ? nil : lock.withLock { self.writer }
        if anew { shelf.forget(span) }
        let kept = shelf.telling(span, language: language)
        let known = lock.withLock { held[span] }
        sheet.update {
            $0.page = known?.page
            $0.telling = kept
        }
        if writer?.silence == nil, kept == nil { writer?.warm(JournalAsk.pieceRules) }
        let page: JournalPage
        if let known, isFresh(known) {
            page = known.page
        } else {
            let evidence = await reach.evidence(span, sources)
            guard !Task.isCancelled else { return }
            guard evidence.answered else {
                sheet.update { $0.phase = .unreachable }
                return
            }
            page = headed(JournalGather.page(span, from: evidence, now: clock(), calendar: calendar()))
            hold(page)
        }
        guard !page.isQuiet else {
            sheet.update {
                $0.page = page
                $0.telling = nil
                $0.phase = .quiet
            }
            return
        }
        let silence = self.silence
        sheet.update {
            $0.page = page
            $0.phase = silence.map(JournalReading.Phase.plain) ?? .writing
        }
        await withTaskGroup(of: Void.self) { group in
            if page.figures == nil {
                group.addTask { [self] in
                    guard let tally = await reach.tally(span, sources), !Task.isCancelled else { return }
                    let counted = sheet.update { $0.page = $0.page.map { JournalGather.page($0, with: tally) } }
                    if let page = counted.page { hold(page) }
                }
            }
            if silence == nil, let writer {
                group.addTask { [self] in await write(page, on: sheet, by: writer, from: kept, anew: anew, sources: sources) }
            }
        }
    }

    private func isFresh(_ held: Held) -> Bool {
        !held.page.isLive || clock().timeIntervalSince(held.at) < Self.pageHolds
    }

    private func hold(_ page: JournalPage) {
        let now = clock()
        lock.withLock {
            held[page.span] = Held(page: page, at: now)
            if held.count > Self.pagesHeld, let oldest = held.min(by: { $0.value.at < $1.value.at })?.key {
                held.removeValue(forKey: oldest)
            }
        }
    }

    /// Seven days with the headline each of them already has.
    private func headed(_ page: JournalPage) -> JournalPage {
        var page = page
        for index in page.days.indices where !page.days[index].isAhead {
            page.days[index].headline = shelf.telling(.day(page.days[index].day), language: language)?.headline
        }
        return page
    }

    /// The sentences other pages already have for chats of this one, for as long as they still
    /// tell the chat. Seven days end on another day each morning and share six with the ones
    /// before, so without this every chat of a week would be told again every day.
    private func lent(_ span: JournalSpan, _ pieces: [JournalPage.Piece]) -> [String: JournalTelling.Line] {
        let calendar = calendar()
        let near: [JournalSpan] = span.isWeek
            ? (1...6).map { .week(span.first.adding(days: -$0, calendar: calendar)) } + span.days(calendar: calendar).map { .day($0) }
            : (0...6).map { .week(span.first.adding(days: -$0, calendar: calendar)) }
        var wanted = Dictionary(pieces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var lines: [String: JournalTelling.Line] = [:]
        for other in near where !wanted.isEmpty {
            guard let telling = shelf.telling(other, language: language) else { continue }
            for (id, line) in telling.lines where wanted[id].map(line.stillTells) == true {
                lines[id] = line
                wanted[id] = nil
            }
        }
        return lines
    }

    /// Forgets every page counted, for when the servers have changed.
    public func forgetPages() { lock.withLock { held.removeAll() } }
}

extension JournalDesk {
    private func write(
        _ page: JournalPage, on sheet: JournalSheet, by writer: any JournalWriter, from kept: JournalTelling?,
        anew: Bool, sources: [ShippedSearch.Source]
    ) async {
        let plan = JournalPlan(page)
        guard let lead = plan.lead else {
            sheet.update { $0.phase = .written }
            return
        }
        var telling = kept ?? JournalTelling(
            writer: writer.name, place: writer.place, language: language, writtenAt: clock())
        let pieces = Dictionary(page.pieces.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        telling.lines = telling.lines.filter { id, line in pieces[id].map(line.stillTells) ?? false }
        if !anew {
            let untold = plan.pieces.filter { JournalPlan.isAsked($0) && telling.lines[$0.id] == nil }
            telling.lines.merge(lent(page.span, untold)) { own, _ in own }
        }
        if telling.lead != lead.id || (JournalPlan.isAsked(lead) && telling.lines[lead.id] == nil) {
            telling.headline = nil
            telling.names = []
        }
        let isRetold = plan.seconds.contains { JournalPlan.isAsked($0) && telling.lines[$0.id] == nil }
        if isRetold || telling.lead != lead.id { telling.lede = nil }
        telling.lead = lead.id
        sheet.update { $0.telling = telling }
        let pen = JournalPen(writer: writer, sheet: sheet, silence: { [self] in self.silence }) { [self] in
            lock.withLock { asked += 1 }
        }
        do {
            try await line(lead, pen, sources)
            if sheet.reading.telling?.headline == nil {
                try await pen.write(.headline(lead, line: words(for: lead, on: sheet), language: writer.language))
            }
            for piece in plan.seconds { try await line(piece, pen, sources) }
            if sheet.reading.telling?.lede == nil, plan.seconds.count > 1 {
                try await pen.write(.lede(plan.seconds.map { words(for: $0, on: sheet) }, language: writer.language))
            }
            if sheet.reading.telling?.names.isEmpty == true, page.pieces.count > 2 {
                try await pen.write(.names(page.ranked + page.talks))
            }
            for piece in plan.rest { try await line(piece, pen, sources) }
            settle(sheet, .written)
        } catch let stopped as JournalPen.Stopped {
            settle(sheet, .plain(stopped.silence))
        } catch {
            settle(sheet, nil)
        }
        onOutcome?("journal \(page.span.key): \(page.changes) changes, \(page.chats) chats, \(pen.outcome), \(sheet.reading.phase)")
    }

    private func settle(_ sheet: JournalSheet, _ phase: JournalReading.Phase?) {
        let now = clock()
        let reading = sheet.update {
            $0.pen = nil
            $0.telling?.writtenAt = now
            if let phase { $0.phase = phase }
        }
        if let telling = reading.telling { shelf.keep(telling, for: reading.span) }
    }

    /// What a piece says of itself: its line once it has one, or its largest change.
    private func words(for piece: JournalPage.Piece, on sheet: JournalSheet) -> String {
        sheet.reading.telling?.lines[piece.id]?.text ?? JournalWords.line(piece)
    }

    private func line(_ piece: JournalPage.Piece, _ pen: JournalPen, _ sources: [ShippedSearch.Source]) async throws {
        guard JournalPlan.isAsked(piece), pen.sheet.reading.telling?.lines[piece.id] == nil else { return }
        var piece = piece
        if piece.changes.isEmpty {
            let (question, answer) = await reach.words(piece, sources)
            piece.question = question
            piece.answer = answer ?? piece.answer
            guard piece.answer != nil else { return }
        }
        try await pen.write(.piece(piece, language: pen.writer.language), weight: piece.weight)
    }
}

/// The one copy of a page's reading while it is filled in from several sides at once: the figures
/// arrive while the first sentences are written.
final class JournalSheet: @unchecked Sendable {
    private let lock = NSLock()
    private let show: @Sendable (JournalReading) -> Void
    private var current: JournalReading

    init(_ reading: JournalReading, show: @escaping @Sendable (JournalReading) -> Void) {
        current = reading
        self.show = show
        show(reading)
    }

    var reading: JournalReading { lock.withLock { current } }

    @discardableResult
    func update(_ change: (inout JournalReading) -> Void) -> JournalReading {
        lock.withLock {
            let was = current
            change(&current)
            if current != was { show(current) }
            return current
        }
    }
}

/// Writes one ask after the other onto a sheet, a word at a time, and takes back what cannot stand.
final class JournalPen: @unchecked Sendable {
    struct Stopped: Error { let silence: JournalSilence }

    let writer: any JournalWriter
    let sheet: JournalSheet
    private let silence: @Sendable () -> JournalSilence?
    private let count: @Sendable () -> Void
    private var failures = 0
    private let began = Date()
    private var firstWord: Date?
    private var asks = 0
    private var tokens = (read: 0, written: 0)

    /// What the writing came to, for the log: never a word of what was written.
    var outcome: String {
        let first = firstWord.map { String(format: "%.1f s to the first word", $0.timeIntervalSince(began)) } ?? "no words"
        return String(format: "%d asks in %.1f s, ", asks, Date().timeIntervalSince(began)) + first
            + ", \(tokens.read) tokens read, \(tokens.written) written"
    }

    init(
        writer: any JournalWriter, sheet: JournalSheet, silence: @escaping @Sendable () -> JournalSilence?,
        count: @escaping @Sendable () -> Void
    ) {
        self.writer = writer
        self.sheet = sheet
        self.silence = silence
        self.count = count
    }

    func write(_ ask: JournalAsk, weight: Int = 0) async throws {
        try Task.checkCancellation()
        if let silence = silence() { throw Stopped(silence: silence) }
        count()
        asks += 1
        sheet.update { $0.pen = ask.part }
        var line = JournalTelling.Line(text: "", weight: weight)
        var names: [String] = []
        var latest = ""
        do {
            for try await stroke in writer.write(ask) {
                try Task.checkCancellation()
                switch stroke {
                case .kind(let kind): line.kind = kind
                case .names(let found): names = JournalText.names(found, by: ask.evidence)
                case .usage(let read, let written):
                    tokens = (tokens.read + read, tokens.written + written)
                    continue
                case .text(let text):
                    latest = text
                    guard JournalText.proven(text + "…", by: ask.evidence, as: .names) != nil else { continue }
                    line.text = text
                    if firstWord == nil { firstWord = Date() }
                }
                put(line, names, for: ask.part)
            }
            try Task.checkCancellation()
            failures = 0
            if ask.part != .names { line.text = JournalText.proven(latest, by: ask.evidence, as: ask.part) ?? "" }
        } catch is CancellationError {
            line.text = ""
            put(line, [], for: ask.part)
            throw CancellationError()
        } catch {
            line.text = ""
            names = []
            try fail(error, ask.part, line)
        }
        put(line, names, for: ask.part)
    }

    /// A refusal costs one sentence; anything else is let pass once.
    private func fail(_ error: any Error, _ part: JournalAsk.Part, _ empty: JournalTelling.Line) throws {
        put(empty, [], for: part)
        switch error as? JournalFailure {
        case .refused: return
        case .heldBack: throw Stopped(silence: .heldBack)
        case .unavailable: throw Stopped(silence: silence() ?? .failed)
        case .broken, nil:
            failures += 1
            if failures >= JournalDesk.mostFailures { throw Stopped(silence: silence() ?? .failed) }
        }
    }

    private func put(_ line: JournalTelling.Line, _ names: [String], for part: JournalAsk.Part) {
        let text = line.text.isEmpty ? nil : line.text
        sheet.update { reading in
            switch part {
            case .piece(let id): reading.telling?.lines[id] = text.map { _ in line }
            case .headline: reading.telling?.headline = text
            case .lede: reading.telling?.lede = text
            case .names: reading.telling?.names = names
            }
        }
    }
}
