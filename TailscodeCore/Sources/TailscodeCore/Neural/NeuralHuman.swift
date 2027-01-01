import CodingAgentKit
import Foundation

/// What a step did, as a sentence a person reads: "Read film.sh", "Searched for compaction",
/// "Built the project", "Ran the build again". The raw tool and argument stay beside it as the
/// secondary line. The words come from the call's kind, its name and its arguments and nothing
/// else. A command says what its agent wrote beside it ("Check the released tags"); one with
/// nothing beside it is classified by the program in it that tells the most, never guessed at
/// past that; and one waiting for a person's yes is always read from the command itself.
public enum NeuralHuman {
    /// What kind of command a shell step ran.
    public enum CommandClass: Sendable, Equatable {
        case build
        case test
        case lint
        case gitStatus
        case gitDiff
        case gitCommit
        case gitPush
        /// Another git subcommand, by name.
        case gitOther(String)
        /// An install, of a package when exactly one was named.
        case install(String?)
        /// A search of files, for what it looked for when that can be said.
        case search(String?)
        /// Files read or listed, by the names of the ones it read. No names is a folder looked
        /// around in, or files only the shell knows the names of.
        case look([String])
        case fetch
        /// ffmpeg and ffprobe, by program.
        case media(String)
        /// A script run by path or through an interpreter, by file name.
        case script(String)
        /// A file a command wrote whole (`cat > a.sh <<EOF`) or changed in place, by name.
        case write(String)
        case edit(String)
        case other(String)
        /// A command with no program in it.
        case none

        /// How much it tells of what a command line is about: a check, a commit or an install
        /// over a script or a file it wrote, those over any other program, that over looking
        /// around, and all of them over the folder it made and the line it printed on the way.
        var weight: Int {
            switch self {
            case .build, .test, .lint, .gitCommit, .gitPush, .install: return 6
            case .script, .media, .write, .edit: return 5
            case .search, .look, .fetch, .gitStatus, .gitDiff: return 3
            case .gitOther(let sub):
                switch sub.lowercased() {
                case "log", "blame", "shortlog", "reflog", "describe", "ls-files", "grep": return 3
                case "add", "fetch", "rev-parse", "rev-list", "remote", "branch", "config": return 2
                default: return 4
                }
            case .other(let program):
                switch program.lowercased() {
                case "echo", "printf", "sleep", "date", "clear": return 1
                case "mkdir", "touch", "chmod", "rm", "cp", "mv", "ln", "seq", "kill", "pkill", "killall",
                    "pgrep", "ps", "which", "type", "command":
                    return 2
                default: return 4
                }
            case .none: return 0
            }
        }

        /// Whether it is a check a result reports: a build, the tests, a linter.
        public var checkKind: CheckKind? {
            switch self {
            case .build: return .build
            case .test: return .test
            case .lint: return .lint
            default: return nil
            }
        }
    }

    public enum CheckKind: Sendable, Equatable, CaseIterable {
        case build
        case test
        case lint

        /// "Built the project", "Ran the tests", "Ran the linter".
        public var title: String {
            switch self {
            case .build: return NeuralReading.humanBuilt
            case .test: return NeuralReading.humanTests
            case .lint: return NeuralReading.humanLint
            }
        }

        /// "Ran the build again" and its siblings.
        public var againTitle: String {
            switch self {
            case .build: return Localized.text("Ran the build again")
            case .test: return Localized.text("Ran the tests again")
            case .lint: return Localized.text("Ran the linter again")
            }
        }
    }

    /// A step's sentence, the raw tool name and the raw argument kept beside it.
    public struct Title: Sendable, Equatable {
        public let text: String
        /// The tool's own name: "Bash", "Read".
        public let raw: String
        /// The command, path or pattern as the agent wrote it; nil for a step with none.
        public let secondary: String?
    }

    // MARK: Titles

