import Foundation

/// What a command line did, read from its programs: the part of the line that tells the most, and
/// the file or the words it was about.
extension NeuralHuman {
    /// The sentence for a kind of command.
    public static func title(of cls: CommandClass) -> String {
        switch cls {
        case .build: return NeuralReading.humanBuilt
        case .test: return NeuralReading.humanTests
        case .lint: return NeuralReading.humanLint
        case .gitStatus: return Localized.text("Checked git status")
        case .gitDiff: return Localized.text("Looked at the diff")
        case .gitCommit: return Localized.text("Committed")
        case .gitPush: return Localized.text("Pushed")
        case .gitOther(let sub):
            return ShellReading.phrase(git: sub, .done) ?? Localized.text("Ran git %@", sub)
        case .install(let package):
            return package.flatMap { $0.contains(where: \.isLetter) ? Localized.text("Installed %@", $0) : nil }
                ?? Localized.text("Installed")
        case .search(let words):
            return words.map { Localized.text("Searched for %@", $0) } ?? NeuralReading.humanSearchFiles
        case .look(let names):
            guard let name = names.first else { return Localized.text("Looked at files") }
            return names.count == 1 ? NeuralReading.humanRead(name) : Localized.text("Read %lld files", names.count)
        case .fetch: return NeuralReading.humanFetchPage
        case .write(let name): return NeuralReading.humanWrote(name)
        case .edit(let name): return Localized.text("Edited %@", name)
        case .other(let program):
            return ShellReading.phrase(program: program, .done) ?? Localized.text("Ran %@", program)
        case .media(let program), .script(let program):
            return Localized.text("Ran %@", program)
        case .none: return Localized.text("Ran a command")
        }
    }

    /// The same for a command that runs again after a failed run.
    public static func againTitle(_ cls: CommandClass) -> String {
        if let check = cls.checkKind { return check.againTitle }
        return Localized.text("%@ again", title(of: cls))
    }

    /// The class of a shell command: the program in it that tells the most, past env assignments,
    /// `sudo`, `time`, `cd x &&` and the like, and past everything after a pipe. A line that prints
    /// a heading, reads two files and runs the tests ran the tests; of two that tell as much, the
    /// first is the one it is about. A command handed to another machine is read as what it does
    /// there.
    public static func classify(_ command: String) -> CommandClass {
        telling(command)?.cls ?? .none
    }

    private static func telling(_ command: String) -> (cls: CommandClass, words: [String])? {
        var best: (cls: CommandClass, words: [String])?
        var read: [String] = []
        for found in everyClass(of: command) {
            if case .look(let names) = found.cls { read += names.filter { !read.contains($0) } }
            if best.map({ found.cls.weight > $0.cls.weight }) ?? true { best = found }
        }
        if case .look? = best?.cls { best?.cls = .look(read) }
        return best
    }

    /// Every program a command line runs, each with its class and its words past the prefixes:
    /// `cd x && swift test && git push` is a test and a push, where `classify` says only the
    /// first. A command handed to `ssh` or to a shell's `-c` is read as the commands it holds.
    public static func everyClass(of command: String) -> [(cls: CommandClass, words: [String])] {
        everyClass(of: command, depth: 0)
    }

    private static func everyClass(of command: String, depth: Int) -> [(cls: CommandClass, words: [String])] {
        var out: [(cls: CommandClass, words: [String])] = []
        for head in heads(of: command) {
            let (plain, written) = redirected(head)
            let words = strippedPrefixes(plain)
            guard let first = words.first else { continue }
            let program = baseName(first)
            if program.isEmpty || skipped.contains(program) { continue }
            let arguments = Array(words.dropFirst())
            if depth < 2, let inner = carried(program: program, arguments: arguments) {
                let held = everyClass(of: inner, depth: depth + 1)
                if !held.isEmpty {
                    out.append(contentsOf: held)
                    continue
                }
            }
            if program.hasPrefix("$") {
                out.append((.none, words))
            } else if let written, ["cat", "tee"].contains(program) {
                out.append((.write(written), words))
            } else {
                out.append((classify(program: program, arguments: arguments), words))
            }
        }
        return out
    }

