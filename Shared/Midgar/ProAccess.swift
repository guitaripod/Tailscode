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
/// The app is open source and every screen is in the free copy, which watches; Pro is steering its agents past the Pro
/// week (`ProSteering`) and everything past one machine, and every check here is an honest gate. The purchase engine is
/// `MidgarStore`: it listens to `Transaction.updates`, finishes what it grants, carries the Midgar ID as the
/// `appAccountToken` and reports every purchase to the Midgar ledger. This model reads `store.isEntitled(to: "pro")` and
/// keeps what the engine does not:
///
/// - A cached flag, so a launch without a network still opens as Pro until the engine has answered.
/// - A copy that sells nothing, the direct Mac build, which is unlocked rather than pretending to sell.
/// - A developer unlock for debug builds on the phone, switched off by `--simulate-free`.
/// - The Pro week (`ProWeek`): every gate reads `hasProAccess`, which it opens; only the purchase screens read `isPro`.
/// - How Pro is paid for here (`ProPlans.Standing`), read from StoreKit's own history without finishing anything: a copy
///   whose three yearly payments stand holds Pro whether or not the subscription goes on.
/// - Whether this copy was first downloaded before 2.0, read once from `AppTransaction`, which is what its early price
///   hangs on.
@MainActor
@Observable
final class ProAccess {
    enum PurchaseOutcome: Sendable, Equatable {
        case success, pending, cancelled, unverified
    }

    enum RestoreOutcome: Sendable, Equatable {
        case restored, nothingFound, cancelled
    }

    static let shared: ProAccess = {
        let access = ProAccess(
            store: TailscodeMidgar.shared.store,
            sellsPro: TailscodeMidgar.sellsPro,
            debugUnlock: debugUnlockByDefault,
            week: .live(),
            appTransaction: liveAppTransaction,
            storeStanding: storeKitStanding)
        access.remindsOfCharges = true
        return access
    }()

    /// The first download as StoreKit verified it: the version it was, and whether a Mac made it, where StoreKit says.
    struct FirstDownload: Sendable, Equatable {
        let originalAppVersion: String
        let originalPlatformIsMac: Bool?
    }

    /// The plans as the store prices them for this storefront. A plan the store did not answer for is nil, and the early
    /// price is there only while it stands for this copy.
    struct Plans: Sendable, Equatable {
        var yearly: StoreProduct?
        var monthly: StoreProduct?
        var once: StoreProduct?
        var early: StoreProduct?
        var earlyEnds: Date?

        var isEmpty: Bool { yearly == nil && monthly == nil && once == nil && early == nil }
    }

    static let didChange = Notification.Name("ProAccess.didChange")

    private static let cacheKey = "tailscode.isPro"
    private static let firstDownloadKey = "tailscode.steering.gate"
    private static let standingKey = "tailscode.plans.standing"
    private static let firstRanKey = "tailscode.plans.firstRan"

    /// Whether this copy can sell anything. Every surface that would offer a purchase reads this rather
    /// than the compile flag.
    let sellsPro: Bool

    private(set) var isPro: Bool

    /// The Pro week as of the last check. `didChange` is posted when it begins and when it ends.
    private(set) var proWeekPhase: ProWeek.Phase

    /// Whether this copy was first downloaded before 2.0; nil until StoreKit has answered once.
    private(set) var startedBeforeGate: Bool?

    /// How Pro is paid for on this Apple Account, as of the last read of the store.
    private(set) var standing: ProPlans.Standing

    @ObservationIgnored private let store: MidgarStore?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let debugUnlock: Bool
    @ObservationIgnored private var eventsTask: Task<Void, Never>?
    @ObservationIgnored private let week: ProWeekStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var weekTimer: Task<Void, Never>?
    @ObservationIgnored private let appTransaction: (@Sendable () async -> FirstDownload?)?
    @ObservationIgnored private let storeStanding: (@Sendable () async -> ProPlans.Standing)?
    @ObservationIgnored private var weekRecord: ProWeek.Record
    @ObservationIgnored private var standingIsStaged = false
    /// Whether a change of standing sets the reminder of the next charge (`ProChargeReminder`), which only the app's own
    /// instance does.
    @ObservationIgnored var remindsOfCharges = false

