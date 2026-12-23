import CodingAgentKit
import MidgarStage
import MidgarUI
import TailscodeCore
import UIKit

/// The iPhone's sidebar over Home: the agents of the chats at work or touched last as a shelf of their faces, every place the iPad's sidebar lists from the same outline,
/// and, while this copy has no Pro, Pro or its free week on the Pro sheet's own stage under the first of them. A swipe from the leading edge or Home's bar button opens it;
/// a window wide enough for the workspace's own columns has those instead.
@MainActor
final class PhoneSidebar: NSObject {
    enum Identifier {
        static let recent = "recent"
        static let recentPrefix = "recent."
        static let faces = "faces"
        static let facePrefix = "face."
        static let offer = "card.pro"
        static let cards = "cards"
    }

    /// A chat at work or touched lately, whether its turn is open now, and what its agent's face looks like under the
    /// theme in front.
    struct Recent {
        var entry: SessionEntry
        var isLive: Bool
        var look = ""
        /// What the chat's row is acting out on Home now, and whether it has settled, so its face on the shelf acts
        /// out the same.
        var icon: ActivityIcon?
        var settled = false

        var crest: AgentCrest { AgentCrest.read(entry) }

        /// The face of this chat's agent: a picture while the drawer is being built, a living face once it shows.
        var art: MidgarSidebarArt {
            var hasher = Hasher()
            hasher.combine(crest)
            hasher.combine(look)
            hasher.combine(ChatSelection.key(entry))
            return MidgarSidebarArt(Identifier.facePrefix + String(UInt(bitPattern: hasher.finalize()), radix: 36), shape: .icon)
        }
    }

    /// How many faces stand on the shelf over the drawer's places: as many as the shelf has room for.
    static let recentCount = 3

    /// The chats whose agents stand on the shelf: those at work first, then those touched last, as many as it holds.
    static func faced(_ entries: [SessionEntry], isLive: (SessionEntry) -> Bool) -> [(entry: SessionEntry, isLive: Bool)] {
        var live: [(entry: SessionEntry, isLive: Bool)] = []
        var rest: [(entry: SessionEntry, isLive: Bool)] = []
        for entry in entries {
            if isLive(entry) {
                live.append((entry, true))
                if live.count == recentCount { break }
            } else if rest.count < recentCount {
                rest.append((entry, false))
            }
        }
        return Array((live + rest).prefix(recentCount))
    }

    /// Everything the drawer is made from.
    struct Facts {
        var digest = ChatListDigest()
        /// The chats whose agents stand on the shelf, those at work first (`faced`), as many as `recentCount`.
        var recent: [Recent] = []
        var machine: String?
        var address: String?
        var version = ""
        var isRendering = false
        var isPainting = false
        /// The theme's dark colours the Pro stage is lit and painted in, since the sidebar's stage is always dark, or nil
        /// where nothing has been drawn yet.
        var inks: ProStage.Inks?
        /// The machines the Pro stage's cards are drawn with.
        var machines: [ProStage.Machine] = []
        /// How many chats run at ultracode now, whose share of the sidebar's rain falls in its rainbow.
        var ultracode = 0
    }

    /// The engine, for the calls the workspace and Home make as the window changes: the bar button and leaving.
    let sidebar: MidgarSidebar
    private weak var workspace: WorkspaceSplitViewController?
    private var listed: MidgarSidebarContent?
    private var outline: [String: SidebarOutline.Item] = [:]
    /// The face each picture key on the shelf is drawn from, with the traits it is drawn under.
    private var faceArt: [String: (crest: AgentCrest, traits: UITraitCollection)] = [:]
    /// The chat each living face on the shelf stands for, and what it is acting out now.
    private var facePoses: [String: Recent] = [:]
    /// The living faces standing on the shelf, kept only while the shelf shows them.
    private let liveFaces = NSMapTable<NSString, AgentFaceView>.strongToWeakObjects()
    /// What moves behind the Colosseum's portal, which fights only while the drawer is open.
    private lazy var portal: ColosseumGlimpseView = {
        let portal = ColosseumGlimpseView.portal()
        portal.setHeld(!sidebar.headsOpen, by: .shut)
        return portal
    }()
    /// The colours and machines the Pro stage's cards were last listed with, which its pictures are painted from.
    private var stageDrawing: (inks: ProStage.Inks, machines: [ProStage.Machine])?
    private var isStale = true
    private var pending: Task<Void, Never>?
    /// How long the listing holds still before the drawer reads it again: a finished turn moves it three or four times
    /// in a row.
    private static let settle = Duration.milliseconds(800)
    private static let ages = RelativeDateTimeFormatter()

