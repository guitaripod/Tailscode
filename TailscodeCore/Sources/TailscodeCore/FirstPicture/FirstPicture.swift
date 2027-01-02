import CodingAgentKit
import Foundation

/// What somebody who has never made a picture on their own computer is shown, from the first look to
/// the moment the Studio opens: which computer, what it takes, one button, and how far it has come.
///
/// It is a value. `FirstPictureDesk` makes a new one whenever something is heard, and a client draws it
/// and hands back the action that was pressed.
public struct FirstPicture: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case looking
        case offer
        case working
        case trouble
        case impossible
        case ready
    }

    /// One plain thing worth knowing before the press, with its mark.
    public struct Fact: Sendable, Equatable {
        public let symbol: String
        public let words: String
    }

    public enum Act: Sendable, Equatable {
        case setUp
        case lookAgain
        /// Connects a first computer, for somebody who has none.
        case addServer
        /// Opens the server's own screen, where it is updated.
        case openServer(String)
        /// Has the picture painted in the cloud, now.
        case cloud
        /// Has the device itself paint it.
        case device
        /// Opens the device's own setup, where it can have the model and has not.
        case setUpDevice
        /// Takes the model off the device again.
        case removeDevice
        /// Shows what it takes to make them on a computer, to somebody the cloud was shown first.
        case computer
    }

    public struct Button: Sendable, Equatable {
        public let title: String
        public let act: Act
    }

    /// A computer that could be the one, when there is more than one.
    public struct Choice: Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let card: String?
        public let chosen: Bool
    }

    public var phase: Phase
    public var title: String
    public var body: String
    public var facts: [Fact] = []
    public var button: Button?
    /// The other way to a picture, under the first and quieter than it.
    public var second: Button?
    /// One line under the title of the second.
    public var secondNote: String?
    /// One more, where both the device and the cloud stand beside a computer, and the line under its title.
    public var third: Button?
    public var thirdNote: String?
    /// The way back to a computer, on a page the cloud leads. It stands where the way to one's own ComfyUI does.
    public var aside: Button?
    /// Why the computer never will, in a few words, for a page the cloud leads.
    var obstacle: String?
    /// The small print under the button, and while the computer works one thing worth knowing by the time it is done.
    public var note: String?
    /// How far the install has come, 0 to 1, while one runs or after one stopped.
    public var fraction: Double?
    /// The same in words: `11 of 25 GB, about 4 minutes left`.
    public var measure: String?
    public var choices: [Choice] = []
    public var canStop = false
    /// Whether the page is about the device itself, which nobody has a renderer of their own for.
    public internal(set) var isDevice = false
    /// The server the page is about, by its name in the saved ones.
    public var home: String?
    /// The renderer to open the Studio on, once there is one.
    public var endpoint: ForgeEndpoint?

    /// Where the picture that stands for the wait is between noise and finished. The first of it shows
    /// at once and the last of it is kept for the moment the machine answers.
    public var develops: Double {
        switch phase {
        case .looking: return 0
        case .offer, .impossible, .ready: return 1
        case .working, .trouble: return 0.08 + 0.80 * min(max(fraction ?? 0, 0), 1)
        }
    }

    /// Whether the noise in it moves: only while somebody's machine is at work.
    public var stirs: Bool { phase == .looking || phase == .working }

    public var spoken: String { ([title, measure, body] + facts.map(\.words)).compactMap { $0 }.joined(separator: ". ") }
}

/// A server and what it said.
struct PictureCandidate: Sendable, Equatable {
    let home: PictureServer
    let answer: PictureServerAnswer

    var offer: PictureOffer? {
        guard case .report(let report) = answer else { return nil }
        return PictureOffer(report)
    }

    private var rank: Int {
        switch answer {
        case .report: return offer?.rank ?? 6
        case .tooOld: return 4
        case .wantsPassword, .unreachable: return 6
        }
    }

    /// The best place to make pictures of those there are: one already at it, then the one with the
    /// most memory on its card, then one something can be done about: a card with no driver, a computer that is
    /// off. One that never will comes last. The order they are saved in decides between equals.
    static func best(of candidates: [PictureCandidate]) -> PictureCandidate? {
        candidates.enumerated().min { a, b in
            let left = (a.element.rank, -(a.element.offer?.memoryMB ?? 0), a.offset)
            let right = (b.element.rank, -(b.element.offer?.memoryMB ?? 0), b.offset)
            return left < right
        }?.element
    }
}

extension FirstPicture {
    public static var looking: FirstPicture {
        FirstPicture(phase: .looking, title: FirstPictureWords.title, body: Localized.text("Looking at your computers…"))
    }

