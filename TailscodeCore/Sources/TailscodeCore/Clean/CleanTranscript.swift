import CodingAgentKit
import Foundation

/// What a press under an agent's words opens: the reply Clean tidied (its stop, how many words it
/// saved, who tidied it), the status lines folded under its newest one, or both at once. Drawn as a
/// mark after the last word (`CleanMark`).
public struct CleanBar: Sendable, Equatable, Hashable {
    public let key: String
    public let chat: String?
    public let name: String
    public let wordsBefore: Int
    public let wordsAfter: Int
    /// The model that tidied it, with where it runs; nil when the rules did.
    public let writer: String?
    public let place: String?
    public let unfolded: Bool
    /// A model's version is being written.
    public let writing: Bool
    /// How many status lines are folded above the newest one (`CleanUpdates`); 0 where none are.
    public let folded: Int
    /// The run of status lines folded above a line that was itself tidied, which the same press opens.
    public private(set) var updates: String? = nil

    /// "✦ Telegram · 619 → 48 words"; the mark only when a model wrote. "21 earlier updates" for
    /// a run of status lines, after the words when the newest one was tidied too.
    public var line: String {
        let earlier = folded == 1 ? Localized.text("1 earlier update") : Localized.text("%lld earlier updates", folded)
        guard isTidied else { return earlier }
        let counts = Localized.text("%ld → %ld words", wordsBefore, wordsAfter)
        let mark = writer == nil ? "" : "\u{2726} "
        return "\(mark)\(name) · \(counts)" + (folded > 0 ? " · \(earlier)" : "")
    }

    private var isTidied: Bool { folded == 0 || updates != nil }

    /// This reply's bar opening the run folded above it as well: whole only once both are.
    func folding(_ run: CleanBar) -> CleanBar {
        var both = CleanBar(
            key: key, chat: chat, name: name, wordsBefore: wordsBefore, wordsAfter: wordsAfter,
            writer: writer, place: place, unfolded: unfolded && run.unfolded, writing: writing,
            folded: run.folded)
        both.updates = run.key
        return both
    }

    /// Opens everything the bar stands for, or folds it all again.
    public func toggle() { CleanUnfold.toggle(key, updates: updates) }

    /// Who tidied, for an accessibility label and a tooltip.
    public var credit: String {
        guard isTidied else { return Localized.text("Earlier status updates, folded away") }
        guard let writer else { return Localized.text("Tidied by the rules on this device") }
        if let place, !place.isEmpty { return Localized.text("Tidied by %@ %@", writer, place) }
        return Localized.text("Tidied by %@", writer)
    }

    public var toggleTitle: String { Self.toggleTitle(unfolded: unfolded) }

    static func toggleTitle(unfolded: Bool) -> String {
        unfolded ? Localized.text("Show less") : Localized.text("Show all")
    }
}

/// What a transcript draws for one run of an agent's words.
public struct CleanShown: Sendable, Equatable {
    public let text: String
    public let bar: CleanBar?
    public let decisions: [CleanDecision]
    /// The words were held until they were tidied. A client writes them with the stream cascade
    /// rather than pasting the lump. False for history, a saved version, and words still arriving.
    public let write: Bool
    /// The reply is held until it is tidied, and draws in its place what is on its way.
    public let holding: CleanHolding?

    public init(
        text: String, bar: CleanBar?, decisions: [CleanDecision], write: Bool = false, holding: CleanHolding? = nil
    ) {
        self.text = text
        self.bar = bar
        self.decisions = decisions
        self.write = write
        self.holding = holding
    }

    static func held(_ holding: CleanHolding) -> CleanShown {
        CleanShown(text: "", bar: nil, decisions: [], holding: holding)
    }

    public static func plain(_ text: String) -> CleanShown {
        CleanShown(text: text, bar: nil, decisions: [], write: false)
    }
}

