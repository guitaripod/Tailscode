import AppKit
import ImageIO
import TailscodeCore
import UniformTypeIdentifiers

/// A clip's brief, as the dock edits it: `ForgeRunner`'s board seen through the seam the dock draws
/// every lane's brief through. The words, the pills and the start-from picture are the board's own —
/// the runner above the window is what holds them — and this adds the three things the board does
/// not: the helper that writes the caption, the machine's gallery a first frame can be picked from,
/// and what a drop means. Nothing here decides a word; every sentence is Core's.
@MainActor
final class VideoBrief: StudioBriefing {
    enum Change: Equatable {
        case state
        case rewrite
    }

    let runner: ForgeRunner
    var noticeHandler: ((String, StudioOffer?) -> Void)?
    var onSetup: (() -> Void)?
    var onChecklist: (() -> Void)?
    var onChange: ((Change) -> Void)?
    var onRender: (() -> Void)?

    private(set) var draft: ImageGenRewriteDraft?
    private(set) var helperServers: [ImageGenHelperServer] = []
    private(set) var surveying = false
    private let rewriter = ImageGenRewriter(home: StudioPlatform.home)
    private var gallery: ImageLibrary
    private var galleryEndpoint: ImageGenEndpoint
    private var galleryWatchers: [ObjectIdentifier: GalleryWatcher] = [:]

    private struct GalleryWatcher {
        weak var owner: AnyObject?
        let notify: @MainActor () -> Void
    }

    init(runner: ForgeRunner) {
        self.runner = runner
        let endpoint = Self.galleryEndpoint(for: runner)
        galleryEndpoint = endpoint
        gallery = ImageLibrary(endpoint: endpoint)
        wireGallery()
    }

    private static func galleryEndpoint(for runner: ForgeRunner) -> ImageGenEndpoint {
        runner.endpoint.map { ImageGenEndpoint(sharing: $0) } ?? ImageGenEndpoint(host: "127.0.0.1")
    }

    private var board: ForgeBoard { runner.board }

    var wordsPlaceholder: String {
        board.recipe.frame == nil
            ? Localized.text("Describe a clip, or drop a picture to start it from") : board.prompt
    }

    var goTitle: String { Localized.text("Render") }

    var draftWords: String { board.recipe.prompt }

    var isBusy: Bool { runner.isRendering }

    /// None: a clip is minutes of the machine, and one at a time is what the runner follows.
    var severalCounts: [Int] { [] }

    var estimateLine: String { StudioVideoChips.estimate(board: board) }

    func estimate(count: Int) -> String? { estimateLine }

    var startEmptyTitle: String { ForgeField.frame.label }

    var startEmptyHint: String { ForgeWords.frameHint }

    /// The machine's pictures, which is where a first frame can come from without anything
    /// travelling. One ComfyUI holds both model sets, so it is the same folder the Image lane shows
    /// when the Studio is pointed at the same machine; it follows the renderer when that moves.
    var library: ImageLibrary {
        let wanted = Self.galleryEndpoint(for: runner)
        if wanted != galleryEndpoint {
            gallery.cancel()
            gallery.onChange = nil
            galleryEndpoint = wanted
            gallery = ImageLibrary(endpoint: wanted)
            wireGallery()
        }
        return gallery
    }

    private func wireGallery() {
        gallery.onChange = { [weak self] _ in
            guard let self else { return }
            self.galleryWatchers = self.galleryWatchers.filter { $0.value.owner != nil }
            for watcher in self.galleryWatchers.values { watcher.notify() }
        }
    }

    func watchLibrary(_ owner: AnyObject, _ block: @escaping @MainActor () -> Void) {
        galleryWatchers[ObjectIdentifier(owner)] = GalleryWatcher(owner: owner, notify: block)
    }

    func unwatchLibrary(_ owner: AnyObject) {
        galleryWatchers.removeValue(forKey: ObjectIdentifier(owner))
    }

    var startHold: StudioStartHold? {
        guard let frame = board.recipe.frame else { return nil }
        let runner = self.runner
        let gallery = library
        switch frame {
        case .file(let path):
            return StudioStartHold(
                id: "file:" + path, name: frame.label, tooltip: frame.detail,
                thumbnail: {
                    await Task.detached {
                        FileManager.default.contents(atPath: path).flatMap {
                            ImageLibrary.downsample($0, longestSide: 160)
                        }
                    }.value
                })
        case .kept(let name):
            return StudioStartHold(
                id: "kept:" + name, name: frame.label, tooltip: frame.detail,
                thumbnail: {
                    guard let item = gallery.items.first(where: { $0.annotatedName == name }),
                        let image = await gallery.thumbnail(of: item)
                    else { return nil }
                    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                })
        case .clipEnd(let asset):
            let leading = board.continuing
            let name = leading?.title ?? frame.label
            return StudioStartHold(
                id: "clip:" + (leading?.id ?? asset.annotatedName), name: name,
                tooltip: "\(name) — \(frame.detail)",
                thumbnail: {
                    guard let leading, let image = await MacClipPosters.poster(for: leading, via: runner)
                    else { return nil }
                    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                })
        }
    }