    init(workspace: WorkspaceSplitViewController) {
        self.workspace = workspace
        sidebar = MidgarSidebar(host: workspace, configuration: MidgarSidebarConfiguration(isStaged: { PhoneSidebar.isStaged }))
        super.init()
        sidebar.delegate = self
    }

    /// Starts listening for the swipe, and follows the theme and everything the outline reads.
    func install() {
        sidebar.install()
        MidgarTheme.install(Theme.midgar)
        workspace?.registerForTraitChanges([ThemeIdentityTrait.self]) { [weak self] (_: WorkspaceSplitViewController, _: UITraitCollection) in
            MidgarTheme.install(Theme.midgar)
            self?.listingChanged()
        }
        for name: Notification.Name in [
            ProAccess.didChange, ProInvitation.didChange, MasterDesk.didChange, SavedChatStore.didChange,
            SessionPinStore.didChange, ImageGenStore.didChange, ImageStudio.didChange, ForgeRunner.didChange,
        ] {
            NotificationCenter.default.addObserver(self, selector: #selector(listingChanged), name: name, object: nil)
        }
    }

    /// Home's board or a store moved. The drawer reads the listing again once it has held still and no finger is on
    /// Home, so no frame of a scroll, a swipe or a landing pays for it, and shows it when what it lists changed.
    @objc func listingChanged() {
        guard sidebar.isAvailable else { return }
        isStale = true
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            self?.readWhenStill()
        }
    }

    /// The window changed width: a drawer it now has lists what it missed while the window had columns.
    func widthChanged() {
        sidebar.widthChanged()
        listingChanged()
    }

    /// Columns have their own sidebar, so the drawer leaves the window and its list stops laying out. One that was out
    /// goes without a word that it closed.
    func yieldToColumns() {
        sidebar.uninstall()
        lookIn(false)
    }

