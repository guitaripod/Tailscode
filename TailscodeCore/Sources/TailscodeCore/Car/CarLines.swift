import Foundation

/// Every sentence car mode says, built from the board. Each leads with whose it is, so the driver knows which chat
/// before the news, and none carries code, a link or a folder: a command waiting on an approval is the one thing read
/// whole, because it is what is being decided.
public enum CarLines {
    /// What a told answer may take when the driver asks for it, against the shorter line said unasked.
    public static let readWordLimit = 70

    public static func who(title: String, machine: String, showsMachines: Bool) -> String {
        let named = CarSpeech.title(title)
        return showsMachines ? Localized.text("%@ on %@", named, machine) : named
    }

    /// Where everything stands, in one breath.
    public static func status(_ board: AgentBoard, doneSince: Int) -> String {
        var parts: [String] = []
        let waiting = board.needsYou.count
        if waiting == 1, let card = board.needsYou.first {
            parts.append(
                Localized.text(
                    "One needs you: %@.",
                    who(title: card.title, machine: card.machine, showsMachines: board.showsMachines)))
        } else if waiting > 1 {
            parts.append(Localized.text("%@ need you.", count(waiting)))
        }
        let working = board.working.count + board.background.count
        if working > 0 { parts.append(Localized.text("%@ working.", count(working))) }
        if doneSince > 0 { parts.append(Localized.text("%@ done since you set off.", count(doneSince))) }
        return parts.isEmpty ? Localized.text("Nothing running.") : parts.joined(separator: " ")
    }

    /// What an agent waits on, and how it may be answered from the road.
    public static func ask(_ card: AgentAskCard, moving: Bool, showsMachines: Bool) -> String {
        let person = who(title: card.title, machine: card.machine, showsMachines: showsMachines)
        let ask = card.ask
        guard ask.isApproval else {
            var line = Localized.text("%@ asks: %@", person, ensureStop(CarSpeech.plain(ask.lead, limit: 30)))
            let options = ask.options.prefix(4)
            for (index, option) in options.enumerated() {
                line += " " + Localized.text("%@, %@.", ordinal(index + 1), CarSpeech.plain(option, limit: 8))
            }
            if ask.options.count > options.count {
                line += " " + Localized.text("%@ more when you park.", count(ask.options.count - options.count))
            }
            if ask.options.isEmpty { line += " " + Localized.text("Say your answer.") }
            return line
        }
        let what = wanted(ask)
        let allowance = CommandRisk.read(ask).allowance(moving: moving)
        let ending: String
        switch allowance {
        case .voice: ending = Localized.text("Allow, deny, or wait?")
        case .press: ending = moving ? Localized.text("Press allow, or say deny or wait.") : Localized.text("Allow or deny?")
        case .parked: ending = Localized.text("That one waits until you park. Deny or wait?")
        }
        return "\(person) \(what). \(ending)"
    }

    /// "wants to run git push origin master", the verb and what it acts on.
    static func wanted(_ ask: AgentAsk) -> String {
        let object = ask.object ?? ""
        switch ask.action {
        case .run:
            return Localized.text("wants to run %@", CarSpeech.command(object))
        case .edit:
            return Localized.text("wants to edit %@", CarSpeech.file(object))
        case .read:
            return object.isEmpty ? Localized.text("wants to look something up") : Localized.text("wants to read %@", CarSpeech.file(object))
        case .use, .question:
            return object.isEmpty ? Localized.text("wants to use a tool") : Localized.text("wants to use %@", CarSpeech.title(object))
        }
    }

    /// Turns that ended since the last line, said together when there are several.
    public static func finished(_ finishes: [AgentFinish], showsMachines: Bool) -> String {
        guard finishes.count > 1 else {
            guard let finish = finishes.first else { return "" }
            return finished(finish, showsMachines: showsMachines)
        }
        let names = finishes.map { who(title: $0.title, machine: $0.machine, showsMachines: showsMachines) }
        let failed = finishes.filter { $0.outcome == .failed }.count
        var line = Localized.text("%@ done: %@.", count(finishes.count), list(names))
        if failed == 1 {
            line += " " + Localized.text("One of them failed.")
        } else if failed > 1 {
            line += " " + Localized.text("%@ of them failed.", count(failed))
        }
        return line + " " + Localized.text("Say read it to hear them.")
    }

