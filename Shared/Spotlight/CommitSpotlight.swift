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
    private static var told: String?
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
    static func tell() {
        guard let index = ShippedDesk.shared.held, index.answers else { return }
        let items = ShippedSpotlight.items(index)
        let digest = ShippedSpotlight.digest(items)
        guard digest != told else { return }
        told = digest
        Task { @MainActor in
            let store = CSSearchableIndex.default()
            do {
                try await store.deleteSearchableItems(
                    withDomainIdentifiers: [ShippedSpotlight.domain])
                try await store.indexSearchableItems(items.map(searchable))
                MidgarLog.info("spotlight holds \(items.count) commits", category: .session)
            } catch {
                told = nil
                MidgarLog.error(
                    "spotlight refused \(items.count) commits: \(error.localizedDescription)",
                    category: .session)
            }
        }
    }

    static func searchable(_ item: ShippedSpotlight.Item) -> CSSearchableItem {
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
