import CodingAgentKit
import Foundation

/// What an answer says the agent did, held against what the turn shows it doing. "The tests pass",
/// "committed and pushed", "installed 1.4.0": each is a claim of a kind a command proves, and the
/// turn's own steps either hold that command's run, show its last run failing, or hold nothing of
/// the kind. Rules only, offline and the same on every client; nothing is asked of a model, so a
/// receipt is never a guess about a guess.
///
/// It would rather miss a claim than invent one: a sentence that is a plan, a condition, a
/// question or a denial ("I'll push once the tests pass", "nothing was installed") claims nothing,
/// and a word that only describes ("the installed binary") is not a claim either.
public enum NeuralReceipts {
    public enum Kind: Sendable, Equatable, CaseIterable {
        case tests
        case build
        case lint
        case commit
        case push
        case install
        case deploy
        case release

        /// "Tests pass", "Pushed": the claim in the reader's words.
        public var word: String {
            switch self {
            case .tests: return Localized.text("Tests pass")
            case .build: return Localized.text("It builds")
            case .lint: return Localized.text("Lint is clean")
            case .commit: return Localized.text("Committed")
            case .push: return Localized.text("Pushed")
            case .install: return Localized.text("Installed")
            case .deploy: return Localized.text("Deployed")
            case .release: return Localized.text("Released")
            }
        }

        /// What the turn would have to hold to back it: "a test run", "a push".
        var wanted: String {
            switch self {
            case .tests: return Localized.text("a test run")
            case .build: return Localized.text("a build")
            case .lint: return Localized.text("a lint run")
            case .commit: return Localized.text("a commit")
            case .push: return Localized.text("a push")
            case .install: return Localized.text("an install")
            case .deploy: return Localized.text("a deploy")
            case .release: return Localized.text("a tag or a release")
            }
        }
    }

    public enum Standing: Sendable, Equatable {
        /// The turn ran the command, and its last run ended well.
        case backed
        /// The turn ran the command, and its last run failed.
        case contradicted
        /// No command of the kind ran in the turn, but an agent it asked did work it cannot see.
        case delegated
        /// No command of the kind ran in the turn.
        case unbacked

        /// Whether the reader should look: the claim stands on nothing, or on a failure.
        public var isDoubtful: Bool { self == .contradicted || self == .unbacked }

        public var tone: NeuralTone {
            switch self {
            case .backed, .delegated: return .quiet
            case .contradicted, .unbacked: return .attention
            }
        }

        /// "Backed", "Contradicted", "Left to an agent", "Not shown".
        public var word: String {
            switch self {
            case .backed: return Localized.text("Backed")
            case .contradicted: return Localized.text("Contradicted")
            case .delegated: return Localized.text("Left to an agent")
            case .unbacked: return Localized.text("Not shown")
            }
        }
    }

    /// One claim and the step that stands behind it, or the absence of one.
    public struct Claim: Sendable, Equatable, Identifiable {
        public let kind: Kind
        /// The answer's own sentence that made it, on one line.
        public let quote: String
        public let standing: Standing
        /// The step that backs, contradicts or was handed it; nil for an unbacked claim.
        public let stepID: String?
        /// One-based, the step's.
        public let number: Int?
        /// The command as the agent ran it, on one line.
        public let command: String?
        /// The run's last line of output, or the line that names its error.
        public let evidence: String?
        /// The run is in an earlier turn of the conversation, not this one.
        public var inEarlierTurn = false

        public var id: String { "claim:\(kind)" }

        /// What a row shows of it: the command that backs or fails it, or the answer's own words
        /// where nothing ran.
        public var shown: String { command ?? quote }

        /// The standing in a word or two beside the step's number: "Backed", "Last run failed",
        /// "Backed earlier", "Not shown".
        public var verdictWords: String {
            switch (standing, inEarlierTurn) {
            case (.backed, true): return Localized.text("Backed earlier")
            case (.contradicted, true): return Localized.text("Failed earlier")
            case (.contradicted, false): return Localized.text("Last run failed")
            default: return standing.word
            }
        }

        /// "Backed by step 14", "Its last run, step 9, failed", "Nothing in this turn shows a push".
        public var reason: String {
            if inEarlierTurn {
                return standing == .contradicted
                    ? Localized.text("Its last run, in an earlier turn, failed") : Localized.text("Backed by an earlier turn")
            }
            switch standing {
            case .backed:
                return number.map { Localized.text("Backed by step %lld", $0) } ?? standing.word
            case .contradicted:
                return number.map { Localized.text("Its last run, step %lld, failed", $0) } ?? standing.word
            case .delegated:
                return number.map { Localized.text("Step %lld handed it to an agent", $0) } ?? standing.word
            case .unbacked:
                return Localized.text("Nothing in this turn shows %@", kind.wanted)
            }
        }
    }

