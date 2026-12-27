import CodingAgentKit
import Foundation

/// One run as a row on the board: what it set out to do, where it is or how it ended, which repository,
/// how long ago, and a ladder small enough to read at a glance.
public struct DelegateRunRow: Sendable, Equatable, Identifiable {
    public var runID: String
    public var headline: String
    public var detail: String
    public var repo: String
    public var age: String
    public var badge: String?
    public var tone: ActivityTone
    public var activity: ActivityKind?
    /// One state per tier, cheapest first — the run's ladder at the size of a row.
    public var rungs: [DelegateRungState]
    public var spoken: String

    public var id: String { runID }

    public init(story: DelegateRunStory, run: DelegateRun?, now: Date = Date()) {
        runID = story.runID
        headline = story.headline
        detail = story.subtitle
        repo = run.map { DelegateWords.repoName($0.repo) } ?? story.packet?.repo.map(DelegateWords.repoName) ?? ""
        let stamp = run?.finished ?? run?.created
        age = stamp.map { Elapsed.age(of: $0, asOf: now) } ?? ""
        badge = story.badge
        tone = story.tone
        activity = story.activity
        rungs = story.ladder.rungs.map(\.state)
        spoken = [headline, badge, detail, repo].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// The board's runs grouped by what they ask of the person reading them: the ones waiting on you, the
/// ones still out, and everything that has settled.
public struct DelegateRunSection: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Hashable {
        case needsYou
        case running
        case earlier
    }

    public var kind: Kind
    public var rows: [DelegateRunRow]

    public var id: String { kind.rawValue }

    public var title: String {
        switch kind {
        case .needsYou: return Localized.text("Needs you")
        case .running: return Localized.text("Running")
        case .earlier: return Localized.text("Earlier")
        }
    }

    /// What is waiting or still out is why a person opened the board, so it stands above the ladder;
    /// what has settled is a record and follows it.
    public var standsAboveLadder: Bool { kind != .earlier }

    public init(kind: Kind, rows: [DelegateRunRow]) {
        self.kind = kind
        self.rows = rows
    }
}

/// One tier as the board draws it: the rung, the model answering there, whether it is up, and what
/// the table says it has done.
public struct DelegateBoardRung: Sendable, Hashable, Identifiable {
    public var tier: String
    public var label: String
    public var model: String
    public var fullModel: String
    /// Said only when it means something: answering, or down and why. An entry with no health check
    /// says nothing rather than "not probed", which reads like a fault.
    public var health: String?
    public var tone: ActivityTone
    /// "93%" across every class, or nil for a rung nothing has run on yet.
    public var rate: String?
    /// "42 of 45 passed · 6.4s average", the rate said out in full.
    public var record: String?

    public var id: String { tier }

    public var title: String { label.isEmpty ? tier : label }

    /// What the second line says: the record, or that there is none.
    public var recordLine: String { record ?? Localized.text("untried") }

    public init(tier: DelegateTier, stats: [DelegateStat]) {
        self.tier = tier.tier
        label = tier.label
        let entry = tier.activeEntry
        fullModel = entry?.model ?? tier.chain.first?.model ?? "–"
        model = DelegateWords.shortModel(fullModel)
        if entry == nil {
            health = tier.chain.compactMap(\.reason).first ?? Localized.text("nothing answering")
            tone = .danger
        } else if entry?.healthy == true {
            health = Localized.text("answering")
            tone = .live
        } else {
            health = nil
            tone = .quiet
        }
        let mine = stats.filter { $0.tier == tier.tier }
        let attempts = mine.reduce(0) { $0 + $1.attempts }
        if attempts > 0 {
            let passes = mine.reduce(0) { $0 + $1.passes }
            let weighted = mine.reduce(0.0) { $0 + $1.averageMS * Double($1.attempts) } / Double(attempts)
            rate = "\(Int((Double(passes) / Double(attempts) * 100).rounded()))%"
            record = Localized.text("%d of %d passed · %@ average", passes, attempts, Elapsed.precise(milliseconds: Int(weighted)))
        } else {
            rate = nil
            record = nil
        }
    }
}

/// Something a run invites a person to do, with the weight it is drawn at.
public struct DelegateRunAction: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        case approve
        case hold
        case apply
        case discard
        case cancel
        case replay(tier: String)
        case duplicate
    }

    public enum Role: Sendable, Hashable {
        case primary
        case normal
        case destructive
    }

    public var kind: Kind
    public var title: String
    public var detail: String?
    public var role: Role

    public var id: String {
        switch kind {
        case .approve: return "approve"
        case .hold: return "hold"
        case .apply: return "apply"
        case .discard: return "discard"
        case .cancel: return "cancel"
        case .replay(let tier): return "replay:\(tier)"
        case .duplicate: return "duplicate"
        }
    }

    public init(kind: Kind, title: String, detail: String? = nil, role: Role = .normal) {
        self.kind = kind
        self.title = title
        self.detail = detail
        self.role = role
    }
}

