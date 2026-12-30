import AppKit
import TailscodeCore

/// One tile on the shelf: a render on its way or one that did not arrive, a picture made this
/// session, or one the machine kept. The shelf is one list whichever lane it is in (pictures and
/// clips differ only in the poster a tile draws and the badge it wears), so a lane contributes these
/// and the shell draws them.
struct StudioShelfItem: Equatable, Sendable, Identifiable {
    enum Kind: Sendable {
        case picture
        case clip
    }

    let id: String
    let words: String
    let kind: Kind
    /// A render rather than something to look at: it wears a face of its own, and is neither dragged
    /// out nor opened.
    let isJob: Bool
    let madeAt: Date?
    let bytes: Int?
    let badge: String?
    let isMissing: Bool
    /// It arrived while something else was on the stage, and nobody has looked at it yet.
    let isUnseen: Bool
    /// The cloud painted it, on a shelf that has a computer's beside it.
    let isCloud: Bool

    init(
        id: String, words: String, kind: Kind = .picture, isJob: Bool = false, madeAt: Date? = nil,
        bytes: Int? = nil, badge: String? = nil, isMissing: Bool = false, isUnseen: Bool = false,
        isCloud: Bool = false
    ) {
        self.id = id
        self.words = words
        self.kind = kind
        self.isJob = isJob
        self.madeAt = madeAt
        self.bytes = bytes
        self.badge = badge
        self.isMissing = isMissing
        self.isUnseen = isUnseen
        self.isCloud = isCloud
    }

    /// A tile of Core's shelf, wearing what this Mac knows about the picture.
    ///
    /// - Parameter marksCloud: whether there is anything to tell a cloud picture from.
    init(
        _ entry: StudioShelfEntry, marksCloud: Bool = false, facts: (ImageGenLibraryItem) -> ImageGenLibraryFacts?
    ) {
        switch entry.source {
        case .job(let job):
            self.init(id: entry.id, words: job.ask.prompt, isJob: true, madeAt: job.askedAt)
        case .session(let picture), .machine(_, madeHere: let picture?):
            self.init(
                id: entry.id, words: picture.prompt, madeAt: picture.madeAt,
                bytes: entry.item.flatMap(facts)?.bytes, isUnseen: entry.isUnseen,
                isCloud: marksCloud && picture.cloud != nil)
        case .machine(let item, madeHere: nil):
            let known = facts(item)
            self.init(
                id: entry.id, words: known?.recipe?.prompt ?? "", madeAt: known?.modifiedAt,
                bytes: known?.bytes, isUnseen: entry.isUnseen)
        }
    }
}

/// One row of a menu about a picture, a render or a clip, with what it does. It carries whatever it
/// was offered for, so a row chosen after the stage has moved on still acts on the right thing.
@MainActor
struct StudioMenuRow {
    let id: String
    let title: String
    let symbol: String
    let hint: String
    /// A line under the title, for what a press takes.
    let detail: String?
    /// The choices it opens in the place of doing something itself.
    let choices: [StudioMenuRow]
    let perform: @MainActor () -> Void

    init(
        id: String, title: String, symbol: String, hint: String = "", detail: String? = nil,
        choices: [StudioMenuRow] = [],
        perform: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.hint = hint
        self.detail = detail
        self.choices = choices
        self.perform = perform
    }

    init(_ verb: StudioStageVerb, perform: @escaping @MainActor () -> Void) {
        self.init(
            id: verb.id, title: verb.title, symbol: verb.symbol, hint: verb.hint, perform: perform)
    }

    /// The rows as a menu, each run apart from the next; runs with nothing in them leave no gap.
    static func menu(_ sections: [[StudioMenuRow]]) -> NSMenu? {
        let runs = sections.filter { !$0.isEmpty }
        guard !runs.isEmpty else { return nil }
        let menu = NSMenu()
        for (index, run) in runs.enumerated() {
            if index > 0 { menu.addItem(.separator()) }
            for row in run {
                let item = ClosureMenuItem(title: row.title) { row.perform() }
                if !row.symbol.isEmpty { item.image = StudioTheme.symbol(row.symbol, size: 12) }
                item.subtitle = row.detail
                item.submenu = Self.menu([row.choices])
                if !row.hint.isEmpty { item.toolTip = row.hint }
                menu.addItem(item)
            }
        }
        return menu
    }
}

/// A verb as the stage's capsule and a menu draw it: a word, a symbol, what it promises and whether it
/// destroys something. The Image lane's come from Core's `ImageGenAction` and the
/// Video lane's from its own vocabulary, so the capsule is one control for both and a lane decides
/// only which verbs exist; `id` is what a lane resolves a press back to.
struct StudioStageVerb: Equatable, Sendable {
    let id: String
    let title: String
    let hint: String
    let symbol: String
    let isDestructive: Bool
    /// The Studio's key that does the same to what is on the stage.
    let key: StudioKey?