    /// The command another program was handed to run: the last word of `ssh host 'cmd'`, the word
    /// after a shell's `-c`.
    private static func carried(program: String, arguments: [String]) -> String? {
        switch program.lowercased() {
        case "ssh":
            guard arguments.count >= 2, let last = arguments.last, !last.hasPrefix("-") else { return nil }
            return last
        case "bash", "sh", "zsh", "dash", "fish":
            guard let at = arguments.firstIndex(of: "-c") ?? arguments.firstIndex(of: "-lc"),
                at + 1 < arguments.count
            else { return nil }
            return arguments[at + 1]
        default:
            return nil
        }
    }

    /// The program of a command that tells the most, as written: "swift", "foo.sh".
    public static func program(of command: String) -> String? {
        guard let telling = telling(command) else { return nil }
        switch telling.cls {
        case .media(let name), .script(let name), .other(let name): return name
        default: return telling.words.first.map(baseName)
        }
    }

    /// A head without its redirections, and the file it sent its words to: `cat > a.sh` wrote
    /// `a.sh`. What goes to `/dev/null` or to another stream is no file.
    private static func redirected(_ words: [String]) -> (words: [String], written: String?) {
        var kept: [String] = []
        var written: String?
        var index = 0
        while index < words.count {
            let word = words[index]
            index += 1
            guard word.utf8.contains(where: { $0 == Mark.greater || $0 == Mark.less }) else {
                kept.append(word)
                continue
            }
            let rest = word.drop { $0.isNumber || $0 == "&" }
            guard let mark = rest.first, mark == ">" || mark == "<" else {
                kept.append(word)
                continue
            }
            var target = String(rest.drop { $0 == ">" || $0 == "<" || $0 == "|" })
            if target.isEmpty, index < words.count {
                target = words[index]
                index += 1
            }
            if mark == ">", !target.hasPrefix("&"), !target.hasPrefix("/dev/") {
                let name = baseName(target)
                if !name.isEmpty, !name.contains("$") { written = name }
            }
        }
        if written == nil, kept.first == "tee" {
            written = kept.dropFirst().first { !$0.hasPrefix("-") }.map(baseName)
        }
        return (kept, written)
    }

    private static let skipped: Set<String> = [
        "cd", "pushd", "popd", "export", "set", "unset", "source", ".", "alias", "ulimit", "umask",
        "true", ":", "shopt", "trap", "false", "exit", "return", "wait", "local", "declare", "readonly",
        "typeset", "read", "shift", "break", "continue", "eval", "[", "[[", "]", "]]", "test", "for",
        "case", "select", "function", "done", "fi", "esac", "}", "let", "disown", "jobs", "hash",
    ]

    /// The words a shell's own grammar puts in front of a command: `do swift test`, `if ! make`.
    private static let grammar: Set<String> = [
        "do", "then", "else", "elif", "if", "while", "until", "!", "{", "(", "((", "&",
    ]

    private static let wrappers: Set<String> = [
        "sudo", "time", "nice", "nohup", "command", "exec", "env", "doas", "caffeinate", "stdbuf",
        "ionice", "chrt", "setsid", "xcrun",
    ]

