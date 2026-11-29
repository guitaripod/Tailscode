import Foundation
import MidgarCommerce
import MidgarCore
import Observation
import StoreKit
import TailscodeCore

#if canImport(UIKit)
    import UIKit
#elseif canImport(AppKit)
    import AppKit
#endif

/// Whether Pro is held, and the one way the iPhone app and the Mac app buy and restore it.
///
/// The app is open source and every screen is in the free copy, so Pro is what a person gets past one machine, and for
/// a copy downloaded from 2.0 on, steering its agents past its Pro week (`ProSteering`); every check here is an honest
/// gate. The purchase engine is `MidgarStore`: it listens to `Transaction.updates`, finishes what it grants,
/// carries the Midgar ID as the `appAccountToken` and reports every purchase to the Midgar ledger. This
/// model reads `store.isEntitled(to: "pro")` and keeps three things the engine does not:
///
/// - A cached flag, so a launch without a network still opens as Pro until the engine has answered.
/// - A copy that sells nothing, the direct Mac build, which is unlocked rather than pretending to sell.
/// - A developer unlock for debug builds on the phone, switched off by `--simulate-free`.
/// - The Pro week (`ProWeek`): every gate reads `hasProAccess`, which it opens; only the purchase screens read `isPro`.
/// - Which side of the steering gate this copy was downloaded on (`ProSteering`, D48), read once from `AppTransaction`.
@MainActor
@Observable
final class ProAccess {
    enum PurchaseOutcome: Sendable, Equatable {
        case success, pending, cancelled, unverified
    }

    enum RestoreOutcome: Sendable, Equatable {
        case restored, nothingFound, cancelled
    }

    static let shared = ProAccess(
        store: TailscodeMidgar.shared.store,
        sellsPro: TailscodeMidgar.sellsPro,
        debugUnlock: debugUnlockByDefault,
        week: .live(),
        appTransaction: liveAppTransaction)

    /// The first download as StoreKit verified it: the version it was, and whether a Mac made it, where StoreKit says.
    struct FirstDownload: Sendable, Equatable {
        let originalAppVersion: String
        let originalPlatformIsMac: Bool?
    }

    static let didChange = Notification.Name("ProAccess.didChange")

    private static let cacheKey = "tailscode.isPro"
    private static let steeringKey = "tailscode.steering.gate"

    /// Whether this copy can sell anything. Every surface that would offer a purchase reads this rather
    /// than the compile flag.
    let sellsPro: Bool

    private(set) var isPro: Bool

    /// The Pro week as of the last check. `didChange` is posted when it begins and when it ends.
    private(set) var proWeekPhase: ProWeek.Phase

    /// Whether this copy was first downloaded before the steering gate; nil until StoreKit has answered once.
    private(set) var startedBeforeSteeringGate: Bool?

    @ObservationIgnored private let store: MidgarStore?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let debugUnlock: Bool
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored private let week: ProWeekStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var weekTimer: Task<Void, Never>?
    @ObservationIgnored private let appTransaction: (@Sendable () async -> FirstDownload?)?

    /// Debug builds on the phone are Pro by default so the developer's own device is never gated; pass
    /// `--simulate-free` to exercise the paywall and gates.
    static var debugUnlockByDefault: Bool {
        #if DEBUG && os(iOS)
            return !CommandLine.arguments.contains("--simulate-free")
        #else
            return false
        #endif
    }

    /// - Parameters:
    ///   - week: Where the Pro week is remembered. Only the shared instance passes the live store, keychain included;
    ///     every other instance, as in tests, keeps the week in `defaults` alone.
    ///   - now: The clock, injectable for tests.
    ///   - appTransaction: Reads the first download from StoreKit; nil, as in tests, leaves the steering gate undecided.
    init(
        store: MidgarStore?, sellsPro: Bool, defaults: UserDefaults = .standard,
        debugUnlock: Bool = false, week: ProWeekStore? = nil, now: @escaping () -> Date = Date.init,
        appTransaction: (@Sendable () async -> FirstDownload?)? = nil
    ) {
        self.store = store
        self.sellsPro = sellsPro
        self.defaults = defaults
        self.debugUnlock = debugUnlock
        self.week = week ?? ProWeekStore(defaults: defaults, usesKeychain: false)
        self.now = now
        self.appTransaction = appTransaction
        isPro = debugUnlock || !sellsPro || defaults.bool(forKey: Self.cacheKey)
        proWeekPhase = ProWeek.phase(start: self.week.start, now: now())
        startedBeforeSteeringGate = defaults.string(forKey: Self.steeringKey).map { $0 != "gated" }
    }

    /// Pro is held or the Pro week runs. Every gate reads this.
    var hasProAccess: Bool { isPro || proWeekPhase.isActive }

    /// Whether this copy may send, approve, answer and start chats (`ProSteering`). The demo world is the platform gate's to
    /// add.
    var canSteer: Bool {
        ProSteering.allows(
            hasProAccess: hasProAccess, sellsPro: sellsPro, demo: false, startedBeforeGate: startedBeforeSteeringGate)
    }

