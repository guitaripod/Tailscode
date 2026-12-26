import CodingAgentKit
import Foundation

/// One errand the empty surface offers. It is not a canned prompt so much as the first half of a
/// sentence: the words land in the composer with the caret at their end, and the person finishes
/// them. A built-in is never sent by touching it — a question the app wrote and sent on its own
/// behalf is the one thing a quick ask must never do — while an action the person wrote may send
/// at once, because then the words are theirs.
public struct QuickAskStarter: Sendable, Equatable, Identifiable {
    /// What a row opens before the words are the person's again.
    public enum Opening: String, Sendable, Equatable {
        case none
        case photos
        case camera
        case files
    }

    /// What the aim must be able to do for the row to be offered at all.
    public enum Need: String, Sendable, Equatable {
        case nothing
        case attachments
        case vision
        case camera
    }

    public let action: QuickAskAction

    public init(action: QuickAskAction) {
        self.action = action
    }

    public var id: String { action.id }
    public var symbol: String { action.symbol }
    public var glyph: String { action.glyph }
    public var title: String { action.title }
    public var detail: String { action.detail }
    public var prompt: String { action.prompt }

    public var opens: Opening {
        for gather in action.gathers {
            switch gather {
            case .photo: return .photos
            case .camera: return .camera
            case .file: return .files
            case .session, .screen: continue
            }
        }
        return .none
    }

    public var needs: Need {
        switch opens {
        case .photos: return .vision
        case .camera: return .camera
        case .files: return .attachments
        case .none: return .nothing
        }
    }
}

/// The empty surface's argument for itself. A composer with nothing in it and no explanation is a
/// text box; these rows are what say that the thing on the other end reads pictures, makes them,
/// searches, fixes and fetches — that a quick ask is a way into everything the agent can do and
/// not only a place to type a question. They are the person's actions (`QuickAskActions`), offered
/// against what the current aim and surface can take, so the list is never a menu of
/// disappointments, and what this device reaches for floats to the top without ever hiding the
/// rest.
public enum QuickAskStarters {
    /// The app's own rows, whatever the person has done with them.
    public static var all: [QuickAskStarter] {
        QuickAskBuiltIns.starters.map(QuickAskStarter.init(action:))
    }

    /// The rows this aim can honour, most recently used first and the person's own order behind
    /// them. A recent row that the current aim cannot carry out is dropped like any other: what
    /// this device reached for last is a preference, never a promise the model has to keep.
    public static func offered(
        for abilities: ModelAbilities, surface: QuickAskSurfaceAbilities = .phone,
        recents: [String] = QuickAskStarterRecents.recent(),
        actions: [QuickAskAction] = QuickAskActions.visible()
    ) -> [QuickAskStarter] {
        let capable = actions.filter {
            $0.offer == .always && $0.isOffered(abilities: abilities, surface: surface)
        }.map(QuickAskStarter.init(action:))
        let ranked = recents.compactMap { id in capable.first { $0.id == id } }
        return ranked + capable.filter { starter in !ranked.contains { $0.id == starter.id } }
    }

    public static func starter(id: String) -> QuickAskStarter? {
        QuickAskActions.action(id: id).map(QuickAskStarter.init(action:))
    }
}

/// Which errands this device reaches for. Ordinary recency, kept small: the point is that the two
/// or three things somebody actually does with a quick ask stop being the two or three rows they
/// have to look for.
public enum QuickAskStarterRecents {
    nonisolated(unsafe) private static let defaults = UserDefaults.standard
    private static let key = "tailscode.quickask.starters"
    public static let capacity = 3

    public static func recent() -> [String] {
        defaults.stringArray(forKey: key) ?? []
    }

    public static func record(_ id: String) {
        var kept = recent().filter { $0 != id }
        kept.insert(id, at: 0)
        defaults.set(Array(kept.prefix(capacity)), forKey: key)
    }

    public static func clear() {
        defaults.removeObject(forKey: key)
    }
}

/// The questions already asked here. A quick ask mints an ordinary conversation with no project
/// directory, which is exactly what makes it findable again: the surface can offer the last few
/// back without a listing of its own, so a lookup that turned into something worth continuing is
/// one touch away instead of somewhere in the chat list.
public enum QuickAskRecents {
    public static let capacity = 3

