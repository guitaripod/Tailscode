import Foundation
import Synchronization

/// Every word about a picture painted in the cloud, for every client.
public enum CloudWords {
    /// What the place is called wherever a model or a machine would be.
    public static var name: String { Localized.text("Cloud") }

    public static let symbol = "cloud"

    /// Whether anything about the cloud may be said at all, for words that stand far from the Studio. It is what
    /// the server last answered, so a copy that never asks (Linux, the direct Mac build) never says a word.
    public static var isOffered: Bool { posed.withLock { $0 } || ImageGenStore.cloudCatalog().isOffered }

    /// Speaks of the cloud while a staged one stands in for it, whatever the server last answered.
    public static func pose(_ isPosed: Bool) { posed.withLock { $0 = isPosed } }

    private static let posed = Mutex(false)

    static var guidePurpose: String {
        Localized.text("A picture can be painted in the cloud too, and only that one leaves your network.")
    }

    static var guideLimits: [String] {
        [
            Localized.text(
                "Cloud makes pictures and no clips. Each one is counted, and Google or OpenAI gets your words and the pictures you attach."),
            Localized.text("Cloud never makes nudity, never undresses anyone, and turns down more than a model of your own does."),
        ]
    }

    /// Who paints, said wherever it is chosen.
    public static var painters: String { Localized.text("Google or OpenAI") }

    public static var paintedBy: String { Localized.text("Painted by Google or OpenAI") }

    /// The free picture in Max on the first page, where it is all that somebody new has.
    static var freeInMax: String { Localized.text("1 free in the best quality, nothing to install") }

    static func freeNothingToInstall(_ count: Int) -> String {
        count == 1
            ? Localized.text("1 picture free, nothing to install")
            : Localized.text("%@ pictures free, nothing to install", "\(count)")
    }

    public static var leaves: String { Localized.text("Leaves your network") }

    public static func onMachine(_ machine: String) -> String {
        Localized.text("On %@, unlimited", machine)
    }

    public static func size(_ size: CloudSize) -> String { size.rawValue }

    /// The line under Cloud in the menu of models.
    public static func modelLine(_ standing: CloudStanding?) -> String {
        guard let left = standing.map(left) else { return painters }
        return Localized.text("%@ · %@", painters, left)
    }

    /// How many are left, as a pill and a menu say it.
    public static func left(_ standing: CloudStanding) -> String {
        if standing.closed?.isInForce() == true { return Localized.text("Closed") }
        if let free = standing.freeLeft { return Localized.text("%@ free left", "\(free)") }
        if standing.hasOnlyFreeMax { return Localized.text("1 free in Max") }
        return Localized.text("%@ left", "\(standing.left)")
    }

    /// What Generate says under its title: what the press counts as, and where there is width of how many. Where
    /// it takes more than there is, only how many are left.
    public static func uses(_ count: Int, of left: Int? = nil) -> String {
        guard count > 0 else { return Localized.text("free once") }
        guard let left else { return Localized.text("uses %@", "\(count)") }
        guard left >= count else { return Localized.text("%@ left", "\(left)") }
        return Localized.text("uses %@ of %@", "\(count)", "\(left)")
    }

    public static var painting: String { Localized.text("Painting in the cloud") }

    public static func aboutLeft(_ seconds: TimeInterval) -> String {
        Localized.text("about %@ left", ForgeClock.words(max(1, seconds)))
    }

    /// The line an empty stage has while Cloud is chosen, and the one its shelf has while nothing is on it.
    public static var emptyBody: String { Localized.text("Describe a picture. Google or OpenAI paints it.") }

    /// What the shelf is called where no computer has one of its own.
    public static var shelfTitle: String { Localized.text("Your pictures") }

    /// A picture whose file was taken away behind the app's back.
    public static var gone: String { Localized.text("This picture is no longer on this device.") }

    /// Back to a computer from a Studio that has only ever had the cloud.
    public static var useComputer: String { FirstPictureWords.useComputer }