    /// The sentence for step `index` of `steps`: a command that follows a failed run of itself
    /// reads as a retry.
    public static func title(at index: Int, in steps: [NeuralStep]) -> Title {
        let step = steps[index]
        return Title(
            text: sentence(for: step, retry: isRetry(at: index, in: steps)),
            raw: NeuralReading.title(of: step), secondary: step.detail.isEmpty ? nil : step.detail)
    }

    /// Every step's sentence in one pass: O(steps), where `title(at:in:)` looks back each time.
    public static func titles(for steps: [NeuralStep]) -> [Title] {
        zip(steps, sentences(for: steps) { _ in nil }).map { step, text in
            Title(
                text: text, raw: NeuralReading.title(of: step),
                secondary: step.detail.isEmpty ? nil : step.detail)
        }
    }

    /// Every step's sentence, where `kept` answers for the steps whose sentence is already known:
    /// reading what a command did is most of what a list of steps costs, and a turn that grew by
    /// one step says nothing new about the ones before it.
    static func sentences(for steps: [NeuralStep], kept: (Int) -> String?) -> [String] {
        var failed = Set<NeuralTie>()
        return steps.enumerated().map { index, step in
            var retry = false
            if step.tieIsCommand, let tie = step.tie {
                retry = !failed.isEmpty && failed.contains(tie)
                if step.status == .failed { failed.insert(tie) }
            }
            return kept(index) ?? sentence(for: step, retry: retry)
        }
    }

    /// The sentence for a step on its own, with no way to tell a retry.
    public static func title(for step: NeuralStep) -> String {
        sentence(for: step, retry: false)
    }

    /// Whether a sentence already says an argument: "Asking an agent: Watch the cut and confirm\u{2026}"
    /// beside "Watch the cut and confirm the first tap lands on the riff" is the same words twice
    /// on one line, and so is "Used the frames-cli skill" beside `frames-cli`. The sentence says
    /// it when it holds the argument's whole first line as words of its own, or the first two
    /// dozen characters of a longer one, which is what a sentence that was cut to fit still has.
    public static func says(_ sentence: String, argument: String) -> Bool {
        let wanted = NeuralReadoutText.oneLine(NeuralReadoutText.firstLine(argument), limit: 160)
            .lowercased()
        let length = wanted.count
        guard length >= 2 else { return false }
        let said = sentence.lowercased()
        let needle = Array((length > 24 ? wanted.prefix(24) : wanted[...]).utf8)
        var from = said.utf8.startIndex
        while let start = NeuralReadoutText.firstIndex(of: needle, in: said, from: from) {
            if length > 24 { return true }
            let end = said.utf8.index(start, offsetBy: needle.count)
            let before = start == said.startIndex ? nil : said[said.index(before: start)]
            let after = end == said.endIndex ? nil : said[end]
            if !(before?.isLetter ?? false), !(before?.isNumber ?? false), !(after?.isLetter ?? false),
                !(after?.isNumber ?? false)
            {
                return true
            }
            from = said.utf8.index(after: start)
        }
        return false
    }

    /// Whether an earlier step ran this very command and failed.
    public static func isRetry(at index: Int, in steps: [NeuralStep]) -> Bool {
        let step = steps[index]
        guard step.tieIsCommand, let key = step.tieKey else { return false }
        return steps[..<index].contains { $0.tieIsCommand && $0.tieKey == key && $0.status == .failed }
    }