    /// The recent asks on one server: newest first, project chats and subagent transcripts left
    /// out, and nothing invented for a server that has never been asked anything.
    public static func asks(
        among entries: [SessionEntry], profileID: String, limit: Int = capacity
    ) -> [SessionEntry] {
        entries
            .filter {
                $0.profileID == profileID && $0.session.directory == nil
                    && !$0.session.isSubagent
            }
            .sorted { $0.session.updatedAt > $1.session.updatedAt }
            .prefix(limit)
            .map { $0 }
    }
}

/// What the one prompt box on a client's front door is aimed at.
///
/// A desktop takes a key from the whole machine, so its quick ask is a window that arrives over
/// whatever was in front. A phone has no key to take and no window to arrive in — but it already
/// has a prompt box sitting at the bottom of its front door, and a question differs from the thing
/// typed there in exactly one way: it has no project. So the phone's quick ask is that same box in
/// its other lane, and the switch between them is the whole gesture: no sheet to summon, no second
/// composer to learn, and the words survive the flip because each lane keeps its own draft.
///
/// The two lanes are told apart by what they aim at rather than by what they can do: `chat` starts
/// a conversation in a project, `ask` starts one on a machine with the ask's own model — and both
/// send pictures, files and slash commands, because a lookup and an errand are the same gesture.
public enum QuickAskLane: String, Sendable, CaseIterable {
    case chat
    case ask
    case image
    case video

    /// The lanes in the order a flip walks them, which is also the order a swipe reads them:
    /// the everyday lane first, the question beside it, and the two that spend another machine's
    /// card last — the most deliberate flip is the longest one, and the cheaper of the two comes
    /// first because seconds of a card and minutes of one are not the same decision.
    public static var order: [QuickAskLane] { allCases }

    /// Whether this lane needs a machine with a card behind it before it means anything.
    public var needsRenderer: Bool {
        switch self {
        case .chat, .ask: return false
        case .image, .video: return true
        }
    }

    /// The lanes worth showing on a device that knows what it knows.
    ///
    /// This is the whole of why the switch has no setting: a lane is not turned on, it is either
    /// backed by a machine or it is not. The video lane stays whatever the answer is, because it
    /// is the road to pointing at that machine in the first place — a door that vanishes before
    /// anyone has walked through it is a feature nobody can find. A picture is
    /// first set up in the Studio, which is always on the menu, so its lane arrives with the renderer.
    public static func offered(imaging: Bool) -> [QuickAskLane] {
        order.filter { $0 != .image || imaging }
    }

    /// The lane after this one, wrapping, among the lanes actually on offer — a walk must never
    /// land somewhere the switch is not drawing.
    public var toggled: QuickAskLane { advanced(by: 1) }

    public func advanced(by steps: Int, among lanes: [QuickAskLane] = QuickAskLane.order)
        -> QuickAskLane
    {
        let all = lanes.isEmpty ? Self.order : lanes
        guard let index = all.firstIndex(of: self) else { return all[0] }
        let count = all.count
        return all[((index + steps) % count + count) % count]
    }

    /// The word the switch wears. Three lanes cannot share one static label, so the switch
    /// states the lane in force — which is also the one fact the bar owes the reader.
    public var word: String {
        switch self {
        case .chat: return Localized.text("Chat")
        case .ask: return Localized.text("Ask")
        case .image: return Localized.text("Image")
        case .video: return Localized.text("Video")
        }
    }

    /// The switch's symbol on the Apple clients: the lane's own face, so the pill reads at a
    /// glance before the word does. Video wears the forge's one symbol everywhere it appears.
    public var symbol: String {
        switch self {
        case .chat: return "bubble.left"
        case .ask: return "sparkle"
        case .image: return ImageGenEntryPoint.symbol
        case .video: return ForgeEntryPoint.symbol
        }
    }

    public var placeholder: String {
        switch self {
        case .chat: return Localized.text("Start a new chat…")
        case .ask: return Localized.text("Ask anything — no project, no setup")
        case .image: return Localized.text("Describe the image…")
        case .video: return Localized.text("Describe the video…")
        }
    }

    /// What the send control promises. Two lanes send words to a machine that answers in words;
    /// the third spends minutes of another machine's card, and a control that says so is the
    /// difference between a flip nobody noticed and a render nobody meant.
    public var sendLabel: String {
        switch self {
        case .chat, .ask: return Localized.text("Send")
        case .image, .video: return Localized.text("Render")
        }
    }

