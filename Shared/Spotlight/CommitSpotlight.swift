import CoreSpotlight
import Foundation
import MidgarCore
import TailscodeCore
import UniformTypeIdentifiers

/// The commits the fleet's chats made, told to the system's own search on this device, so the chat
/// behind a change is found from Spotlight the way a file or a message is: type a few words of the
/// change or a hash, and the result opens the chat that made it.
///
/// What is told is what Shipped already holds (`ShippedSpotlight`), and it is told again only when
/// it changed. When nobody has searched for half an hour, coming forward asks every server once
/// more, so the index follows the work without a search having to happen first. Nothing leaves the
/// device by being indexed.
@MainActor
enum CommitSpotlight {
    private static var lastAsked: Date?
    private static var listening: NSObjectProtocol?

    /// The app came forward: follow fresh readings from now on, and ask every server again when
    /// the last reading is old.
    static func cameForward(sources: @MainActor () -> [ShippedSearch.Source]) {
        if listening == nil {
            listening = NotificationCenter.default.addObserver(
                forName: ShippedDesk.didLoad, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated { tell() }
            }
        }
        guard !ShippedDesk.shared.isMuted else { return }
        if let lastAsked, Date().timeIntervalSince(lastAsked) < ShippedSpotlight.refreshEvery {
            return
        }
        lastAsked = Date()
        let asked = sources()
        guard !asked.isEmpty else { return }
        Task { _ = await ShippedDesk.shared.index(sources: asked) }
    }

    /// Tells the system's search what Shipped holds now, unless it already knows exactly that.
    ///
    /// The items, their digest and the system's own records are made away from the main thread:
    /// fifteen hundred commits cost an iPhone XS's main thread a quarter of a second, six seconds
    /// into every launch. What was told outlives the process, because every launch used to delete
    /// the whole domain and write it again; an unchanged fleet is told again after a day all the
    /// same, in case the system let the index go.
    static func tell() {
        guard let index = ShippedDesk.shared.held, index.answers else { return }
        Task.detached(priority: .utility) {
            let items = ShippedSpotlight.items(index)
            let digest = ShippedSpotlight.digest(items)
            guard await claim(digest) else { return }
            let store = CSSearchableIndex.default()
            do {
                try await store.deleteSearchableItems(withDomainIdentifiers: [ShippedSpotlight.domain])
                try await store.indexSearchableItems(items.map(searchable))
                await settle(digest)
                MidgarLog.info("spotlight holds \(items.count) commits", category: .session)
            } catch {
                await release(digest)
                MidgarLog.error(
                    "spotlight refused \(items.count) commits: \(error.localizedDescription)",
                    category: .session)
            }
        }
    }

    private static var telling: String?
    private static let toldKey = "tailscode.spotlight.told"
    private static let toldAtKey = "tailscode.spotlight.toldAt"
    private static let retellAfter: TimeInterval = 86_400

    /// Whether the index should be told `digest` now: not while the same reading is on its way,
    /// and not when it was told within the day.
    private static func claim(_ digest: String) -> Bool {
        guard telling != digest else { return false }
        let defaults = UserDefaults.standard
        if defaults.string(forKey: toldKey) == digest,
            Date().timeIntervalSince1970 - defaults.double(forKey: toldAtKey) < retellAfter
        {
            return false
        }
        telling = digest
        return true
    }

    private static func settle(_ digest: String) {
        if telling == digest { telling = nil }
        UserDefaults.standard.set(digest, forKey: toldKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: toldAtKey)
    }

    private static func release(_ digest: String) {
        if telling == digest { telling = nil }
    }

    /// Forgets what the index was told, so the next reading is told whatever it says.
    static func forget() {
        telling = nil
        UserDefaults.standard.removeObject(forKey: toldKey)
        UserDefaults.standard.removeObject(forKey: toldAtKey)
    }

    nonisolated static func searchable(_ item: ShippedSpotlight.Item) -> CSSearchableItem {
        let attributes = CSSearchableItemAttributeSet(contentType: .text)
        attributes.title = item.title
        attributes.contentDescription = item.detail
        attributes.keywords = item.keywords
        attributes.contentCreationDate = item.date
        attributes.contentModificationDate = item.date
        let entry = CSSearchableItem(
            uniqueIdentifier: item.identifier, domainIdentifier: ShippedSpotlight.domain,
            attributeSet: attributes)
        entry.expirationDate = Date().addingTimeInterval(400 * 86_400)
        return entry
    }

    #if DEBUG
        /// Asks the system's search for what was told and writes how much it found to the log:
        /// the proof on a real device that the index holds the commits, since only the app that
        /// told it may ask it.
        static func verify(word: String) {
            let query = check(word)
            asking.append(query)
            query.start()
        }

        /// The query and its answers, made outside the main actor: CoreSpotlight hands the answers
        /// over on a queue of its own, and a handler made in a main-actor function is held to the
        /// main actor, so the first answer stopped the app on an iPhone and an iPad.
        nonisolated private static func check(_ word: String) -> CSSearchQuery {
            let tally = Tally()
            let escaped = word.replacingOccurrences(of: "\"", with: "")
            let query = CSSearchQuery(
                queryString: "title == \"*\(escaped)*\"cd || keywords == \"\(escaped)*\"cd",
                queryContext: {
                    let context = CSSearchQueryContext()
                    context.fetchAttributes = ["title"]
                    return context
                }())
            let asked = ObjectIdentifier(query)
            query.foundItemsHandler = { items in
                tally.add(items.compactMap { $0.attributeSet.title })
            }
            query.completionHandler = { error in
                Task { @MainActor in asking.removeAll { ObjectIdentifier($0) == asked } }
                let found = tally.titles
                MidgarLog.info(
                    "spotlight check: \(found.count) commits say “\(escaped)”\(error.map { " (\($0.localizedDescription))" } ?? "")\(found.first.map { ", first: \($0)" } ?? "")",
                    category: .session)
            }
            return query
        }

        /// A query is let go of when nothing holds it, and then it never answers: each one is held
        /// here until it has.
        private static var asking: [CSSearchQuery] = []

        private final class Tally: @unchecked Sendable {
            private let lock = NSLock()
            private var found: [String] = []
            func add(_ titles: [String]) { lock.withLock { found += titles } }
            var titles: [String] { lock.withLock { found } }
        }
    #endif

    /// The chat a Spotlight result names, as the `tailscode://session/<id>` link every other way
    /// into a chat already follows. Nil for any other activity.
    nonisolated static func link(from activity: NSUserActivity) -> URL? {
        guard activity.activityType == CSSearchableItemActionType,
            let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String,
            ShippedSpotlight.session(in: identifier) != nil
        else { return nil }
        return URL(string: identifier)
    }
}