    static func sentence(for step: NeuralStep, retry: Bool) -> String {
        if NeuralReading.isThought(step) || NeuralReading.isNote(step) {
            return NeuralReading.title(of: step)
        }
        if holdsTheTurn(step) { return presentSentence(for: step, retry: retry) }
        let call = step.call?.call
        switch kind(of: step) {
        case .shell:
            let own = described(step)
            if !retry, let own { return own }
            let cls = classify(field(call, ["command"]) ?? step.detail)
            if let own, cls.checkKind == nil { return Localized.text("%@ again", own) }
            return retry ? againTitle(cls) : title(of: cls)
        case .fileRead:
            return named(NeuralReading.humanRead, fallback: NeuralReading.humanReadFile, step: step)
        case .fileEdit:
            guard let name = fileName(of: step) else { return NeuralReading.humanEditFile }
            if let tally = NeuralReading.tally(step.added ?? 0, step.removed ?? 0) {
                return Localized.text("Edited %1$@ (%2$@)", name, tally)
            }
            return Localized.text("Edited %@", name)
        case .fileWrite:
            return named(NeuralReading.humanWrote, fallback: NeuralReading.humanWroteFile, step: step)
        case .fileSearch:
            if let pattern = field(call, ["pattern", "query"]) ?? patternFallback(step) {
                return Localized.text("Searched for %@", clip(searched(pattern)))
            }
            if let path = field(call, ["path"]) {
                return Localized.text("Listed %@", NeuralReadoutText.split(path: path).file)
            }
            return NeuralReading.humanSearchFiles
        case .webSearch:
            guard let query = field(call, ["query"]) ?? nonEmpty(step.detail) else {
                return NeuralReading.humanSearchWeb
            }
            return Localized.text("Searched the web for %@", clip(query))
        case .webFetch:
            guard let url = field(call, ["url"]) ?? nonEmpty(step.detail) else {
                return NeuralReading.humanFetchPage
            }
            return Localized.text("Fetched %@", URL(string: url)?.host ?? clip(url))
        case .subagent:
            let words = field(call, ["description", "prompt"]) ?? nonEmpty(step.detail)
            guard let words else { return Localized.text("Asked an agent") }
            return Localized.text("Asked an agent: %@", clip(NeuralReadoutText.firstLine(words)))
        case .workflow:
            guard let name = workflowName(call) ?? nonEmpty(step.detail) else {
                return Localized.text("Ran a workflow")
            }
            return Localized.text("Ran the %@ workflow", clip(name))
        case .skill:
            guard let name = field(call, ["skill"]) ?? nonEmpty(step.detail) else {
                return Localized.text("Used a skill")
            }
            return Localized.text("Used the %@ skill", clip(name))
        case .taskTracking:
            return TaskBoard.isBoardCall(call?.name ?? step.title)
                ? Localized.text("Updated its plan") : Localized.text("Looked at its plan")
        case .question:
            return Localized.text("Asked you a question")
        case .other:
            return described(step) ?? Localized.text("Used %@", NeuralReading.title(of: step))
        }
    }

    /// What the step in flight is doing, as a person says it while it happens: "Running the tests".
    /// A thought or a note keeps its own words, and a command that follows a failed run of itself
    /// reads "again".
    public static func presentTitle(at index: Int, in steps: [NeuralStep]) -> String {
        presentSentence(for: steps[index], retry: isRetry(at: index, in: steps))
    }

    /// The present-tense sentence for a step on its own.
    public static func presentTitle(for step: NeuralStep) -> String {
        presentSentence(for: step, retry: false)
    }