    /// Whether steering is part of Pro for this copy, so the Pro sheet and the week speak of it.
    var steeringIsPro: Bool { sellsPro && startedBeforeSteeringGate == false }

    /// When the Pro week ends, while it runs for a copy that has not bought Pro.
    var proWeekEndsAt: Date? {
        guard !isPro, case .active(let endsAt) = proWeekPhase else { return nil }
        return endsAt
    }

    /// Whether the Pro sheet may offer the week: a copy that sells Pro, has not bought it and never had a week here.
    var canStartProWeek: Bool { sellsPro && !isPro && proWeekPhase == .notStarted }

    /// The week is over for a copy that did not buy Pro, and its note has not been shown.
    var isProWeekEndNoticeDue: Bool { !isPro && proWeekPhase.hasEnded && !week.endNoticeShown }

    func markProWeekEndNoticeShown() {
        week.endNoticeShown = true
    }

    /// Starts the week for the person who asked for it. `servers` is how many servers are saved now, which is how many the
    /// free copy keeps connected afterwards. Returns whether it started.
    @discardableResult
    func startProWeek(servers: Int) -> Bool {
        guard canStartProWeek else { return false }
        let start = now()
        week.keeps = max(ProOffer.freeServerLimit, servers)
        week.saveStart(start)
        MidgarLog.info("pro week started, ends \(start.addingTimeInterval(ProWeek.length))", category: .commerce)
        refreshProWeek()
        return true
    }

    /// Brings the phase up to date, tells the screens when it changed, and wakes again when the week ends, so an app left
    /// open closes the week on time.
    func refreshProWeek() {
        let current = now()
        let phase = ProWeek.phase(start: week.start, now: current)
        weekTimer?.cancel()
        if case .active(let endsAt) = phase {
            let delay = max(1, endsAt.timeIntervalSince(current))
            weekTimer = Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.refreshProWeek()
            }
        }
        guard phase != proWeekPhase else { return }
        proWeekPhase = phase
        MidgarLog.info("pro week -> \(phase)", category: .commerce)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// A server saved while the week runs is lent by it, and rests after the week unless Pro is bought.
    func noteServerAdded(_ id: String) {
        guard !isPro, proWeekPhase.isActive else { return }
        week.lent = week.lent.union([id])
    }

    /// A deleted server is no longer lent or picked.
    func forgetServer(_ id: String) {
        week.lent = week.lent.subtracting([id])
        week.picks = week.picks.filter { $0 != id }
    }

    /// The saved servers that rest now (`ServerAllowance`), from the ids of every saved server in the order they were saved.
    func restingServerIDs(saved: [String]) -> Set<String> {
        ServerAllowance.resting(
            saved: saved, lent: week.lent, picks: week.picks, keeps: week.keeps, isPro: isPro, phase: proWeekPhase)
    }