/// The one call each client's row builder makes for an agent's words: what to draw at the stop the
/// chat is read at. A reply watched being written that a model will tidy is held back while it
/// streams and until the model's version lands (at most `CleanDesk.longest`), drawn meanwhile as
/// what is on its way (`CleanHolding`).
/// The landed version is written by the stream cascade (`write`, `CleanWrite`) rather than pasted,
/// so it is read once, as writing. Its accepted version is saved by `CleanDesk` so later launches
/// draw it at once. A finished reply a chat is opened onto draws at once from that saved version
/// when one exists, and otherwise from the rules, never asking a model and never changing under
/// its reader. Otherwise words still streaming in are drawn as the rules will leave them, so a
/// reply never shrinks under its reader when it settles. Nothing here waits, and nothing costs
/// more than the rules on one reply.
public enum CleanTranscript {
    /// A reply this short is read as it is; only its questions become buttons.
    public static let shortest = 40
    /// How many of a chat's newest answers a model may tidy; older ones keep the rules' version.
    public static let newestForModel = 3

    /// A reply the stop would leave nothing of is drawn as written.
    ///
    /// - Parameters:
    ///   - key: the words' own row id, stable while the message stands.
    ///   - isAnswer: the words end the message (no tool call after them), which is what a reply is;
    ///     words between tool calls are narration.
    ///   - sealed: the words will not grow (`MessageSegment.isSealed`).
    ///   - eligible: one of the chat's newest answers, which a model may tidy when watched live.
    ///   - staysHere: the chat is one this computer only watches, whose words no model elsewhere reads.
    public static func shown(
        _ text: String, key: String, chat: String?, surface: CleanSurface, isAnswer: Bool, sealed: Bool,
        eligible: Bool, staysHere: Bool = false, desk: CleanDesk = .shared
    ) -> CleanShown {
        let recipe = CleanSetting.current
        let level = recipe.level(chat: CleanChatLevels.level(for: chat), surface: surface)
        guard level > .everyWord else { return .plain(text) }
        guard isAnswer else {
            if level.hidesNarration { return CleanShown(text: "", bar: nil, decisions: []) }
            let edited = CleanRules.edited(CleanText.blocks(text), isNarration: true)
            return .plain(edited.isEmpty ? "" : CleanText.markdown(edited))
        }
        let unfolded = CleanUnfold.isOpen(key)
        guard sealed else {
            if eligible, !unfolded, let teller = desk.teller(for: recipe, staysHere: staysHere) {
                let since = desk.noteLive(key: key)
                return .held(
                    CleanHolding(
                        key: key, phase: .arriving, name: recipe.name(of: level), level: level,
                        words: CleanText.words(text), writer: Self.name(of: teller), since: since))
            }
            return streaming(text, key: key, level: level, recipe: recipe, unfolded: unfolded)
        }
        let short = !CleanText.hasMore(than: shortest, text)
        let live = !short && !unfolded && desk.wasLive(key: key)
        let (result, writing) = desk.result(
            key: key, text: text, level: level, recipe: recipe, eligible: eligible && live, staysHere: staysHere)
        if writing, !short, !unfolded, desk.wasLive(key: key), let since = desk.liveSince(key: key) {
            let teller = desk.teller(for: recipe, staysHere: staysHere)
            return .held(
                CleanHolding(
                    key: key, phase: .tidying, name: recipe.name(of: level), level: level,
                    words: CleanText.words(text), writer: teller.map(Self.name(of:)), since: since))
        }
        let cut = result.wordsAfter < result.wordsBefore
        let write = live
        let isEmptied = result.text.isEmpty && result.decisions.isEmpty
        if short || isEmptied || (!cut && result.decisions.isEmpty) {
            guard !result.decisions.isEmpty, !unfolded else {
                return write ? CleanShown(text: text, bar: nil, decisions: [], write: true) : .plain(text)
            }
            return CleanShown(text: result.text, bar: nil, decisions: result.decisions, write: write)
        }
        CleanReceipt.count(key, saved: unfolded ? 0 : result.wordsBefore - result.wordsAfter)
        if result.wordsBefore >= previewWords, !staysHere { CleanPreviewSource.offer(text) }
        let bar = CleanBar(
            key: key, chat: chat, name: recipe.name(of: level), wordsBefore: result.wordsBefore,
            wordsAfter: result.wordsAfter, writer: result.writer, place: result.place, unfolded: unfolded,
            writing: writing, folded: 0)
        return CleanShown(
            text: unfolded ? text : result.text, bar: bar, decisions: result.decisions, write: write && !unfolded)
    }