    /// The window is one stack again; the drawer listens at once and warms its panel once the
    /// rotation has settled, so the turn pays for neither.
    func returnToStack() {
        sidebar.install()
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(400)) { [weak self] in
            guard let self, self.workspace?.isShowingColumns == false else { return }
            self.sidebar.warm()
        }
    }

    private func readWhenStill() {
        pending = nil
        guard isStale, sidebar.isAvailable else { return }
        if workspace?.home.isUnderFinger == true { return listingChanged() }
        let shown = listed
        if read() != shown { sidebar.reload() }
    }

    /// What the drawer lists now, kept for every later ask until the listing moves again.
    private func read() -> MidgarSidebarContent {
        let facts = facts ?? Facts()
        let items = SidebarOutline.sections(SidebarReading(digest: facts.digest, place: .home)).flatMap(\.1)
        outline = Dictionary(items.map { (SidebarOutline.id($0), $0) }) { first, _ in first }
        let content = Self.content(facts)
        if let traits = workspace?.home.traitCollection {
            faceArt = Dictionary(facts.recent.map { ($0.art.key, ($0.crest, traits)) }) { first, _ in first }
        }
        facePoses = Dictionary(facts.recent.map { ($0.art.key, $0) }) { first, _ in first }
        for (key, recent) in facePoses { liveFaces.object(forKey: key as NSString).map { Self.wear($0, recent) } }
        stageDrawing = facts.inks.map { ($0, facts.machines) }
        listed = content
        isStale = false
        return content
    }

    /// A launch that drives itself, a tour, a bench or a screenshot, never spends the first look.
    nonisolated static var isStaged: Bool {
        let process = ProcessInfo.processInfo
        return process.environment.keys.contains { $0.hasPrefix("TAILSCODE_") } || process.arguments.contains("--demo")
    }

    private var facts: Facts? {
        guard let home = workspace?.home else { return nil }
        let servers = home.viewModel.servers
        let target = AppPreferences.lastComposeTarget?.profileID
        let machine = servers.first { $0.id == target } ?? servers.first
        let traits = home.traitCollection
        let recent = Self.faced(home.viewModel.entries, isLive: home.isLive).map { chat in
            let face = home.rowFace(chat.entry)
            return Recent(
                entry: chat.entry, isLive: chat.isLive, look: AgentFaceArt.look(AgentCrest.read(chat.entry), traits: traits),
                icon: face.icon, settled: face.settled)
        }
        var digest = ChatListDigest(listing: home.viewModel, isLive: home.isLive)
        digest.signal = home.agentsSignal
        return Facts(
            digest: digest, recent: recent,
            machine: machine?.name, address: machine?.baseURL.host,
            version: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
            isRendering: ForgeRunner.shared.isRendering,
            isPainting: StudioNotices.shared.out > 0, inks: ProStage.Inks(home.traitCollection.modifyingTraits { $0.userInterfaceStyle = .dark }),
            machines: ProStage.Machine.saved(in: home.traitCollection),
            ultracode: Self.ultracodeChats(home.viewModel.entries, isLive: home.isLive))
    }

    /// How many chats at work run at ultracode now, or as many as a Debug launch poses
    /// (`TAILSCODE_SIDEBAR_ULTRACODE=<n>`) for a check or a screenshot.
    private static func ultracodeChats(_ entries: [SessionEntry], isLive: (SessionEntry) -> Bool) -> Int {
        #if DEBUG
            if let posed = ProcessInfo.processInfo.environment["TAILSCODE_SIDEBAR_ULTRACODE"].flatMap(Int.init) { return posed }
        #endif
        let activity = SessionActivity.shared
        return entries.filter { isLive($0) && activity.runsUltracode($0) }.count
    }

    static func content(_ facts: Facts) -> MidgarSidebarContent {
        let digest = facts.digest
        let outline = SidebarOutline.sections(SidebarReading(digest: digest, place: .home))
        var sections: [MidgarSidebarSection] = []
        if !facts.recent.isEmpty {
            sections.append(MidgarSidebarSection(
                id: Identifier.recent, title: String(localized: "Recent"),
                items: [.shelf(Identifier.faces, title: String(localized: "Recent"), items: facts.recent.map(recentRow))]))
        }
        for (section, items) in outline {
            let title = SidebarOutline.title(of: section)
            sections.append(MidgarSidebarSection(
                id: SidebarOutline.id(.header(section)), title: title.isEmpty ? nil : title,
                items: items.compactMap { row($0, facts) }))
        }
        if let stage = stage(facts) {
            let places = sections.firstIndex { $0.id != Identifier.recent }.map { $0 + 1 } ?? sections.endIndex
            sections.insert(MidgarSidebarSection(id: Identifier.cards, items: [MidgarSidebarItem(id: Identifier.offer, kind: .premium(stage))]), at: places)
        }
        return MidgarSidebarContent(header: header(facts), sections: sections, footer: footer(facts.version), floor: floor(facts))
    }

    /// The sidebar's rain rising behind the foot for a copy that owns Pro, which the stage at the top no longer sells.
    private static func floor(_ facts: Facts) -> MidgarHeroLook? {
        guard ProAccess.shared.isPro, !posesStage, let inks = facts.inks else { return nil }
        return ProStage.floorLook(inks, ultracode: facts.ultracode)
    }

    /// The ids the drawer lists from the outline, in order: what a test holds to the iPad sidebar's `listedIDs`.
    static func listedIDs(_ facts: Facts) -> [String] {
        let cards: Set<String> = [Identifier.recent, Identifier.cards]
        return content(facts).sections.filter { !cards.contains($0.id) }.flatMap(\.items).map(\.id)
    }

    /// A row as the iPad's sidebar draws it: a machine and a pinned chat in their agent's colour, and what has work going
    /// on now, a place, the live chats, a machine, a pinned chat or a master, moving.
    private static func row(_ item: SidebarOutline.Item, _ facts: Facts) -> MidgarSidebarItem? {
        let digest = facts.digest
        let id = SidebarOutline.id(item)
        switch item {
        case .header: return nil
        case .place(.agents) where ColosseumGlimpseView.isAvailable: return portal(id, digest.signal)
        case .place(let place):
            return .row(
                id, title: SidebarOutline.title(of: place), symbol: SidebarOutline.symbol(of: place),
                tint: MidgarColor(SidebarOutline.tint(of: place)), isLive: isBusy(place, facts))
        case .scope(let scope):
            let title = SidebarOutline.title(of: scope, in: digest)
            let badge = SidebarOutline.count(of: scope, in: digest)?.nonZero
            let server = digest.servers.first { scope == .server($0.id) }
            let unreachable = server?.unreachable == true
            let isLive = scope == .live ? digest.live > 0 : (server?.live ?? 0) > 0
            return .row(
                id, title: title, symbol: SidebarOutline.symbol(of: scope, in: digest), badge: badge,
                spokenLabel: unreachable ? "\(title), \(String(localized: "Server unreachable"))" : nil,
                tint: MidgarColor(SidebarOutline.tint(of: scope, in: digest)), isLive: isLive && !unreachable)
        case .pinned(let key):
            guard let pinned = digest.pinned.first(where: { $0.key == key }) else { return nil }
            return .row(
                id, title: SessionListViewController.displayTitle(pinned.title), symbol: pinned.backend.symbolName,
                tint: MidgarColor(pinned.backend.brandColor), isLive: pinned.activity != nil)
        case .master(let master):
            guard let row = MasterDesk.shared.board.rows.first(where: { $0.id == master }) else { return nil }
            return .row(id, title: row.master.name, symbol: MasterStyle.symbol, badge: MasterReading.badge(row.master)?.nonZero,
                        spokenLabel: "\(row.master.name), \(MasterReading.state(row.master).text)",
                        tint: MidgarColor(SidebarOutline.tint(of: .masters)), isLive: row.master.task != nil)
        case .newMaster:
            return .row(id, title: MasterWords.newMaster, symbol: "plus", tint: MidgarColor(SidebarOutline.tint(of: .masters)))
        }
    }

    /// The Colosseum as a window onto its fight, with what goes on in it under its name.
    private static func portal(_ id: String, _ signal: PresenceSignal) -> MidgarSidebarItem {
        MidgarSidebarItem(id: id, kind: .window(SidebarOutline.portal(signal)))
    }

    /// Whether the place has work going on now, as the iPad's sidebar says: a chat live for the Colosseum, a render,
    /// a picture.
    private static func isBusy(_ place: SidebarPlace, _ facts: Facts) -> Bool {
        switch place {
        case .agents: facts.digest.live > 0
        case .video: facts.isRendering
        case .images: facts.isPainting
        default: false
        }
    }

    /// A chat at work or touched lately as its agent's face, the face every chat row and its fighter in the Colosseum wear, with
    /// its title under it and what it is doing now while its turn is open, or where and when it was last touched. The
    /// shelf's live mark stays off it, since the face already acts out the work and the line under it names it.
    static func recentRow(_ recent: Recent) -> MidgarSidebarItem {
        let entry = recent.entry
        let session = entry.session
        let when = ages.localizedString(for: session.updatedAt, relativeTo: Date())
        let task = session.agentTask?.trimmingCharacters(in: .whitespacesAndNewlines)
        let doing = task.flatMap { $0.isEmpty ? nil : $0 } ?? String(localized: "Working")
        let subtitle = recent.isLive ? doing : when
        let title = SessionListViewController.displayTitle(session.title)
        let spoken = [title, recent.crest.spoken, entry.profileName].joined(separator: ", ")
        return .row(
            Identifier.recentPrefix + ChatSelection.key(entry), title: title, symbol: entry.backendType.symbolName,
            art: recent.art, spokenLabel: spoken, tint: MidgarColor(Theme.Color.crest(recent.crest)), symbolStyle: .tile,
            subtitle: subtitle, isLive: false)
    }

    /// Pro's free week while it can be started, Pro itself after it, and nothing for a copy that has Pro or sells none,
    /// on the sidebar's own cut of the Pro sheet's stage (`ProStage.sidebarLook`) hanging its tour of what Pro adds, each card drawn
    /// with this copy's machines and naming its perk as it comes to the front.
    private static func stage(_ facts: Facts) -> MidgarSidebarPremium? {
        let access = ProAccess.shared
        guard (access.sellsPro && !access.hasProAccess) || posesStage, let inks = facts.inks else { return nil }
        let perks = ProOffer.perks(liveActivities: true)
        let subject = ProStage.tour(of: perks.map(\.symbol), leading: nil, machines: facts.machines)
        guard case .tour(let tour) = subject else { return nil }
        let signature = stageSignature(inks, tour.machines)
        let cards = tour.stops.map { benefit in
            MidgarSidebarPremium.Card(
                MidgarSidebarArt(benefit.cardID(drawnFrom: signature)),
                caption: perks.first { ProStage.Benefit(perkSymbol: $0.symbol) == benefit }?.text)
        }
        let week = access.canStartProWeek
        return MidgarSidebarPremium(
            name: ProOffer.title, symbol: ProStage.proSymbol, title: week ? ProWeek.offerTitle : ProOffer.headline,
            body: week ? ProWeek.offerBody : ProInvitation.body(.pro), action: week ? ProWeek.startTitle : String(localized: "Unlock Pro"),
            look: ProStage.sidebarLook(inks, for: subject, ultracode: facts.ultracode), cards: cards)
    }

    /// Whether a Debug launch asks for the Pro stage whatever this copy holds (`TAILSCODE_SIDEBAR_PRO=1`), so the demo
    /// world, which has Pro, can show it for a check or a screenshot.
    private static var posesStage: Bool {
        #if DEBUG
            ProcessInfo.processInfo.environment["TAILSCODE_SIDEBAR_PRO"] == "1"
        #else
            false
        #endif
    }

    /// Everything a stage card is drawn from, so the sidebar asks for it again when the theme or a machine changes.
    private static func stageSignature(_ inks: ProStage.Inks, _ machines: [ProStage.Machine]) -> String {
        let theme = [inks.accent, inks.info, inks.special, inks.surface, inks.label].map(ProStage.hex)
        let saved = machines.map { [$0.id, $0.name, $0.symbol, ProStage.hex($0.tint)].joined(separator: ":") }
        return (theme + saved).joined(separator: ",")
    }

    /// The machine new chats go to, over the plan, or over its address while this copy has no plan to name.
    private static func header(_ facts: Facts) -> MidgarSidebarHeader {
        let access = ProAccess.shared
        let plan: String? = access.isPro ? ProOffer.title : access.proWeekDaysUsed.map(ProWeek.progressText(used:))
        return MidgarSidebarHeader(
            name: facts.machine ?? "Tailscode", subtitle: plan ?? facts.address ?? "", spokenLabel: String(localized: "Settings"))
    }

    private static func footer(_ version: String) -> MidgarSidebarFooter {
        MidgarSidebarFooter(
            text: "Tailscode \(version)", symbol: "arrow.down.circle", spokenLabel: String(localized: "Software Updates"))
    }
}