    /// Every claim of a turn's answer, one per kind, in the order the answer makes them.
    public struct Reading: Sendable, Equatable {
        public let claims: [Claim]

        public var backed: Int { claims.filter { $0.standing == .backed }.count }
        public var doubtful: Int { claims.filter { $0.standing.isDoubtful }.count }
        public var contradicted: Int { claims.filter { $0.standing == .contradicted }.count }
        public var isEmpty: Bool { claims.isEmpty }

        /// "3 claims · 2 backed · 1 not shown": the whole tally; nil without a claim.
        public var tally: String? {
            guard !claims.isEmpty else { return nil }
            var parts = [
                claims.count == 1 ? Localized.text("1 claim") : Localized.text("%lld claims", claims.count)
            ]
            if backed > 0 { parts.append(Localized.text("%lld backed", backed)) }
            let delegated = claims.filter { $0.standing == .delegated }.count
            if delegated > 0 { parts.append(Localized.text("%lld left to an agent", delegated)) }
            if contradicted > 0 { parts.append(Localized.text("%lld contradicted", contradicted)) }
            let unbacked = claims.filter { $0.standing == .unbacked }.count
            if unbacked > 0 { parts.append(Localized.text("%lld not shown", unbacked)) }
            return parts.dropFirst().reduce(parts[0]) { Localized.text("%1$@ · %2$@", $0, $1) }
        }

        /// The card's clause, only when something needs a look: "1 claim contradicted",
        /// "2 claims not shown"; nil when every claim stands.
        public var doubtWords: String? {
            guard doubtful > 0 else { return nil }
            if contradicted > 0 {
                return contradicted == 1
                    ? Localized.text("1 claim contradicted") : Localized.text("%lld claims contradicted", contradicted)
            }
            return doubtful == 1 ? Localized.text("1 claim not shown") : Localized.text("%lld claims not shown", doubtful)
        }
    }

    /// The last run of each kind in the conversation before a turn: what backs an answer that
    /// reports work an earlier turn did (a turn woken by work coming back, or by the server, says
    /// what the whole task came to).
    public struct Ledger: Sendable, Hashable {
        public struct Run: Sendable, Hashable {
            public let command: String
            public let ok: Bool
            public let evidence: String?
        }

        public let runs: [Kind: Run]

        public static let empty = Ledger(runs: [:])
    }

    /// The ledger of the messages before turn `turnID`, read once per turn: the history before a
    /// turn does not change, so it is kept by the turn's id. It is laid together from what each
    /// message ran (`runs(of:)`), read once per settled message, so the turns of a long
    /// conversation cost one pass over its shell runs between them, never one pass from the start
    /// each.
    public static func ledger(before turnID: String, in messages: [ChatMessage]) -> Ledger {
        if let held = ledgers.held(turnID) { return held }
        guard let end = messages.firstIndex(where: { $0.id == turnID }) else {
            return Ledger(runs: messages.reduce(into: [:]) { $0.merge(runs(of: $1)) { _, newer in newer } })
        }
        var start = 0
        var runs: [Kind: Ledger.Run] = [:]
        for index in stride(from: end - 1, through: 0, by: -1) {
            if let earlier = ledgers.held(messages[index].id) {
                start = index
                runs = earlier.runs
                break
            }
        }
        for message in messages[start..<end] {
            runs.merge(Self.runs(of: message)) { _, newer in newer }
        }
        let ledger = Ledger(runs: runs)
        ledgers.hold(ledger, for: turnID)
        return ledger
    }

