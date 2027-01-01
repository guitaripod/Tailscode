import AppKit
import ImageIO
import TailscodeCore

/// The helper that writes a better paragraph for the words, as the dock and its rewrite card see
/// it: one asker for both lanes, because the helper is filed once for the device and the card, the
/// picker and the four things to do with a rewrite are the same control whichever lane wrote the
/// ask. A lane only decides what the helper is told about the thing being made.
@MainActor
protocol StudioWriting: AnyObject {
    var draft: ImageGenRewriteDraft? { get }
    var enhancing: Bool { get }
    var helper: ImageGenHelper? { get }
    var helperServers: [YourModelServer] { get }
    var surveying: Bool { get }
    func enhance(_ brief: String, instruction: String?)
    func dismissRewrite()
    func surveyHelpers()
    func setHelper(_ candidate: YourModelCandidate)
    func writeOnDevice()
    func toggleHelper()
}

extension StudioWriting {
    func enhance(_ brief: String) { enhance(brief, instruction: nil) }
}

/// A decision that is a line of words — what to keep out, what is heard — asked for in a small
/// popover over the pill that opened it.
struct StudioWordsField {
    let title: String
    let hint: String
    let placeholder: String
    let current: String
    let apply: @MainActor (String) -> Void
}

/// The picture a lane starts from, as the 56-point slot draws it: what it is called, what it
/// promises, and how to get a small copy of it — a picture on disk, one the machine keeps, or the
/// poster of the clip it continues. A render may work from several, and the slot shows the first.
struct StudioStartHold {
    let id: String
    let name: String
    let tooltip: String
    var count = 1
    let thumbnail: @MainActor () async -> CGImage?
}

/// The brief the dock edits, as a lane describes it. The dock is one control for both lanes — the
/// words, the pills, Enhance, the start slot, the estimate and Go — and everything that differs
/// between a picture and a clip comes through here: which pills there are and what each opens, what
/// the start slot holds, what Go asks for and what a drop means.
@MainActor
protocol StudioBriefing: StudioWriting {
    var wordsPlaceholder: String { get }
    var goTitle: String { get }
    var draftWords: String { get }
    /// Whether the lane is making something and makes one thing at a time, so that Go is Stop.
    var isBusy: Bool { get }
    /// How many can be asked for in one press beside the ordinary one.
    var severalCounts: [Int] { get }
    var noticeHandler: ((String, StudioOffer?) -> Void)? { get set }
    var library: ImageLibrary { get }
    /// Reads the shelf of whatever keeps the pictures again, where there is one to ask.
    func refreshLibrary()
    var startHold: StudioStartHold? { get }
    var startEmptyTitle: String { get }
    var startEmptyHint: String { get }

    /// What a press should cost, or where the work happens while nobody knows.
    var estimateLine: String { get }
    /// The same beside a button that says itself what the press takes.
    var footLine: String { get }
    /// What asking for that many at once should cost. Nil while nobody knows.
    func estimate(count: Int) -> String?
    /// What a press takes of what is counted, for the button itself. Nil where nothing is.
    var goCost: StudioGoButton.Cost? { get }
    /// Whether what was asked for is still being looked at before it goes.
    var isAsking: Bool { get }
    func rememberDraft(_ words: String)
    func submit(prompt: String, count: Int)
    /// What having the computer and the cloud each paint one takes. Nil where there are not both.
    var oneFromEachDetail: String? { get }
    func submitToEach(prompt: String)
    func stop()
    func followWriter(aspect: ImageGenAspect?)
    func chips() -> [StudioChip]
    func toggle(_ chip: StudioChip)
    func menu(for chip: StudioChip, gallery: @escaping @MainActor () -> Void) -> NSMenu?
    func wordsField(for chip: StudioChip) -> StudioWordsField?
    func fillStartMenu(_ menu: NSMenu, gallery: @escaping @MainActor () -> Void)
    func releaseStart()
    func hold(drops: [StudioDrop], then done: @escaping @MainActor (Bool) -> Void)
    func hold(gallery item: ImageGenLibraryItem)
    func watchLibrary(_ owner: AnyObject, _ block: @escaping @MainActor () -> Void)
    func unwatchLibrary(_ owner: AnyObject)
}