    /// The words the box holds, handed to the board — but only when they are different from what it
    /// has: the board answers any edit by putting a finished render back to a draft, and a box that
    /// was merely filled from the board says nothing the board does not already know.
    func rememberDraft(_ words: String) {
        guard words != board.recipe.prompt else { return }
        runner.describe(words)
    }

    /// One render of what the board holds. The board's own `begin` answers *play* once a clip has
    /// landed, which is right for a row and wrong for the button that renders: this asks for the
    /// next clip from what is in the boxes, and says where to go when there is no machine to ask. A
    /// clip that has just landed is on the stage already, so the button is an offer to make another
    /// take of it: the same seed would be asked to make the same clip again.
    func submit(prompt: String, count: Int = 1) {
        let another = StudioVideoRetake.needsNewSeed(job: board.job)
        runner.describe(prompt)
        guard runner.endpoint != nil else {
            onSetup?()
            return
        }
        guard board.blocker == nil else {
            onChecklist?()
            return
        }
        guard board.recipe.isRenderable, !runner.isRendering else { return }
        if another { runner.pick(.seed, id: "reroll") }
        MacHaptics.shared.play(.send)
        onRender?()
        runner.start(board.recipe)
    }

    func stop() {
        runner.stop()
    }

    var helper: ImageGenHelper? { BriefWriters.shown(inCloud: false) }

    var enhancing: Bool { draft?.isWriting == true }

    func enhance(_ brief: String, instruction: String?) {
        let words = brief.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, !enhancing else { return }
        let previous = instruction == nil ? nil : draft?.written
        let context = ForgeRewriteContext(
            recipe: board.recipe, sizeChosen: board.sizeChosen, instruction: instruction,
            previous: previous)
        let near = runner.endpoint.map { ImageGenEndpoint(sharing: $0) }
        rewriter.start(
            brief: words, ask: context.ask(words), writers: BriefWriters.now(inCloud: false), near: near,
            onHelper: { ImageGenStore.remember(helper: $0) },
            onChange: { [weak self] draft in MainThread.call { self?.follow(draft) } })
        draft = nil
        onChange?(.rewrite)
    }

    private func follow(_ draft: ImageGenRewriteDraft?) {
        guard let draft else {
            self.draft = nil
            onChange?(.state)
            noticeHandler?(ImageGenRewriteWords.noneFoundTitle, nil)
            return
        }
        let growing = self.draft?.isWriting == true && draft.isWriting
        self.draft = draft
        onChange?(growing ? .rewrite : .state)
    }

    func dismissRewrite() {
        rewriter.cancel()
        draft = nil
        onChange?(.state)
    }

    /// Takes the shape a writer asked for when taking its words. A clip that continues another has
    /// that clip's own shape, and a size somebody chose by hand is kept — the board decides both.
    func followWriter(aspect: ImageGenAspect?) {
        guard let aspect, board.recipe.frame?.isClipEnd != true else { return }
        runner.follow(size: ForgeSize.following(aspect))
    }

    func surveyHelpers() {
        guard !surveying else { return }
        surveying = true
        onChange?(.state)
        let near = runner.endpoint.map { ImageGenEndpoint(sharing: $0) }
        Task { [weak self] in
            let servers = await Task.detached { await ImageGenHelperFinder.survey(near: near) }.value
            guard let self else { return }
            self.surveying = false
            self.helperServers = servers
            if let found = ImageGenHelperFinder.preferred(across: servers),
                ImageGenStore.helper()?.yields(to: found) ?? true
            {
                ImageGenStore.remember(helper: found)
            }
            self.onChange?(.state)
        }
    }

    func setHelper(_ helper: ImageGenHelper?) {
        var chosen = helper
        chosen?.chosenByHand = true
        ImageGenStore.remember(helper: chosen)
        ImageGenStore.remember(writer: .machine)
        onChange?(.state)
    }

    func writeOnDevice() {
        ImageGenStore.remember(writer: .device)
        onChange?(.state)
    }

    func toggleHelper() {
        guard var current = ImageGenStore.helper() else { return }
        current.enabled.toggle()
        ImageGenStore.remember(helper: current)
        onChange?(.state)
    }

    /// A rewrite put on the card by hand, for a state staged without a helper to write one.
    func stage(draft staged: ImageGenRewriteDraft?) {
        guard staged != nil || draft != nil else { return }
        draft = staged
        onChange?(.state)
    }

    /// Lets go of a rewrite still being written. The Studio's panel closing is not a reason to
    /// stop one; leaving the app is.
    func release() {
        rewriter.cancel()
    }

