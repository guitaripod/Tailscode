import CodingAgentKit
import Foundation

/// Every word a client draws for peers: a run's card, the group row, the chat header's count,
/// the toasts Stop raises, the question deleting a lead asks, and the lines on a peer's own chat
/// (docs/model-swarm.md §7, §8). One reading, so the three clients say the same thing.
public enum PeerReading {
    /// How long a peer whose machine is away is waited for before the run fails.
    public static let awayLimit: TimeInterval = 600

    /// The role tag on a card's header.
    public static func role(_ role: PeerRole) -> String {
        switch role {
        case .work: Localized.text("work")
        case .ask: Localized.text("ask")
        case .check: Localized.text("check")
        }
    }

    /// The line under the role control in a chip's menu.
    public static func roleMeaning(_ role: PeerRole) -> String {
        switch role {
        case .work: Localized.text("Changes files in its own copy and hands the change back")
        case .ask: Localized.text("Reads and answers, and changes nothing")
        case .check: Localized.text("Reviews every change before the lead may apply it")
        }
    }

    /// The state where the header's time goes: the elapsed time while it works or once it
    /// settled, "waits for you" while the person owes it an answer.
    public static func clock(_ run: PeerRun, now: Date) -> String {
        if run.state == .waitsForPerson { return Localized.text("waits for you") }
        let end = run.settledAt ?? now
        return Elapsed.running(end.timeIntervalSince(run.startedAt))
    }

    /// What the run has spent: free for a local model, an estimate otherwise, nothing before the
    /// first figure arrives. A question to a chat is never called free: nobody chose its model for it.
    public static func spend(_ run: PeerRun) -> String? {
        if run.local == true { return run.chat == nil ? Localized.text("free") : nil }
        guard let usd = run.spendUSD, usd > 0 else { return nil }
        return "~" + Money.estimate(usd)
    }

    /// The one line under the header: the step while it works, the wait while it waits, the
    /// headline once done, the reason once failed.
    public static func line(_ run: PeerRun, now: Date) -> String? {
        switch run.state {
        case .starting:
            return run.chat == nil ? Localized.text("Starting on %@", run.machine) : Localized.text("Asking")
        case .working:
            return run.step
        case .waitsForPerson:
            guard let ask = run.asks?.first else { return Localized.text("Waits for you") }
            return ask.question == true ? Localized.text("%@ asks you", run.name) : ask.title
        case .waitingForMachine:
            let waited = Elapsed.running(min(awayLimit, max(0, now.timeIntervalSince(run.awaySince ?? now))))
            return Localized.text("Waiting for %@ · %@ of %@", run.machine, waited, Elapsed.brief(awayLimit))
        case .waitingForChange:
            return Localized.text("Waiting for a change to check")
        case .waitingForTurn:
            return Localized.text("Waits until this chat is free")
        case .checking:
            return Localized.text("With its checkers")
        case .done:
            return headline(run)
        case .failed:
            if let refusal = run.refusal, refusal.kind != .other {
                return Self.refusal(refusal, machine: run.machine, now: now)
            }
            return run.failure ?? Localized.text("%@ stopped with an error", run.name)
        case .stopped:
            return run.failure ?? Localized.text("Stopped")
        }
    }

    /// What came of a run, as words: its answer is markdown and a card's line is not.
    public static func headline(_ run: PeerRun) -> String? {
        guard let headline = run.headline.map(NoticeWords.plain), !headline.isEmpty else { return nil }
        return headline
    }

    /// Whether a run's card is one line: a run that is over is news once, and after that a place to
    /// open. A change it handed in keeps a second line, because that is still to be used or refused.
    public static func isLine(_ run: PeerRun, open: Bool) -> Bool { run.state.isSettled && !open }

    /// The words beside the name on that line: what came of it, and how it ended where it said nothing.
    public static func outcome(_ run: PeerRun, now: Date) -> String {
        line(run, now: now) ?? Localized.text("Done")
    }

    /// "+212 −18 · 4 files", nil for a run that changed nothing.
    public static func patch(_ run: PeerRun) -> String? {
        guard let files = run.files, !files.files.isEmpty else { return nil }
        let count = files.files.count == 1 ? Localized.text("1 file") : Localized.text("%d files", files.files.count)
        return "+\(files.added) −\(files.removed) · " + count
    }

    /// What applying did, said for the card: "Applied by Opus", "Applied 3 of 4 files",
    /// "Conflicts in LevelLoader.swift", "Not applied"; nil before anyone tried.
    public static func applied(_ run: PeerRun, lead: String) -> String? {
        guard let applied = run.applied else { return nil }
        if applied.refused != nil { return Localized.text("Not applied") }
        if !applied.conflicts.isEmpty {
            let names = applied.conflicts.map { ($0 as NSString).lastPathComponent }
            return Localized.text("Conflicts in %@", names.joined(separator: ", "))
        }
        let total = run.files?.files.count ?? applied.applied.count
        if applied.applied.count < total {
            return Localized.text("Applied %d of %d files", applied.applied.count, total)
        }
        return Localized.text("Applied by %@", lead)
    }