    /// Debug builds on the phone are Pro by default so the developer's own device is never gated; pass
    /// `--simulate-free` to exercise the paywall and gates.
    static var debugUnlockByDefault: Bool {
        #if DEBUG && os(iOS)
            return !simulatesFree
        #else
            return false
        #endif
    }

    /// Whether a debug launch asked to be a copy without Pro, `--simulate-free`: the phone's developer unlock is off
    /// and what an earlier launch cached is not believed, so a Mac whose settings remember Pro shows the plans too.
    static var simulatesFree: Bool {
        #if DEBUG
            return CommandLine.arguments.contains("--simulate-free")
        #else
            return false
        #endif
    }

    /// - Parameters:
    ///   - week: Where the Pro week is remembered. Only the shared instance passes the live store, keychain included;
    ///     every other instance, as in tests, keeps the week in `defaults` alone.
    ///   - now: The clock, injectable for tests.
    ///   - appTransaction: Reads the first download from StoreKit; nil, as in tests, leaves it unknown.
    ///   - storeStanding: Reads how Pro is paid for from StoreKit; nil, as in tests, leaves the standing as cached.
    init(
        store: MidgarStore?, sellsPro: Bool, defaults: UserDefaults = .standard,
        debugUnlock: Bool = false, week: ProWeekStore? = nil, now: @escaping () -> Date = Date.init,
        appTransaction: (@Sendable () async -> FirstDownload?)? = nil,
        storeStanding: (@Sendable () async -> ProPlans.Standing)? = nil
    ) {
        self.store = store
        self.sellsPro = sellsPro
        self.defaults = defaults
        self.debugUnlock = debugUnlock
        self.week = week ?? ProWeekStore(defaults: defaults, usesKeychain: false)
        self.now = now
        self.appTransaction = appTransaction
        self.storeStanding = storeStanding
        isPro = debugUnlock || !sellsPro || (!Self.simulatesFree && defaults.bool(forKey: Self.cacheKey))
        weekRecord = self.week.record
        proWeekPhase = ProWeek.phase(weekRecord, now: now())
        startedBeforeGate = defaults.string(forKey: Self.firstDownloadKey).map { $0 != "gated" }
        standing =
            defaults.data(forKey: Self.standingKey).flatMap { try? JSONDecoder().decode(ProPlans.Standing.self, from: $0) }
            ?? ProPlans.Standing()
        if sellsPro, defaults.object(forKey: Self.firstRanKey) == nil {
            defaults.set(now().timeIntervalSince1970, forKey: Self.firstRanKey)
        }
    }

    /// Pro is held or the Pro week runs. Every gate reads this.
    var hasProAccess: Bool { isPro || proWeekPhase.isActive }

    /// Whether this copy may send, approve, answer and start chats (`ProSteering`). The demo world is the platform gate's to
    /// add.
    var canSteer: Bool {
        ProSteering.allows(hasProAccess: hasProAccess, sellsPro: sellsPro, demo: false)
    }

    /// Whether a steer said or pressed in car mode goes through: on the road it does on every copy (D61).
    func canSteer(driving: Bool) -> Bool {
        ProSteering.allows(hasProAccess: hasProAccess, sellsPro: sellsPro, demo: false, driving: driving)
    }

    /// How many days of the Pro week are used, while it runs for a copy that has not bought Pro.
    var proWeekDaysUsed: Int? {
        guard !isPro, case .active(let used, _) = proWeekPhase else { return nil }
        return used
    }

    /// Whether there is a plan left to take: a copy without Pro, or one whose Pro is paid by the month, which is still
    /// offered the year and the one payment.
    var offersPlans: Bool { sellsPro && (!isPro || standing.paysByMonth) }

    /// Until when this copy is offered the unlock sold before 2.0 at its own price (`ProPlans.earlyOfferEnds`), while
    /// there is a plan left for it to take.
    var earlyOfferEnds: Date? {
        guard offersPlans else { return nil }
        let firstRan = (defaults.object(forKey: Self.firstRanKey) as? Double).map(Date.init(timeIntervalSince1970:))
        return ProPlans.earlyOfferEnds(startedBeforeGate: startedBeforeGate, firstRan: firstRan, now: now())
    }

    /// What Home's card about money has to say now (`ProNotice`), given the turns finished on this device.
    func notice(turns: Int) -> ProNotice? {
        ProNotice.due(standing: standing, sellsPro: sellsPro, earlyOfferEnds: earlyOfferEnds, turns: turns, now: now())
    }