extension PhoneSidebar: MidgarSidebarDelegate {
    func sidebarContent(_ sidebar: MidgarSidebar) -> MidgarSidebarContent {
        listed ?? read()
    }

    func sidebarStandingItem(_ sidebar: MidgarSidebar) -> String? {
        SidebarOutline.id(.place(.home))
    }

    /// Home, as the root of the phone's one stack, at rest and with nothing over it.
    func sidebarFront(_ sidebar: MidgarSidebar) -> UIViewController? {
        guard let workspace, !workspace.isShowingColumns, workspace.presentedViewController == nil,
            let stack = workspace.home.navigationController, stack.viewControllers.count == 1,
            stack.topViewController === workspace.home, stack.transitionCoordinator == nil
        else { return nil }
        return workspace.home
    }

    func sidebar(_ sidebar: MidgarSidebar, didSelect item: MidgarSidebarItem) { go(to: item.id) }

    func sidebar(_ sidebar: MidgarSidebar, didSelectLocked item: MidgarSidebarItem) { go(to: item.id) }

    func sidebarDidSelectHeader(_ sidebar: MidgarSidebar) { workspace?.openSettings() }

    func sidebarDidSelectFooter(_ sidebar: MidgarSidebar) {
        guard let home = workspace?.home else { return }
        UpdateCenterViewController.present(from: home)
    }