    private static func name(of teller: CleanDesk.Teller) -> String {
        switch teller {
        case .yours(let helper): helper.label ?? helper.model
        case .device(let model): model.name
        }
    }

    /// A reply still being written, as the rules leave it: the same words its settled version
    /// starts from, without the bar or a model's version, which wait for it to settle.
    private static func streaming(
        _ text: String, key: String, level: CleanLevel, recipe: CleanRecipe, unfolded: Bool
    ) -> CleanShown {
        guard !unfolded, CleanText.hasMore(than: shortest, text) else { return .plain(text) }
        let result = CleanStreamMemo.rules(key: key, text: text, level: level, recipe: recipe)
        guard result.wordsAfter < result.wordsBefore || !result.decisions.isEmpty else { return .plain(text) }
        return CleanShown(text: result.text, bar: nil, decisions: result.decisions)
    }

    /// The keys of a chat's newest answers a model may tidy, newest last: what a row builder
    /// passes as `eligible`.
    public static func eligibleKeys(_ answerKeys: [String]) -> Set<String> {
        Set(answerKeys.suffix(newestForModel))
    }

    /// The settings preview: the same reply at any stop. A model is asked only for the stop the
    /// slider rests on (`settled`), never for every stop dragged past.
    public static func preview(
        _ text: String, level: CleanLevel, settled: Bool, desk: CleanDesk = .shared
    ) -> CleanShown {
        let recipe = CleanSetting.current
        guard level > .everyWord else { return .plain(text) }
        let (result, writing) = desk.result(
            key: "preview", text: text, level: level, recipe: recipe, eligible: settled)
        let bar = CleanBar(
            key: "preview", chat: nil, name: recipe.name(of: level), wordsBefore: result.wordsBefore,
            wordsAfter: result.wordsAfter, writer: result.writer, place: result.place, unfolded: false,
            writing: writing, folded: 0)
        return CleanShown(text: result.text, bar: bar, decisions: result.decisions)
    }

    /// The fewest words a reply of the person's needs to stand in the preview.
    public static let previewWords = 120

    /// A reply to show in the preview when the person has none yet.
    public static var sample: String {
        Localized.text(
            """
            Yes, the iPad can share most of it. Today every detail page is one long column, so on a wide monitor you scroll past empty space on both sides. The model picker already solves this by deciding the layout in shared code and drawing several columns at once.

            **The plan**
            - **A header that stays put:** title, ratings and actions in a short band, with Resume on the right. Only the columns below it scroll.
            - **Show page, three columns:** seasons, the open season's episodes, and a side pane for the episode under the pointer.
            - **Person page:** portrait fixed on the left and the whole filmography as one grid on the right.

            I'd hold it to one goal: at 2560×1440 the median show page needs no scrolling at all. Let me know if you want me to adjust anything.

            **Decisions I need from you**
            - Show page: three columns, or seasons in a menu and two wider columns?
            - Order: Linux first, then the iPad?
            """)
    }
}

/// How many words Clean kept a person from having to read, by day, for the last fortnight.
public enum CleanReceipt {
    public static let key = "tailscode.clean.receipt"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var counted: Set<String> = []

    static func count(_ key: String, saved: Int, at date: Date = Date()) {
        guard saved > 0, lock.withLock({ counted.insert(key).inserted }) else { return }
        let day = Self.day(date)
        var days = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
        days[day, default: 0] += saved
        let oldest = Self.day(date.addingTimeInterval(-14 * 86_400))
        days = days.filter { $0.key >= oldest }
        UserDefaults.standard.set(days, forKey: Self.key)
    }

    /// Words not read in the last seven days, today included.
    public static func week(at date: Date = Date()) -> Int {
        let days = UserDefaults.standard.dictionary(forKey: key) as? [String: Int] ?? [:]
        let from = day(date.addingTimeInterval(-6 * 86_400))
        return days.filter { $0.key >= from }.reduce(0) { $0 + $1.value }
    }

    public static func line(at date: Date = Date()) -> String? {
        let saved = week(at: date)
        guard saved > 0 else { return nil }
        let minutes = max(1, Int((Double(saved) / readingWordsPerMinute).rounded()))
        return Localized.text("This week: %ld words you didn’t have to read, about %ld minutes.", saved, minutes)
    }