    init(
        id: String, title: String, hint: String, symbol: String, isDestructive: Bool = false,
        key: StudioKey? = nil
    ) {
        self.id = id
        self.title = title
        self.hint = hint
        self.symbol = symbol
        self.isDestructive = isDestructive
        self.key = key
    }

    init(_ action: ImageGenAction) {
        self.init(
            id: action.rawValue, title: action == .reference ? action.phoneTitle : action.title,
            hint: action.hint, symbol: action.symbol, isDestructive: action.isDestructive,
            key: StudioKey(doing: action))
    }

    /// The Image lane's hand-off: this picture becomes the first frame of a clip.
    static var animate: StudioStageVerb {
        StudioStageVerb(
            id: "animate", title: ForgeWords.animateTitle, hint: ForgeWords.animateHint, symbol: "film")
    }

    static let changeID = "firstchange"

    static func change(_ change: FirstPictureChange) -> StudioStageVerb {
        StudioStageVerb(id: changeID, title: change.title, hint: change.prompt, symbol: change.symbol)
    }

    static let compareID = "compare"

    /// The same picture by the other painter.
    static func compare(_ other: ImageGenExhibit, machine: String) -> StudioStageVerb {
        StudioStageVerb(
            id: compareID, title: CloudWords.compare, hint: CloudWords.compareHint(other, machine: machine),
            symbol: CloudWords.compareSymbol)
    }

    static let maxID = "freemax"

    /// The one free picture in Max.
    static var freeMax: StudioStageVerb {
        StudioStageVerb(
            id: maxID, title: CloudWords.tryMax, hint: CloudWords.tryMaxHint, symbol: CloudWords.maxSymbol)
    }

    /// Everything else, a press away: the same menu a right click on the stage opens.
    static var more: StudioStageVerb {
        StudioStageVerb(id: "more", title: "", hint: ImageGenWords.moreTitle, symbol: "ellipsis")
    }

    static var stop: StudioStageVerb {
        StudioStageVerb(
            id: "stop", title: ImageGenWords.stopTitle, hint: "", symbol: "stop.fill", isDestructive: true, key: .stop)
    }

    static func stopAll(_ out: Int) -> StudioStageVerb {
        StudioStageVerb(
            id: "stopall", title: ImageGenJobWords.stopAll, hint: ImageGenJobWords.out(out),
            symbol: "stop.circle")
    }

    var imageAction: ImageGenAction? { ImageGenAction(rawValue: id) }
}

/// What the stage is saying, decided once from the desk so the stage, its verbs and the shelf can
/// never disagree about it. Every sentence is Core's.
enum StudioStageState: Equatable {
    case empty
    case drafting
    case waiting(String)
    case painting(String)
    case finishing(String)
    case done
    /// One that did not arrive, and why.
    case failed(String)
    /// Nothing was sent, because the machine lacks what the engine needs.
    case refused(String)

    /// Whether the stage is following a render that is out.
    var isWorking: Bool {
        switch self {
        case .waiting, .painting, .finishing: return true
        case .empty, .drafting, .done, .failed, .refused: return false
        }
    }

    /// Whether the stage says something went wrong, over whatever was there before.
    var isTrouble: Bool {
        switch self {
        case .failed, .refused: return true
        default: return false
        }
    }

    /// Whether nothing but the words of a wait differ, so a stage has a line to change and nothing to
    /// rearrange.
    func isSamePose(as other: StudioStageState) -> Bool {
        switch (self, other) {
        case (.waiting, .waiting), (.painting, .painting), (.finishing, .finishing): return true
        default: return self == other
        }
    }

    static func read(_ desk: ImageGenDesk, now: Date = Date()) -> StudioStageState {
        if let refusal = desk.refusal { return .refused(refusal) }
        switch desk.stage {
        case .empty:
            return desk.slot.references.isEmpty ? .empty : .drafting
        case .showing:
            return .done
        case .failed(let job, _):
            return .failed(job.failure ?? job.line(now: now))
        case .making(let job, _):
            let line = job.line(now: now)
            switch job.phase {
            case .sending, .waiting, .failed: return .waiting(line)
            case .collecting: return .finishing(line)
            case .painting: break
            }
            switch job.progress?.stage {
            case .painting: return .painting(line)
            case .decoding, .saving: return .finishing(line)
            default: return .waiting(line)
            }
        }
    }
}