/// A file in a run's patch, with how much it changes when the patch has been read.
public struct DelegateFileRow: Sendable, Hashable, Identifiable {
    public var path: String
    public var name: String
    public var folder: String
    /// "+12 −3", or nil until the patch is read.
    public var counts: String?
    public var added: Int?
    public var removed: Int?

    public var id: String { path }

    public init(path: String, file: DelegatePatchFile? = nil) {
        self.path = path
        let parts = path.split(separator: "/")
        name = parts.last.map(String.init) ?? path
        folder = parts.dropLast().joined(separator: "/")
        added = file?.added
        removed = file?.removed
        counts = file.map { $0.isBinary ? Localized.text("binary") : "+\($0.added) −\($0.removed)" }
    }
}

/// One thing a packet said, as the run screen repeats it: a run is judged against what was asked, so
/// what was asked is on the screen it is judged from.
public struct DelegatePacketFact: Sendable, Hashable, Identifiable {
    public var title: String
    public var text: String
    /// A path or a command, set in the monospaced face.
    public var isCode: Bool

    public var id: String { title }

    public init(title: String, text: String, isCode: Bool) {
        self.title = title
        self.text = text
        self.isCode = isCode
    }

    /// Everything a packet said, in the composer's own words and order. The goal is left out when the
    /// headline already carries every word of it.
    static func facts(_ packet: DelegatePacket, headline: String, repo: String) -> [DelegatePacketFact] {
        var facts: [DelegatePacketFact] = []
        let goal = packet.goal.trimmingCharacters(in: .whitespacesAndNewlines)
        if !goal.isEmpty, goal != headline {
            facts.append(DelegatePacketFact(title: DelegateComposerWords.goalLabel, text: goal, isCode: false))
        }
        facts.append(
            packet.paths.isEmpty
                ? DelegatePacketFact(
                    title: DelegateComposerWords.pathsLabel, text: Localized.text("Any file in the repository"), isCode: false)
                : DelegatePacketFact(
                    title: DelegateComposerWords.pathsLabel, text: packet.paths.joined(separator: "\n"), isCode: true))
        let verify = packet.verify?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        facts.append(
            DelegatePacketFact(
                title: DelegateComposerWords.verifyLabel, text: verify.isEmpty ? Localized.text("no verifier") : verify,
                isCode: !verify.isEmpty))
        if !packet.read.isEmpty {
            facts.append(
                DelegatePacketFact(
                    title: DelegateComposerWords.readLabel, text: packet.read.joined(separator: "\n"), isCode: true))
        }
        if let notes = packet.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            facts.append(DelegatePacketFact(title: DelegateComposerWords.notesLabel, text: notes, isCode: false))
        }
        if !repo.isEmpty {
            facts.append(DelegatePacketFact(title: DelegateComposerWords.repoLabel, text: repo, isCode: true))
        }
        return facts
    }
}

/// One run as its own screen reads it: the headline, the facts in a line, the one thing that matters
/// most right now, the ladder, what can be done, the files, and the timeline — every word decided
/// here so the three clients tell one run the same way and draw only the boxes.
public struct DelegateRunReading: Sendable, Equatable {
    /// The block under the headline: why it stopped, what it is waiting for, where the patch went.
    public struct Lead: Sendable, Hashable {
        public var title: String
        /// Where the lead was found — "t2 · attempt 1 · the verifier exited 1".
        public var caption: String?
        public var body: String?
        /// The body is a program's own output and is set in the monospaced face.
        public var bodyIsOutput: Bool
        public var tone: ActivityTone

        public init(title: String, caption: String? = nil, body: String? = nil, bodyIsOutput: Bool = false, tone: ActivityTone) {
            self.title = title
            self.caption = caption
            self.body = body
            self.bodyIsOutput = bodyIsOutput
            self.tone = tone
        }
    }

