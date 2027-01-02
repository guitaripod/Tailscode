import Foundation

/// Every feature that is in beta. A feature leaves beta by its case being deleted, so every client
/// loses its mark together; nothing else decides what wears one.
public enum BetaFeature: String, Sendable, CaseIterable {
    case delegate
    case voiceCall
    case masters
    case device
    case peers
    case pictureStory
    case deviceImages

    /// Alpha is the stage before beta: the mark says the feature is here to be looked at, not
    /// relied on. One catalog, two capsules.
    public enum Stage: String, Sendable {
        case beta
        case alpha

        public var badge: String { Localized.text(rawValue.uppercased()) }
        public var label: String { Localized.text(rawValue.capitalized) }
        public var spoken: String { Localized.text("%@.", label) }
    }

    public var stage: Stage {
        switch self {
        case .device: return .alpha
        default: return .beta
        }
    }

    public var card: BetaCard {
        switch self {
        case .delegate: return Self.delegateCard
        case .voiceCall: return Self.voiceCallCard
        case .masters: return Self.mastersCard
        case .device: return Self.deviceCard
        case .peers: return Self.peersCard
        case .pictureStory: return Self.pictureStoryCard
        case .deviceImages: return Self.deviceImagesCard
        }
    }

    private static var pictureStoryCard: BetaCard {
        BetaCard(
            name: Localized.text("Picture stories"),
            symbol: "photo.stack",
            glyph: "▤",
            title: Localized.text("Picture stories are in beta"),
            lead: Localized.text("A turn's pictures as a few named scenes, newest first, instead of one long grid."),
            paragraphs: [
                pictureStoryWriter.how,
                Localized.text(
                    "It is beta because a model this small names some scenes loosely. The pictures, their order and every number come from the turn itself."),
            ],
            works: [
                Localized.text("Every picture is still under All"),
                Localized.text("A long turn is named from its newest scenes back"),
            ],
            rough: [
                Localized.text("Some scene names are vague or miss the point"),
                pictureStoryWriter.without,
            ],
            changes: [],
            reportName: Localized.text("Tailscode's log on this device"))
    }

    /// Who names a picture story's scenes on this system, and what the page does where nobody can.
    private static var pictureStoryWriter: (how: String, without: String) {
        #if os(Linux)
            (
                Localized.text(
                    "The app splits the pictures into scenes where the agent spoke, and Your model names each one from what the agent said. It is asked only about the scenes you scroll to, once each, and never loaded for it."),
                Localized.text("Without Your model, scenes use the agent's own words")
            )
        #else
            (
                Localized.text(
                    "The app splits the pictures into scenes where the agent spoke, and Apple Intelligence names each one from what the agent said. It all happens on this device, and no model on your servers is asked."),
                Localized.text("Without Apple Intelligence, scenes use the agent's own words")
            )
        #endif
    }

    private static var deviceImagesCard: BetaCard {
        BetaCard(
            name: Localized.text("On-Device Images"), symbol: "camera.aperture", glyph: "◉",
            title: Localized.text("On-Device Images is in beta"),
            lead: Localized.text("The device paints the picture itself with FLUX.2 [klein], with no computer, no cloud and no network."),
            paragraphs: [
                Localized.text(
                    "The model runs on the device's own graphics chip. It is opened while you write, so a picture starts as soon as you press, and it is closed again a minute and a half after the last one."),
                Localized.text(
                    "It is in beta because a phone is a small place for a model this size: pictures are square and 512 pixels wide, they are painted one at a time, and only while the app is in front."),
            ],
            works: [
                Localized.text("Pictures from words, and edits of a picture you already have"),
                Localized.text("The Studio's own queue, shelf and notices"),
                Localized.text("Prompts and pictures never leave the device"),
            ],
            rough: [
                Localized.text("Square only, 512 by 512 pixels"),
                Localized.text("An edit reads one picture, at half that size"),
                Localized.text("Painting stops when you leave the app and starts again when you are back"),
                Localized.text("It needs iOS 27, 12 GB of memory, an A19 Pro or M5 chip or newer, and 4 GB of storage"),
            ],
            changes: [],
            reportName: Localized.text("Tailscode's log on this device"))
    }

