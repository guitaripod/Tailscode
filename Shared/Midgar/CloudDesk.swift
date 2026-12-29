import Foundation
import MidgarCommerce
import MidgarCore
import MidgarCredits
import TailscodeCore

#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

/// What this copy knows of the cloud: whether it paints here at all, what the person has left, and the packs.
///
/// Everything asked of the server is asked once for whoever wants to know, and the last answer is kept, so a
/// Studio opened without a network is the Studio that was closed. A copy with no Midgar services (a test, the
/// direct Mac build) never hears of the cloud and shows nothing of it.
@MainActor
final class CloudDesk {
    static let shared = CloudDesk()
    /// What is left, what stands in the way or whether the cloud is there at all has changed.
    static let didChange = Notification.Name("tailscode.cloud.didChange")

    private(set) var catalog = CloudCatalog.none
    private(set) var standing: CloudStanding?
    /// Why the last look came to nothing, for a page that has nothing else to show.
    private(set) var trouble: CloudRefusal?

    private var client: CloudClient?
    private var credits: MidgarCredits?
    private var store: MidgarStore?
    private var looking: Task<Void, Never>?
    private var lookedAt = Date.distantPast
    /// Asked for while the last look was still out.
    private var asksAgain = false
    private(set) var isPosed = false

    /// How old an answer may be before a page that shows it asks again.
    private static let fresh: TimeInterval = 45

    private init() {}

    /// Whether the cloud may be named anywhere in this copy.
    var isOffered: Bool { catalog.isOffered }

    var model: CloudCatalog.Model? { catalog.model }

    var isLooking: Bool { looking != nil }

    /// The cloud on a page for somebody who has never made a picture, or nil where it cannot paint for them.
    var teaser: CloudTeaser? { CloudTeaser(catalog, told) }

    /// The machine's worth of the pill: what is left, for the Studio's bar.
    var reading: StudioMachineReading { .cloud(told) }

    /// How many of what is left a press leaves out, for the line under Generate.
    var left: Int? { standing?.left }
}

/// Coming to know.
extension CloudDesk {
    /// Joins the cloud to the queue that paints and asks what there is. Called once at launch.
    func start(_ services: TailscodeMidgar.Services) {
        guard client == nil else { return }
        let configuration = MidgarHTTPConfiguration(appID: TailscodeMidgar.appID)
        let client = CloudClient(
            door: TailscodeCloudDoor(identity: services.identity, configuration: configuration),
            note: { MidgarLog.error("cloud: \($0)", category: .ui) },
            model: { ImageGenStore.cloudCatalog().model })
        self.client = client
        store = services.store
        credits = MidgarCredits(
            configuration: MidgarCreditsConfiguration(
                packs: CloudPlans.Pack.allCases.map {
                    MidgarCreditsPack(id: Self.packID($0), productID: $0.rawValue, credits: $0.pictures)
                }),
            http: configuration, identity: services.identity, purchasing: services.store)
        listen()
        guard !isPosed else { return }
        catalog = isHere ? ImageGenStore.cloudCatalog() : .none
        standing = ImageGenStore.cloudStanding()
        ImageGenQueue.shared.paint(with: client, catalog: catalog)
        if catalog.isOffered { tell() }
        followDemo()
        look(force: true)
    }

    /// The name of a pack in the server's catalog: what stands behind the app's own prefix.
    private static func packID(_ pack: CloudPlans.Pack) -> String {
        String(pack.rawValue.dropFirst("com.guitaripod.tailscode.".count))
    }

    /// Whether the companies that paint serve the country this device is in.
    private var isHere: Bool { MidgarModelRegion.shared.modelsAvailable }