    /// What a press costs, for the line over the ways to press it.
    public static func cost(_ count: Int, of left: Int?, seconds: TimeInterval?) -> String {
        guard let seconds else { return uses(count, of: left) }
        return Localized.text("%@ · %@", uses(count, of: left), takes(seconds))
    }

    /// The line under a size in the menu of sizes. Max says what it is, because its name does not.
    public static func sizeLine(_ size: CloudCatalog.Size, uses count: Int) -> String {
        let cost = cost(count, of: nil, seconds: size.seconds)
        return size.size == .max ? Localized.text("%@ · %@", Localized.text("best quality"), cost) : cost
    }

    public static var paintingButton: String { Localized.text("Painting") }

    public static var closeNote: String { Localized.text("You can close this. It lands on your shelf.") }

    public static func opens(at moment: Date, now: Date = Date()) -> String {
        Localized.text(
            "Painted when Cloud opens: %@", ScheduleWords.lowered(ScheduleWords.moment(moment, now: now)))
    }

    public static var opened: String { Localized.text("Cloud is open again. Tap to have it painted.") }

    public static var waitsForApp: String { Localized.text("Cloud goes on with this when you open the app.") }

    public static func takes(_ seconds: TimeInterval) -> String {
        Localized.text("about %@ in the cloud", ForgeClock.words(seconds))
    }

    public static func arrived(_ seconds: TimeInterval) -> String {
        Localized.text("Painted in %@ in the cloud", ForgeClock.words(seconds))
    }

    /// The words of what is not wanted, for a model that reads no list of them.
    static func leavingOut(_ words: String) -> String { "\n\nLeave out: " + words }

    /// What a model is told to finish a picture with. It is read by the model and by nobody else.
    static func finishing(_ words: String) -> String {
        "Make the finished version of the attached picture. Keep its composition, framing, subjects, poses, colours "
            + "and light exactly as they are. Add true detail and clean edges, and put right small mistakes such as "
            + "malformed hands or broken lettering. Add nothing that is not there. It was described as: " + words
    }
}

/// What a finished cloud picture says about itself, and what can be done with it that a machine's cannot.
extension CloudWords {
    /// *Cloud · Google · 2K · counted as 2*, in the place of the steps and the seed a machine's has.
    public static func facts(_ made: CloudMade, dimensions: String?) -> String {
        let counted =
            made.counted == 0
            ? Localized.text("not counted") : made.counted > 1 ? Localized.text("counted as %@", "\(made.counted)") : nil
        return [name, made.maker.isEmpty ? nil : made.maker, made.size.rawValue, dimensions, counted]
            .compactMap { $0 }.joined(separator: " · ")
    }

    public static var deleteTitle: String { Localized.text("Delete") }

    public static var deleteHint: String {
        Localized.text("Take it off this device. A cloud picture is kept nowhere else.")
    }

    public static var deleteQuestion: String { Localized.text("Delete this picture?") }

    public static var deleteWarning: String {
        Localized.text("It is on this device and nowhere else, so it cannot be brought back.")
    }

    public static var deleted: String { Localized.text("Picture deleted") }

    /// Again, on a picture that is counted.
    public static func again(uses count: Int) -> String {
        Localized.text("Again · uses %@", "\(count)")
    }

    public static func several(_ number: Int, uses count: Int) -> String {
        Localized.text("%@ more like this · uses %@", "\(number)", "\(count)")
    }

    /// The one free picture in Max, offered under a picture the cloud has just made.
    public static var tryMax: String { Localized.text("Try Max Free") }

    public static var tryMaxHint: String {
        Localized.text("The same words, painted by the best model there is. The first one costs nothing.")
    }

    /// Why a press at another size finds nothing to paint with while the free picture is still there.
    public static var freeWaitsInMax: String {
        Localized.text("Your free picture is one in Max, the best quality. Other sizes take pictures from a pack or from Pro.")
    }