    /// The face for the computer that was settled on, `snapshot` being what is known of an install there.
    static func reading(
        _ chosen: PictureCandidate?, among all: [PictureCandidate], snapshot: SetupSnapshot?, locale: Locale = .current
    ) -> FirstPicture {
        guard let chosen else {
            var face = FirstPicture(
                phase: .impossible, title: FirstPictureWords.title, body: FirstPictureWords.noServer,
                button: Button(title: FirstPictureWords.addServer, act: .addServer))
            face.obstacle = FirstPictureWords.unlimited
            return face
        }
        var face = reading(chosen, snapshot: snapshot, locale: locale)
        face.home = chosen.home.id
        let able = all.filter { $0.offer?.state == .open }
        if face.phase == .offer, able.count > 1 {
            face.choices = able.map {
                Choice(id: $0.home.id, name: $0.home.name, card: $0.offer?.card, chosen: $0.home.id == chosen.home.id)
            }
        }
        return face
    }

    private static func reading(_ chosen: PictureCandidate, snapshot: SetupSnapshot?, locale: Locale) -> FirstPicture {
        let name = chosen.home.name
        if let job = snapshot?.job ?? snapshot?.report?.job, !job.state.isSettled {
            return working(job, on: name, eta: snapshot?.eta, locale: locale)
        }
        if let snapshot, let failed = snapshot.failed { return stopped(failed, on: name) }
        switch chosen.answer {
        case .wantsPassword, .unreachable: return trouble(FirstPictureWords.away(name), FirstPictureWords.awayAdvice)
        case .tooOld:
            var face = trouble(FirstPictureWords.old(name), FirstPictureWords.oldAdvice(name))
            face.button = Button(title: Localized.text("Update %@", name), act: .openServer(chosen.home.id))
            return face
        case .report: break
        }
        guard let offer = chosen.offer else { return trouble(FirstPictureWords.away(name), FirstPictureWords.awayAdvice) }
        switch offer.state {
        case .ready:
            var face = FirstPicture(phase: .ready, title: FirstPictureWords.ready, body: FirstPictureWords.readyBody)
            face.endpoint = ForgeEndpoint(host: chosen.home.host, port: offer.port)
            return face
        case .working: return working(nil, on: name, eta: nil, locale: locale)
        case .blocked:
            return trouble(
                Localized.text("%@ is short of room", name), FirstPictureWords.room(freeMB: offer.freeMB, needMB: offer.needMB, locale: locale))
        case .impossible(let reason): return impossible(reason, offer: offer, on: name, locale: locale)
        case .open:
            if let failure = offer.lastFailure {
                return stopped(SetupJob(id: "", fix: PictureOffer.checkID, state: .failed, failure: failure), on: name)
            }
            return self.offer(offer, on: name, locale: locale)
        }
    }

    private static func offer(_ offer: PictureOffer, on name: String, locale: Locale) -> FirstPicture {
        var facts = [Fact(symbol: "desktopcomputer", words: [name, offer.card].compactMap { $0 }.joined(separator: " · "))]
        if let bytes = offer.bytes, bytes > 0 {
            facts.append(Fact(symbol: "arrow.down.circle", words: FirstPictureWords.download(bytes, locale: locale)))
        }
        facts.append(Fact(symbol: "lock", words: FirstPictureWords.network))
        return FirstPicture(
            phase: .offer, title: FirstPictureWords.title, body: Localized.text("Describe a picture and %@ paints it.", name), facts: facts,
            button: Button(title: Localized.text("Set Up"), act: .setUp), note: FirstPictureWords.contents)
    }

    static func working(_ job: SetupJob?, on name: String, eta: TimeInterval?, locale: Locale) -> FirstPicture {
        let starting = job?.step == "start"
        var face = FirstPicture(
            phase: .working, title: Localized.text("Setting up %@", name),
            body: Localized.text("You can leave the app. It goes on without you."))
        face.fraction = job?.fraction
        face.measure = starting
            ? Localized.text("Starting it for the first time") : job.flatMap { SetupReading.jobLine($0, eta: eta, locale: locale) }
        face.note = FirstPictureWords.lesson(at: starting ? 1 : job?.fraction ?? 0)
        face.canStop = true
        return face
    }

    static func stopped(_ job: SetupJob, on name: String) -> FirstPicture {
        var face = trouble(Localized.text("Setting up %@ stopped", name), FirstPictureWords.failure(job.failure))
        face.fraction = job.fraction
        face.button = Button(title: Localized.text("Go On"), act: .setUp)
        return face
    }