    public var runID: String
    public var headline: String
    public var facts: String
    public var badge: String?
    public var tone: ActivityTone
    public var activity: ActivityKind?
    public var lead: Lead?
    public var ladder: DelegateLadder
    public var rail: [DelegateRailRung]
    public var primary: DelegateRunAction?
    public var secondary: [DelegateRunAction]
    /// Every rung the packet can be run again on, for the "Run again on…" menu; empty while it runs.
    public var replayTiers: [String]
    public var filesTitle: String?
    public var files: [DelegateFileRow]
    public var timeline: [DelegateStoryLine]
    public var repo: String
    public var isLive: Bool
    /// When a run still out began, for the clock that runs beside its facts.
    public var startedAt: Date?
    /// What the packet asked for, folded under the run it became.
    public var packet: [DelegatePacketFact]
    /// One sentence saying what the run is showing right now, on the scripted machine only.
    public var teaching: String?

    public static var packetTitle: String { Localized.text("What it was asked") }
    public static var timelineTitle: String { Localized.text("What happened") }
    public static var replayMenuTitle: String { Localized.text("Run again on…") }

    public init(story: DelegateRunStory, run: DelegateRun?, tierOrder: [String], patch: String? = nil) {
        runID = story.runID
        headline = story.headline
        badge = story.badge
        tone = story.tone
        activity = story.activity
        ladder = story.ladder
        rail = story.rail
        isLive = story.isLive
        let place = run?.repo ?? story.packet?.repo ?? ""
        repo = place
        facts = Self.facts(story: story, run: run)
        startedAt = story.isLive ? run?.created : nil
        packet = story.packet.map { DelegatePacketFact.facts($0, headline: story.headline, repo: place) } ?? []
        lead = Self.lead(story: story, repo: repo)
        let order = tierOrder.isEmpty ? story.tierOrder : tierOrder
        (primary, secondary) = Self.actions(story: story, tierOrder: order)
        replayTiers = story.isLive ? [] : order
        let parsed = patch.map(DelegatePatch.files) ?? []
        let paths = story.patchFiles.isEmpty ? parsed.map(\.path) : story.patchFiles
        files = paths.map { path in DelegateFileRow(path: path, file: parsed.first { $0.path == path }) }
        filesTitle = Self.filesTitle(story: story, count: paths.count)
        timeline = story.isLive ? story.lines : story.lines.filter { !$0.isProgress && !$0.isStart }
    }