    /// An adult reading English on a screen, the figure behind every "minutes saved".
    public static let readingWordsPerMinute = 238.0

    private static func day(_ date: Date) -> String {
        let parts = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}

extension CleanTranscript {
    /// The keys of a message's answer: its words after its last tool call, as
    /// `"<message id>:<part id>"`.
    public static func answerKeys(of message: ChatMessage) -> [String] {
        guard message.role == .assistant else { return [] }
        let afterTools = message.parts.lastIndex { part in
            if case .tool = part.kind { return true }
            return false
        }.map { $0 + 1 } ?? 0
        return message.parts[afterTools...].compactMap { part in
            guard case .text(let text) = part.kind, !text.isEmpty else { return nil }
            return "\(message.id):\(part.id)"
        }
    }

    /// The key of the conversation's newest answer, whose questions are still open.
    public static func newestAnswer(_ messages: [ChatMessage]) -> String? {
        for message in messages.reversed() {
            if message.role == .user { return nil }
            if let last = answerKeys(of: message).last { return last }
        }
        return nil
    }

    /// The newest answers of a conversation a model may tidy, read from the end so a long
    /// conversation costs its last few messages.
    public static func eligible(_ messages: [ChatMessage]) -> Set<String> {
        var keys: [String] = []
        for message in messages.reversed() where message.role == .assistant {
            keys = answerKeys(of: message) + keys
            if keys.count >= newestForModel { break }
        }
        return Set(keys.suffix(newestForModel))
    }

    /// How alike a question must be to one the open answer asks for the older one to stand down.
    static let sameQuestion = 0.5

    /// The answers among a chat's newest whose every question the open answer asks again, in
    /// other words: the older line would only repeat the buttons under it. Reads the last few
    /// answers, never the conversation.
    public static func superseded(_ messages: [ChatMessage], open: String?) -> Set<String> {
        guard let open else { return [] }
        var texts: [(key: String, text: String)] = []
        for message in messages.reversed() where message.role == .assistant {
            for part in message.parts.reversed() {
                guard case .text(let text) = part.kind, !text.isEmpty else { continue }
                let key = "\(message.id):\(part.id)"
                if answerKeys(of: message).contains(key) { texts.append((key, text)) }
            }
            if texts.count >= newestForModel { break }
        }
        guard let newest = texts.first(where: { $0.key == open }) else { return [] }
        let asked = Self.questions(newest.text)
        guard !asked.isEmpty else { return [] }
        var out: Set<String> = []
        for older in texts where older.key != open {
            let questions = Self.questions(older.text)
            guard !questions.isEmpty else { continue }
            let repeated = questions.allSatisfy { question in
                asked.contains { CleanPick.likeness(question, $0) >= sameQuestion }
            }
            if repeated { out.insert(older.key) }
        }
        return out
    }

    private static func questions(_ text: String) -> [String] {
        CleanDecisions.read(CleanText.blocks(text)).decisions.map(\.question)
    }

    /// Whether a Clean change named by `CleanChange.key(_:)` touches this conversation, so a pane
    /// reading another chat skips the rebuild and a settings preview never reaches a transcript.
    public static func affects(_ key: String, messages: [ChatMessage]) -> Bool {
        guard key != "preview" else { return false }
        if key.hasPrefix("updates:") {
            let id = String(key.dropFirst("updates:".count))
            return messages.contains { $0.id == id }
        }
        return messages.contains { message in
            message.role == .assistant && answerKeys(of: message).contains(key)
        }
    }
}

/// The questions a tidied reply asks, as a transcript row carries them.
public struct CleanAsking: Sendable, Hashable {
    public let key: String
    public let chat: String?
    public let decisions: [CleanDecision]
    /// Under the newest reply of a settled turn: the questions are still open, so they are buttons.
    /// Older ones stand as lines.
    public let active: Bool
    /// What the person picked so far, by question, as it stood when the row was made: part of the
    /// row's identity, so a pick is a changed row every client redraws rather than one it keeps.
    public let picks: [Int: String]

    public init(key: String, chat: String?, decisions: [CleanDecision], active: Bool) {
        self.key = key
        self.chat = chat
        self.decisions = decisions
        self.active = active
        self.picks = CleanPicks.picks(key)
    }