    /// The press reached the machine and nothing came of it.
    static func unbegun(on name: String) -> FirstPicture {
        trouble(Localized.text("%@ did not start setting up", name), FirstPictureWords.awayAdvice)
    }

    static func trouble(_ title: String, _ body: String) -> FirstPicture {
        FirstPicture(
            phase: .trouble, title: title, body: body, button: Button(title: FirstPictureWords.lookAgain, act: .lookAgain))
    }

    /// The press is on its way to the machine, which has not said anything yet.
    static func begun(on name: String, home: String? = nil) -> FirstPicture {
        var face = working(nil, on: name, eta: nil, locale: .current)
        face.home = home
        face.canStop = false
        face.fraction = 0
        face.measure = Localized.text("Starting")
        return face
    }

    static func impossible(_ reason: String, offer: PictureOffer, on name: String, locale: Locale) -> FirstPicture {
        var face = FirstPicture(
            phase: .impossible, title: FirstPictureWords.impossibleTitle(reason, name),
            body: FirstPictureWords.impossible(
                reason, name: name, memoryMB: offer.memoryMB, system: offer.system, locale: locale),
            button: Button(title: FirstPictureWords.lookAgain, act: .lookAgain))
        face.obstacle = FirstPictureWords.obstacle(reason, name)
        return face
    }
}

/// Every sentence of the first setup.
public enum FirstPictureWords {
    public static var title: String { Localized.text("Make pictures on your own computer") }
    static var ready: String { Localized.text("Ready to paint") }
    static var readyBody: String { Localized.text("Describe the first one.") }
    static var told: String { Localized.text("You can leave the app. You hear from it when this is done.") }
    static var readyAsked: String { Localized.text("Your first picture is next.") }
    public static var lookAgain: String { Localized.text("Look Again") }
    static var addServer: String { Localized.text("Add a Computer") }
    public static var ownRenderer: String { Localized.text("I already have ComfyUI") }
    /// The way to the questions somebody new to this has (`FirstPictureAnswer`).
    public static var howItWorks: String { Localized.text("How It Works") }
    public static var stop: String { Localized.text("Stop") }
    public static var stopTitle: String { Localized.text("Stop setting it up?") }
    public static var stopBody: String { Localized.text("What was downloaded so far is deleted.") }
    public static var goOn: String { Localized.text("Go On") }
    /// Over the starters, while there is nothing to do but wait.
    public static var chooseFirst: String { Localized.text("What should the first one be?") }
    /// The same once one is chosen. `paints` is whether this copy may ask for a picture by itself then.
    public static func chosenFirst(paints: Bool) -> String {
        paints
            ? Localized.text("It is painted as soon as this is done.")
            : Localized.text("It will be in the box when this is done.")
    }

    /// In the empty line under the ideas.
    public static var ownWords: String { Localized.text("Or a picture of your own") }
    /// Said once, as the first picture lands.
    public static var firstLanded: String { Localized.text("Your first picture. Now change it with a few words.") }
    static var network: String { Localized.text("What you make stays on your network") }

    static var cloudTitle: String { Localized.text("Make your first picture") }
    static var cloudBody: String { Localized.text("Say what it is, and it is painted here.") }
    static var cloudNow: String { Localized.text("Make a Picture Now") }
    static var cloudInstead: String { Localized.text("Make One in the Cloud Now") }
    /// While a computer is still being set up, for the picture that waits for it.
    static var cloudMeanwhile: String { Localized.text("Paint It Now, in the Cloud") }
    /// Said as a computer takes over from the cloud.
    public static func computerPaints(_ name: String) -> String {
        Localized.text("%@ is ready and paints from now on", name)
    }
    public static var useComputer: String { Localized.text("Use a computer of your own") }
    static var unlimited: String { Localized.text("A Linux PC with an NVIDIA card makes them without limit") }

    /// Why a computer never will, as one of three facts. Nil for a reason that somebody can do something about,
    /// which keeps its own page.
    static func obstacle(_ reason: String, _ name: String) -> String? {
        switch reason {
        case "system": return Localized.text("%@ can't: it takes Linux and an NVIDIA card", name)
        case "card": return Localized.text("%@ can't: it has no NVIDIA card", name)
        case "smallCard": return Localized.text("%@ can't: its graphics card is too small", name)
        case "services": return Localized.text("%@ can't: it has no systemd", name)
        default: return nil
        }
    }

    /// What the download is and what it takes on a line people know the speed of: `23 GB download,
    /// about 33 minutes at 100 Mbit/s`.
    static func download(_ bytes: Int64, locale: Locale = .current) -> String {
        Localized.text(
            "%1$@ download, %2$@ at 100 Mbit/s", SetupFormat.bytes(bytes, locale: locale),
            SetupFormat.duration(seconds: Double(bytes) * 8 / 100_000_000, locale: locale))
    }