    /// A check's chip: the checker and its word, or that it gave none.
    public static func verdict(_ check: PeerCheck) -> String {
        switch check.verdict {
        case .pass: Localized.text("%@ passes it", check.handle)
        case .concerns: Localized.text("%@ has concerns", check.handle)
        case .fail: Localized.text("%@ fails it", check.handle)
        case nil: Localized.text("%@ gave no verdict", check.handle)
        }
    }

    /// "answered by …" when the provider ran another model than the one asked for.
    public static func ran(_ run: PeerRun) -> String? {
        guard let ran = run.ran, !ran.isEmpty, !run.model.hasSuffix(ran), ran != run.model else { return nil }
        return Localized.text("answered by %@", ran)
    }

    /// "3 of 7 · current todo" while a peer keeps a todo list.
    public static func todos(done: Int?, total: Int?, current: String?) -> String? {
        guard let total, total > 0 else { return nil }
        let count = Localized.text("%d of %d", done ?? 0, total)
        guard let current, !current.isEmpty else { return count }
        return count + " · " + current
    }

    /// The group row for more than three runs started at once: "4 peers · 2 working · 1 waits for you".
    public static func group(_ runs: [PeerRun]) -> String {
        var parts = [runs.allSatisfy { $0.chat != nil } ? chats(runs.count) : peers(runs.count)]
        let working = runs.filter { !$0.state.isSettled && $0.state != .waitsForPerson }.count
        let waiting = runs.filter { $0.state == .waitsForPerson }.count
        let failed = runs.filter { $0.state == .failed }.count
        if working > 0 { parts.append(Localized.text("%d working", working)) }
        if waiting > 0 { parts.append(Localized.text("%d waits for you", waiting)) }
        if failed > 0 { parts.append(Localized.text("%d failed", failed)) }
        if working == 0, waiting == 0, failed == 0 { parts.append(Localized.text("all done")) }
        return parts.joined(separator: " · ")
    }

    /// Whether a run's card floats out of its group: a decision is never hidden.
    public static func floats(_ run: PeerRun) -> Bool { run.state == .waitsForPerson }

    /// The chat header's count: "Opus · 3 peers working", or "2 peers wait for you"; nil when no
    /// run is going.
    public static func header(lead: String, runs all: [PeerRun]) -> String? {
        let runs = all.filter { $0.speaks != true || $0.state == .waitsForPerson }
        let waiting = runs.filter { $0.state == .waitsForPerson }.count
        if waiting > 0 {
            return waiting == 1 ? Localized.text("1 peer waits for you") : Localized.text("%d peers wait for you", waiting)
        }
        let working = runs.filter { !$0.state.isSettled }.count
        guard working > 0 else { return nil }
        if runs.allSatisfy({ $0.state.isSettled || $0.chat != nil }) {
            let asking = working == 1 ? Localized.text("asking 1 chat") : Localized.text("asking %d chats", working)
            return lead + " · " + asking
        }
        let count = working == 1 ? Localized.text("1 peer working") : Localized.text("%d peers working", working)
        return lead + " · " + count
    }

    /// "4 peers", the disclosure on a lead's row and the group's count.
    public static func peers(_ count: Int) -> String {
        count == 1 ? Localized.text("1 peer") : Localized.text("%d peers", count)
    }

    /// What a lead's menu says to bring back the peers that are over, and to put them away.
    public static func showPeers(_ count: Int) -> String {
        count == 1 ? Localized.text("Show 1 peer") : Localized.text("Show %d peers", count)
    }

    public static var hidePeers: String { Localized.text("Hide peers") }

    /// "2 chats", what a row over several questions counts.
    static func chats(_ count: Int) -> String {
        count == 1 ? Localized.text("1 chat") : Localized.text("%d chats", count)
    }

    /// The line over a question another of the person's chats put to this one: "Opus asks from
    /// “Pixie store page”".
    public static func asks(_ task: PeerTaskHeader) -> String {
        Localized.text("%1$@ asks from “%2$@”", task.leadName, PeerChip.cut(task.chat))
    }

    /// The row a `chat_read` call is: "Reading “Pixie marketing film”", in the title the roster gave
    /// the chat when it is known and the agent's own word for it otherwise.
    public static func reading(chat: String, done: Bool) -> String {
        done ? Localized.text("Read “%@”", chat) : Localized.text("Reading “%@”", chat)
    }

    /// What a `chat_read` or `chat_ask` call is doing, wherever a call is one line; nil for every
    /// other call.
    public static func reading(_ call: ToolCall) -> String? {
        guard PeerSeat.reads(call) || PeerSeat.asks(call), let chat = PeerSeat.title(of: call) else { return nil }
        let done = call.status == .completed
        if PeerSeat.reads(call) { return reading(chat: chat, done: done) }
        return done ? Localized.text("Asked “%@”", chat) : Localized.text("Asking “%@”", chat)
    }