extension StudioBriefing {
    var goCost: StudioGoButton.Cost? { nil }
    var isAsking: Bool { false }
    var oneFromEachDetail: String? { nil }
    func submitToEach(prompt: String) {}
    var footLine: String { estimateLine }
    func refreshLibrary() { library.refresh() }
}

extension ImageStudio: StudioBriefing {
    var goCost: StudioGoButton.Cost? {
        cost().map { StudioGoButton.Cost(short: CloudWords.uses($0.uses), long: CloudWords.uses($0.uses, of: $0.left)) }
    }

    var footLine: String { cloudEstimate ?? estimateLine }

    var oneFromEachDetail: String? { offersBoth ? bothDetail : nil }

    func submitToEach(prompt: String) { submitToBoth(prompt: prompt) }

    /// The box asks for what will be done with what is held.
    var wordsPlaceholder: String {
        switch slot.references.count {
        case 0: return Localized.text("Describe a picture, or drop one here to edit")
        case 1: return Localized.text("What to change in %@…", slot.references[0].called)
        default: return ImageGenWords.addressHint
        }
    }

    var goTitle: String { ImageGenWords.renderTitle(mode: .generate) }

    var draftWords: String { slot.promptDraft }

    /// Never: a picture asked for while others are painting joins them.
    var isBusy: Bool { false }

    var severalCounts: [Int] { ImageGenJobWords.severalCounts }

    var startEmptyTitle: String { ImageGenWords.attachTitle }

    var startEmptyHint: String { ImageGenWords.attachHint }

    var startHold: StudioStartHold? {
        guard let held = slot.reference else { return nil }
        let library = self.library
        let all = slot.references
        let tooltip =
            all.count > 1
            ? ([ImageGenWords.attachedCount(all.count)] + all.map(\.name)).joined(separator: "\n")
            : ImageGenWords.referenceHint(held)
        return StudioStartHold(
            id: held.id, name: held.name, tooltip: tooltip, count: all.count,
            thumbnail: { await Self.small(of: held, from: library) })
    }

    private static func small(of held: ImageGenReference, from library: ImageLibrary) async -> CGImage? {
        let path = held.path
        if !path.isEmpty,
            let image = await Task.detached(operation: {
                FileManager.default.contents(atPath: path).flatMap {
                    ImageLibrary.downsample($0, longestSide: 160)
                }
            }).value
        {
            return image
        }
        guard let kept = held.kept, let image = await library.thumbnail(of: kept) else { return nil }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    func chips() -> [StudioChip] {
        StudioChips.read(slot: slot, engineBlocked: engineBlocked)
    }

    func toggle(_ chip: StudioChip) {
        if chip.kind == .cutout { setCutout(!slot.cutout) }
    }

    func menu(for chip: StudioChip, gallery: @escaping @MainActor () -> Void) -> NSMenu? {
        StudioChipMenu.menu(for: chip.kind, studio: self, library: gallery)
    }

    func wordsField(for chip: StudioChip) -> StudioWordsField? {
        guard chip.kind == .avoid else { return nil }
        return StudioWordsField(
            title: ImageGenWords.avoidTitle, hint: ImageGenWords.avoidHint,
            placeholder: ImageGenWords.avoidPlaceholder, current: slot.negative
        ) { [weak self] words in self?.setNegative(words) }
    }

    func fillStartMenu(_ menu: NSMenu, gallery: @escaping @MainActor () -> Void) {
        StudioReferenceMenu.fill(menu, studio: self, library: gallery)
    }

    /// Lets go of the picture the slot is showing, and the next one takes its place.
    func releaseStart() { slot.reference.map { detach($0.id) } }

    func hold(drops: [StudioDrop], then done: @escaping @MainActor (Bool) -> Void) {
        StudioDrop.hold(drops, in: self, then: done)
    }

    func hold(gallery item: ImageGenLibraryItem) { start(from: .kept(item)) }

    func watchLibrary(_ owner: AnyObject, _ block: @escaping @MainActor () -> Void) {
        watch(owner) { change in
            if case .shelf = change { block() }
        }
    }

    func unwatchLibrary(_ owner: AnyObject) { unwatch(owner) }
}