    /// The same words painted again in Max, once that is counted.
    public static func again(inMax count: Int) -> String {
        count == 0 ? tryMax : Localized.text("The Same in Max · uses %@", "\(count)")
    }

    public static let maxSymbol = "star"
}

/// The page that names what leaves the network, shown once before the first picture does. The words belong to
/// ``CloudConsent/version``: a change to any fact in them is a new version, asked for again.
extension CloudWords {
    public struct Fact: Sendable, Equatable {
        public let symbol: String
        public let title: String
        public let detail: String
    }

    public static var consentTitle: String { Localized.text("This picture leaves your network") }

    public static var consentBody: String {
        Localized.text("Everything else in Tailscode stays between your devices. A cloud picture does not.")
    }

    public static var consentFacts: [Fact] {
        [
            Fact(
                symbol: "square.and.arrow.up",
                title: Localized.text("Your words and the pictures you attach"),
                detail: Localized.text(
                    "go through Midgar, who makes Tailscode. OpenAI checks them, and Google or OpenAI paints.")),
            Fact(
                symbol: "nosign", title: Localized.text("Not used for training"),
                detail: Localized.text(
                    "Google keeps a record for up to 55 days and OpenAI for up to 30, to catch abuse.")),
            Fact(
                symbol: "trash", title: Localized.text("Midgar's copy is deleted"),
                detail: Localized.text("as soon as the picture is on this device.")),
            Fact(
                symbol: "hand.raised", title: Localized.text("Never nudity, never undressing anyone"),
                detail: Localized.text("Asking again and again closes Cloud for you.")),
        ]
    }

    /// What is told to Apple about a pack, which stands with the packs and where the answer can be taken back.
    public static var refundNote: String {
        Localized.text("If you ask Apple for a refund of a pack, I tell them how many of its pictures were used.")
    }

    public static var agree: String { Localized.text("Agree and Paint") }

    public static var agreeTitle: String { Localized.text("Agree") }

    public static var notNow: String { Localized.text("Not Now") }

    public static var takeBack: String { Localized.text("Stop Sending Pictures") }

    public static var takeBackNote: String {
        Localized.text("Cloud asks again before the next picture leaves. What you have left is kept.")
    }

    public static func agreedNote(_ agreed: Bool) -> String {
        agreed
            ? Localized.text("You agreed that cloud pictures leave your network")
            : Localized.text("Nothing has left your network. Cloud asks before the first picture does.")
    }

    public static var privacy: String { Localized.text("Privacy Policy") }

    public static var rules: String { Localized.text("What may not be made") }
}

/// What a refusal says on the stage and in a notice.
extension CloudRefusal {
    public var title: String {
        switch kind {
        case .words, .unclear: return Localized.text("This one isn't painted")
        case .closed:
            return until == nil
                ? Localized.text("Cloud is closed for you") : Localized.text("Cloud is closed until tomorrow")
        case .full: return Localized.text("Cloud is full for today")
        case .limit: return Localized.text("That is a lot of pictures")
        case .short: return Localized.text("Not enough pictures left")
        case .consent: return CloudWords.consentTitle
        case .device: return Localized.text("Apple could not vouch for this device")
        case .account: return Localized.text("Your Midgar ID was not accepted")
        case .check: return Localized.text("The check is not answering")
        case .down, .silent: return Localized.text("Cloud is not answering")
        case .tooMuch: return Localized.text("More than Cloud can read")
        case .wrong: return Localized.text("Cloud could not read this")
        case .source: return Localized.text("A picture is missing")
        case .room: return Localized.text("There is no room here")
        case .outdated: return Localized.text("This version is too old for Cloud")
        case .away: return Localized.text("Cloud is not here right now")
        case .gone: return Localized.text("This picture is gone")
        case .other: return Localized.text("This one was not painted")
        }
    }

