import Foundation

/// How much of a decision can be made on words heard instead of read, which is how car mode sorts what an agent waits on.
///
/// A driver decides on a spoken sentence with a glance at most, so what an Allow can cost decides how it may be given:
/// a read, an edit or an answer is given by voice; a command that stays on the machine and can be undone is read out
/// whole and given by a press; anything that leaves the machine, destroys work or cannot be read with confidence is
/// never allowed while the car moves. Deny and wait are always free.
public enum CommandRisk: Sendable, Equatable, Comparable {
    /// Reading, searching, editing a file, answering a question.
    case light
    /// A command that stays on the machine and can be undone: a build, a test, a local commit.
    case reversible
    /// A command that leaves the machine, destroys work, raises its rights, or is too long or too strange to judge by
    /// ear.
    case irreversible

    /// How an Allow may be given for this ask while the car moves, and once it is parked.
    public enum Allowance: Sendable, Equatable {
        /// Said or pressed.
        case voice
        /// Pressed, after the whole command was read out; a spoken allow arms the press.
        case press
        /// Only deny or wait until the car is parked.
        case parked
    }

    /// The most words a command may take to say and still be judged by ear.
    public static let spokenWordLimit = 30

    public func allowance(moving: Bool) -> Allowance {
        guard moving else { return .press }
        switch self {
        case .light: return .voice
        case .reversible: return .press
        case .irreversible: return .parked
        }
    }

    public static func read(_ ask: AgentAsk) -> CommandRisk {
        switch ask.action {
        case .question, .read: return .light
        case .edit: return path(ask.object)
        case .run: return command(ask.object ?? "")
        case .use: return tool(ask.object ?? "")
        }
    }

    /// A file an agent wants to write: light inside a project, irreversible where a write reaches keys, credentials or
    /// the system.
    public static func path(_ path: String?) -> CommandRisk {
        guard let path, !path.isEmpty else { return .irreversible }
        let lowered = path.lowercased()
        let guarded = [
            "/.ssh/", "/.gnupg/", "/.aws/", "/.kube/", "/.config/gh/", "/.netrc", "/etc/", "/usr/", "/system/",
            "/library/launch", "/.zshrc", "/.bashrc", "/.profile", "/.gitconfig",
        ]
        if lowered.hasPrefix("/etc") || lowered.hasPrefix("/usr") || lowered.hasPrefix("/system") { return .irreversible }
        if guarded.contains(where: lowered.contains) { return .irreversible }
        let name = (lowered as NSString).lastPathComponent
        if name == ".env" || name.hasPrefix(".env.") || name.hasSuffix(".pem") || name.hasSuffix(".key")
            || name.contains("secret") || name.contains("credential")
        {
            return .irreversible
        }
        return .light
    }

    /// A tool that is neither a command nor a file: one from an outside server may send or change anything, so only
    /// the harness's own are allowed by a press.
    public static func tool(_ name: String) -> CommandRisk {
        let lowered = name.lowercased()
        if lowered.isEmpty || lowered.hasPrefix("mcp__") || lowered.contains("mcp_") { return .irreversible }
        return .reversible
    }

