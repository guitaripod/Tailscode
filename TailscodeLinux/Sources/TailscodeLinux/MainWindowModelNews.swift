import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The desk's half of catalog news: every server asked what it runs at launch and every six hours
/// (`ModelNewsWatch`), and each line of news found raised once as a notification while the window
/// is not in front. A click brings the window up with the party open on the strip.
final class ModelNewsDesk: @unchecked Sendable {
    static let shared = ModelNewsDesk()
    private var task: Task<Void, Never>?
    private var observer: ObserverToken?

    func start(open: @escaping @Sendable () -> Void, isFront: @escaping @Sendable () -> Bool) {
        guard task == nil else { return }
        Notifier.shared.onModelNews = { Gtk.onMain { open() } }
        observer = ObserverToken(
            NotificationCenter.default.addObserver(
                forName: ModelNews.didChange, object: nil, queue: nil
            ) { [weak self] _ in
                Gtk.onMain { [weak self] in self?.announce(isFront: isFront()) }
            })
        task = Task.detached(priority: .utility) {
            await ModelNewsWatch.run {
                await MachineFeatures.servers().map { (profileID: $0.profile.id, backend: $0.backend) }
            }
        }
        announce(isFront: isFront())
    }

    /// Takes the news no notification has carried. With the window in front it is marked carried
    /// and dropped, because the pill's spark already says it where the person is looking.
    private func announce(isFront: Bool) {
        let fresh = ModelNews.takeUnannounced()
        guard !fresh.isEmpty, !isFront else { return }
        Task {
            let names = Dictionary(
                (await ServerDirectory.shared.profiles()).map { ($0.id, $0.name) },
                uniquingKeysWith: { first, _ in first })
            Gtk.onMain {
                for item in fresh.prefix(3) {
                    Notifier.shared.raiseModelNews(item, server: names[item.profileID] ?? item.profileID)
                }
            }
        }
    }
}

extension MainWindow {
    func startModelNews() {
        guard !DesktopGuard.isHarnessed || DemoMode.isActive else { return }
        ModelNewsDesk.shared.start(
            open: { [weak self] in
                guard let self else { return }
                self.raise()
                Gtk.after(250) { [weak self] in self?.activePane.openParty() }
            },
            isFront: { [weak self] in self?.windowIsActive ?? false })
    }
}