    /// Keeps `id` connected in place of `replacing`, which rests instead.
    func keepServer(_ id: String, replacing: String, connected: [String]) {
        week.picks = ServerAllowance.keep(id, replacing: replacing, connected: connected)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    #if DEBUG
        /// `TAILSCODE_PRO_WEEK=<days>` starts the week that many days ago with its note unseen and every saved server but the
        /// first lent by it, so 8 shows the end note and a resting server; `none` forgets the week.
        func stageProWeekIfAsked(savedServers: [String]) {
            guard let value = ProcessInfo.processInfo.environment["TAILSCODE_PRO_WEEK"] else { return }
            week.reset()
            if let days = Double(value) {
                week.saveStart(now().addingTimeInterval(-days * 86_400))
                week.keeps = ProOffer.freeServerLimit
                week.lent = Set(savedServers.dropFirst())
            }
            refreshProWeek()
            NotificationCenter.default.post(name: Self.didChange, object: nil)
            MidgarLog.info("debug: pro week staged \(value)", category: .commerce)
        }
    #endif

    /// Reads what the store holds at launch, reports the purchases made before the store existed to the
    /// ledger once, and follows the store from then on: an Ask to Buy approval, a refund and a purchase
    /// made on another device all arrive as events.
    func start() {
        refreshProWeek()
        if sellsPro { Task { await decideSteeringGateIfNeeded() } }
        guard sellsPro, let store, eventsTask == nil else { return }
        eventsTask = Task { [weak self] in
            let events = await store.events()
            await self?.refreshEntitlements()
            await store.reportPurchaseHistory()
            for await event in events {
                await self?.handle(event)
            }
        }
    }

    func refreshEntitlements() async {
        refreshProWeek()
        guard sellsPro, let store else { return }
        await store.refresh()
        await adoptEntitlement(of: store)
    }

    /// The unlock as StoreKit prices it for this storefront. An unreachable store answers with nothing rather than
    /// failing.
    func proProduct() async -> StoreProduct? {
        guard let store else { return nil }
        return (try? await store.products())?.first { $0.id == ProOffer.productID }
    }

    #if os(iOS)
        /// - Parameter scene: the scene the confirmation sheet hangs from. Without one StoreKit finds the
        ///   foreground window itself, which a test host has none of.
        func purchase(_ product: StoreProduct, confirmIn scene: UIScene? = nil) async throws
            -> PurchaseOutcome
        {
            try await settle { store in
                if let scene {
                    return try await store.purchase(product.id, confirmIn: scene)
                }
                return try await store.purchase(product.id)
            }
        }
    #endif

    #if os(macOS)
        /// - Parameter window: the window the purchase was asked for from, which is where StoreKit hangs
        ///   its confirmation. Read from whatever happened to be key, a purchase started as a sheet or a
        ///   popover closed could find no window at all and confirm into one never shown.
        func purchase(_ product: StoreProduct, in window: NSWindow?) async throws -> PurchaseOutcome {
            let host = window ?? NSApplication.shared.keyWindow ?? NSApplication.shared.mainWindow
            return try await settle { store in
                if let host {
                    return try await store.purchase(product.id, confirmIn: host)
                }
                return try await store.purchase(product.id)
            }
        }
    #endif

    func restore() async throws -> RestoreOutcome {
        guard let store else { throw PurchaseFailure.other }
        do {
            try await store.restore()
        } catch let error as MidgarStoreError {
            if PurchaseFailure.isCancellation(error) { return .cancelled }
            throw PurchaseFailure(error)
        }
        await adoptEntitlement(of: store)
        return isPro ? .restored : .nothingFound
    }

    /// Runs one purchase on the store and turns what it ended in into the outcomes the screens show. A
    /// transaction that failed verification is an outcome, a dismissed sheet is a cancel, and every other
    /// store failure is thrown as a sentence. A purchase that went through answers the Pro sheet, so the
    /// review prompt may ask again (`ReviewPromptPolicy.notePurchase`).
    func settle(
        _ attempt: (MidgarStore) async throws -> MidgarPurchaseResult
    ) async throws -> PurchaseOutcome {
        guard let store else { throw PurchaseFailure.other }
        do {
            let result = try await attempt(store)
            await adoptEntitlement(of: store)
            switch result {
            case .purchased:
                ReviewPromptPolicy.notePurchase()
                return .success
            case .pending: return .pending
            case .cancelled: return .cancelled
            }
        } catch let error as MidgarStoreError {
            if PurchaseFailure.isCancellation(error) { return .cancelled }
            if case .unverifiedTransaction = error { return .unverified }
            throw PurchaseFailure(error)
        }
    }

    private func handle(_ event: MidgarStoreEvent) async {
        switch event {
        case .entitlementsChanged:
            if let store { await adoptEntitlement(of: store) }
        case .purchaseApproved(let productID):
            MidgarLog.info("purchase of \(productID) approved", category: .commerce)
        case .refused(let productID):
            MidgarLog.error("purchase of \(productID) failed verification", category: .commerce)
        }
    }

    /// Decides once, from the first download, which side of the steering gate this copy is on, and keeps the answer, so a
    /// later launch without a network reads it at once. Until it is known, or when StoreKit cannot say, the copy steers.
    private func decideSteeringGateIfNeeded() async {
        #if DEBUG
            if let staged = ProcessInfo.processInfo.environment["TAILSCODE_STEERING"] {
                startedBeforeSteeringGate = !staged.hasPrefix("gated")
                MidgarLog.info("steering gate: staged \(staged)", category: .commerce)
                NotificationCenter.default.post(name: Self.didChange, object: nil)
                return
            }
        #endif
        guard defaults.string(forKey: Self.steeringKey) == nil, let appTransaction else { return }
        guard let first = await appTransaction() else {
            MidgarLog.notice("steering gate: no verified app transaction, steering stays open", category: .commerce)
            return
        }
        let before = ProSteering.startedBeforeGate(
            originalAppVersion: first.originalAppVersion, originalPlatformIsMac: first.originalPlatformIsMac)
        defaults.set(before ? "open" : "gated", forKey: Self.steeringKey)
        startedBeforeSteeringGate = before
        MidgarLog.info(
            "steering gate: \(before ? "open" : "gated") (originalAppVersion=\(first.originalAppVersion))", category: .commerce)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The verified `AppTransaction` of this install, read without a sign-in prompt.
    private static let liveAppTransaction: @Sendable () async -> FirstDownload? = {
        guard let result = try? await AppTransaction.shared, case .verified(let transaction) = result else { return nil }
        var isMac: Bool?
        if #available(iOS 18.4, macOS 15.4, *) { isMac = transaction.originalPlatform == .macOS }
        return FirstDownload(originalAppVersion: transaction.originalAppVersion, originalPlatformIsMac: isMac)
    }

    private func adoptEntitlement(of store: MidgarStore) async {
        setPro(await store.isEntitled(to: TailscodeMidgar.entitlement))
    }

    private func setPro(_ value: Bool) {
        guard !debugUnlock, isPro != value else { return }
        isPro = value
        defaults.set(value, forKey: Self.cacheKey)
        MidgarLog.info("pro entitlement -> \(value)", category: .commerce)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