    /// A shell command, read segment by segment: the riskiest part decides.
    public static func command(_ text: String) -> CommandRisk {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .irreversible }
        if CarSpeech.words(in: CarSpeech.command(trimmed)) > spokenWordLimit { return .irreversible }
        if trimmed.contains("$(") || trimmed.contains("`") || trimmed.contains("<<") { return .irreversible }
        var worst = CommandRisk.light
        for segment in segments(of: trimmed) {
            worst = max(worst, segmentRisk(segment))
            if worst == .irreversible { break }
        }
        return max(worst, .reversible)
    }

    /// The simple commands a line is built from, split where the shell would run another. A redirection's `&` (`2>&1`,
    /// `&>`) stays in its word.
    static func segments(of text: String) -> [[String]] {
        var segments: [[String]] = []
        var words: [String] = []
        var word = ""
        var quote: Character?
        let characters = Array(text)
        func endWord() {
            if !word.isEmpty { words.append(word) }
            word = ""
        }
        func endSegment() {
            endWord()
            if !words.isEmpty { segments.append(words) }
            words = []
        }
        var index = 0
        while index < characters.count {
            let character = characters[index]
            let previous: Character? = index > 0 ? characters[index - 1] : nil
            let next: Character? = index + 1 < characters.count ? characters[index + 1] : nil
            if let open = quote {
                if character == open { quote = nil } else { word.append(character) }
            } else if character == "'" || character == "\"" {
                quote = character
            } else if character == "\\", let next {
                index += 1
                if next != "\n" { word.append(next) }
            } else if character == "&", previous == ">" || next == ">" {
                word.append(character)
            } else if character == ";" || character == "\n" || character == "|" || character == "&" {
                endSegment()
            } else if character == " " || character == "\t" {
                endWord()
            } else {
                word.append(character)
            }
            index += 1
        }
        endSegment()
        return segments
    }

    private static let raising: Set<String> = ["sudo", "doas", "su", "pkexec", "runas"]

    private static let leaving: Set<String> = [
        "ssh", "scp", "sftp", "mosh", "telnet", "ftp", "nc", "ncat", "netcat", "socat", "mail", "sendmail", "mutt",
        "osascript", "eval", "exec", "source", ".", "xargs", "env", "nohup", "kubectl", "helm", "terraform",
        "pulumi", "ansible", "ansible-playbook", "wrangler", "vercel", "netlify", "fly", "flyctl", "heroku", "firebase",
        "aws", "gcloud", "az", "doctl", "asc", "altool", "fastlane", "twine", "shutdown", "reboot", "halt",
        "poweroff", "launchctl", "systemctl", "service", "crontab", "dd", "mkfs", "diskutil", "fdisk", "parted",
        "shred", "srm", "killall", "pkill", "kill", "security", "defaults", "tccutil", "csrutil", "nvram", "iptables",
        "ufw", "chown", "passwd", "useradd", "userdel", "visudo", "open", "xdg-open",
    ]

    private static let reading: Set<String> = [
        "cat", "ls", "pwd", "echo", "head", "tail", "wc", "grep", "rg", "fd", "tree", "which", "date", "stat", "du",
        "df", "file", "diff", "sort", "uniq", "less", "more", "jq", "printf", "true", "false", "test", "uname", "whoami",
        "cut", "tr", "awk", "sed", "basename", "dirname", "realpath", "nl", "column", "type", "command",
    ]

    private static func segmentRisk(_ given: [String]) -> CommandRisk {
        var words = given
        while let first = words.first, first.contains("="), !first.hasPrefix("-") { words.removeFirst() }
        guard let head = words.first else { return .reversible }
        let program = (head as NSString).lastPathComponent.lowercased()
        let rest = Array(words.dropFirst())
        if rest.contains(where: { $0.hasPrefix(">") && $0.contains("/dev/") && !$0.contains("/dev/null") }) {
            return .irreversible
        }
        if raising.contains(program) || leaving.contains(program) { return .irreversible }
        if program.contains("deploy") || rest.contains(where: { $0.lowercased().contains("deploy") }) { return .irreversible }
        switch program {
        case "rm", "rmdir", "unlink", "truncate":
            return .irreversible
        case "find":
            return rest.contains(where: { ["-delete", "-exec", "-execdir", "-ok", "-okdir"].contains($0) })
                ? .irreversible : .light
        case "bash", "sh", "zsh", "fish", "dash", "ksh":
            return rest.isEmpty || rest.contains("-c") ? .irreversible : .reversible
        case "chmod":
            return rest.contains("-R") || rest.contains(where: { $0.hasPrefix("/") }) ? .irreversible : .reversible
        case "git":
            return git(rest)
        case "gh":
            return gh(rest)
        case "curl", "wget", "http", "https", "xh":
            return web(rest)
        case "docker", "podman":
            let verb = rest.first { !$0.hasPrefix("-") } ?? ""
            return ["push", "rm", "rmi", "prune", "system", "volume", "login", "stack", "swarm"].contains(verb)
                ? .irreversible : .reversible
        case "npm", "pnpm", "yarn", "bun", "cargo", "pip", "pip3", "gem", "pod", "dotnet", "mvn", "gradle", "swift":
            let verbs: Set<String> = ["publish", "unpublish", "deprecate", "yank", "trunk", "owner", "login", "adduser"]
            return rest.contains(where: verbs.contains) ? .irreversible : .reversible
        case "brew", "apt", "apt-get", "pacman", "yay", "paru", "dnf", "port", "snap", "flatpak":
            let verbs: Set<String> = ["uninstall", "remove", "purge", "autoremove", "-R", "-Rns", "-Rs", "-Rdd"]
            return rest.contains(where: verbs.contains) ? .irreversible : .reversible
        case "rsync":
            return rest.contains(where: { $0.contains(":") || $0.hasPrefix("--delete") }) ? .irreversible : .reversible
        case "mv", "cp", "ln", "install", "tee":
            return rest.contains(where: touchesSystem) ? .irreversible : .reversible
        default:
            if reading.contains(program) {
                if program == "sed", rest.contains(where: { $0.hasPrefix("-i") }) { return .reversible }
                if rest.contains(where: { $0.hasPrefix(">") }) { return .reversible }
                return .light
            }
            return rest.contains("publish") ? .irreversible : .reversible
        }
    }

    private static func touchesSystem(_ word: String) -> Bool {
        let path = word.lowercased()
        return path.hasPrefix("/etc") || path.hasPrefix("/usr") || path.hasPrefix("/system") || path.hasPrefix("/library")
            || path.hasPrefix("~/.") || path.contains("/.ssh")
    }

    private static func git(_ rest: [String]) -> CommandRisk {
        guard let verb = rest.first(where: { !$0.hasPrefix("-") }) else { return .light }
        let flags = Set(rest)
        let forced = flags.contains("--force") || flags.contains("-f") || flags.contains("--force-with-lease")
        switch verb {
        case "status", "log", "diff", "show", "blame", "grep", "ls-files", "rev-parse", "describe", "shortlog",
            "reflog", "fetch":
            return .light
        case "config":
            if flags.contains("--global") || flags.contains("--system") { return .irreversible }
            return rest.filter({ !$0.hasPrefix("-") }).count > 2 ? .reversible : .light
        case "branch":
            if flags.contains("-d") || flags.contains("-D") || flags.contains("--delete") || flags.contains("-M") || forced {
                return .irreversible
            }
            return rest.filter({ !$0.hasPrefix("-") }).count > 1 ? .reversible : .light
        case "push", "clean", "filter-branch", "filter-repo", "gc", "prune", "send-email", "request-pull":
            return .irreversible
        case "reset":
            return flags.contains("--hard") || flags.contains("--merge") || flags.contains("--keep") ? .irreversible : .reversible
        case "checkout", "restore", "switch":
            return flags.contains("--") || flags.contains(".") || forced || flags.contains("--discard-changes")
                || flags.contains("--worktree") ? .irreversible : .reversible
        case "stash":
            return flags.contains("drop") || flags.contains("clear") ? .irreversible : .reversible
        case "tag":
            return flags.contains("-d") || flags.contains("--delete") || forced ? .irreversible : .reversible
        case "remote":
            return rest.filter({ !$0.hasPrefix("-") }).count > 1 ? .irreversible : .light
        default:
            return forced ? .irreversible : .reversible
        }
    }

    private static func gh(_ rest: [String]) -> CommandRisk {
        let verbs = rest.filter { !$0.hasPrefix("-") }
        guard let noun = verbs.first else { return .light }
        let verb = verbs.dropFirst().first ?? ""
        if noun == "api" {
            if let index = rest.firstIndex(where: { $0 == "-X" || $0 == "--method" }), index + 1 < rest.count {
                return rest[index + 1].uppercased() == "GET" ? .light : .irreversible
            }
            let fields: Set<String> = ["-f", "-F", "--field", "--raw-field", "--input"]
            return rest.contains(where: fields.contains) ? .irreversible : .light
        }
        if ["view", "list", "status", "diff", "checks", "watch", "search"].contains(verb) || noun == "search" {
            return .light
        }
        if noun == "auth", verb == "status" { return .light }
        return .irreversible
    }

    private static func web(_ rest: [String]) -> CommandRisk {
        let writes: Set<String> = [
            "-d", "--data", "--data-raw", "--data-binary", "--data-urlencode", "-F", "--form", "--form-string", "-T",
            "--upload-file", "--json", "--post-data", "--post-file", "--body-data", "--body-file",
        ]
        if rest.contains(where: { writes.contains($0) || $0.hasPrefix("--data") || $0.hasPrefix("--json") }) {
            return .irreversible
        }
        if let index = rest.firstIndex(where: { $0 == "-X" || $0 == "--request" || $0 == "--method" }),
            index + 1 < rest.count, !["GET", "HEAD"].contains(rest[index + 1].uppercased())
        {
            return .irreversible
        }
        if rest.contains(where: { $0.hasPrefix("-X") && $0.count > 2 && !["-XGET", "-XHEAD"].contains($0.uppercased()) }) {
            return .irreversible
        }
        if rest.contains(where: { $0 == "|" }) { return .irreversible }
        if rest.contains("-o") || rest.contains("-O") || rest.contains("--output") { return .reversible }
        return .light
    }
}