    /// The last shell run of each kind in one message, kept by its id once the message has
    /// settled. Only a winner's command is trimmed and its output read for evidence.
    private static func runs(of message: ChatMessage) -> [Kind: Ledger.Run] {
        var finished: [ToolCall] = []
        for part in message.parts {
            guard case .tool(let call) = part.kind, call.cachedKind == .shell,
                call.status == .completed || call.status == .error
            else { continue }
            finished.append(call)
        }
        var hasher = Hasher()
        hasher.combine(message.parts.count)
        hasher.combine(finished.count)
        hasher.combine(finished.last?.id)
        let stamp = hasher.finalize()
        let settled = !message.isStreaming
        if settled, let held = ledgers.runs(of: message.id, stamp: stamp) { return held }
        var winners: [Kind: ToolCall] = [:]
        for call in finished {
            for kind in kinds(of: command(of: call)) { winners[kind] = call }
        }
        var made: [String: Ledger.Run] = [:]
        let runs = winners.mapValues { call in
            if let run = made[call.id] { return run }
            let run = Ledger.Run(
                command: NeuralReadoutText.oneLine(command(of: call), limit: 160), ok: call.status == .completed,
                evidence: call.output.flatMap { lastLine(of: $0) })
            made[call.id] = run
            return run
        }
        if settled { ledgers.hold(runs, of: message.id, stamp: stamp) }
        return runs
    }

    private static func command(of call: ToolCall) -> String {
        call.input?["command"]?.stringValue ?? call.input?["cmd"]?.stringValue ?? ""
    }

    private static let ledgers = LedgerCache()

    final class LedgerCache: @unchecked Sendable {
        private let lock = NSLock()
        private var held: [String: Ledger] = [:]

        func held(_ turnID: String) -> Ledger? {
            lock.lock()
            defer { lock.unlock() }
            return held[turnID]
        }

        func hold(_ ledger: Ledger, for turnID: String) {
            lock.lock()
            defer { lock.unlock() }
            if held.count >= 512 { held.removeAll(keepingCapacity: true) }
            held[turnID] = ledger
        }

        private var messageRuns: [String: (stamp: Int, runs: [Kind: Ledger.Run])] = [:]

        func runs(of messageID: String, stamp: Int) -> [Kind: Ledger.Run]? {
            lock.lock()
            defer { lock.unlock() }
            guard let held = messageRuns[messageID], held.stamp == stamp else { return nil }
            return held.runs
        }

        func hold(_ runs: [Kind: Ledger.Run], of messageID: String, stamp: Int) {
            lock.lock()
            defer { lock.unlock() }
            if messageRuns.count >= 8192 { messageRuns.removeAll(keepingCapacity: true) }
            messageRuns[messageID] = (stamp, runs)
        }
    }

    /// Reads `answer` against `steps`, and against `earlier` for a kind this turn did not run:
    /// O(answer + steps). A turn still running claims nothing yet.
    public static func read(answer: String, steps: [NeuralStep], earlier: Ledger = .empty) -> Reading {
        let said = claims(in: answer)
        guard !said.isEmpty else { return Reading(claims: []) }
        let runs = shellRuns(steps)
        let handed = steps.indices.filter { index in
            guard steps[index].status == .ok, let kind = steps[index].call?.call.cachedKind else { return false }
            return kind == .subagent || kind == .workflow
        }
        let made = said.map { kind, quote -> Claim in
            var relevant = runs.filter { $0.kinds.contains(kind) }
            if relevant.isEmpty, kind == .build {
                relevant = runs.filter { $0.kinds.contains(.tests) && steps[$0.index].status == .ok }
            }
            if let last = relevant.last {
                let step = steps[last.index]
                let failed = step.status == .failed
                return Claim(
                    kind: kind, quote: quote, standing: failed ? .contradicted : .backed, stepID: step.id,
                    number: last.index + 1, command: NeuralReadoutText.oneLine(last.command, limit: 160),
                    evidence: failed ? errorEvidence(step) : lastLine(of: step))
            }
            if let run = earlier.runs[kind] ?? (kind == .build ? earlier.runs[.tests].flatMap { $0.ok ? $0 : nil } : nil) {
                var claim = Claim(
                    kind: kind, quote: quote, standing: run.ok ? .backed : .contradicted, stepID: nil, number: nil,
                    command: run.command, evidence: run.evidence)
                claim.inEarlierTurn = true
                return claim
            }
            if let index = handed.last(where: { mentions(kind, steps[$0]) }) {
                return Claim(
                    kind: kind, quote: quote, standing: .delegated, stepID: steps[index].id,
                    number: index + 1, command: nil, evidence: nil)
            }
            return Claim(
                kind: kind, quote: quote, standing: .unbacked, stepID: nil, number: nil, command: nil,
                evidence: nil)
        }
        return Reading(claims: made)
    }

    // MARK: Steps

    /// Whether the work handed to an agent names the kind: a reviewer asked to read a diff did not
    /// push it, and a delegate asked to run the suite and push may have.
    static func mentions(_ kind: Kind, _ step: NeuralStep) -> Bool {
        guard let call = step.call?.call else { return false }
        var words = call.output ?? ""
        if case .object(let fields)? = call.input {
            for value in fields.values {
                if case .string(let text) = value { words += " " + text }
            }
        }
        let lowered = words.lowercased()
        return stems(of: kind).contains { lowered.contains($0) }
    }