    static func presentSentence(for step: NeuralStep, retry: Bool) -> String {
        if NeuralReading.isThought(step) || NeuralReading.isNote(step) {
            return NeuralReading.title(of: step)
        }
        let call = step.call?.call
        switch kind(of: step) {
        case .shell:
            let title = described(step) ?? presentTitle(of: classify(field(call, ["command"]) ?? step.detail))
            return retry ? Localized.text("%@ again", title) : title
        case .fileRead:
            return named(
                { Localized.text("Reading %@", $0) }, fallback: Localized.text("Reading a file"),
                step: step)
        case .fileEdit:
            return named(
                { Localized.text("Editing %@", $0) }, fallback: Localized.text("Editing a file"),
                step: step)
        case .fileWrite:
            return named(
                { Localized.text("Writing %@", $0) }, fallback: Localized.text("Writing a file"),
                step: step)
        case .fileSearch:
            if let pattern = field(call, ["pattern", "query"]) ?? patternFallback(step) {
                return Localized.text("Searching for %@", clip(searched(pattern)))
            }
            if let path = field(call, ["path"]) {
                return Localized.text("Listing %@", NeuralReadoutText.split(path: path).file)
            }
            return Localized.text("Searching the files")
        case .webSearch:
            guard let query = field(call, ["query"]) ?? nonEmpty(step.detail) else {
                return Localized.text("Searching the web")
            }
            return Localized.text("Searching the web for %@", clip(query))
        case .webFetch:
            guard let url = field(call, ["url"]) ?? nonEmpty(step.detail) else {
                return Localized.text("Fetching a page")
            }
            return Localized.text("Fetching %@", URL(string: url)?.host ?? clip(url))
        case .subagent:
            let words = field(call, ["description", "prompt"]) ?? nonEmpty(step.detail)
            guard let words else { return Localized.text("Asking an agent") }
            return Localized.text("Asking an agent: %@", clip(NeuralReadoutText.firstLine(words)))
        case .workflow:
            guard let name = workflowName(call) ?? nonEmpty(step.detail) else {
                return Localized.text("Running a workflow")
            }
            return Localized.text("Running the %@ workflow", clip(name))
        case .skill:
            guard let name = field(call, ["skill"]) ?? nonEmpty(step.detail) else {
                return Localized.text("Using a skill")
            }
            return Localized.text("Using the %@ skill", clip(name))
        case .taskTracking:
            return TaskBoard.isBoardCall(call?.name ?? step.title)
                ? Localized.text("Updating its plan") : Localized.text("Looking at its plan")
        case .question:
            return Localized.text("Asking you a question")
        case .other:
            return call.flatMap(PeerCallWords.reading) ?? described(step)
                ?? Localized.text("Using %@", NeuralReading.title(of: step))
        }
    }

    /// A command class in the present tense.
    public static func presentTitle(of cls: CommandClass) -> String {
        switch cls {
        case .build: return Localized.text("Building the project")
        case .test: return Localized.text("Running the tests")
        case .lint: return Localized.text("Running the linter")
        case .gitStatus: return Localized.text("Checking git status")
        case .gitDiff: return Localized.text("Looking at the diff")
        case .gitCommit: return Localized.text("Committing")
        case .gitPush: return Localized.text("Pushing")
        case .gitOther(let sub):
            return ShellReading.phrase(git: sub, .running) ?? Localized.text("Running git %@", sub)
        case .install(let package):
            return package.map { Localized.text("Installing %@", $0) } ?? Localized.text("Installing")
        case .search(let words):
            return words.map { Localized.text("Searching for %@", $0) } ?? Localized.text("Searching the files")
        case .look(let names):
            return names.count == 1
                ? Localized.text("Reading %@", names[0]) : Localized.text("Looking at files")
        case .fetch: return Localized.text("Fetching a page")
        case .write(let name): return Localized.text("Writing %@", name)
        case .edit(let name): return Localized.text("Editing %@", name)
        case .other(let program):
            return ShellReading.phrase(program: program, .running) ?? Localized.text("Running %@", program)
        case .media(let program), .script(let program):
            return Localized.text("Running %@", program)
        case .none: return Localized.text("Running a command")
        }
    }

    private static func kind(of step: NeuralStep) -> ToolCallSummary.Kind {
        if let call = step.call?.call { return call.cachedKind }
        return ToolKindMemo.kind(ofToolNamed: step.title)
    }

    private static func field(_ call: ToolCall?, _ keys: [String]) -> String? {
        guard let input = call?.input else { return nil }
        for key in keys {
            if let value = input[key]?.stringValue, !value.isEmpty { return value }
        }
        return nil
    }

    private static func nonEmpty(_ text: String) -> String? { text.isEmpty ? nil : text }