    private static var peersCard: BetaCard {
        BetaCard(
            name: Localized.text("Model peers"),
            symbol: "person.2.wave.2",
            glyph: "◆",
            title: Localized.text("Model peers are in beta"),
            lead: Localized.text("@ other models, on this machine or another, and this chat's model leads them."),
            paragraphs: [
                Localized.text(
                    "Each model you @ runs as its own peer, on the server you picked it from, and its card under the lead's answer shows what it is doing, what it costs and what it found. The lead reads their answers and decides what to keep."),
                Localized.text(
                    "It is beta because a lot has to line up across machines: each server needs tailscode-server 1.72 or newer, an agent that runs the model, and credit or a plan with its provider. When a provider says no, the card says why and when it takes requests again."),
                Localized.text(
                    "When a peer does the wrong thing, or a card says something that isn't so, the server log on the peer's machine has the run."),
            ],
            works: [
                Localized.text("Peers run at the same time, on any of your servers"),
                Localized.text("Stop ends the lead and its peers; each card's ■ stops one"),
                Localized.text("A refused model is ranked last in the @ list, with its reason"),
            ],
            rough: [
                Localized.text("The lead's own failure still shows its agent's words"),
                Localized.text("No Peers sheet, Live Activity or Colosseum entry yet"),
                Localized.text("Every server in the chat needs tailscode-server 1.72 or newer"),
            ],
            changes: [],
            reportName: Localized.text("tailscode-server on the peer's machine"))
    }

    private static var deviceCard: BetaCard {
        BetaCard(
            name: Localized.text("iPhone Duo"), symbol: "iphone", glyph: "▯",
            title: Localized.text("The iPhone Duo is in alpha"),
            lead: Localized.text("The Mac's own Duo, with your apps and data — early, and not yet a daily driver."),
            paragraphs: [
                Localized.text(
                    "This is the Mac's real iPhone Duo simulator, not a picture of one. Opening the tool takes over that device and streams it to the Studio, so the apps already installed there — and their data — are the ones you use. The Mac has to be awake and reachable on the tailnet."),
                Localized.text(
                    "Alpha means the seams still show. The input path is live, but a 60 Hz simulator and a 60 fps picture set the ceiling; gestures, keys and hardware buttons are still being tuned; and a physical iPhone is a different lane."),
                Localized.text(
                    "Use it to try the device and its controls, not to trust it with work you cannot redo. When something is wrong, the Mac's previewd log has the whole story."),
            ],
            works: [
                Localized.text("The Mac's default Duo, with its own apps and data"),
                Localized.text("Live touch, Home, Switcher, Lock, volume, Siri and the side button"),
                Localized.text("Turn, Pose and the 0–180° fold slider"),
            ],
            rough: [
                Localized.text("60 fps at most; the simulator does not expose 120"),
                Localized.text("Gestures, keys and hardware buttons are still being tuned"),
                Localized.text("A physical iPhone is not this lane; this is the Duo simulator"),
                Localized.text("The Mac must be awake and on the tailnet"),
            ],
            changes: [],
            reportName: Localized.text("the Mac's previewd log"),
            stage: .alpha)
    }

    private static var delegateCard: BetaCard {
        BetaCard(
            name: Localized.text("Delegate"),
            symbol: DelegateEntryPoint.symbol,
            glyph: DelegateEntryPoint.glyph,
            title: Localized.text("Delegate is in beta"),
            lead: Localized.text("Hand bounded tasks to your own cheaper models and read the verified result."),
            paragraphs: [
                Localized.text(
                    "Delegate is new and still being shaped. It does real work every day, and what it learns there changes it: the packet, the ladder, the words a run is told in and the tier a class starts at will keep moving between releases until the feature is right."),
                Localized.text(
                    "Beta does not mean pretend. A run is real work on your machine — every attempt is verified before its patch lands, and a patch lands unstaged in your working tree, so read it the way you would read a pull request before you keep it."),
                Localized.text(
                    "When a run, a rung or a sentence here gets something wrong, that is worth reporting: this stage exists to hear it, and the dispatcher's own log on that machine carries every word a report needs."),
            ],
            works: [
                Localized.text("Every attempt is verified before its patch lands"),
                Localized.text("A patch lands unstaged in your working tree; nothing is committed for you"),
            ],
            rough: [
                Localized.text("The packet, the ladder and the tier a class starts at keep moving between releases")
            ],
            changes: [],
            reportName: Localized.text("the dispatcher's own log on that machine"))
    }