    /// The reason in a sentence or two.
    ///
    /// - Parameter left: how many pictures the person has, which a closing keeps.
    public func sentence(left: Int? = nil, now: Date = Date()) -> String {
        switch kind {
        case .words: return Self.reasonSentence(reason) + " " + Self.nothingCounted
        case .unclear:
            return Localized.text("The model gave no picture back, which happens with harmless ones too.") + " "
                + Self.nothingCounted
        case .closed: return closedSentence(left: left ?? self.left)
        case .full:
            return opensAgain(now: now) + " " + Localized.text("Your words are kept and nothing was counted.")
        case .limit:
            return Localized.text("You have made as many as one person can for now.") + " " + opensAgain(now: now)
        case .short:
            let left = self.left ?? left ?? 0
            return left == 0
                ? Localized.text("You have none left. Your words are kept.")
                : Localized.text("You have %@ left, and this takes more. Your words are kept.", "\(left)")
        case .consent: return Localized.text("Cloud asks before a picture leaves your network. Your words are kept.")
        case .device:
            return Localized.text("Cloud only paints for a device Apple knows. This usually passes in a moment.")
                + " " + Self.nothingCounted
        case .account: return Localized.text("This usually passes in a moment.") + " " + Self.nothingCounted
        case .check:
            return Localized.text("Every picture is checked first, and nothing is painted without that.") + " "
                + Self.nothingCounted
        case .down: return Localized.text("Neither Google nor OpenAI paints right now.") + " " + Self.nothingCounted
        case .silent:
            return Localized.text("Your words are kept. If the picture was made, trying again brings it here.")
        case .tooMuch:
            return Localized.text(
                "It takes %@ characters and %@ pictures to start from at most.",
                CloudLimits.characters.formatted(), "\(CloudLimits.pictures)")
        case .wrong: return Localized.text("Try other words or another picture to start from.") + " " + Self.nothingCounted
        case .source: return Localized.text("A picture this starts from is no longer on this device.")
        case .room:
            return Localized.text("The picture is made and kept for you until tomorrow. Make some room and try again.")
        case .outdated: return Localized.text("Update Tailscode to make cloud pictures.")
        case .away: return Localized.text("Your words are kept. Look again later.")
        case .gone:
            return Localized.text("It was made and nobody came for it in a day. Trying again makes a new one.")
        case .other: return Localized.text("Your words are kept.") + " " + Self.nothingCounted
        }
    }

    /// The mark over it: a hand for a rule, a clock for a wait, and Cloud's own for whatever is Cloud's.
    public var symbol: String {
        switch kind {
        case .words, .unclear: return "hand.raised"
        case .closed, .limit: return "clock"
        case .source, .gone, .tooMuch, .wrong: return "photo"
        case .full, .short, .consent, .device, .account, .check, .down, .silent, .room, .outdated, .away, .other:
            return CloudWords.symbol
        }
    }

    /// Whether it is about waiting rather than about the picture.
    public var isWait: Bool {
        switch kind {
        case .closed, .limit, .down, .silent, .check: return true
        default: return false
        }
    }

    public static var nothingCounted: String { Localized.text("Nothing was counted.") }

    /// Both together, for a notice and a tile, which have one line.
    public var line: String { title }

    private func opensAgain(now: Date) -> String {
        guard let until, until > now else { return Localized.text("It opens again soon.") }
        return Localized.text(
            "It opens again: %@.", ScheduleWords.lowered(ScheduleWords.moment(until, now: now)))
    }

    private func closedSentence(left: Int?) -> String {
        let why: String
        if until == nil {
            why = Localized.text("Too many requests were against its rules. It stays closed until I have looked.")
        } else if reason == "many" {
            why = Localized.text("Too many requests today were turned down.")
        } else {
            why = Localized.text("Three requests today were against its rules.")
        }
        guard let left, left > 0 else { return why }
        return why + " "
            + (left == 1
                ? Localized.text("The picture you have left is kept.")
                : Localized.text("The %@ pictures you have are kept.", "\(left)"))
    }