/// When the Studio gives up a piece of itself so the picture can keep its room, which is Core's rule
/// at this Mac's sizes: under 960 points of width the shelf is a strip above the dock, and where a strip
/// would leave the picture less than the 160 points it is worth being shown at, or has nothing on it,
/// the strip stands aside. The chips stay in view in any room: they are one row here either way.
enum StudioFolding {
    static let metrics = StudioMetrics(
        railMinimumWidth: 960, settingsFoldHeight: 0, settingsFoldWidth: 0,
        railWidth: Double(StudioTheme.shelfWidth), tileSide: Double(StudioTheme.stripHeight), gutter: 4,
        stageMargin: 0, verbsBand: Double(StudioTheme.captionBand + StudioTheme.dockInset + 12),
        dockMinimumHeight: Double(StudioTheme.dockBase))

    /// - Parameters:
    ///   - height: the room the whole Studio has, its own toolbar included.
    ///   - chrome: what of that height the toolbar takes.
    ///   - dock: how tall the dock is as it stands.
    ///   - isBare: whether there is nothing to put on the shelf.
    static func arrange(
        width: Double, height: Double, chrome: Double = 0, dock: Double, isBare: Bool = false
    ) -> StudioArrangement {
        StudioArrangement.resolve(
            width: width, height: height - chrome, dock: StudioDockRoom(laidOut: dock, folded: dock),
            isBare: isBare, metrics: metrics)
    }
}

/// One control in the dock's second row.
struct StudioChip: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case field(ImageGenField)
        case forge(ForgeField)
        case cutout
        case avoid
        case sound
        case seed
        case reference
    }

    let kind: Kind
    let label: String
    let value: String
    let symbol: String
    let isOn: Bool
    let isWarning: Bool
    let isLabelled: Bool
    /// Whether the next render would read this decision.
    let isEnabled: Bool

    init(
        kind: Kind, label: String, value: String, symbol: String, isOn: Bool, isWarning: Bool,
        isLabelled: Bool = false, isEnabled: Bool = true
    ) {
        self.kind = kind
        self.label = label
        self.value = value
        self.symbol = symbol
        self.isOn = isOn
        self.isWarning = isWarning
        self.isLabelled = isLabelled
        self.isEnabled = isEnabled
    }

    /// Whether what is chosen here sends the picture out of the house, which the chip wears as an edge of its own.
    var leavesNetwork: Bool { kind == .field(.engine) && isOn }

    var spoken: String {
        let words = value.isEmpty ? label : "\(label), \(value)"
        return leavesNetwork ? "\(words), \(CloudWords.leaves)" : words
    }
}

/// What the dock's chips say, from the slot: Core's decisions that apply to what is chosen, then the
/// switches that sit beside them. The shape and the size stay where they are while an edit takes both
/// from the picture it starts from: the row does not move under a pointer that has just dropped one. Nothing here names a thing Core does not (`applies`, `value` and
/// the field's own label and symbol decide), so the composer's pills and the Studio's can never
/// disagree about what a picture is made from.
enum StudioChips {
    static func read(slot: ImageGenSlot, engineBlocked: Bool) -> [StudioChip] {
        var chips: [StudioChip] = []
        for field in ImageGenField.allCases {
            let applies = slot.applies(field)
            guard applies || field == .aspect || field == .size else { continue }
            chips.append(
                StudioChip(
                    kind: .field(field), label: field.label,
                    value: field == .aspect && !applies
                        ? ImageGenWords.aspectOriginal : slot.value(of: field),
                    symbol: field == .engine && slot.paintsInCloud ? CloudWords.symbol : field.symbol,
                    isOn: field == .engine && slot.paintsInCloud,
                    isWarning: field == .engine && engineBlocked, isEnabled: applies))
        }
        if slot.cutoutApplies {
            chips.append(
                StudioChip(
                    kind: .cutout, label: ImageGenWords.cutoutTitle, value: "",
                    symbol: slot.cutout ? "checkmark.circle.fill" : "circle.dashed", isOn: slot.cutout,
                    isWarning: false))
        }
        if slot.negativeApplies {
            let words = slot.negative.trimmingCharacters(in: .whitespacesAndNewlines)
            chips.append(
                StudioChip(
                    kind: .avoid, label: ImageGenWords.avoidTitle,
                    value: words.isEmpty ? "" : words.ellipsized(to: 18),
                    symbol: "nosign", isOn: !words.isEmpty, isWarning: false))
        }
        if slot.seedApplies {
            chips.append(
                StudioChip(
                    kind: .seed, label: Localized.text("Seed"),
                    value: slot.seed.chip,
                    symbol: slot.seed.isHeld ? "lock.fill" : "dice", isOn: slot.seed.isHeld,
                    isWarning: false))
        }
        chips.append(
            StudioChip(
                kind: .reference, label: ImageGenWords.attachTitle,
                value: slot.references.isEmpty
                    ? "" : ImageGenWords.attachedCount(slot.references.count),
                symbol: "photo.badge.plus", isOn: !slot.references.isEmpty, isWarning: false))
        return chips
    }
}