    /// Whether the Pro sheet may offer the week: a copy that sells Pro, has not bought it and never had a week here.
    var canStartProWeek: Bool { sellsPro && !isPro && proWeekPhase == .notStarted }

    /// The week is over for a copy that did not buy Pro, and its note has not been shown.
    var isProWeekEndNoticeDue: Bool { !isPro && proWeekPhase.hasEnded && !week.endNoticeShown }

    func markProWeekEndNoticeShown() {
        week.endNoticeShown = true
    }

    /// Starts the week for the person who asked for it, spending today as its first day. `servers` is how many servers
    /// are saved now, which is how many the free copy keeps connected afterwards; a count an earlier week left stands.
    /// Returns whether it started.
    @discardableResult
    func startProWeek(servers: Int) -> Bool {
        guard canStartProWeek else { return false }
        if week.keeps == 0 { week.keeps = max(ProOffer.freeServerLimit, servers) }
        spendToday()
        MidgarLog.info("pro week started", category: .commerce)
        TailscodeFunnel.proWeekStarted()
        return proWeekPhase.isActive
    }

    /// The copy was put to use while its week runs: a steer, or the app opened with a server the week lent. Today is
    /// spent, once.
    func noteProWeekUse() {
        guard sellsPro, !isPro, proWeekPhase.isActive else { return }
        spendToday()
    }

    /// The app came to the front: the week is brought up to date, and a day on which a server it lent is saved counts
    /// as used.
    func appBecameActive(savedServers: [String]) {
        refreshProWeek()
        if savedServers.contains(where: week.lent.contains) { noteProWeekUse() }
    }

    private func spendToday() {
        let next = ProWeek.spending(weekRecord, now: now())
        guard next != weekRecord else { return }
        weekRecord = next
        week.save(next)
        MidgarLog.info("pro week: \(next.spent.count) of \(ProWeek.days) days spent", category: .commerce)
        refreshProWeek()
    }