    private func listen() {
        for name in [ProAccess.didChange, MidgarModelRegion.didChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainThread.call { self?.look(force: true) }
            }
        }
        ImageGenQueue.shared.watch { event in
            DispatchQueue.main.async { MainThread.call { CloudDesk.shared.hear(event) } }
        }
        guard let credits else { return }
        Task { [weak self] in
            for await _ in await credits.events() { self?.look(force: true) }
        }
    }

    /// One that landed was counted, and one that was refused may have closed the door.
    private func hear(_ event: ImageGenQueueEvent) {
        guard event.job.endpoint.isCloud else { return }
        switch event {
        case .landed:
            if event.job.ask.cloud == .max { standing = standing?.withoutFreeMax }
            look(force: true)
        case .failed(let job):
            guard let refusal = job.refusal else { return }
            MidgarLog.info(
                "cloud: not painted: \(refusal.kind.rawValue) \(refusal.reason ?? "") \(refusal.detail ?? "")", category: .ui)
            look(force: true)
        default: break
        }
    }

    /// Asks the server what it can paint and what the person has, unless it has just said so.
    func look(force: Bool = false) {
        guard let client, !isPosed, force || Date().timeIntervalSince(lookedAt) > Self.fresh else { return }
        guard looking == nil else {
            asksAgain = asksAgain || force
            return
        }
        lookedAt = Date()
        looking = Task { [weak self] in
            async let catalog = Result.of { try await client.catalog() }
            async let standing = Result.of { try await client.standing() }
            let answers = await (catalog, standing)
            guard let self else { return }
            self.looking = nil
            self.take(answers.0, answers.1)
            guard self.asksAgain else { return }
            self.asksAgain = false
            self.look(force: true)
        }
        if isOffered { tell() }
    }

    /// The same, and hands over what came of it.
    private func looked() async {
        look(force: true)
        while let looking { await looking.value }
    }

    private func take(_ catalog: Result<CloudCatalog, any Error>, _ standing: Result<CloudStanding, any Error>) {
        guard !isPosed else { return }
        if case .success(let fresh) = catalog {
            ImageGenStore.remember(cloudCatalog: isHere ? fresh : .none)
            self.catalog = isHere ? fresh : .none
        }
        switch standing {
        case .success(let fresh):
            self.standing = fresh
            trouble = nil
            ImageGenStore.remember(cloudStanding: fresh)
        case .failure(let error):
            trouble = error as? CloudRefusal ?? CloudRefusal(.silent)
            MidgarLog.info("cloud: what is left could not be read: \(error)", category: .ui)
        }
        ImageGenQueue.shared.paint(with: client, catalog: self.catalog)
        tell()
        followDemo()
    }

    private func tell() { NotificationCenter.default.post(name: Self.didChange, object: nil) }
}

/// Being allowed to paint.
extension CloudDesk {
    /// Whether the next picture in Max costs nothing: the free one is to be had and is not on its way already.
    var maxIsFree: Bool {
        standing?.maxFree == true && model?.size(.max) != nil
            && !ImageGenQueue.shared.everything.contains { $0.endpoint.isCloud && $0.isOut && $0.ask.cloud == .max }
    }

    /// What is left as a page says it: without the free picture in Max while that one is on its way.
    var told: CloudStanding? { maxIsFree ? standing : standing?.withoutFreeMax }

    /// The size a first picture is asked for at: Max while that one is free, because the best there is says more than
    /// any price list, and the ordinary one from then on.
    var firstSize: CloudSize { maxIsFree ? .max : .oneK }

    /// What pictures of one size take of what is left.
    func takes(_ size: CloudSize, count: Int = 1) -> Int {
        let each = model?.counts(size) ?? size.standardCount
        return told?.takes(size, each: each, count: count) ?? each * max(0, count)
    }

    /// Whether a press that counts as `count` may go. The server is only waited for where nothing it said is
    /// recent enough to go by: it decides again when the picture is asked for.
    func answer(for count: Int) async -> CloudGate.Answer {
        guard isOffered else { return .refuse(CloudRefusal(.away)) }
        if let standing, Date().timeIntervalSince(lookedAt) < 600 || isPosed {
            let answer = CloudGate.answer(for: count, standing: standing)
            if answer == .paint || isPosed { return answer }
            if case .ask = answer { return answer }
        }
        await looked()
        guard let standing else { return .refuse(trouble ?? CloudRefusal(.silent)) }
        return CloudGate.answer(for: count, standing: standing)
    }

    /// The person said yes to the page that names what leaves their network.
    func agree() async throws {
        if let client, !isPosed {
            try await client.agree(to: CloudConsent.version)
            await looked()
        } else {
            standing = standing?.agreed(to: CloudConsent.version)
            tell()
        }
        MidgarLog.info("cloud: agreed to version \(CloudConsent.version)", category: .ui)
    }

    func takeBackConsent() async throws {
        if let client, !isPosed {
            try await client.takeBackConsent()
            await looked()
        } else {
            standing = standing?.agreed(to: 0)
            tell()
        }
        MidgarLog.info("cloud: consent taken back", category: .ui)
    }
}

/// The packs.
extension CloudDesk {
    struct Offer: Identifiable, Equatable {
        let pack: CloudPlans.Pack
        let price: String
        /// What one picture of it comes to, in the price's own currency.
        let each: String

        var id: String { pack.rawValue }
    }

    enum Purchase: Equatable {
        case added(Int)
        /// Paid for, and not in the balance yet.
        case coming(Int)
        case awaitingApproval
        case cancelled
    }

    func offers() async throws -> [Offer] {
        if isPosed { return CloudDemo.offers }
        guard let credits else { return [] }
        return try await credits.offers().compactMap { offer in
            guard let pack = CloudPlans.Pack(rawValue: offer.pack.productID) else { return nil }
            return Offer(
                pack: pack, price: offer.product.displayPrice, each: Self.each(of: offer.product, among: pack.pictures))
        }
    }