/// The verbs in the capsule under the stage. Core decides which exist and which of them are worth a
/// button of their own; this puts the hand-off to the Video lane beside the one that starts the next
/// render from the picture, because both begin something from what is on the stage, and the rest a
/// press away at the end.
enum StudioVerbs {
    /// - Parameter lead: the one thing to try next on a picture, which then keeps only what goes with it.
    static func faces(hasWords: Bool, lead: StudioStageVerb? = nil) -> [StudioStageVerb] {
        if let lead { return [lead, StudioStageVerb(.reference), StudioStageVerb(.save), .more] }
        var faces = ImageGenAction.buttons(hasWords: hasWords, sharing: true, tapOpens: false)
            .map { StudioStageVerb($0) }
        let after = faces.firstIndex { $0.id == ImageGenAction.reference.rawValue }
        faces.insert(.animate, at: after.map { $0 + 1 } ?? faces.count)
        faces.append(.more)
        return faces
    }

    /// Under a render: the way to take it back, and all of them when there are several.
    ///
    /// - Parameter canStop: whether this one can still be taken back, which one the cloud has cannot.
    static func working(canStop: Bool = true, out: Int) -> [StudioStageVerb] {
        (canStop ? [.stop] : []) + (out > 1 ? [.stopAll(out)] : []) + [.more]
    }
}

/// How the Mac wears the Studio's keys. ⌘ chords are shown in the menu; the monitor routes both,
/// because a window that is in front owns its own keys before the menu is asked.
extension StudioKey {
    /// The ones the Studio menu lists. Copy is the Edit menu's, and closing is the sheet's own.
    static var inMenu: [StudioKey] { allCases.filter { $0 != .copy && $0 != .close } }

    /// Whether a conversation's menu item wears the same chord, and sits earlier in the menu bar: ⌘↩
    /// is Send, ⇧⌘↩ is Zoom Split, ⌘. is Stop Turn, ⌘E is Archive and ⌘⇧E is Archived Chats.
    var sharesChordWithConversation: Bool {
        switch self {
        case .generate, .several, .stop, .enhance, .editThis: return true
        default: return false
        }
    }

    /// Puts the key on an item that does what the key does, for a menu that teaches it.
    @MainActor
    func mark(_ item: NSMenuItem) {
        guard chord.command else { return }
        item.keyEquivalent = chord.key
        item.keyEquivalentModifierMask = chord.shift ? [.command, .shift] : [.command]
    }

    /// The key that does to the picture on the stage what `action` does to one.
    init?(doing action: ImageGenAction) {
        switch action {
        case .save: self = .save
        case .copy: self = .copy
        case .open: self = .open
        case .again: self = .again
        case .reference: self = .editThis
        case .share, .several, .recall, .hide, .unhide, .discard, .stage: return nil
        }
    }

    /// What a control that does this wears: the key held with Command, or one that is the Studio's only
    /// while no words are being typed.
    var tag: KeyTag? {
        if chord.command { return .command(written) }
        switch self {
        case .previousTile: return SurfaceKey("left").map(KeyTag.key)
        case .nextTile: return SurfaceKey("right").map(KeyTag.key)
        case .open: return SurfaceKey("space").map(KeyTag.key)
        case .remove: return SurfaceKey("backspace").map(KeyTag.key)
        case .close: return SurfaceKey("escape", .always).map(KeyTag.key)
        default: return nil
        }
    }

    /// A key held with Command the way a menu writes it.
    var written: String {
        (chord.shift ? "⇧⌘" : "⌘") + (chord.key == "\r" ? "↩" : chord.key.uppercased())
    }
}

/// What the Studio's menu items say: what a key does to a picture, or in the video lane to a clip.
enum StudioMenuWords {
    /// What a menu item says for the lane that is in front.
    static func title(_ key: StudioKey, lane: StudioLaneID) -> String {
        lane == .video ? key.clipTitle : key.title
    }

    /// The key a menu item cannot carry as an equivalent — it would take it from every text field —
    /// worn in its title instead.
    static func keyHint(_ key: StudioKey) -> String {
        switch key {
        case .previousTile: return "←"
        case .nextTile: return "→"
        case .open: return Localized.text("Space")
        case .remove: return "⌫"
        default: return ""
        }
    }
}