    private static func stems(of kind: Kind) -> [String] {
        switch kind {
        case .tests: return ["test", "suite", "spec"]
        case .build: return ["build", "compile"]
        case .lint: return ["lint"]
        case .commit: return ["commit"]
        case .push: return ["push"]
        case .install: return ["install"]
        case .deploy: return ["deploy"]
        case .release: return ["release", "tag", "publish"]
        }
    }

    struct Run {
        let index: Int
        let command: String
        let kinds: Set<Kind>
    }

    /// The shell steps that ended, each with the kinds of claim its command can back.
    static func shellRuns(_ steps: [NeuralStep]) -> [Run] {
        steps.enumerated().compactMap { index, step -> Run? in
            guard step.status == .ok || step.status == .failed, let call = step.call?.call,
                call.cachedKind == .shell
            else { return nil }
            let command = call.input?["command"]?.stringValue ?? call.input?["cmd"]?.stringValue ?? step.detail
            let kinds = kinds(of: command)
            return kinds.isEmpty ? nil : Run(index: index, command: command, kinds: kinds)
        }
    }

    /// The kinds of claim a command line can back.
    static func kinds(of command: String) -> Set<Kind> {
        var out = Set<Kind>()
        for (cls, words) in NeuralHuman.everyClass(of: command) {
            let lowered = words.map { $0.lowercased() }
            let program = lowered.first.map { $0.split(separator: "/").last.map(String.init) ?? $0 } ?? ""
            switch cls {
            case .test: out.insert(.tests)
            case .build: out.insert(.build)
            case .lint: out.insert(.lint)
            case .gitCommit: out.insert(.commit)
            case .gitPush:
                out.insert(.push)
                if lowered.contains("--tags") || lowered.contains(where: { $0.hasPrefix("refs/tags/") })
                    || lowered.dropFirst(2).contains(where: isVersion)
                {
                    out.insert(.release)
                }
            case .install: out.insert(.install)
            case .gitOther(let sub):
                if sub.lowercased() == "tag" { out.insert(.release) }
            case .script(let name):
                let name = name.lowercased()
                if name.contains("selftest") || name.contains("test") { out.insert(.tests) }
                if name.contains("build") { out.insert(.build) }
                if name.contains("lint") { out.insert(.lint) }
                if name.contains("install") { out.insert(.install) }
                if name.contains("deploy") { out.insert(.deploy) }
                if name.contains("release") || name.contains("publish") { out.insert(.release) }
                if lowered.contains(where: { $0 == "--selftest" || $0 == "selftest" }) { out.insert(.tests) }
            default:
                break
            }
            let rest = lowered.dropFirst()
            if rest.contains("--selftest") || rest.contains("selftest") { out.insert(.tests) }
            if rest.contains("deploy") || program.contains("deploy") { out.insert(.deploy) }
            if rest.first == "publish" { out.insert(.release) }
            if program == "gh", rest.first == "release", rest.dropFirst().first == "create" { out.insert(.release) }
        }
        return out
    }

    private static func lastLine(of step: NeuralStep) -> String? {
        guard let output = step.call?.call.output else { return step.outputLines.last }
        return lastLine(of: output)
    }

    static func lastLine(of output: String) -> String? {
        var end = output.endIndex
        while end > output.startIndex {
            let lineStart = output[..<end].lastIndex(of: "\n").map { output.index(after: $0) } ?? output.startIndex
            let line = output[lineStart..<end].trimmingCharacters(in: .whitespaces)
            if !line.isEmpty { return NeuralReadoutText.oneLine(line, limit: 160) }
            guard lineStart > output.startIndex else { break }
            end = output.index(before: lineStart)
        }
        return nil
    }

    private static func errorEvidence(_ step: NeuralStep) -> String? {
        let line = NeuralReadoutBuilder.errorLine(of: step)
        return line.isEmpty ? lastLine(of: step) : NeuralReadoutText.oneLine(line, limit: 160)
    }

    // MARK: Answer

    /// The kinds an answer claims, one each, with the sentence that first claims it.
    static func claims(in answer: String) -> [(Kind, String)] {
        var out: [(Kind, String)] = []
        var seen = Set<Kind>()
        for sentence in sentences(of: answer) {
            for kind in kinds(claimedBy: sentence.words) where !seen.contains(kind) {
                seen.insert(kind)
                out.append((kind, sentence.quote))
            }
        }
        return out
    }