    /// What a turn is doing where only its tool's name is known: "Asking another chat". Nil for every
    /// tool but the two that reach one.
    static func tool(named name: String) -> String? {
        switch PeerSeat.tool(name) {
        case "chat_ask": return Localized.text("Asking another chat")
        case "chat_read": return Localized.text("Reading another chat")
        default: return nil
        }
    }

    /// A question's card as it is said aloud: "Question to Film the launch clip on studio".
    public static func asking(_ run: PeerRun) -> String {
        Localized.text("Question to %1$@ on %2$@", run.name, run.machine)
    }

    /// The ■ on a run's card: it stops a peer, and takes a question back.
    public static func stops(_ run: PeerRun) -> String {
        run.chat == nil ? Localized.text("Stop %@", run.name) : Localized.text("Stop asking “%@”", run.name)
    }

    /// Stop's toast, naming the lead and every run it stopped: "Stopped Opus, Astra and Qwen 2".
    public static func stopped(lead: String, runs: [String]) -> String {
        Localized.text("Stopped %@", list([lead] + runs))
    }

    /// The toast for stopping the lead alone.
    public static var peersKeepGoing: String { Localized.text("Peers keep going") }

    /// What deleting a lead with peer chats asks, and its two answers.
    public static func deleteQuestion(title: String, peerChats: Int) -> (question: String, all: String, keep: String) {
        let question = peerChats == 1
            ? Localized.text("Delete %@ and its peer chat?", title)
            : Localized.text("Delete %@ and its %d peer chats?", title, peerChats)
        return (question, Localized.text("Delete all"), Localized.text("Keep peer chats"))
    }

    /// The line under a peer chat's title: "Asked by Opus in “Mushroom game”".
    public static func askedBy(_ asked: PeerAskedBy) -> String {
        Localized.text("Asked by %@ in “%@”", asked.model, asked.title)
    }

    /// A peer chat's second line on a list that lacks the lead's server.
    public static func forLead(_ asked: PeerAskedBy) -> String {
        Localized.text("for %@ on %@", asked.title, asked.machine)
    }

    /// The placeholder in a peer chat's box.
    public static func seenBy(_ asked: PeerAskedBy) -> String {
        Localized.text("%@ sees what you say", asked.model)
    }

    /// The lead's spend line gains the peers' share: "+ peers ~$0.41".
    public static func peersSpend(_ runs: [PeerRun]) -> String? {
        let usd = runs.compactMap(\.spendUSD).reduce(0, +)
        guard usd > 0 else { return nil }
        return Localized.text("+ peers %@", "~" + Money.estimate(usd))
    }

    /// Why a provider would not run a model, in the reader's words: "OpenCode Go has no balance
    /// left · resets in 14d 3h". A kind this client does not know reads as the server's sentence.
    public static func refusal(_ refusal: ModelRefusal, machine: String, now: Date = Date()) -> String {
        let provider = refusal.providerName ?? refusal.provider ?? Localized.text("The provider")
        let sentence: String
        switch refusal.kind {
        case .balance: sentence = Localized.text("%@ has no balance left", provider)
        case .limit: sentence = Localized.text("%@ is limiting requests", provider)
        case .key: sentence = Localized.text("%1$@ has no key on %2$@", provider, machine)
        case .signIn: sentence = Localized.text("Not signed in to %1$@ on %2$@", provider, machine)
        case .model: sentence = Localized.text("%@ doesn't offer this model", machine)
        case .free: sentence = Localized.text("Free models on %@ are used up", provider)
        case .other: return refusal.words
        }
        guard let resetsAt = refusal.resetsAt, resetsAt > now else { return sentence }
        return sentence + " · " + Localized.text("resets in %@", QuotaSurface.countdown(to: resetsAt, now: now))
    }

    /// A model row on a server whose bridge cannot take calls.
    public static func cannotTakeCalls(machine: String) -> String {
        Localized.text("%@'s server needs 1.72 to take calls", machine)
    }

    /// A chat's row on a server whose bridge cannot let another chat read and ask it.
    public static func cannotLinkChats(machine: String) -> String {
        Localized.text("%@'s server needs 1.96 to link chats", machine)
    }

    /// The one row the Models section shows when this chat's own server cannot lead.
    public static var cannotLead: String { Localized.text("This chat's server needs 1.72 to lead others") }

    /// The model a run's bar wears: its family's hue, or the hue its name hashes to.
    public static func chip(_ run: PeerRun) -> ModelChip {
        ModelChip(name: run.faceName, family: ModelTint.family(run.model), effort: run.level)
    }

    /// The model a chip's ball wears.
    public static func chip(_ chip: PeerChip) -> ModelChip {
        ModelChip(name: chip.faceName, family: ModelTint.family(chip.model), effort: chip.level)
    }

    /// The placeholder while the box holds chips, so it stays clear who reads the words.
    public static func message(lead: String) -> String { Localized.text("Message %@", lead) }

    /// A sentence's list: "Opus", "Opus and Astra", "Opus, Astra and Qwen 2".
    static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " " + Localized.text("and") + " " + names.last!
    }
}