    func sidebarYieldsToSystem(_ sidebar: MidgarSidebar) -> Bool {
        workspace?.isShowingColumns ?? true
    }

    /// The drawer covers Home's own window and shows its portal, so one of the two fights at a time.
    func sidebarDidOpen(_ sidebar: MidgarSidebar) { lookIn(true) }

    func sidebarDidClose(_ sidebar: MidgarSidebar) { lookIn(false) }

    private func lookIn(_ isOpen: Bool) {
        portal.setHeld(!isOpen, by: .shut)
        workspace?.home.corner.glimpse.setHeld(isOpen, by: .sidebar)
    }

    /// The Colosseum behind its portal, or a chat's agent on the shelf as its living face, acting out what the chat is
    /// doing while the drawer shows it.
    func sidebar(_ sidebar: MidgarSidebar, liveViewFor art: MidgarSidebarArt) -> UIView? {
        if art == SidebarOutline.portalArt { return portal }
        guard let recent = facePoses[art.key] else { return nil }
        let face = AgentFaceView(size: .shelf)
        Self.wear(face, recent)
        liveFaces.setObject(face, forKey: art.key as NSString)
        return face
    }

    private static func wear(_ face: AgentFaceView, _ recent: Recent) {
        face.show(recent.crest, icon: recent.icon, settled: recent.settled, seed: recent.entry.session.id)
    }