    public static func finished(_ finish: AgentFinish, showsMachines: Bool) -> String {
        let person = who(title: finish.title, machine: finish.machine, showsMachines: showsMachines)
        switch finish.outcome {
        case .failed:
            let reason = finish.reason.map { CarSpeech.plain($0, limit: 14) } ?? ""
            return reason.isEmpty
                ? Localized.text("%@ failed.", person) : Localized.text("%@ failed: %@", person, ensureStop(reason))
        case .stopped:
            return Localized.text("%@ stopped.", person)
        case .done, .unknown:
            let said = finish.brief.said.map { CarSpeech.plain($0) } ?? ""
            return said.isEmpty
                ? Localized.text("%@ is done.", person) : Localized.text("%@ is done. %@", person, ensureStop(said))
        }
    }

    /// The whole of what a finished turn said, as long as a driver would listen to.
    public static func readOut(_ finish: AgentFinish, showsMachines: Bool) -> String {
        let person = who(title: finish.title, machine: finish.machine, showsMachines: showsMachines)
        let said = (finish.brief.said ?? finish.reason).map { CarSpeech.plain($0, limit: readWordLimit) } ?? ""
        guard !said.isEmpty else { return Localized.text("%@ said nothing more.", person) }
        return "\(person): \(ensureStop(said))"
    }

    /// The words about to go to a chat, said back before they leave.
    public static func sending(_ words: String, to title: String) -> String {
        Localized.text("To %@: %@ Sending in three.", CarSpeech.title(title), ensureStop(CarSpeech.plain(words, limit: 40)))
    }

    public static var sent: String { Localized.text("Sent.") }
    public static var allowed: String { Localized.text("Allowed.") }
    public static var denied: String { Localized.text("Denied.") }
    public static var answered: String { Localized.text("Answered.") }
    public static var stopped: String { Localized.text("Stopped.") }
    public static var cancelled: String { Localized.text("Not sent.") }
    /// Said when an ask is put off: until the car stops while it moves, for later once it has.
    public static func waiting(moving: Bool) -> String {
        moving ? Localized.text("It waits until you park.") : Localized.text("Left for later.")
    }
    public static var pressToAllow: String { Localized.text("Press allow to let it run.") }
    public static var parkToAllow: String { Localized.text("That one can only be allowed once you park.") }
    public static var nothingToReply: String { Localized.text("No chat to reply to yet. Say status first.") }
    public static var nothingWaiting: String { Localized.text("Nothing is waiting on you.") }
    public static var nothingToRead: String { Localized.text("Nothing has finished yet.") }
    public static var notHeard: String { Localized.text("I didn't catch that.") }
    public static var busy: String { Localized.text("That chat is busy. Say it again when it's done.") }
    public static var notAnOption: String { Localized.text("That isn't one of the options.") }
    public static var opening: String { Localized.text("Car mode. I'll tell you when an agent needs you.") }

    public static func failed(_ why: String) -> String {
        Localized.text("Couldn't do that: %@", ensureStop(CarSpeech.plain(why, limit: 14)))
    }

    static func ordinal(_ number: Int) -> String {
        switch number {
        case 1: return Localized.text("One")
        case 2: return Localized.text("Two")
        case 3: return Localized.text("Three")
        case 4: return Localized.text("Four")
        default: return "\(number)"
        }
    }

    static func count(_ number: Int) -> String {
        number <= 4 ? ordinal(number) : "\(number)"
    }

    static func list(_ names: [String]) -> String {
        guard names.count > 1 else { return names.first ?? "" }
        let shown = names.prefix(3)
        let head = shown.dropLast().joined(separator: ", ")
        if names.count > 3 { return Localized.text("%@, %@ and %lld more", head, shown.last!, names.count - 3) }
        return Localized.text("%@ and %@", head, shown.last!)
    }

    static func ensureStop(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let last = trimmed.last else { return trimmed }
        return ".!?…".contains(last) ? trimmed : trimmed + "."
    }
}