    private static func each(of product: StoreProduct, among count: Int) -> String {
        let format = Decimal.FormatStyle.Currency(code: product.currencyCode ?? "USD", locale: product.priceLocale ?? .current)
        return (product.price / Decimal(count)).formatted(format)
    }

    #if os(macOS)
        typealias Anchor = NSWindow
    #else
        typealias Anchor = UIScene
    #endif

    /// Buys a pack, confirmed in the window it was asked for from.
    func buy(_ pack: CloudPlans.Pack, in anchor: Anchor?) async throws -> Purchase {
        if isPosed { throw CloudSaleRefused(words: CloudWords.demoSellsNothing) }
        guard let credits, let store else { throw PurchaseFailure.other }
        do {
            guard let anchor else { return read(try await credits.buy(Self.packID(pack)), pack) }
            switch try await store.purchaseReceipt(pack.rawValue, confirmIn: anchor) {
            case .cancelled: return .cancelled
            case .pending: return .awaitingApproval
            case .purchased(let receipt): return read(try await credits.redeem(receipt), pack)
            }
        } catch let error as MidgarStoreError {
            if PurchaseFailure.isCancellation(error) { return .cancelled }
            throw PurchaseFailure(error)
        } catch let error as MidgarCreditsError {
            MidgarLog.error("cloud: a pack was not bought: \(error)", category: .commerce)
            throw Self.failure(error)
        }
    }

    /// What came of a purchase, with the balance asked for again where it is in there by now.
    private func read(_ result: MidgarCreditsPurchaseResult, _ pack: CloudPlans.Pack) -> Purchase {
        switch result {
        case .credited(_, let added, _):
            look(force: true)
            return .added(added)
        case .creditPending: return .coming(pack.pictures)
        case .awaitingApproval: return .awaitingApproval
        case .cancelled: return .cancelled
        }
    }

    private static func failure(_ error: MidgarCreditsError) -> any Error {
        switch error {
        case .store(let error): return PurchaseFailure(error)
        case .offline: return PurchaseFailure.unreachable
        case .purchaseRejected: return CloudSaleRefused(words: CloudWords.purchaseRejected)
        case .notConfigured: return PurchaseFailure.notAvailableInStorefront
        default: return PurchaseFailure.other
        }
    }
}

/// No pack was handed over, for a reason of the cloud's own: the demo world sells none, or the App Store took the
/// payment and the server would not have it, which only I can sort out.
struct CloudSaleRefused: LocalizedError {
    let words: String

    var errorDescription: String? { words }
}

extension CloudDesk {
    /// Puts a cloud on this copy that nobody's network has a part in: the demo world's, and a staged screen's.
    /// Nothing about it is written down.
    func pose(_ standing: CloudStanding = CloudDemo.standing, painter: (any CloudPainter)? = nil) {
        isPosed = true
        CloudWords.pose(true)
        catalog = CloudDemo.catalog
        self.standing = standing
        trouble = nil
        ImageGenQueue.shared.paint(with: painter, catalog: catalog)
        tell()
    }

    /// The demo world has a cloud where the real one is offered and nowhere else, so it never shows a person
    /// something their own copy does not have.
    func followDemo() {
        guard DemoMode.isActive else { return unpose() }
        guard !isPosed, isOffered else { return }
        pose(CloudDemo.standing.agreed(to: 0), painter: CloudDemoPainter())
    }

    /// Back to the real one, as the demo world is left, with the pictures it drew off the shelf.
    private func unpose() {
        guard isPosed else { return }
        isPosed = false
        CloudWords.pose(false)
        let shelf = CloudShelf.shared
        shelf.pictures.filter { $0.cloud?.model == CloudDemo.modelID }.forEach(shelf.delete)
        catalog = client == nil ? .none : ImageGenStore.cloudCatalog()
        standing = client == nil ? nil : ImageGenStore.cloudStanding()
        ImageGenQueue.shared.paint(with: client, catalog: catalog)
        tell()
        look(force: true)
    }

    /// What a posed one has left after a picture of this size, and how many that was.
    func spendPosed(_ size: CloudSize) -> Int {
        guard isPosed, let held = standing else { return 0 }
        let count = held.takes(size, each: model?.counts(size) ?? 1)
        standing = (size == .max ? held.withoutFreeMax : held).spending(count)
        tell()
        return count
    }
}

extension Result where Failure == any Error {
    fileprivate static func of(_ work: () async throws -> Success) async -> Self {
        do { return .success(try await work()) } catch { return .failure(error) }
    }
}
