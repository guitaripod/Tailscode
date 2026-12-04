import AppKit
import CodingAgentKit
import TailscodeCore

/// The Mac's half of catalog news: every server asked what it runs at launch and every six hours
/// (`ModelNewsWatch`), and each line of news found raised once as a notification while the app is
/// not in front. A click brings the window up with the party open on the strip.
@MainActor
final class MacModelNews {
    static let shared = MacModelNews()
    private var task: Task<Void, Never>?
    private var observer: NSObjectProtocol?

    func start(open: @escaping () -> Void) {
        guard task == nil else { return }
        MacNotifier.shared.onOpenParty = open
        observer = NotificationCenter.default.addObserver(
            forName: ModelNews.didChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.announce() }
        }
        task = Task.detached(priority: .utility) {
            await ModelNewsWatch.run {
                await MainActor.run {
                    MachineDesk.shared.servers().map { (profileID: $0.profile.id, backend: $0.backend) }
                }
            }
        }
        announce()
    }

    /// Takes the news no notification has carried. With the app in front it is marked carried
    /// and dropped, because the pill's spark already says it where the person is looking.
    private func announce() {
        let fresh = ModelNews.takeUnannounced()
        guard !fresh.isEmpty, !NSApp.isActive else { return }
        let names = Dictionary(
            ServerDirectory.shared.profiles.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        for item in fresh.prefix(3) {
            MacNotifier.shared.raiseModelNews(item, server: names[item.profileID] ?? item.profileID)
        }
    }
}