    static func reasonSentence(_ reason: String?) -> String {
        switch reason {
        case "sexual": return Localized.text("It asks for nudity, which Cloud never makes.")
        case "child": return Localized.text("It puts a child into something Cloud never shows.")
        case "violence": return Localized.text("It asks for gore, which Cloud never makes.")
        case "hate": return Localized.text("It is meant to hurt or insult people, which Cloud never helps with.")
        case "self_harm": return Localized.text("It is about hurting yourself, which Cloud never shows.")
        case "copy": return Localized.text("It is too close to a work somebody else owns.")
        default: return Localized.text("The model turned it down for its content.")
        }
    }
}

extension CloudAct {
    public func title(machine: String? = nil) -> String {
        switch self {
        case .changeWords: return Localized.text("Change the Words")
        case .mistake: return Localized.text("This Is a Mistake")
        case .tryAgain: return Localized.text("Try Again")
        case .onMachine:
            return machine.map { Localized.text("Paint on %@ Instead", $0) }
                ?? Localized.text("Paint on Your Computer Instead")
        case .whenOpens: return Localized.text("Paint It When It Opens")
        case .look: return Localized.text("Ask Me to Look at It")
        case .more: return Localized.text("Get More Pictures")
        case .agree: return Localized.text("Read and Agree")
        }
    }
}

/// The way to the cloud from a picture a computer did not make.
extension CloudWords {
    public static var thisOne: String { Localized.text("Paint This One in the Cloud") }

    public static func thisOneDetail(_ count: Int, left: Int?) -> String {
        guard count > 0 else { return Localized.text("Free, in Max · leaves your network") }
        guard let left else { return Localized.text("Uses %@ · leaves your network", "\(count)") }
        return Localized.text("Uses %@ of %@ · leaves your network", "\(count)", "\(left)")
    }

    /// The heading over the computer's own models while it does not answer, in the place of what they cost.
    public static func onMachine(_ machine: String, isAway: Bool) -> String {
        isAway ? ImageGenJobWords.notAnswering(machine: machine) : onMachine(machine)
    }

    public static var machineAway: String {
        Localized.text("Your words are kept. Try again when it is back, or have this one painted in the cloud.")
    }
}

/// Going from one painter to the other with a picture that is there.
extension CloudWords {
    public static var finish: String { Localized.text("Finish in the Cloud") }

    public static var finishHint: String {
        Localized.text("The same picture, larger and cleaner. It leaves your network.")
    }

    public static let finishSymbol = "wand.and.rays"

    /// A picture's words painted by the cloud beside the computer's own.
    public static func sameWords(uses count: Int) -> String {
        count == 0
            ? Localized.text("Same Words in the Cloud · free in Max")
            : Localized.text("Same Words in the Cloud · uses %@", "\(count)")
    }

    /// A cloud picture's words painted by the computer, which is never counted.
    public static func sameWords(on machine: String) -> String { Localized.text("Same Words on %@", machine) }

    public static var sameWordsHint: String {
        Localized.text("Painted afresh from the same words, to put beside this one")
    }

    public static var oneFromEach: String { Localized.text("One from Each") }

    public static let oneFromEachSymbol = "square.split.2x1"

    public static func oneFromEachDetail(machine: String, uses count: Int, left: Int?) -> String {
        Localized.text("%@ and Cloud · %@", machine, uses(count, of: left))
    }

    public static var compare: String { Localized.text("Compare") }

    public static let compareSymbol = "arrow.left.arrow.right"

    /// What a press on Compare shows.
    public static func compareHint(_ other: ImageGenExhibit, machine: String) -> String {
        other.cloud == nil
            ? Localized.text("Show the one from %@", machine) : Localized.text("Show the one from the cloud")
    }
}

/// How much one request may hold. The server refuses more.
public enum CloudLimits {
    public static let characters = 4_000
    public static let pictures = 6
    /// The longest side a picture is scaled to before it leaves, which is as much as the models read.
    public static let side = 2_048
    /// How many can be asked for in one press.
    public static let several = 4
}