    /// The reply the picks make, nil before any: read from the picks held now, so a Send wired to
    /// a row drawn before the last pick still sends every answer.
    public var answer: String? {
        let picks = CleanPicks.picks(key)
        guard !picks.isEmpty else { return nil }
        return CleanDecisions.answer(picks, to: decisions)
    }

    /// Whether a press sends at once: one question, and an answer is a tap.
    public var sendsOnPick: Bool { decisions.count == 1 }

    public var sendTitle: String {
        let count = picks.count
        guard decisions.count > 1 else { return Localized.text("Send") }
        return Localized.text("Send %ld of %ld", count, decisions.count)
    }

    /// How a question reads above its buttons: its topic when it has one, the question otherwise.
    public static func heading(_ decision: CleanDecision) -> String {
        decision.question
    }

    public static var accessibilityHint: String { Localized.text("Picks an answer to send to the agent.") }
}

/// The rules' version of each reply being written, as it stood at its last length, so a rebuild
/// with no new words costs nothing. A reply is known by its words themselves: a digest of them reads
/// every one to say what comparing them says at once.
enum CleanStreamMemo {
    private struct Held {
        let text: String
        let level: CleanLevel
        let recipe: CleanRecipe
        let result: CleanResult
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: [String: Held] = [:]

    static func rules(key: String, text: String, level: CleanLevel, recipe: CleanRecipe) -> CleanResult {
        if let kept = lock.withLock({ held[key] }), kept.level == level, kept.recipe == recipe, kept.text == text {
            return kept.result
        }
        let result = CleanDesk.rules(text, level: level, recipe: recipe)
        lock.withLock {
            if held.count >= 8 { held.removeAll() }
            held[key] = Held(text: text, level: level, recipe: recipe, result: result)
        }
        return result
    }
}

/// The answers a person picked under a reply, in memory until sent.
public enum CleanPicks {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: [String: [Int: String]] = [:]

    public static func picks(_ key: String) -> [Int: String] { lock.withLock { held[key] ?? [:] } }

    /// Picks an answer, or takes it back when it was the one picked.
    public static func pick(_ answer: String, question: Int, in key: String) {
        lock.withLock {
            var picks = held[key] ?? [:]
            picks[question] = picks[question] == answer ? nil : answer
            held[key] = picks.isEmpty ? nil : picks
        }
        CleanState.bump(key)
    }

    public static func clear(_ key: String) {
        lock.withLock { held[key] = nil }
        CleanState.bump(key)
    }
}

/// The newest long reply the person read, in memory only, so the settings preview shows Clean on
/// their own words rather than a sample. Never one of a chat that stays on this computer, since the
/// preview has their model tidy it wherever that runs, and none from before this computer's own chats
/// came on show, since that chat may be one of them by now.
public enum CleanPreviewSource {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var held: String?

    static func offer(_ text: String) { lock.withLock { held = text } }

    static func forget() { lock.withLock { held = nil } }

    public static var text: String { lock.withLock { held } ?? CleanTranscript.sample }

    public static var isSample: Bool { lock.withLock { held == nil } }
}

/// Who tidies with a model now, said in Settings.
public enum CleanTellerWords {
    /// The switch that lets a model tidy, as Clean's page and Your model's both call it.
    public static var useTitle: String { Localized.text("Tidy with a model") }

    /// The same for who would tidy now, which is what a settings row says.
    public static func line() -> String {
        let recipe = CleanSetting.current
        return line(CleanDesk.shared.teller(for: recipe), recipe: recipe)
    }

