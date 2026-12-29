import Foundation

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// A rewrite in progress, and then landed: the words the person typed, the paragraph the helper
/// is writing over them, the shape it chose, and where it stands. The card every client draws
/// reads this and nothing else, so the desk and the phone can never say different things about
/// the same rewrite.
public struct ImageGenRewriteDraft: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case writing
        case landed
        case failed(String)
    }

    public let original: String
    public var written: String
    public var aspect: ImageGenAspect?
    public var phase: Phase
    public let helper: ImageGenHelper
    /// What the person asked to change, when this draft is a revision of the one before it.
    public let instruction: String?
    public let startedAt: Date

    public init(
        original: String, written: String = "", aspect: ImageGenAspect? = nil,
        phase: Phase = .writing, helper: ImageGenHelper, instruction: String? = nil,
        startedAt: Date = Date()
    ) {
        self.original = original
        self.written = written
        self.aspect = aspect
        self.phase = phase
        self.helper = helper
        self.instruction = instruction
        self.startedAt = startedAt
    }

    public var isWriting: Bool { phase == .writing }

    public var words: Int { ImageGenBrief.words(in: written) }

    /// Whether there is a paragraph worth taking: landed, and not empty.
    public var isUsable: Bool {
        phase == .landed && !written.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The card's first line: who is writing, or who wrote, how much, and in what shape.
    public var headline: String {
        switch phase {
        case .writing:
            return ImageGenRewriteWords.writingLine(helper: helper, words: words)
        case .landed:
            return ImageGenRewriteWords.landedLine(helper: helper, words: words, aspect: aspect)
        case .failed(let reason):
            return reason
        }
    }

    /// What a screen reader is told when the card changes state, which is not every token.
    public var announcement: String {
        switch phase {
        case .writing: return ImageGenRewriteWords.writingLine(helper: helper, words: nil)
        case .landed: return headline
        case .failed(let reason): return reason
        }
    }
}

/// Every word the rewrite card says, in one place.
public enum ImageGenRewriteWords {
    public static var useTitle: String { Localized.text("Use these words") }
    public static var useHint: String {
        Localized.text("Put the paragraph in the box, where it can still be edited")
    }
    public static var keepTitle: String { Localized.text("Keep mine") }
    public static var keepHint: String { Localized.text("Close the rewrite and leave the box as it was") }
    public static var againTitle: String { Localized.text("Write again") }
    public static var againHint: String { Localized.text("Another pass, with the same brief") }
    public static var stopTitle: String { Localized.text("Stop") }
    public static var reviseTitle: String { Localized.text("Revise") }
    public static var instructionPlaceholder: String {
        Localized.text("Tell the helper what to change, then press Return")
    }
    public static var loadedMark: String { Localized.text("in memory") }
    public static var chooseTitle: String { Localized.text("Helper") }
    public static var chooseHint: String {
        Localized.text("Which model rewrites the brief, and on which machine")
    }
    public static var lookAgainTitle: String { Localized.text("Look again") }
    public static var lookAgainHint: String {
        Localized.text("Ask every machine on the way for the models it serves")
    }
    public static var lookingTitle: String { Localized.text("Looking for models…") }
    public static var noneFoundTitle: String { Localized.text("No prompt helper found") }
    /// The list's own line when no machine answered. Beside the device's model, which can write, it is only the
    /// machines that are missing.
    public static func noneFoundTitle(besideDevice: Bool) -> String {
        besideDevice ? Localized.text("No model server answered") : noneFoundTitle
    }
    public static var noneFoundHint: String {
        Localized.text(
            "Anything OpenAI-shaped will do: Ollama, llama-swap, llama.cpp, LM Studio or vLLM on the machine that paints or on this one")
    }
    /// The studio's own line under the count: which model would write, as a link that opens
    /// the list. Reads as a sentence rather than a control, because it is one.
    public static func withLine(_ name: String) -> String {
        Localized.text("with %@", name)
    }

    public static var offTitle: String { Localized.text("Do not rewrite briefs") }
    public static var onTitle: String { Localized.text("Rewrite briefs again") }

    public static func writingLine(helper: ImageGenHelper, words: Int?) -> String {
        guard let words, words > 0 else {
            return Localized.text("Writing with %@ on %@…", helper.name, helper.displayHost)
        }
        return Localized.text(
            "Writing with %@ · %@ words…", helper.name, "\(words)")
    }

    public static func landedLine(helper: ImageGenHelper, words: Int, aspect: ImageGenAspect?)
        -> String
    {
        var parts = [
            Localized.text("Rewritten by %@", helper.name),
            words == 1 ? Localized.text("1 word") : Localized.text("%@ words", "\(words)"),
        ]
        if let aspect { parts.append(aspect.ratioLabel) }
        return parts.joined(separator: " · ")
    }

    /// The menu row for one model, and its second line.
    public static func modelRow(_ model: ImageGenHelperModel, current: Bool) -> String {
        current ? "✓ \(model.label)" : "   \(model.label)"
    }
}

/// One rewrite from start to landing, run above whichever surface asked for it. The rewriter
/// finds a helper when none is filed, streams the paragraph as it is written, and reports every
/// change of the draft where the surface lives. Cancelling stops the stream and reports nothing
/// further.
public final class ImageGenRewriter: @unchecked Sendable {
    /// Takes one piece of work to the thread a surface draws on, in the order it was given them.
    public typealias Home = @Sendable (@escaping @Sendable () -> Void) -> Void

