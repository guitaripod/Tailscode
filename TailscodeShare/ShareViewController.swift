import MidgarCore
import UIKit
import UniformTypeIdentifiers

/// Tailscode in another app's share sheet. What was shared is copied into a drop in the app group
/// (`HandoffDrop`) and the app is opened on it, where the person chooses the chat, folder or
/// machine it goes to; nothing is sent from here. A share the system does not let this open the
/// app for is kept, and the app asks about it the next time it comes forward.
///
/// The app is what the person is waiting for, so nothing is drawn while the wait is short: the
/// taking starts before the view is on screen and off the main thread, and the card comes up only
/// for a share slow enough to need one.
final class ShareViewController: UIViewController {
    private static let patience: Duration = .milliseconds(350)

    private static let windowPatience: Duration = .seconds(2)

    private lazy var card = UIVisualEffectView(effect: ShareViewController.cardEffect)
    private lazy var mark = UIImageView()
    private lazy var message = UILabel()
    private lazy var done = UIButton(configuration: .borderedProminent())
    private var isBuilt = false
    private var isOver = false
    private var hosted: CheckedContinuation<Void, Never>?
    private let began = ContinuousClock.now

    override func viewDidLoad() {
        super.viewDidLoad()
        TailscodeLogging.configure()
        let parcel = ShareParcel(providers: providers)
        let taking = Task.detached(priority: .userInitiated) { await parcel.take() }
        Task { [weak self] in
            let outcome = await taking.value
            await self?.deliver(outcome)
        }
        Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            self?.showWaiting()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        settleInWindow()
    }

    private func settleInWindow() {
        hosted?.resume()
        hosted = nil
    }

    /// The app is asked for through the responder chain, which reaches it only from a view in a
    /// window, and a small share can be ready before there is one. A window that never comes ends
    /// the wait, and the drop is kept for the app to ask about.
    private func waitForWindow() async {
        guard viewIfLoaded?.window == nil else { return }
        Task { [weak self] in
            try? await Task.sleep(for: Self.windowPatience)
            self?.settleInWindow()
        }
        await withCheckedContinuation { hosted = $0 }
    }

    private func showWaiting() {
        guard !isOver else { return }
        build()
        if !UIAccessibility.isReduceMotionEnabled { mark.addSymbolEffect(.pulse, options: .repeating) }
    }

    private static var cardEffect: UIVisualEffect {
        if #available(iOS 26.0, *) { return UIGlassEffect(style: .regular) }
        return UIBlurEffect(style: .systemThickMaterial)
    }

    private func build() {
        guard !isBuilt else { return }
        isBuilt = true
        view.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        card.layer.cornerRadius = 28
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        show(symbol: "paperplane.fill", tint: .systemBlue)
        message.text = String(localized: "Opening Tailscode…")
        message.font = .preferredFont(forTextStyle: .headline)
        message.adjustsFontForContentSizeCategory = true
        message.textAlignment = .center
        message.numberOfLines = 0
        done.configuration?.title = String(localized: "Done")
        done.configuration?.cornerStyle = .capsule
        done.isHidden = true
        done.addAction(UIAction { [weak self] _ in self?.finish() }, for: .touchUpInside)
        let column = UIStackView(arrangedSubviews: [mark, message, done])
        column.axis = .vertical
        column.spacing = 16
        column.alignment = .center
        column.translatesAutoresizingMaskIntoConstraints = false
        card.contentView.addSubview(column)
        view.addSubview(card)
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualToConstant: 340),
            card.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),
            card.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 24),
            column.topAnchor.constraint(equalTo: card.topAnchor, constant: 28),
            column.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -24),
            column.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 24),
            column.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -24),
        ])
    }

    private func show(symbol: String, tint: UIColor) {
        mark.image = UIImage(systemName: symbol)
        mark.tintColor = tint
    }

    private var providers: [NSItemProvider] {
        (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
    }

    private func deliver(_ outcome: ShareParcel.Outcome) async {
        switch outcome {
        case .unreachable:
            say(String(localized: "Tailscode couldn't take this. Open Tailscode once, then share again."))
        case .empty:
            say(String(localized: "There was nothing here Tailscode can take."))
        case .dropped(let id):
            let taken = ContinuousClock.now
            await waitForWindow()
            guard let link = HandoffDrop.link(for: id), openApp(link) else {
                return say(
                    String(localized: "Saved. Open Tailscode to choose where it goes."),
                    symbol: "checkmark.circle.fill", tint: .systemGreen)
            }
            finish()
            MidgarLog.info(
                "share: taken in \(taken - began), app asked for at \(ContinuousClock.now - began)",
                category: .lifecycle)
        }
    }

    private func say(
        _ text: String, symbol: String = "exclamationmark.triangle.fill", tint: UIColor = .systemOrange
    ) {
        isOver = true
        build()
        mark.removeAllSymbolEffects()
        show(symbol: symbol, tint: tint)
        message.text = text
        done.isHidden = false
    }

    private func finish() {
        isOver = true
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// The containing app opened from the share sheet. An extension has no `UIApplication.shared`,
    /// so the application is found on the responder chain and asked through its own open method.
    private func openApp(_ url: URL) -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if let application = current as? UIApplication, application.responds(to: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let open = unsafeBitCast(application.method(for: selector), to: Open.self)
                open(application, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = current.next
        }
        return false
    }
}