    /// Brings the phase up to date, closes a week that ran out, tells the screens when it changed, and wakes again at the
    /// last day's midnight, so an app left open closes the week on time.
    func refreshProWeek() {
        let current = now()
        let closed = ProWeek.closing(weekRecord, now: current)
        if closed != weekRecord {
            weekRecord = closed
            week.save(closed)
        }
        let phase = ProWeek.phase(weekRecord, now: current)
        weekTimer?.cancel()
        if case .active(_, let endsAt?) = phase {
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
        /// `TAILSCODE_PRO_WEEK=<days>` stages a week with that many days spent before today, its note unseen and every saved
        /// server but the first lent by it, so 3 shows it running and 8 shows the end note and a resting server; `over` is
        /// a week that ended with its note already read, and `none` forgets the week.
        func stageProWeekIfAsked(savedServers: [String]) {
            guard let value = ProcessInfo.processInfo.environment["TAILSCODE_PRO_WEEK"] else { return }
            week.reset()
            weekRecord = ProWeek.Record()
            if let days = value == "over" ? ProWeek.days : Int(value) {
                week.endNoticeShown = value == "over"
                let today = ProWeek.day(of: now())
                let spent = min(days, ProWeek.days)
                weekRecord = ProWeek.Record(spent: Array((today - spent)..<today), isOver: days >= ProWeek.days)
                week.save(weekRecord)
                week.keeps = ProOffer.freeServerLimit
                week.lent = Set(savedServers.dropFirst())
            }
            refreshProWeek()
            NotificationCenter.default.post(name: Self.didChange, object: nil)
            MidgarLog.info("debug: pro week staged \(value)", category: .commerce)
        }

        /// `TAILSCODE_PRO_STANDING=<payments>,<days until the period ends>,<1 when it renews>` stages a yearly plan, so
        /// `1,5,1` shows a renewal a week ahead and `3,200,1` a paid-up copy still renewing; a fourth part, `month`, makes
        /// it the monthly plan. Pro follows it. Nothing is kept and no reminder is set, so a device in real use is left as
        /// it was.
        private func stageStandingIfAsked() {
            guard let value = ProcessInfo.processInfo.environment["TAILSCODE_PRO_STANDING"] else { return }
            let parts = value.split(separator: ",").compactMap { Double($0) }
            guard parts.count == 3 else { return }
            let cycle: ProPlans.Cycle = value.hasSuffix(",month") ? .month : .year
            standingIsStaged = true
            standing = ProPlans.Standing(
                payments: Int(parts[0]), periodEnds: now().addingTimeInterval(parts[1] * 86_400), willRenew: parts[2] == 1,
                cycle: cycle, renewsBy: cycle)
            isPro = true
            NotificationCenter.default.post(name: Self.didChange, object: nil)
            MidgarLog.info("debug: pro standing staged \(value)", category: .commerce)
        }
    #endif

    /// Reads what the store holds at launch, reports the purchases made before the store existed to the
    /// ledger once, and follows the store from then on: an Ask to Buy approval, a refund and a purchase
    /// made on another device all arrive as events.
    func start() {
        refreshProWeek()
        #if DEBUG
            stageStandingIfAsked()
        #endif
        if sellsPro { Task { await readFirstDownloadIfNeeded() } }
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

    /// The plans as StoreKit prices them for this storefront, without the month for a copy already paying by it. An
    /// unreachable store answers with none rather than failing.
    func plans() async -> Plans {
        let early = earlyOfferEnds
        #if DEBUG
            if let staged = ProcessInfo.processInfo.environment["TAILSCODE_DEBUG_PRICE"] {
                var plans = Self.stagedPlans(staged, earlyEnds: early)
                if standing.paysByMonth { plans.monthly = nil }
                return plans
            }
        #endif
        guard let store, let products = try? await store.products() else { return Plans() }
        return Plans(
            yearly: products.first { $0.id == ProPlans.yearlyID },
            monthly: standing.paysByMonth ? nil : products.first { $0.id == ProPlans.monthlyID },
            once: products.first { $0.id == ProPlans.onceID },
            early: early == nil ? nil : products.first { $0.id == ProOffer.productID },
            earlyEnds: early)
    }

    /// One plan's price as the store shows it, for a line that names it.
    func displayPrice(of productID: String) async -> String? {
        #if DEBUG
            if let staged = ProcessInfo.processInfo.environment["TAILSCODE_DEBUG_PRICE"] {
                let plans = Self.stagedPlans(staged, earlyEnds: .distantFuture)
                return [plans.yearly, plans.monthly, plans.once, plans.early].compactMap { $0 }.first { $0.id == productID }?.displayPrice
            }
        #endif
        guard let store else { return nil }
        return (try? await store.products())?.first { $0.id == productID }?.displayPrice
    }

    #if DEBUG
        /// `TAILSCODE_DEBUG_PRICE=<yearly>,<once>,<early>,<monthly>` stands in for a store that cannot answer, as on a screenshot
        /// launch: the buttons carry these prices and buy nothing.
        private static func stagedPlans(_ value: String, earlyEnds: Date?) -> Plans {
            let prices = value.split(separator: ",").map(String.init)
            func product(_ id: String, _ index: Int) -> StoreProduct? {
                guard index < prices.count else { return nil }
                return StoreProduct(id: id, displayName: ProOffer.title, description: "", displayPrice: prices[index])
            }
            return Plans(
                yearly: product(ProPlans.yearlyID, 0), monthly: product(ProPlans.monthlyID, 3),
                once: product(ProPlans.onceID, 1),
                early: earlyEnds == nil ? nil : product(ProOffer.productID, 2), earlyEnds: earlyEnds)
        }
    #endif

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
    /// review prompt may ask again (`ReviewPromptPolicy.notePurchase`). The store counts the checkout.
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

    /// Reads once, from the first download, whether this copy is from before 2.0, and keeps the answer, so a later launch
    /// without a network has it at once. Until StoreKit says, the copy is not offered the early price.
    private func readFirstDownloadIfNeeded() async {
        #if DEBUG
            if let staged = ProcessInfo.processInfo.environment["TAILSCODE_STEERING"] {
                startedBeforeGate = !staged.hasPrefix("gated")
                MidgarLog.info("first download: staged \(staged)", category: .commerce)
                NotificationCenter.default.post(name: Self.didChange, object: nil)
                return
            }
        #endif
        guard defaults.string(forKey: Self.firstDownloadKey) == nil, let appTransaction else { return }
        guard let first = await appTransaction() else {
            MidgarLog.notice("first download: no verified app transaction yet", category: .commerce)
            return
        }
        let before = ProSteering.startedBeforeGate(
            originalAppVersion: first.originalAppVersion, originalPlatformIsMac: first.originalPlatformIsMac)
        defaults.set(before ? "open" : "gated", forKey: Self.firstDownloadKey)
        startedBeforeGate = before
        MidgarLog.info(
            "first download: \(before ? "before 2.0" : "2.0 or later") (originalAppVersion=\(first.originalAppVersion))",
            category: .commerce)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// The verified `AppTransaction` of this install, read without a sign-in prompt.
    private static let liveAppTransaction: @Sendable () async -> FirstDownload? = {
        guard let result = try? await AppTransaction.shared, case .verified(let transaction) = result else { return nil }
        var isMac: Bool?
        if #available(iOS 18.4, macOS 15.4, *) { isMac = transaction.originalPlatform == .macOS }
        return FirstDownload(originalAppVersion: transaction.originalAppVersion, originalPlatformIsMac: isMac)
    }

    /// How Pro is paid for, from StoreKit's own history, read and never finished: yearly payments that stand, a one-time
    /// purchase, and the period in force with what it was paid by, whether it renews and as which plan.
    static let storeKitStanding: @Sendable () async -> ProPlans.Standing = {
        var payments = Set<UInt64>()
        var ownsOutright = false
        for await result in Transaction.all {
            guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
            switch transaction.productID {
            case ProPlans.yearlyID: payments.insert(transaction.id)
            case ProPlans.onceID, ProOffer.productID: ownsOutright = true
            default: break
            }
        }
        var standing = ProPlans.Standing(ownsOutright: ownsOutright, payments: payments.count)
        guard let (cycle, period) = await periodInForce() else { return standing }
        standing.periodEnds = period.expirationDate
        standing.cycle = cycle
        standing.renewsBy = cycle
        if let status = await period.subscriptionStatus, case .verified(let renewal) = status.renewalInfo {
            standing.willRenew = renewal.willAutoRenew
            standing.renewsBy = renewal.autoRenewPreference.map { $0 == ProPlans.monthlyID ? .month : .year } ?? cycle
        }
        return standing
    }

    /// The subscription payment whose period is running, the year before the month: a month changed for a year is over the
    /// moment the year is paid, though its own days have not run out.
    nonisolated private static func periodInForce() async -> (ProPlans.Cycle, Transaction)? {
        for (cycle, id) in [(ProPlans.Cycle.year, ProPlans.yearlyID), (.month, ProPlans.monthlyID)] {
            guard case .verified(let latest)? = await Transaction.latest(for: id), latest.revocationDate == nil,
                !latest.isUpgraded, let end = latest.expirationDate, end > Date()
            else { continue }
            return (cycle, latest)
        }
        return nil
    }

    /// Pro is held when the store grants it now, or when three yearly payments stand, which own it even after the
    /// subscription has lapsed. A one-time purchase is the store's to grant and to take back, so a refund of one
    /// ends Pro on the store's word alone, whatever the list of transactions says at that moment.
    private func adoptEntitlement(of store: MidgarStore) async {
        let entitled = await store.isEntitled(to: TailscodeMidgar.entitlement)
        if let storeStanding, !standingIsStaged { setStanding(await storeStanding()) }
        guard !standingIsStaged else { return }
        setPro(entitled || standing.isPaidUp)
    }

    private func setStanding(_ value: ProPlans.Standing) {
        guard standing != value else { return }
        standing = value
        defaults.set(try? JSONEncoder().encode(value), forKey: Self.standingKey)
        MidgarLog.info(
            "pro standing -> payments \(value.payments), outright \(value.ownsOutright), by \(value.cycle?.rawValue ?? "none"), renews \(value.willRenew)",
            category: .commerce)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
        guard remindsOfCharges else { return }
        Task { await ProChargeReminder.schedule(for: value, price: await displayPrice(of: ProPlans.yearlyID)) }
    }

    private func setPro(_ value: Bool) {
        guard !debugUnlock, isPro != value else { return }
        isPro = value
        defaults.set(value, forKey: Self.cacheKey)
        MidgarLog.info("pro entitlement -> \(value)", category: .commerce)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }
}