    /// The settings the video lane wears as chips over the box — every value the board can walk
    /// by itself, in the board's own order, so the composer and the forge surface never disagree
    /// about what a render is made from.
    public static var videoChips: [ForgeField] {
        ForgeField.allCases.filter(\.isCyclable)
    }

    /// The settings the image lane wears as chips over the box — the same three the studio
    /// walks, so the composer and the surface never disagree about what a picture is made from.
    public static var imageChips: [ImageGenField] { ImageGenField.allCases }

    /// What a screen reader is told the switch is, said as the state it is in. A toggle that reads
    /// out its verb instead of its state leaves the one fact a blind reader came for unsaid.
    public var spoken: String {
        switch self {
        case .chat:
            return Localized.text(
                "Chat lane. Sending starts a chat in the project named beside this switch.")
        case .ask:
            return Localized.text(
                "Quick ask on. Sending asks the named machine with no project, on the model this ask remembers."
            )
        case .image:
            return Localized.text(
                "Image lane. Sending paints a picture on the machine with the card, with the settings named over this box."
            )
        case .video:
            return Localized.text(
                "Video lane. Sending renders a video on the machine with the card, with the settings named over this box."
            )
        }
    }
}

/// The flip as a gesture: a horizontal swipe on the prompt box walks the lanes, with enough
/// travel demanded that a scroll begun on the bar never changes where a send goes. The
/// arithmetic is Core's so the feel is a fact rather than a per-client guess: the distance that
/// commits, the fraction of a drag the bar visibly follows, and how far it leans before the
/// spring takes over. A desktop has no swipe to give — its pointer flips the switch — so only
/// the phone reads these.
public enum ComposerLaneSwipe {
    /// Points of travel that commit a flip. More than a scroll's sideways wobble, less than a
    /// third of any phone's width, so the gesture is deliberate and still cheap.
    public static let threshold: Double = 64
    /// How much of the finger's travel the bar visibly follows, so the drag reads as weight
    /// rather than as the bar leaving.
    public static let follow: Double = 1.0 / 3.0
    /// The farthest the bar leans, in points, however far the finger goes.
    public static let lean: Double = 28

    /// How far the bar draws itself displaced for a drag of `translation` points.
    public static func offset(for translation: Double) -> Double {
        let eased = translation * follow
        return max(-lean, min(lean, eased))
    }

    /// The lane a completed drag lands in, or nil for travel that stayed under the threshold.
    /// Dragging left pulls the next lane in; dragging right pulls the previous one back — among
    /// the lanes this client is actually drawing, so a swipe can never land on one the switch
    /// does not show.
    public static func landed(
        _ lane: QuickAskLane, translation: Double, among lanes: [QuickAskLane] = QuickAskLane.order
    ) -> QuickAskLane? {
        guard abs(translation) >= threshold else { return nil }
        return lane.advanced(by: translation < 0 ? 1 : -1, among: lanes)
    }
}

/// The words the empty ask lane argues for itself with, and the ones its recents wear. Held here
/// rather than in a client so the offer and the memory are described the same way wherever the
/// lane is drawn — a sheet summoned over a docked bar, or rows down a summoned panel.
public enum QuickAskWords {
    public static var offer: String { Localized.text("Try") }
    public static var asked: String { Localized.text("Asked here") }
    public static var untitled: String { Localized.text("Untitled question") }
    public static var noServers: String { Localized.text("Add a server to ask anything") }
    public static var setAside: String { Localized.text("Not this") }
}

/// What the surface is doing with the question in it. The words are the whole point: a quick ask
/// that is waiting says which machine it is waiting on, and one that failed says so where the
/// asking happened rather than as an alert on whatever screen a dismissal revealed.
public enum QuickAskComposition {
    /// Whether there is anything to send. Attachments alone are a send — a picture handed over
    /// with no words is a question, and the agent can be trusted to see it.
    public static func canSend(text: String, attachments: Int) -> Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachments > 0
    }

    /// What a picture or file waiting in the composer is called once the aim can no longer take
    /// it, said as the thing that happened rather than as an error somebody made.
    public static func droppedNotice(count: Int) -> String {
        count == 1
            ? Localized.text("The attachment was removed — this model can't read it.")
            : Localized.text("%@ attachments were removed — this model can't read them.", "\(count)")
    }

    public static func waitingTitle(server: String) -> String {
        Localized.text("Asking %@…", server)
    }
}