    private let lock = NSLock()
    private let home: Home
    private var task: Task<Void, Never>?
    /// Which rewrite is the one wanted. Every start and every cancel moves it on, so one that was
    /// overtaken finds that it is no longer its turn whenever it looks.
    private var turn = 0

    public init(home: @escaping Home) { self.home = home }

    deinit { task?.cancel() }

    /// Starts one rewrite. `writers` are asked in their order: one that does not answer, or will not write
    /// this, leaves it to the next. With none the machines near `endpoint` are surveyed and the best writer is
    /// filed for next time. `onChange` fires with the draft each time it changes, ending on `.landed` or
    /// `.failed`; `onHelper` fires once when a helper was found rather than filed.
    ///
    /// Any ask will do: the video forge composes its own brief and reads the same paragraph back.
    public func start(
        brief: String, ask: ImageGenRewriteAsk, writers: [ImageGenHelper],
        near endpoint: ImageGenEndpoint?, session: URLSession = .shared,
        onHelper: @escaping @Sendable (ImageGenHelper) -> Void,
        onChange: @escaping @Sendable (ImageGenRewriteDraft?) -> Void
    ) {
        let original = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        let turn = takeTurn()
        let tell: @Sendable (ImageGenRewriteDraft?) -> Void = { [weak self, home] draft in
            home { [weak self] in
                guard self?.isTurn(turn) == true else { return }
                onChange(draft)
            }
        }
        let work = Task.detached { [weak self, home] in
            var writers = writers.filter(\.enabled)
            if writers.isEmpty {
                let servers = await ImageGenHelperFinder.survey(near: endpoint, session: session)
                if let found = ImageGenHelperFinder.preferred(across: servers) {
                    writers = [found]
                    home { onHelper(found) }
                }
            }
            guard !writers.isEmpty else { return tell(nil) }
            for (index, writer) in writers.enumerated() {
                guard self?.isTurn(turn) == true else { return }
                let isLast = index == writers.count - 1
                if !isLast, !writer.isOnDevice,
                    await ImageGenHelperFinder.server(at: writer.address, session: session) == nil
                {
                    continue
                }
                let isDone = await Self.write(ask, over: original, with: writer, session: session) { draft in
                    if case .failed = draft.phase, !isLast { return }
                    tell(draft)
                }
                if isDone { return }
            }
        }
        lock.withLock { if self.turn == turn { task = work } else { work.cancel() } }
    }

    /// A picture's brief written by the one helper this device knows, or by one that is found.
    public func start(
        brief: String, context: ImageGenRewriteContext, filed: ImageGenHelper?,
        near endpoint: ImageGenEndpoint?, session: URLSession = .shared,
        onHelper: @escaping @Sendable (ImageGenHelper) -> Void,
        onChange: @escaping @Sendable (ImageGenRewriteDraft?) -> Void
    ) {
        let original = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        start(
            brief: original, ask: ImageGenRewriteAsk(brief: original, context: context),
            writers: filed.map { [$0] } ?? [], near: endpoint, session: session, onHelper: onHelper, onChange: onChange)
    }

    /// Has one writer write, and answers whether that was the end of it: landed, or stopped by the person.
    private static func write(
        _ ask: ImageGenRewriteAsk, over original: String, with writer: ImageGenHelper, session: URLSession,
        tell: @escaping @Sendable (ImageGenRewriteDraft) -> Void
    ) async -> Bool {
        let held = Held(ImageGenRewriteDraft(original: original, helper: writer, instruction: ask.instruction))
        tell(held.value)
        do {
            let pace = Pace()
            let read = try await ImageGenEnhancer(helper: writer, session: session).stream(ask) { text in
                let draft = held.revise { $0.written = text }
                if pace.isDue() { tell(draft) }
            }
            tell(
                held.revise {
                    $0.written = read.prompt
                    $0.aspect = read.aspect
                    $0.phase = .landed
                })
            return true
        } catch ImageGenEnhancer.Failure.cancelled {
            return true
        } catch {
            let failure = error as? ImageGenEnhancer.Failure ?? .unreachable
            tell(held.revise { $0.phase = .failed(failure.reason) })
            return false
        }
    }

    public func cancel() { _ = takeTurn() }

    private func takeTurn() -> Int {
        let (next, running) = lock.withLock { () -> (Int, Task<Void, Never>?) in
            turn += 1
            defer { task = nil }
            return (turn, task)
        }
        running?.cancel()
        return next
    }

    private func isTurn(_ mine: Int) -> Bool { lock.withLock { turn == mine } }

    /// How often a growing paragraph is shown. A quick model writes a token every few milliseconds, and
    /// a surface that lays its words out again for each one has no time left for the person.
    private final class Pace: @unchecked Sendable {
        private static let interval: Duration = .milliseconds(50)
        private let lock = NSLock()
        private var shown: ContinuousClock.Instant?

        func isDue() -> Bool {
            lock.withLock {
                let now = ContinuousClock.now
                if let shown, now - shown < Self.interval { return false }
                shown = now
                return true
            }
        }
    }

    private final class Held: @unchecked Sendable {
        private let lock = NSLock()
        private var held: ImageGenRewriteDraft
        init(_ value: ImageGenRewriteDraft) { held = value }
        var value: ImageGenRewriteDraft { lock.withLock { held } }
        func revise(_ edit: (inout ImageGenRewriteDraft) -> Void) -> ImageGenRewriteDraft {
            lock.withLock {
                edit(&held)
                return held
            }
        }
    }
}