    /// Whether a step is work handed to agents that is still going: a workflow or an agent the
    /// harness waits on can run for half an hour, and a past-tense sentence for it reads as done
    /// the whole time, so it is said in the present until it ends.
    private static func holdsTheTurn(_ step: NeuralStep) -> Bool {
        guard step.status == .running else { return false }
        switch kind(of: step) {
        case .workflow, .subagent: return true
        default: return false
        }
    }

    /// A workflow's name as its call gives it (`WorkflowMeta.name(of:)`).
    private static func workflowName(_ call: ToolCall?) -> String? {
        call.flatMap(WorkflowMeta.name(of:))
    }

    /// The longest words of its own a step says in its title.
    static let describedLimit = 90

    /// What the agent wrote beside a call to say what it is for: "Check the released tags". Nil
    /// when it wrote nothing, when what it wrote is a document rather than a line, for another
    /// service's tool, whose `description` is something it is being given, and while the call
    /// waits for a person's yes, who is shown what it does and never what it says of itself.
    private static func described(_ step: NeuralStep) -> String? {
        guard step.status != .waitingApproval, let call = step.call?.call, !call.name.contains("__"),
            let raw = field(call, ["description"]), raw.utf8.count <= 400
        else { return nil }
        var line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.contains(where: \.isNewline), line.contains(where: \.isLetter) else { return nil }
        while line.hasSuffix(".") { line.removeLast() }
        guard let first = line.first else { return nil }
        if first.isLowercase, !line.prefix(while: { !$0.isWhitespace }).dropFirst().contains(where: \.isUppercase) {
            line = first.uppercased() + line.dropFirst()
        }
        return NeuralReadoutText.capped(NeuralReadoutText.oneLine(line, limit: 400), limit: describedLimit).text
    }

    /// A search's words, without the prefix a search for a tool by name is written with.
    private static func searched(_ pattern: String) -> String {
        pattern.hasPrefix("select:") ? String(pattern.dropFirst(7)) : pattern
    }

    private static func patternFallback(_ step: NeuralStep) -> String? {
        guard step.call == nil, !step.detail.isEmpty else { return nil }
        return step.detail.split(separator: " ", maxSplits: 1).first.map(String.init)
    }

    private static func fileName(of step: NeuralStep) -> String? {
        let path =
            field(
                step.call?.call, ["file_path", "filePath", "path", "notebook_path"])
            ?? step.tieKey ?? nonEmpty(step.detail)
        guard let path else { return nil }
        let name = NeuralReadoutText.split(path: path).file
        return name.isEmpty ? nil : name
    }

    private static func named(_ make: (String) -> String, fallback: String, step: NeuralStep) -> String {
        fileName(of: step).map(make) ?? fallback
    }

    static func clip(_ text: String) -> String {
        let one = NeuralReadoutText.oneLine(text, limit: 120)
        return NeuralReadoutText.capped(one, limit: 48).text
    }
}

extension NeuralReading {
    public static var humanBuilt: String { Localized.text("Built the project") }
    public static var humanTests: String { Localized.text("Ran the tests") }
    public static var humanLint: String { Localized.text("Ran the linter") }
    public static var humanSearchFiles: String { Localized.text("Searched the files") }
    public static var humanFetchPage: String { Localized.text("Fetched a page") }
    public static var humanSearchWeb: String { Localized.text("Searched the web") }
    public static var humanReadFile: String { Localized.text("Read a file") }
    public static var humanEditFile: String { Localized.text("Edited a file") }
    public static var humanWroteFile: String { Localized.text("Wrote a file") }

    static func humanRead(_ name: String) -> String { Localized.text("Read %@", name) }
    static func humanWrote(_ name: String) -> String { Localized.text("Wrote %@", name) }

    /// A step's plain sentence: "Built the project". The tool's own name is `title(of:)`.
    public static func humanTitle(of step: NeuralStep) -> String { NeuralHuman.title(for: step) }
}