    public static func line(_ teller: CleanDesk.Teller?, recipe: CleanRecipe) -> String {
        guard recipe.modelTidies else { return Localized.text("The rules on this device tidy. No model is asked.") }
        switch teller {
        case .yours(let helper):
            return Localized.text(
                "%@ %@ tidies the newest replies while it is in memory.", helper.label ?? helper.model,
                YourModelWords.place(helper))
        case .device(let model):
            return Localized.text("%@ %@ tidies the newest replies while the app is open and the device is cool.", model.name, model.place)
        case nil:
            if let filed = YourModelStore.current(), !YourModelStore.isPrivate(filed) { return YourModelWords.privacy(filed) }
            return Localized.text("No model is set up, so the rules on this device tidy. Set up Your model for better short versions.")
        }
    }
}

/// Clean as one conversation reads it, made once per rebuild: the chat, the screen, the newest
/// answers a model may tidy, and the one whose questions are still open. `off` draws every word as
/// written, which is what a bench and a check build.
public struct CleanReading: Sendable {
    public let chat: String?
    public let surface: CleanSurface
    public let eligible: Set<String>
    public let open: String?
    public let isOn: Bool
    /// The chat is one this computer only watches, whose words no model elsewhere reads.
    public let staysHere: Bool
    /// The status lines folded under newer ones, and what opens each run from its newest.
    public let updates: CleanUpdates
    /// Older answers whose questions the open one asks again, which draw no questions row.
    public let superseded: Set<String>

    public static let off = CleanReading(
        chat: nil, surface: .regular, eligible: [], open: nil, isOn: false, staysHere: false, updates: .none,
        superseded: [])

    /// - Parameter workIsHeld: Ironwit draws each turn's work, the words before its last step among
    ///   it (`CleanUpdates`).
    public static func of(
        _ messages: [ChatMessage], chat: String?, surface: CleanSurface, turnOpen: Bool, staysHere: Bool = false,
        workIsHeld: Bool = false, scans: TranscriptScans? = nil
    ) -> CleanReading {
        let open = turnOpen ? nil : CleanTranscript.newestAnswer(messages)
        return CleanReading(
            chat: chat, surface: surface, eligible: CleanTranscript.eligible(messages), open: open, isOn: true,
            staysHere: staysHere,
            updates: CleanUpdates.read(
                messages, chat: chat, surface: surface, turnOpen: turnOpen, workIsHeld: workIsHeld, scans: scans),
            superseded: CleanTranscript.superseded(messages, open: open))
    }

    /// Whether a message is a status line folded under a newer one, and draws nothing.
    public func hides(_ message: ChatMessage) -> Bool { updates.hidden.contains(message.id) }

    /// What the words end on: their own bar when they were tidied, the run folded above them when
    /// they are the last words of its newest status line, or one bar that opens both.
    public func bar(under shown: CleanShown, key: String, of message: ChatMessage) -> CleanBar? {
        guard let run = updates.bars[message.id], key == CleanUpdates.lastWords(of: message) else { return shown.bar }
        return shown.bar?.folding(run) ?? run
    }

    /// The words as Clean shows them, or nil when Clean is off and they are drawn as written.
    /// `isAnswer` is whether `key` is one of `CleanTranscript.answerKeys(of:)` of its message.
    public func shown(_ text: String, key: String, isAnswer: Bool, sealed: Bool) -> CleanShown? {
        guard isOn else { return nil }
        return CleanTranscript.shown(
            text, key: key, chat: chat, surface: surface, isAnswer: isAnswer, sealed: sealed,
            eligible: eligible.contains(key), staysHere: staysHere)
    }

    /// The questions row of a tidied reply.
    public func asking(_ shown: CleanShown, key: String) -> CleanAsking? {
        guard !shown.decisions.isEmpty, !superseded.contains(key) else { return nil }
        return CleanAsking(key: key, chat: chat, decisions: shown.decisions, active: key == open)
    }

    /// The number a message's rows depend on: its reply's own Clean number, whether its questions are the
    /// open ones, whose words it is, and the run of status lines it opens. A client keys a settled message's memo on it, so a chat that a
    /// server takes over, or that is only watched again, has each reply read anew.
    public func stamp(of message: ChatMessage) -> Int {
        guard isOn else { return 0 }
        let open = open.map { $0.hasPrefix(message.id + ":") } ?? false
        let stoodDown = superseded.contains { $0.hasPrefix(message.id + ":") }
        let own = CleanState.generation(of: message) &* 8 &+ (staysHere ? 4 : 0) &+ (open ? 2 : 0) &+ (stoodDown ? 1 : 0)
        guard let run = updates.bars[message.id] else { return own }
        var hasher = Hasher()
        hasher.combine(own)
        hasher.combine(run)
        return hasher.finalize()
    }
}

/// The glyph an agent's last words end on where Clean left something out (a tidied reply, or the
/// status lines folded above the newest one), in place of a line of its own:
/// which symbol it wears, where a press on it is addressed, and what that press does. Every client
/// draws the mark from here, so a reply reads the same and toggles the same on each.
public enum CleanMark {
    public static let scheme = "tailscode-clean"