    func chips() -> [StudioChip] {
        StudioVideoChips.read(board: board)
    }

    func toggle(_ chip: StudioChip) {}

    func menu(for chip: StudioChip, gallery: @escaping @MainActor () -> Void) -> NSMenu? {
        guard case .forge(let field) = chip.kind else { return nil }
        let menu = NSMenu()
        for choice in board.choices(of: field) {
            let item = ClosureMenuItem(title: choice.menuTitle) { [runner] in
                runner.pick(field, id: choice.id)
            }
            item.state = choice.selected ? .on : .off
            if !choice.detail.isEmpty { item.subtitle = choice.detail }
            menu.addItem(item)
        }
        return menu
    }

    func wordsField(for chip: StudioChip) -> StudioWordsField? {
        switch chip.kind {
        case .avoid:
            return StudioWordsField(
                title: ForgeField.negative.label, hint: ForgeWords.negativeIgnoredHint,
                placeholder: Localized.text("Nothing in particular"), current: board.recipe.negative
            ) { [runner] words in runner.avoid(words) }
        case .sound:
            return StudioWordsField(
                title: ForgeField.sound.label, hint: ForgeWords.soundHint,
                placeholder: ForgeWords.soundPlaceholder, current: board.recipe.sound
            ) { [runner] words in runner.hear(words) }
        default:
            return nil
        }
    }

    /// The doors a first frame comes through on a Mac (a file, the photo library, the camera of a
    /// device nearby, the pasteboard, the machine's own gallery) and the end of a clip already made,
    /// which continues it. Letting go of the frame is one row.
    func fillStartMenu(_ menu: NSMenu, gallery: @escaping @MainActor () -> Void) {
        let file = StudioReferenceMenu.source(.files) { [weak self] in self?.chooseFile() }
        file.subtitle = ForgeWords.pickFileHint
        menu.addItem(file)
        menu.addItem(
            StudioReferenceMenu.source(.photos) { [weak self] in
                StudioPhotoPicker.present(limit: 1) { self?.hold(drops: $0) { _ in } }
            })
        menu.addItem(StudioReferenceMenu.camera())
        let paste = StudioReferenceMenu.source(.clipboard) { [weak self] in
            self?.hold(drops: StudioDrop.readAll(.general)) { _ in }
        }
        if !StudioDrop.accepts(.general) { paste.action = nil }
        menu.addItem(paste)
        menu.addItem(StudioReferenceMenu.source(.library) { gallery() })
        let clips = board.history.filter { board.canContinue($0) }.prefix(3)
        if !clips.isEmpty {
            menu.addItem(.separator())
            for entry in clips {
                guard let asset = entry.asset else { continue }
                let item = ClosureMenuItem(title: ForgeWords.continueTitle(entry)) { [runner] in
                    runner.start(from: .clipEnd(asset))
                }
                item.subtitle = ForgeWords.continueHint
                item.image = StudioTheme.symbol("film", size: 12)
                menu.addItem(item)
            }
        }
        if board.recipe.frame != nil {
            menu.addItem(.separator())
            let none = ClosureMenuItem(title: ForgeWords.noFrameTitle) { [runner] in
                runner.start(from: nil)
            }
            none.image = StudioTheme.symbol("xmark.circle", size: 12)
            menu.addItem(none)
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = ForgeField.frame.label
        panel.begin { [weak self] response in
            MainThread.call {
                guard response == .OK, let url = panel.url else { return }
                self?.hold(drops: [.file(url)]) { _ in }
            }
        }
    }

    func releaseStart() {
        runner.start(from: nil)
    }

    /// What a drop means here: a picture is the clip's first frame, of which there is one, and a tile
    /// dragged out of this shelf is a clip, whose last frame the next one opens on.
    func hold(drops: [StudioDrop], then done: @escaping @MainActor (Bool) -> Void) {
        guard let drop = drops.first else { return done(false) }
        StudioDrop.resolve(drop) { [weak self] picture in
            guard let self else { return done(false) }
            switch picture {
            case .tile(let id)?:
                guard let entry = self.board.history.first(where: { $0.id == id }), let asset = entry.asset
                else { return done(false) }
                guard self.board.canContinue(entry) else {
                    self.noticeHandler?(
                        ForgeWords.continueElsewhere(
                            entry.endpoint?.shortName ?? self.board.endpoint?.shortName ?? ""), nil)
                    return done(false)
                }
                self.runner.start(from: .clipEnd(asset))
                done(true)
            case .path(let path)?:
                self.runner.start(from: .file(path))
                done(true)
            case nil:
                self.noticeHandler?(ImageGenWords.unreadable, nil)
                done(false)
            }
        }
    }

    func hold(gallery item: ImageGenLibraryItem) {
        let facts = library.facts(of: item)
        runner.start(from: .kept(item.annotatedName), width: facts?.width, height: facts?.height)
    }
}