    /// The facts with the clock a live run is under; a settled one already carries how long it took.
    public func facts(now: Date) -> String {
        guard let startedAt else { return facts }
        let elapsed = Int(max(0, now.timeIntervalSince(startedAt)))
        return [facts, Elapsed.running(TimeInterval(elapsed))].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public static func == (lhs: DelegateRunReading, rhs: DelegateRunReading) -> Bool {
        lhs.runID == rhs.runID && lhs.facts == rhs.facts && lhs.badge == rhs.badge && lhs.lead == rhs.lead
            && lhs.ladder == rhs.ladder && lhs.rail == rhs.rail && lhs.primary == rhs.primary && lhs.secondary == rhs.secondary
            && lhs.files == rhs.files && lhs.timeline == rhs.timeline && lhs.filesTitle == rhs.filesTitle
            && lhs.teaching == rhs.teaching && lhs.packet == rhs.packet && lhs.startedAt == rhs.startedAt
    }

    private static func facts(story: DelegateRunStory, run: DelegateRun?) -> String {
        var parts: [String] = []
        if let taskClass = run?.taskClass ?? story.packet?.taskClass { parts.append(taskClass) }
        if let start = story.startTier, let ceiling = story.ceiling {
            parts.append(DelegateWords.range(start, ceiling, names: story.tierLabels))
        }
        if story.mode != .normal { parts.append(DelegateWords.mode(story.mode).lowercased()) }
        let repo = run?.repo ?? story.packet?.repo ?? ""
        if !repo.isEmpty { parts.append(DelegateWords.repoName(repo)) }
        if let duration = story.durationMS ?? Self.duration(run) { parts.append(Elapsed.precise(milliseconds: duration)) }
        let tokens = story.tokensIn + story.tokensOut
        if tokens > 0 { parts.append(Localized.text("%@ tokens", DelegateWords.tokens(tokens))) }
        return parts.joined(separator: " · ")
    }

    private static func duration(_ run: DelegateRun?) -> Int? {
        guard let start = run?.created, let end = run?.finished else { return nil }
        return Int(end.timeIntervalSince(start) * 1000)
    }

    private static func lead(story: DelegateRunStory, repo: String) -> Lead? {
        switch story.status {
        case .running:
            if let pending = story.pendingApproval {
                return Lead(
                    title: Localized.text("%@ is waiting for you", story.leadingName(pending.tier)),
                    body: Localized.text("Approve to let the run spend %@; hold to stop it here.", story.name(pending.tier)),
                    tone: .attention)
            }
            guard let tier = story.currentTier else {
                return Lead(title: Localized.text("Starting"), tone: .live)
            }
            let attempt = story.attempts.filter { $0.tier == tier }.count + 1
            var caption = Localized.text("%@ · attempt %d", story.leadingName(tier), attempt)
            if let model = story.currentModel[tier] { caption += " · " + DelegateWords.shortModel(model) }
            let doing = story.lines.last.flatMap { $0.isProgress && $0.tier == tier ? $0.text : nil }
            return Lead(title: Localized.text("Working"), caption: caption, body: doing, tone: .live)
        case .passed:
            let verified = story.attempts.last { $0.status == .pass }?.verifyExit != nil
            let passedAt = story.passedTier.map { Localized.text("Passed on %@", story.name($0)) } ?? DelegateWords.status(.passed)
            switch story.delivery {
            case .pending:
                return Lead(
                    title: Localized.text("Ready for your review"),
                    caption: passedAt,
                    body: verified
                        ? Localized.text("Its verifier passed. Nothing is in your tree until you apply it.")
                        : Localized.text("Nothing judged this one: no verifier ran, so passing only means a file changed. Read it before you apply it."),
                    tone: .attention)
            case .discarded:
                return Lead(
                    title: Localized.text("Discarded"), caption: passedAt,
                    body: Localized.text("The tree never saw it. The patch is still here to read."), tone: .quiet)
            case .applied, nil:
                return Lead(
                    title: Localized.text("Applied to the tree"), caption: passedAt,
                    body: repo.isEmpty
                        ? Localized.text("Unstaged — read it the way you would read a pull request before you commit it.")
                        : Localized.text("Unstaged in %@ — read it the way you would read a pull request before you commit it.", DelegateWords.repoName(repo)),
                    tone: .live)
            }
        case .failed:
            guard let last = story.lastFailure else {
                return Lead(title: Localized.text("Why it stopped"), body: Localized.text("No rung could take it."), tone: .danger)
            }
            let detail = DelegateRunStory.failureDetail(last)
            return Lead(
                title: Localized.text("Why it stopped"),
                caption: Localized.text("%@ · attempt %d · %@", story.leadingName(last.tier), last.attempt, DelegateRunStory.attemptReason(last)),
                body: detail ?? DelegateWords.tail(last.workerSummary),
                bodyIsOutput: detail != nil,
                tone: .danger)
        case .held:
            return Lead(
                title: Localized.text("Held before %@", story.currentTier.map(story.name) ?? "–"),
                body: Localized.text("You held it before it spent that rung. Run it again there to let it climb."),
                tone: .attention)
        case .cancelled:
            return Lead(title: Localized.text("Cancelled"), tone: .quiet)
        case .error where story.patchDidNotApply:
            return Lead(
                title: Localized.text("It passed, but its patch did not apply"),
                caption: story.passingTier.map { Localized.text("Passed on %@", story.name($0)) },
                body: DelegateWords.tail(story.applyOutput), bodyIsOutput: true, tone: .danger)
        case .error:
            return Lead(
                title: Localized.text("The dispatcher hit an error"),
                body: DelegateWords.tail(story.summary), bodyIsOutput: true, tone: .danger)
        }
    }

    private static func actions(story: DelegateRunStory, tierOrder: [String]) -> (DelegateRunAction?, [DelegateRunAction]) {
        if story.needsApproval, let tier = story.pendingApproval?.tier {
            return (
                DelegateRunAction(kind: .approve, title: Localized.text("Approve %@", story.name(tier)), role: .primary),
                [
                    DelegateRunAction(kind: .hold, title: Localized.text("Hold")),
                    DelegateRunAction(kind: .cancel, title: Localized.text("Cancel run"), role: .destructive),
                ])
        }
        if story.isLive {
            return (nil, [DelegateRunAction(kind: .cancel, title: Localized.text("Cancel run"), role: .destructive)])
        }
        if story.needsReview {
            return (
                DelegateRunAction(
                    kind: .apply, title: Localized.text("Apply to the tree"),
                    detail: Localized.text("Lands the files unstaged; nothing is committed."), role: .primary),
                [
                    DelegateRunAction(
                        kind: .discard, title: Localized.text("Discard"),
                        detail: Localized.text("Sets the patch aside; the tree never sees it."), role: .destructive),
                    action(DelegateNextStep.duplicate),
                ])
        }
        let steps = story.nextSteps(tierOrder: tierOrder).map(action)
        guard story.status != .passed, let first = steps.first, first.kind != .duplicate else { return (nil, steps) }
        var lead = first
        lead.role = .primary
        return (lead, Array(steps.dropFirst()))
    }

    private static func action(_ step: DelegateNextStep) -> DelegateRunAction {
        switch step.kind {
        case .replay(let tier): return DelegateRunAction(kind: .replay(tier: tier), title: step.title, detail: step.detail)
        case .duplicate: return DelegateRunAction(kind: .duplicate, title: step.title, detail: step.detail)
        }
    }

    private static func filesTitle(story: DelegateRunStory, count: Int) -> String? {
        if count > 0, story.patchDidNotApply {
            return count == 1 ? Localized.text("1 file, not applied") : Localized.text("%d files, not applied", count)
        }
        guard count > 0, story.status == .passed else { return nil }
        switch story.delivery {
        case .pending:
            return count == 1 ? Localized.text("1 file to review") : Localized.text("%d files to review", count)
        case .discarded:
            return count == 1 ? Localized.text("1 file, discarded") : Localized.text("%d files, discarded", count)
        case .applied, nil:
            return DelegateWords.filesApplied(count)
        }
    }
}

/// One file's part of a unified diff.
public struct DelegatePatchFile: Sendable, Hashable, Identifiable {
    public var path: String
    public var patch: String
    public var added: Int
    public var removed: Int
    public var isBinary: Bool