    /// Expand while the reply is tidied, compress once it is open whole.
    public static func symbol(_ bar: CleanBar) -> String { symbol(unfolded: bar.unfolded) }

    private static func symbol(unfolded: Bool) -> String {
        unfolded ? "rectangle.compress.vertical" : "rectangle.expand.vertical"
    }

    /// The mark as a character, for a toolkit whose text cannot hold a symbol image: down while the
    /// reply is tidied, up once it is open whole, the same pair a long prompt's fold line wears.
    public static func glyph(_ bar: CleanBar) -> String { bar.unfolded ? "\u{2303}" : "\u{2304}" }

    /// What the mark says to a reader who cannot see it, and as a tooltip.
    public static func spoken(_ bar: CleanBar) -> String {
        let state = bar.writing ? " · " + Localized.text("tidying…") : ""
        return "\(bar.toggleTitle): \(bar.line)\(state). \(bar.credit)"
    }

    /// Whether an address is a mark's, so a link menu never offers to open or copy one.
    public static func owns(_ address: URL) -> Bool { address.scheme == scheme }

    public static func address(_ bar: CleanBar) -> URL {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.host = "toggle"
        parts.queryItems = [
            URLQueryItem(name: "key", value: bar.key),
        ] + (bar.chat.map { [URLQueryItem(name: "chat", value: $0)] } ?? [])
            + (bar.updates.map { [URLQueryItem(name: "updates", value: $0)] } ?? [])
        return parts.url ?? URL(fileURLWithPath: "/")
    }

    private static func value(_ name: String, in address: URL) -> String? {
        guard owns(address) else { return nil }
        return URLComponents(url: address, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == name }?.value
    }

    /// Opens what a mark's address names whole, or tidies it again. False for any other address,
    /// which the caller opens as it would.
    @discardableResult
    public static func press(_ address: URL) -> Bool {
        guard let key = value("key", in: address) else { return false }
        CleanUnfold.toggle(key, updates: value("updates", in: address))
        return true
    }

    /// What a mark does besides its press, for the menu a hold or a secondary click opens on it.
    public struct Choice: Sendable, Equatable {
        public enum Act: Sendable, Equatable {
            case toggle
            /// The whole chat, one stop shorter or fuller.
            case shorter
            case fuller
        }

        public let title: String
        /// An SF Symbol, for a client whose menus carry pictures.
        public let symbol: String
        public let act: Act
    }

    /// The press first, then the stops the chat can still move to from where it is read now.
    public static func choices(_ address: URL, surface: CleanSurface) -> [Choice] {
        guard let key = value("key", in: address) else { return [] }
        let unfolded = CleanUnfold.isOpen(key, updates: value("updates", in: address))
        var choices = [
            Choice(title: CleanBar.toggleTitle(unfolded: unfolded), symbol: symbol(unfolded: unfolded), act: .toggle)
        ]
        guard let chat = value("chat", in: address) else { return choices }
        let level = CleanSetting.current.level(chat: CleanChatLevels.level(for: chat), surface: surface)
        if level.shorter() != level {
            choices.append(
                Choice(title: Localized.text("Shorter in this chat"), symbol: "text.badge.minus", act: .shorter))
        }
        if level.fuller() != level {
            choices.append(Choice(title: Localized.text("Fuller in this chat"), symbol: "text.badge.plus", act: .fuller))
        }
        return choices
    }

    /// Does what a choice says, and gives back the stop the chat landed on when it moved.
    @discardableResult
    public static func take(_ act: Choice.Act, at address: URL, surface: CleanSurface) -> CleanLevel? {
        switch act {
        case .toggle:
            press(address)
            return nil
        case .shorter, .fuller:
            return value("chat", in: address).flatMap {
                CleanChatLevels.nudge($0, by: act == .shorter ? 1 : -1, surface: surface)
            }
        }
    }
}