    private static var mastersCard: BetaCard {
        BetaCard(
            name: MasterWords.title,
            symbol: "person.crop.rectangle.stack",
            glyph: "◈",
            title: Localized.text("Masters are in beta"),
            lead: Localized.text("Standing roles on your machine whose every task starts fresh with what they know."),
            paragraphs: [
                Localized.text(
                    "A master keeps a charter, a notebook and a journal on your machine. Each task is a new conversation that begins with them, so nothing depends on one long chat surviving."),
                Localized.text(
                    "The notebook changes only by your hand: a finished task proposes notes, and you accept or skip each one."),
            ],
            works: [
                Localized.text("Every task starts with the master’s brief"),
                Localized.text("Nothing reaches the notebook until you accept it"),
                Localized.text("Guards run on their own clock and say when one starts failing"),
            ],
            rough: [
                Localized.text("Claude Code machines only, on tailscode-server 1.37 or newer"),
                Localized.text("A debrief costs one extra turn"),
                Localized.text("What a master is made of may still change between releases"),
            ],
            changes: [],
            reportName: Localized.text("tailscode-server on that machine"))
    }

    private static var voiceCallCard: BetaCard {
        BetaCard(
            name: VoiceCallEntryPoint.title,
            symbol: VoiceCallEntryPoint.symbol,
            glyph: VoiceCallEntryPoint.glyph,
            title: Localized.text("Calls are in beta"),
            lead: Localized.text("Speak to this chat and it types what you say, as you say it."),
            paragraphs: [
                Localized.text(
                    "A voice model on your own server's GPU listens and writes down your words, and each finished sentence of three words or more goes to the agent in this chat as an ordinary message, exactly as if you had typed it."),
                Localized.text(
                    "It does not talk back, on purpose: the model that listens is not good enough at talking, so it stays quiet, and a chime says when the agent has finished."),
                Localized.text(
                    "What it heard is shown as it arrives and is sometimes wrong, so the agent gets what was heard; nothing leaves your tailnet, because the audio runs from this device to your own machine and nowhere else."),
            ],
            works: [
                Localized.text("Your words are typed into the chat as you speak"),
                Localized.text("What it heard is shown on the strip as it arrives"),
                Localized.text("A chime says when the agent has finished"),
            ],
            rough: [
                Localized.text("It mishears now and then, and the agent gets what it heard"),
                Localized.text("A pause in the middle of a request can split it into two messages"),
                Localized.text("It does not talk back and cannot stop the agent; use the chat for that"),
                Localized.text("English only"),
                Localized.text(
                    "Needs an NVIDIA GPU with about %@ on your server",
                    SetupFormat.megabytes(VoiceRequirements.gpuMemoryMB)),
            ],
            changes: [],
            reportName: Localized.text("voice-bridge on that machine (journalctl --user -u voice-bridge)"))
    }
}

/// One thing that changed in a feature since an older release, in a sentence. Authored only where
/// there is a real change to report.
public struct BetaChange: Sendable, Equatable {
    public let since: SoftwareVersion
    public let line: String

    public init(since: SoftwareVersion, line: String) {
        self.since = since
        self.line = line
    }
}

/// Everything a client says about a feature in beta. A client draws these fields and invents no word.
public struct BetaCard: Sendable, Equatable {
    public let name: String
    public let symbol: String
    public let glyph: String
    public let title: String
    public let lead: String
    public let paragraphs: [String]
    public let works: [String]
    public let rough: [String]
    /// Newest first. Empty when there is nothing real to report, and the card then shows no such section.
    public let changes: [BetaChange]
    /// Where the feature's log lives, in words a person can act on.
    public let reportName: String
    public let stage: BetaFeature.Stage

    public init(
        name: String, symbol: String, glyph: String, title: String, lead: String,
        paragraphs: [String], works: [String], rough: [String], changes: [BetaChange],
        reportName: String, stage: BetaFeature.Stage = .beta
    ) {
        self.name = name
        self.symbol = symbol
        self.glyph = glyph
        self.title = title
        self.lead = lead
        self.paragraphs = paragraphs
        self.works = works
        self.rough = rough
        self.changes = changes
        self.reportName = reportName
        self.stage = stage
    }

    /// What a screen reader hears where a sighted person sees the capsule.
    public var spoken: String {
        Localized.text("%@. %@ is new; open this to read what that means.", stage.label, name)
    }
}