    static func price(_ price: FirstPicture.Reader.Price) -> String {
        switch price {
        case .free: return Localized.text("Free, however many you make")
        case .week: return Localized.text("Free during your Pro week, then part of Pro")
        case .pro: return Localized.text("Setting up is free. Making pictures is part of Pro")
        }
    }

    /// One thing worth knowing for each stretch of the wait, so that by the time the machine is ready its owner
    /// knows what the picture over the words was doing and how to ask for one.
    static func lesson(at fraction: Double) -> String {
        switch fraction {
        case ..<0.2:
            return Localized.text("Most of the download is the model, which has learnt from pictures and the words that go with them.")
        case ..<0.45:
            return Localized.text("A model paints by clearing noise a little at a time, the way the picture here is doing.")
        case ..<0.7:
            return Localized.text("Say what is in the picture, where it stands and what the light is like. Two sentences are plenty.")
        case ..<0.95:
            return Localized.text("Name how it is made too: a photograph, a watercolour, a still from a film.")
        default:
            return Localized.text("The first picture takes the longest, because the model has to be loaded first.")
        }
    }

    static var contents: String {
        Localized.text("Installs ComfyUI and the Qwen image model, which is for personal and research use only.")
    }

    static var noServer: String {
        Localized.text("Connect a Linux computer with an NVIDIA graphics card, and it is set up from here.")
    }

    static func away(_ name: String) -> String { Localized.text("%@ is not answering", name) }
    static var awayAdvice: String { Localized.text("Check that it is on and that Tailscale is connected.") }
    static func old(_ name: String) -> String { Localized.text("%@ needs its update first", name) }

    static func oldAdvice(_ name: String) -> String {
        Localized.text("The newest server on %@ can set this up by itself.", name)
    }

    static func room(freeMB: Int64?, needMB: Int64?, locale: Locale = .current) -> String {
        guard let freeMB, let needMB else { return Localized.text("There is not enough room on the disk.") }
        return Localized.text(
            "It takes %1$@ of disk and %2$@ is free.", SetupFormat.megabytes(needMB, locale: locale),
            SetupFormat.megabytes(freeMB, locale: locale))
    }

    static func failure(_ reason: String?) -> String {
        switch reason {
        case "noDisk": return Localized.text("The disk filled up. Make some room and go on: nothing is fetched twice.")
        case "driver":
            return Localized.text("Its NVIDIA driver is too old for this. Update the driver, restart the computer and go on.")
        case "service":
            return Localized.text("Everything is there, but it did not start. Going on tries again.")
        default: return Localized.text("The download was interrupted. It goes on from where it stopped.")
        }
    }

    static func impossibleTitle(_ reason: String, _ name: String) -> String {
        switch reason {
        case "taken": return Localized.text("%@ has something there already", name)
        case "tailnet": return Localized.text("%@ is not on Tailscale", name)
        case "driver": return Localized.text("%@ needs its graphics driver", name)
        default: return Localized.text("%@ can't make pictures", name)
        }
    }

    /// `system` is the Linux it runs, by the name in its `os-release`.
    static func impossible(_ reason: String, name: String, memoryMB: Int64?, system: String? = nil, locale: Locale) -> String {
        switch reason {
        case "system":
            return Localized.text("Setting this up takes a Linux PC with an NVIDIA graphics card. ComfyUI you installed yourself works on any computer.")
        case "card": return Localized.text("It has no NVIDIA graphics card that answers. One with 8 GB of memory or more will do.")
        case "driver":
            return ["ubuntu", "pop", "linuxmint", "zorin", "elementary"].contains(system ?? "")
                ? Localized.text("It has an NVIDIA card with no driver running. Open Additional Drivers on it, pick the recommended one and restart it. This page goes on by itself.")
                : Localized.text("It has an NVIDIA card with no driver running. An agent there can help install it, and then the computer needs a restart. This page goes on by itself.")
        case "smallCard":
            return Localized.text(
                "Its graphics card has %@ of memory, and the model needs 8 GB.", SetupFormat.megabytes(memoryMB ?? 0, locale: locale))
        case "services": return Localized.text("It has no systemd for your user, which is what would keep it running.")
        case "tailnet":
            return Localized.text("ComfyUI has no password, so it is only ever opened to your Tailscale network. Connect the computer to it first.")
        case "taken":
            return Localized.text("Something else already answers where ComfyUI would. If it is your ComfyUI, start it so that other devices can reach it.")
        default: return Localized.text("Something about it is in the way, and this version of the app has no words for it.")
        }
    }
}