    /// An agent's face on the shelf, or a card of the Pro stage's tour, painted off the main thread as the Pro sheet
    /// paints it.
    func sidebar(_ sidebar: MidgarSidebar, imageFor art: MidgarSidebarArt) async -> UIImage? {
        if let face = faceArt[art.key] { return AgentFaceArt.image(face.crest, traits: face.traits) }
        guard let benefit = ProStage.Benefit(cardID: art.key), let drawing = stageDrawing else { return nil }
        let image = await Task.detached(priority: .userInitiated) {
            ProTourCards.card(for: benefit, machines: drawing.machines, inks: drawing.inks)
        }.value
        return image.map { UIImage(cgImage: $0) }
    }

    private func go(to id: String) {
        guard let workspace else { return }
        let home = workspace.home
        if id.hasPrefix(Identifier.recentPrefix) {
            let key = String(id.dropFirst(Identifier.recentPrefix.count))
            if let entry = home.viewModel.entries.first(where: { ChatSelection.key($0) == key }) { _ = home.openChat(for: entry) }
        } else if id == Identifier.offer {
            home.acceptProInvitation(placement: .sidebar)
        } else if let item = outline[id] {
            home.open(item)
        }
    }
}

extension Int {
    /// The count as a badge, or nil for none.
    fileprivate var nonZero: String? { self > 0 ? "\(self)" : nil }
}