    /// The last name of a path a command was written with, without the quotes and brackets around it.
    private static func baseName(_ word: String) -> String {
        func isWrapping(_ byte: UInt8) -> Bool {
            switch byte {
            case Mark.double, Mark.single, Mark.open, Mark.close, Mark.backtick, Mark.openBrace, Mark.closeBrace:
                return true
            default: return false
            }
        }
        var name = word.utf8.drop(while: isWrapping)
        while let last = name.last, isWrapping(last) { name.removeLast() }
        let parts = name.split(separator: Mark.slash)
        return String(Substring(parts.last ?? name))
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let equals = word.utf8.firstIndex(of: Mark.equals), equals != word.startIndex else { return false }
        return word[..<equals].allSatisfy { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
            && (word.first.map { $0.isLetter || $0 == "_" } ?? false)
    }

    /// Drops env assignments and wrapper programs (and the options they take) from the front.
    private static func strippedPrefixes(_ words: [String]) -> [String] {
        var rest = words[...]
        while let first = rest.first {
            if isAssignment(first) || grammar.contains(first) || first.hasSuffix("()") {
                rest = rest.dropFirst()
                continue
            }
            let name = baseName(first)
            guard wrappers.contains(name) else { break }
            rest = rest.dropFirst()
            while let next = rest.first, next.hasPrefix("-") || isAssignment(next) {
                rest = rest.dropFirst()
                let takesNext = name == "xcrun" ? ["--sdk", "-sdk"] : ["-u", "-n", "-g"]
                if ["sudo", "nice", "xcrun"].contains(name), takesNext.contains(next), !rest.isEmpty {
                    rest = rest.dropFirst()
                }
            }
        }
        if let first = rest.first, baseName(first) == "timeout" {
            rest = rest.dropFirst()
            while let next = rest.first, next.hasPrefix("-") {
                rest = rest.dropFirst()
                if ["-k", "-s", "--kill-after", "--signal"].contains(next), !rest.isEmpty { rest = rest.dropFirst() }
            }
            if !rest.isEmpty { rest = rest.dropFirst() }
            return strippedPrefixes(Array(rest))
        }
        return Array(rest)
    }

    /// The first command of every pipeline of a command line, as words: `a && b | c; d` has the
    /// heads `a`, `b` and `d`. Quotes keep their words whole and group operators are not read
    /// inside them, a `$( )` is one word however much it holds, and the lines a here-document
    /// feeds a command are text, never commands. It is read byte by byte: every mark of the
    /// grammar is ASCII, which no byte of a longer character can be, and a line can carry a script
    /// of thousands of lines, which a chat's first paint waited for while it was walked a
    /// grapheme at a time.
    static func heads(of command: String) -> [[String]] {
        var command = command
        return command.withUTF8 { heads(in: $0) }
    }

    private static func heads(in bytes: UnsafeBufferPointer<UInt8>) -> [[String]] {
        var out: [[String]] = []
        var words: [String] = []
        var word: [UInt8] = []
        var quote: UInt8?
        var piped = false
        var escaped = false
        var inWord = false
        var documents: [String] = []

        func endWord() {
            if inWord {
                let text = String(decoding: word, as: UTF8.self)
                if let end = documentEnd(after: words.last, word: text) { documents.append(end) }
                words.append(text)
            }
            word.removeAll(keepingCapacity: true)
            inWord = false
        }
        func endCommand(thenPiped: Bool) {
            endWord()
            if !words.isEmpty, !piped { out.append(words) }
            words = []
            piped = thenPiped
        }
        func next(_ index: Int, is byte: UInt8) -> Bool { index + 1 < bytes.count && bytes[index + 1] == byte }

        var index = 0
        while index < bytes.count {
            let c = bytes[index]
            if c == Mark.carriageReturn, next(index, is: Mark.newline) {
                index += 1
                continue
            }
            if escaped {
                escaped = false
                if c == Mark.newline {
                    if quote == nil { endWord() }
                } else {
                    word.append(c)
                    inWord = true
                }
            } else if c == Mark.dollar, quote != Mark.single, next(index, is: Mark.open) {
                let end = substitutionEnd(bytes, from: index + 1)
                word.append(contentsOf: bytes[index..<end])
                inWord = true
                index = end
                continue
            } else if let open = quote {
                if c == open {
                    quote = nil
                } else if c == Mark.backslash, open == Mark.double {
                    escaped = true
                } else {
                    word.append(c)
                }
                inWord = true
            } else {
                switch c {
                case Mark.backslash:
                    escaped = true
                case Mark.double, Mark.single:
                    quote = c
                    inWord = true
                case Mark.newline:
                    endCommand(thenPiped: false)
                    if !documents.isEmpty {
                        index = pastDocuments(documents, in: bytes, from: index + 1)
                        documents = []
                        continue
                    }
                case Mark.semicolon:
                    endCommand(thenPiped: false)
                case Mark.ampersand:
                    if next(index, is: Mark.ampersand) {
                        index += 1
                        endCommand(thenPiped: false)
                    } else if word.last == Mark.greater || (index > 0 && bytes[index - 1] == Mark.greater) {
                        word.append(c)
                        inWord = true
                    } else {
                        endCommand(thenPiped: false)
                    }
                case Mark.pipe:
                    if next(index, is: Mark.pipe) {
                        index += 1
                        endCommand(thenPiped: false)
                    } else {
                        endCommand(thenPiped: true)
                    }
                case Mark.space, Mark.tab:
                    endWord()
                case Mark.hash where !inWord:
                    while index < bytes.count, bytes[index] != Mark.newline { index += 1 }
                    continue
                default:
                    word.append(c)
                    inWord = true
                }
            }
            index += 1
        }
        endCommand(thenPiped: false)
        return out
    }

    /// The bytes a shell's grammar is written in.
    private enum Mark {
        static let tab = UInt8(ascii: "\t")
        static let newline = UInt8(ascii: "\n")
        static let carriageReturn = UInt8(ascii: "\r")
        static let space = UInt8(ascii: " ")
        static let double = UInt8(ascii: "\"")
        static let single = UInt8(ascii: "'")
        static let hash = UInt8(ascii: "#")
        static let dollar = UInt8(ascii: "$")
        static let ampersand = UInt8(ascii: "&")
        static let open = UInt8(ascii: "(")
        static let close = UInt8(ascii: ")")
        static let semicolon = UInt8(ascii: ";")
        static let greater = UInt8(ascii: ">")
        static let less = UInt8(ascii: "<")
        static let equals = UInt8(ascii: "=")
        static let slash = UInt8(ascii: "/")
        static let backtick = UInt8(ascii: "`")
        static let openBrace = UInt8(ascii: "{")
        static let closeBrace = UInt8(ascii: "}")
        static let backslash = UInt8(ascii: "\\")
        static let pipe = UInt8(ascii: "|")
    }

    /// The line that ends the here-document a word opens (`<<EOF`, `<<- EOF`), or nil. A `<<<`
    /// is a string and has no lines after it.
    private static func documentEnd(after previous: String?, word: String) -> String? {
        func end(_ text: Substring) -> String? {
            let name = text.hasPrefix("-") ? text.dropFirst() : text
            return name.isEmpty || name.hasPrefix("<") ? nil : String(name)
        }
        if previous == "<<" || previous == "<<-" { return end(word[...]) }
        guard let at = word.range(of: "<<"), word[..<at.lowerBound].allSatisfy(\.isNumber) else { return nil }
        return end(word[at.upperBound...])
    }

    /// Where the commands go on after the here-documents that begin at `start`.
    private static func pastDocuments(
        _ ends: [String], in bytes: UnsafeBufferPointer<UInt8>, from start: Int
    ) -> Int {
        var index = start
        for end in ends {
            while index < bytes.count {
                let stop = bytes[index...].firstIndex(of: Mark.newline) ?? bytes.count
                var from = index
                var to = stop
                while from < to, isBlank(bytes[from]) { from += 1 }
                while to > from, isBlank(bytes[to - 1]) { to -= 1 }
                index = min(stop + 1, bytes.count)
                if bytes[from..<to].elementsEqual(end.utf8) { break }
            }
        }
        return index
    }

    private static func isBlank(_ byte: UInt8) -> Bool {
        byte == Mark.space || byte == Mark.tab || byte == Mark.carriageReturn
    }

    /// Past the parenthesis that closes the one at `open`, or the end of a line that never does.
    private static func substitutionEnd(_ bytes: UnsafeBufferPointer<UInt8>, from open: Int) -> Int {
        var depth = 0
        var quote: UInt8?
        var index = open
        while index < bytes.count {
            let c = bytes[index]
            if c == Mark.backslash, quote != Mark.single {
                index += 1
            } else if let held = quote {
                if c == held { quote = nil }
            } else if c == Mark.single || c == Mark.double {
                quote = c
            } else if c == Mark.open {
                depth += 1
            } else if c == Mark.close {
                depth -= 1
                if depth == 0 { return index + 1 }
            }
            index += 1
        }
        return bytes.count
    }

    private static func firstArgument(_ arguments: [String]) -> String? {
        arguments.first { !$0.hasPrefix("-") }
    }

    private static let interpreters: Set<String> = [
        "bash", "sh", "zsh", "fish", "dash", "python", "python3", "python2", "node", "deno", "bun",
        "ruby", "perl", "php", "lua", "tsx", "ts-node",
    ]

    private static func classify(program: String, arguments: [String]) -> CommandClass {
        let lowered = program.lowercased()
        let first = firstArgument(arguments)?.lowercased()
        let scriptSuffixes = [".sh", ".bash", ".zsh", ".py", ".rb", ".js", ".mjs", ".ts", ".pl", ".php"]
        if scriptSuffixes.contains(where: { lowered.hasSuffix($0) }) { return .script(program) }
        switch lowered {
        case "swift":
            switch first {
            case "build": return .build
            case "test": return .test
            default: return .other(program)
            }
        case "xcodebuild":
            let all = arguments.map { $0.lowercased() }
            return all.contains("test") || all.contains("test-without-building") ? .test : .build
        case "cargo":
            switch first {
            case "build", "check", "bench": return .build
            case "test", "nextest": return .test
            case "clippy": return .lint
            case "install": return .install(arguments.dropFirst().first { !$0.hasPrefix("-") })
            default: return .other(program)
            }
        case "make", "gmake", "ninja", "cmake", "bazel":
            switch first {
            case "test", "check", "tests": return .test
            case "lint": return .lint
            case "install": return .install(nil)
            case "clean", "distclean": return .other(program)
            default: return .build
            }
        case "npx", "bunx", "uvx", "pipx-run":
            let rest = Array(arguments.drop { $0.hasPrefix("-") })
            guard let tool = rest.first else { return .other(program) }
            return classify(program: baseName(tool), arguments: Array(rest.dropFirst()))
        case "npm", "yarn", "pnpm", "bun-run":
            return packageManager(program: program, arguments: arguments)
        case "go":
            switch first {
            case "build": return .build
            case "test": return .test
            case "vet": return .lint
            case "install": return .install(arguments.dropFirst().first { !$0.hasPrefix("-") })
            default: return .other(program)
            }
        case "gradle", "gradlew", "mvn", "mvnw":
            if arguments.contains(where: { $0.lowercased().contains("test") }) { return .test }
            return .build
        case "tsc", "webpack", "vite", "esbuild", "rollup":
            return .build
        case "pytest", "py.test", "jest", "vitest", "mocha", "ctest", "rspec", "phpunit", "tox",
            "nosetests":
            return .test
        case "swiftlint", "eslint", "ruff", "flake8", "pylint", "shellcheck", "rubocop",
            "golangci-lint", "mypy", "stylelint", "swift-format", "luacheck":
            return .lint
        case "prettier":
            return .lint
        case "git":
            return git(arguments: arguments, program: program)
        case "brew", "apt", "apt-get", "dnf", "yum", "pip", "pip3", "pipx", "gem", "conda", "mamba",
            "flatpak", "snap", "pacman", "yay", "paru", "zypper", "apk", "uv":
            return installer(program: lowered, arguments: arguments) ?? .other(program)
        case "rg", "grep", "egrep", "fgrep", "ag", "ack", "find", "fd", "fdfind", "locate", "mdfind":
            return .search(["find", "fd", "fdfind", "locate", "mdfind"].contains(lowered) ? nil : sought(arguments))
        case "cat", "bat", "head", "tail", "less", "more", "nl":
            return .look(readFiles(arguments))
        case "ls", "ll", "la", "wc", "tree", "stat", "file", "du", "df", "pwd", "readlink", "realpath",
            "basename", "dirname", "awk", "jq", "yq", "diff", "cmp", "comm", "sort", "uniq", "cut",
            "strings", "xxd", "column":
            return .look([])
        case "sed":
            guard arguments.contains(where: { $0.hasPrefix("-i") || $0 == "--in-place" }) else {
                let scripted = arguments.contains("-e")
                return .look(scripted ? [] : readFiles(Array(arguments.filter { !$0.hasPrefix("-") }.dropFirst())))
            }
            let named = arguments.filter { !$0.hasPrefix("-") && !$0.isEmpty }.dropFirst()
            return named.count == 1 && !named.contains { $0.contains("$") || $0.contains("*") }
                ? .edit(baseName(named.first ?? "")) : .other(program)
        case "curl", "wget", "http", "https", "xh":
            return .fetch
        case "ffmpeg", "ffprobe", "ffplay":
            return .media(program)
        default:
            if interpreters.contains(lowered) { return interpreter(program: program, arguments: arguments) }
            return .other(program)
        }
    }

    /// The names of the files a command was given to read, none when one of them is a pattern or a
    /// variable, whose names only the shell knows. A bare number is an option's own: `head -n 20`.
    private static func readFiles(_ arguments: [String]) -> [String] {
        let given = arguments.filter { word in
            !word.hasPrefix("-") && !word.isEmpty && !word.drop { $0 == "+" }.allSatisfy(\.isNumber)
        }
        let names = given.map(baseName)
        guard !zip(given, names).contains(where: { $0.contains(where: "*?[{".contains) || $1.contains("$") || $1.isEmpty })
        else { return [] }
        return names.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// What a search looked for, in words a person reads: the pattern where it is plain text, the
    /// first of several with an ellipsis after it, nothing for one that is only punctuation to
    /// anybody but a computer.
    private static func sought(_ arguments: [String]) -> String? {
        var pattern: String?
        var index = 0
        while index < arguments.count, pattern == nil {
            let word = arguments[index]
            index += 1
            if word == "-e" || word == "--regexp" || !word.hasPrefix("-") {
                pattern = word.hasPrefix("-") ? (index < arguments.count ? arguments[index] : nil) : word
            } else if ["-A", "-B", "-C", "-m", "-g", "-t", "-T", "-f", "--type", "--glob", "-L"].contains(word) {
                index += 1
            }
        }
        guard let pattern else { return nil }
        let choices = pattern.replacingOccurrences(of: "\\|", with: "|").split(separator: "|")
        for choice in choices {
            let plain = plainWords(choice)
            guard let plain, !declarations.contains(plain) else { continue }
            return choices.count > 1 ? clip(plain) + "\u{2026}" : clip(plain)
        }
        return nil
    }

    /// The words a declaration begins with, which name nothing on their own.
    private static let declarations: Set<String> = [
        "func", "class", "struct", "enum", "case", "let", "var", "import", "def", "const", "static",
        "private", "public", "function", "extension", "type", "impl",
    ]

    /// A search pattern without the anchors and escapes around its words, nil when what is left
    /// is still a pattern.
    private static func plainWords(_ pattern: Substring) -> String? {
        var text = String(pattern)
        for (mark, plain) in [("\\b", ""), ("\\.", "."), ("\\(", ""), ("\\)", "")] {
            text = text.replacingOccurrences(of: mark, with: plain)
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: "^$()\\\"' \t"))
        guard text.count >= 3, text.contains(where: \.isLetter), !text.contains(where: "\\[]{}*+?^$()<>".contains)
        else { return nil }
        return text
    }

    private static func packageManager(program: String, arguments: [String]) -> CommandClass {
        let first = firstArgument(arguments)?.lowercased()
        switch first {
        case "test", "t", "tests": return .test
        case "build": return .build
        case "lint": return .lint
        case "install", "i", "add", "ci":
            return .install(arguments.dropFirst().first { !$0.hasPrefix("-") && $0 != first })
        case "run", "run-script":
            let script = arguments.drop { $0 != first }.dropFirst().first { !$0.hasPrefix("-") }?.lowercased() ?? ""
            if script.contains("build") { return .build }
            if script.contains("test") { return .test }
            if script.contains("lint") || script.contains("check") { return .lint }
            return .other(program)
        default:
            return .other(program)
        }
    }

    private static func git(arguments: [String], program: String) -> CommandClass {
        var index = 0
        while index < arguments.count {
            let word = arguments[index]
            if word == "-C" || word == "-c" || word == "--git-dir" || word == "--work-tree" {
                index += 2
            } else if word.hasPrefix("-") {
                index += 1
            } else {
                break
            }
        }
        guard index < arguments.count else { return .other(program) }
        let sub = arguments[index]
        switch sub.lowercased() {
        case "status": return .gitStatus
        case "diff", "show": return .gitDiff
        case "commit": return .gitCommit
        case "push": return .gitPush
        default: return .gitOther(sub)
        }
    }

    private static func installer(program: String, arguments: [String]) -> CommandClass? {
        let words = arguments.filter { !$0.hasPrefix("-") }
        let sub = words.first?.lowercased() ?? ""
        let installs: Bool
        switch program {
        case "pacman": installs = arguments.contains { $0.hasPrefix("-S") && !$0.hasPrefix("-Ss") }
        case "yay", "paru": installs = arguments.isEmpty || arguments.contains { $0.hasPrefix("-S") }
        case "uv": installs = sub == "add" || (sub == "pip" && words.dropFirst().first == "install")
        default: installs = ["install", "add", "i"].contains(sub)
        }
        guard installs else { return nil }
        let package = words.dropFirst(program == "uv" && sub == "pip" ? 2 : 1).first
        return .install(program == "pacman" ? words.first : package)
    }

    private static func interpreter(program: String, arguments: [String]) -> CommandClass {
        var index = 0
        while index < arguments.count {
            let word = arguments[index]
            if word == "-m", index + 1 < arguments.count {
                let module = arguments[index + 1].lowercased()
                if module == "pytest" { return .test }
                if module == "unittest" { return .test }
                if ["ruff", "flake8", "pylint", "mypy"].contains(module) { return .lint }
                return .other(arguments[index + 1])
            }
            if word == "-c" || word == "-e" { return .other(program) }
            if word.hasPrefix("-") {
                index += 1
                continue
            }
            let name = baseName(word)
            return name.isEmpty || name.contains("$") ? .other(program) : .script(name)
        }
        return .other(program)
    }
}