    public var id: String { path }
}

/// A run's patch split by file, so each file opens its own diff with the gutter every desk already
/// draws for the repository surface.
public enum DelegatePatch {
    public static func files(_ patch: String) -> [DelegatePatchFile] {
        var files: [DelegatePatchFile] = []
        var current: DelegatePatchFile?
        for line in patch.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("diff --git ") {
                if let current { files.append(current) }
                current = DelegatePatchFile(path: path(header: line), patch: "", added: 0, removed: 0, isBinary: false)
            }
            guard var file = current else { continue }
            file.patch += file.patch.isEmpty ? String(line) : "\n" + line
            if line.hasPrefix("+++ ") {
                let target = line.dropFirst(4)
                if target.hasPrefix("b/") { file.path = String(target.dropFirst(2)) }
            } else if line.hasPrefix("Binary files ") || line.hasPrefix("GIT binary patch") {
                file.isBinary = true
            } else if line.hasPrefix("+"), !line.hasPrefix("+++") {
                file.added += 1
            } else if line.hasPrefix("-"), !line.hasPrefix("---") {
                file.removed += 1
            }
            current = file
        }
        if let current { files.append(current) }
        return files
    }

    private static func path(header: Substring) -> String {
        let rest = header.dropFirst("diff --git ".count)
        guard let range = rest.range(of: " b/", options: .backwards) else { return String(rest) }
        return String(rest[range.upperBound...])
    }
}

/// A conversation as the dispatcher's surfaces see it: where it works and whether a turn is running
/// there now. Every client already lists its chats; this is the slice of a row these readings need.
public struct DelegateChatFootprint: Sendable, Hashable {
    public var title: String
    public var directory: String
    public var isWorking: Bool

    public init(title: String, directory: String, isWorking: Bool) {
        self.title = title
        self.directory = directory
        self.isWorking = isWorking
    }

    /// The chats a listing holds on one machine, newest first, each with the directory it works in;
    /// a subagent is part of its parent's chat and a chat with no directory has nothing to offer.
    public static func from(_ entries: [SessionEntry], host: String) -> [DelegateChatFootprint] {
        entries
            .filter { $0.host == host && !$0.session.isSubagent }
            .sorted { $0.session.updatedAt > $1.session.updatedAt }
            .compactMap { entry in
                guard let directory = entry.session.directory, !directory.isEmpty else { return nil }
                let title = entry.session.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return DelegateChatFootprint(
                    title: title.isEmpty ? DelegateWords.repoName(directory) : title, directory: directory,
                    isWorking: entry.session.isWorking)
            }
    }
}

/// A repository the composer can offer, so a packet's most error-prone field is picked rather than
/// typed on a phone.
public struct DelegateRepoChoice: Sendable, Hashable, Identifiable {
    public var path: String
    public var name: String
    public var detail: String

    public var id: String { path }
}