    struct Sentence {
        let quote: String
        /// Clauses of lowercased words, split at commas, colons and semicolons.
        let words: [[String]]
    }

    /// The answer's sentences outside its code blocks, a question left out.
    static func sentences(of answer: String) -> [Sentence] {
        var out: [Sentence] = []
        var inFence = false
        for rawLine in answer.split(separator: "\n", omittingEmptySubsequences: true) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                continue
            }
            if inFence || trimmed.hasPrefix("    ") || trimmed.hasPrefix(">") { continue }
            for piece in splitSentences(withoutCode(trimmed)) {
                let quote = piece.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "__", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: " -*#•\t"))
                guard !quote.isEmpty, !quote.hasSuffix("?") else { continue }
                let clauses = quote.lowercased()
                    .replacingOccurrences(of: "\u{2019}", with: "'")
                    .split(whereSeparator: { ",;:()\u{2014}\u{2013}".contains($0) })
                    .map(words(of:))
                    .filter { !$0.isEmpty }
                guard !clauses.isEmpty else { continue }
                out.append(Sentence(quote: NeuralReadoutText.oneLine(quote, limit: 200), words: clauses))
            }
        }
        return out
    }

    private static func withoutCode(_ line: String) -> String {
        guard line.contains("`") else { return line }
        var out = ""
        var inCode = false
        for character in line {
            if character == "`" {
                if !inCode { out.append("code") }
                inCode.toggle()
            } else if !inCode {
                out.append(character)
            }
        }
        return out
    }

    private static func splitSentences(_ line: String) -> [String] {
        var out: [String] = []
        var current = ""
        let characters = Array(line)
        for (index, character) in characters.enumerated() {
            current.append(character)
            guard ".!?".contains(character) else { continue }
            let next = index + 1 < characters.count ? characters[index + 1] : " "
            guard next == " " || next == "\t" else { continue }
            out.append(current)
            current = ""
        }
        if !current.trimmingCharacters(in: .whitespaces).isEmpty { out.append(current) }
        return out
    }

    private static func words<S: StringProtocol>(of clause: S) -> [String] {
        clause.split(whereSeparator: { !($0.isLetter || $0.isNumber || $0 == "'" || $0 == "/" || $0 == ".") })
            .map { String($0).trimmingCharacters(in: CharacterSet(charactersIn: "'.")) }
            .filter { !$0.isEmpty }
    }

    /// The kinds a sentence claims. A denial silences its own clause ("committed, but not
    /// pushed"); a plan, a condition or a "nothing" silences the clauses after it too ("if the
    /// tests pass, pushed and installed"), until one turns with "but".
    static func kinds(claimedBy clauses: [[String]]) -> [Kind] {
        var out: [Kind] = []
        var silenced = false
        for clause in clauses {
            if let first = clause.first, turning.contains(first) { silenced = false }
            if clause.contains(where: isScoping) || addressed(clause) { silenced = true }
            if silenced || clause.contains(where: isDenial) { continue }
            for kind in Kind.allCases where !out.contains(kind) && claims(kind, clause) {
                out.append(kind)
            }
        }
        return out
    }

    private static let turning: Set<String> = ["but", "though", "however", "still"]

    private static let scoping: Set<String> = [
        "will", "should", "would", "could", "can", "may", "might", "must", "if", "once", "when",
        "whenever", "until", "unless", "later", "already", "earlier", "previously", "next", "plan",
        "planned", "want", "wants", "needs", "need", "going", "tomorrow", "nothing", "none", "neither",
        "nor", "todo", "pending",
    ]

    private static let denials: Set<String> = [
        "not", "never", "no", "skipped", "skip", "unable", "cannot", "failed", "fails", "failing",
        "failure", "fail", "yet", "instead", "except", "flaky", "broken",
    ]

    private static func isScoping(_ word: String) -> Bool {
        scoping.contains(word) || word.hasSuffix("'ll") || word.hasSuffix("'d")
    }

    private static func isDenial(_ word: String) -> Bool {
        denials.contains(word) || word.hasSuffix("n't")
    }

    /// A clause about what the person did or may do: "once you've pushed", "you can install".
    private static func addressed(_ clause: [String]) -> Bool {
        guard let at = clause.firstIndex(where: { $0 == "you" || $0 == "you've" || $0 == "you're" }) else {
            return false
        }
        return at == 0 || clause[at - 1] != "for"
    }

    /// Words a past-tense claim may follow: "I pushed", "committed and pushed", "is installed".
    private static let leads: Set<String> = [
        "i", "we", "it", "and", "but", "was", "were", "is", "are", "been", "be", "has", "have", "had",
        "just", "now", "then", "also", "all", "both", "everything", "successfully", "fully", "cleanly",
        "got", "done", "so", "freshly", "since", "changes", "work", "commit", "branch", "it's", "that's",
        "they're", "everything's", "i've", "we've", "fix", "fixes", "change",
    ]

    private static func claims(_ kind: Kind, _ clause: [String]) -> Bool {
        switch kind {
        case .tests:
            return clause.contains(where: testWords.contains) && clause.contains(where: passWords.contains)
        case .build:
            if clause.contains("compiles") { return true }
            if clause.contains("built") {
                return clause.contains("successfully") || clause.contains("cleanly")
            }
            return clause.contains(where: buildWords.contains) && clause.contains(where: builtWords.contains)
                && !clause.contains(where: testWords.contains)
        case .lint:
            return clause.contains(where: lintWords.contains)
                && (clause.contains(where: passWords.contains) || clause.contains("clean"))
        case .commit:
            if verb(["committed"], in: clause) { return true }
            guard let at = clause.firstIndex(where: { $0 == "commit" || $0 == "commits" }), at + 1 < clause.count
            else { return false }
            return isHash(clause[at + 1]) && verb([clause[at]], in: clause)
        case .push: return verb(["pushed", "force-pushed"], in: clause)
        case .install: return verb(["installed", "reinstalled"], in: clause)
        case .deploy: return verb(["deployed", "redeployed"], in: clause)
        case .release:
            return verb(["tagged", "released", "published"], in: clause) && clause.contains(where: isVersion)
        }
    }

    private static let testWords: Set<String> = [
        "test", "tests", "suite", "selftest", "selftests", "specs", "e2e",
    ]
    private static let passWords: Set<String> = [
        "pass", "passes", "passed", "passing", "green", "succeed", "succeeds", "succeeded", "success",
        "successfully", "clean", "cleanly", "ok",
    ]
    private static let buildWords: Set<String> = ["build", "builds", "compile", "compiled"]
    private static let builtWords: Set<String> = [
        "passes", "passed", "passing", "green", "succeeds", "succeeded", "successfully", "clean", "cleanly",
    ]
    private static let lintWords: Set<String> = [
        "lint", "linter", "linters", "swiftlint", "clippy", "eslint", "ruff", "shellcheck",
    ]

    /// Whether one of `verbs` stands as a claim: first in its clause, or after a word a claim may
    /// follow, never as an adjective ("the installed binary").
    private static func verb(_ verbs: Set<String>, in clause: [String]) -> Bool {
        for (index, word) in clause.enumerated() where verbs.contains(word) {
            if index == 0 || leads.contains(clause[index - 1]) { return true }
        }
        return false
    }

    /// "1.64.0", "v2.0.1", "0.94": a version a release is named by.
    static func isVersion(_ word: String) -> Bool {
        let digits = word.hasPrefix("v") ? word.dropFirst() : word[...]
        let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }

    private static func isHash(_ word: String) -> Bool {
        (7...40).contains(word.count) && word.allSatisfy(\.isHexDigit) && word.contains(where: \.isNumber)
    }
}

extension NeuralBrainModel {
    /// What the answer claims and what the turn shows of it; empty while the turn runs.
    public func receipts(answer: String) -> NeuralReceipts.Reading {
        guard turn.outcome != .running, !answer.isEmpty else { return NeuralReceipts.Reading(claims: []) }
        return NeuralReceipts.read(answer: answer, steps: steps, earlier: receiptsLedger)
    }

    /// Reads the answer's claims against this turn and the conversation before it (`messages`,
    /// the client's own), for the card and the account: a store calls it when a settled turn
    /// changes. A running turn is left alone and costs nothing.
    public mutating func vouch(answer: @autoclosure () -> String, messages: @autoclosure () -> [ChatMessage]) {
        guard turn.outcome != .running else {
            if !receiptsReading.isEmpty { receiptsReading = NeuralReceipts.Reading(claims: []) }
            return
        }
        let text = answer()
        guard !text.isEmpty else { return }
        receiptsLedger = NeuralReceipts.ledger(before: turn.id, in: messages())
        receiptsReading = receipts(answer: text)
    }
}