public enum DelegateRepoChoices {
    /// Where this machine's chats work, most recent first, then every repository its runs used — each
    /// path once, named by its last directory and told by what put it on the list.
    public static func make(runs: [DelegateRun], chats: [DelegateChatFootprint], limit: Int = 8) -> [DelegateRepoChoice] {
        var seen: Set<String> = []
        var choices: [DelegateRepoChoice] = []
        func add(_ path: String, _ detail: String) {
            let key = normalized(path)
            guard !key.isEmpty, !seen.contains(key), choices.count < limit else { return }
            seen.insert(key)
            choices.append(DelegateRepoChoice(path: key, name: DelegateWords.repoName(key), detail: detail))
        }
        for chat in chats { add(chat.directory, Localized.text("Chat · %@", chat.title)) }
        let counts = Dictionary(grouping: runs, by: { normalized($0.repo) }).mapValues(\.count)
        for run in runs {
            let count = counts[normalized(run.repo)] ?? 1
            add(run.repo, count == 1 ? Localized.text("1 run here") : Localized.text("%d runs here", count))
        }
        return choices
    }

    static func normalized(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > 1, trimmed.hasSuffix("/") else { return trimmed }
        return String(trimmed.dropLast())
    }
}

/// What applying a held patch would land under: a chat that is working in the same repository right
/// now writes those files too, and the person deserves to hear that before the press, not after.
public enum DelegateApplyCheck {
    public static func cautions(repo: String, chats: [DelegateChatFootprint]) -> [String] {
        let root = DelegateRepoChoices.normalized(repo)
        guard !root.isEmpty else { return [] }
        return chats.filter { chat in
            let directory = DelegateRepoChoices.normalized(chat.directory)
            return chat.isWorking
                && (directory == root || directory.hasPrefix(root + "/") || root.hasPrefix(directory + "/"))
        }
        .map { Localized.text("“%@” is working in this repository right now, and applying lands files under it.", $0.title) }
    }

    public static var confirmTitle: String { Localized.text("Apply while a chat is working here?") }
    public static var confirmAction: String { Localized.text("Apply anyway") }
}

/// A packet started from a conversation: the words the person typed, the repository the chat works
/// in, and the machine it runs on — so the composer opens with its hardest fields already right.
public struct DelegateHandoff: Sendable, Equatable {
    public var host: String
    public var serverName: String
    public var goal: String
    public var repo: String

    public init(host: String, serverName: String, goal: String, repo: String) {
        self.host = host
        self.serverName = serverName
        self.goal = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        self.repo = repo
    }

    public func draft(capabilities: DelegateCapabilities?) -> DelegateDraft {
        var draft = DelegateDraft(capabilities: capabilities, repo: repo)
        draft.goal = goal
        draft.choose(taskClass: draft.taskClass, capabilities: capabilities)
        return draft
    }

    /// The catalog row's words and the menu title wherever a chat offers the door.
    public static var menuTitle: String { Localized.text("Delegate a task…") }
    public static var details: String { Localized.text("Hand a bounded task in this repository to a cheaper tier") }
    public static var argumentHint: String { Localized.text("<the task>") }
}

/// What a refused apply or discard says. The daemon answers 409 with its own reason in JSON — git's
/// words when the tree moved under the patch — and that reason is the message, not the status.
public struct DelegateRefusal: Sendable, Equatable {
    public var title: String
    public var body: String
    /// The body is git's or the daemon's own output and is set in the monospaced face.
    public var bodyIsOutput: Bool

    public init(_ error: Error) {
        guard let agentError = error as? AgentError, case .http(let status, let raw) = agentError else {
            title = Localized.text("The dispatcher could not be reached")
            body = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
            bodyIsOutput = false
            return
        }
        let said = Self.message(raw)
        switch status {
        case 409 where said.contains("patch") && (said.contains("check") || said.contains("does not apply") || said.contains("failed")):
            title = Localized.text("The tree moved under this patch")
            body = said
            bodyIsOutput = true
        case 409:
            title = Localized.text("Nothing is waiting here any more")
            body = said
            bodyIsOutput = false
        case 404:
            title = Localized.text("This dispatcher cannot hold a patch")
            body = Localized.text("It answered without the review routes. delegate 0.4 can hold, apply and discard a patch.")
            bodyIsOutput = false
        default:
            title = Localized.text("The dispatcher refused")
            body = "HTTP \(status) · \(said)"
            bodyIsOutput = false
        }
    }

    static func message(_ raw: String) -> String {
        if let data = raw.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let error = object["error"] as? String
        {
            return error
        }
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
