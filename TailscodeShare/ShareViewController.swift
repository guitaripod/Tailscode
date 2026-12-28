import MidgarCore
import UIKit
import UniformTypeIdentifiers

/// Tailscode in another app's share sheet. What was shared is copied into a drop in the app group
/// (`HandoffDrop`) and the app is opened on it, where the person chooses the chat, folder or
/// machine it goes to; nothing is sent from here. A share the system does not let this open the
/// app for is kept, and the app asks about it the next time it comes forward.
final class ShareViewController: UIViewController {
    private let card = UIVisualEffectView(effect: ShareViewController.cardEffect)
    private let mark = UIImageView()
    private let message = UILabel()
    private let done = UIButton(configuration: .borderedProminent())

    override func viewDidLoad() {
        super.viewDidLoad()
        TailscodeLogging.configure()
        build()
        Task { @MainActor [weak self] in await self?.collect() }
    }

    private static var cardEffect: UIVisualEffect {
        if #available(iOS 26.0, *) { return UIGlassEffect(style: .regular) }
        return UIBlurEffect(style: .systemThickMaterial)
    }

    private func build() {
        view.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        card.layer.cornerRadius = 28
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.translatesAutoresizingMaskIntoConstraints = false
        mark.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 34, weight: .semibold)
        show(symbol: "paperplane.fill", tint: .systemBlue)
        if !UIAccessibility.isReduceMotionEnabled { mark.addSymbolEffect(.pulse, options: .repeating) }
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

    @MainActor
    private func collect() async {
        guard let drop = HandoffDrop.begin() else {
            MidgarLog.error("share: the app group is not reachable", category: .lifecycle)
            return say(String(localized: "Tailscode couldn't take this. Open Tailscode once, then share again."))
        }
        let files = drop.folder.appendingPathComponent(HandoffDrop.filesFolder, isDirectory: true)
        var words: [String] = []
        var left: [HandoffDrop.Left] = []
        var copied = 0
        for provider in providers {
            switch await ShareReading.take(provider, into: files) {
            case .words(let text): words.append(text)
            case .file: copied += 1
            case .left(let name, let bytes): left.append(HandoffDrop.Left(name: name, bytes: bytes))
            case .nothing: continue
            }
        }
        let text = words.joined(separator: "\n\n")
        if !text.isEmpty {
            try? Data(text.utf8).write(to: drop.folder.appendingPathComponent(HandoffDrop.wordsFile))
        }
        if !left.isEmpty, let data = try? JSONEncoder().encode(left) {
            try? data.write(to: drop.folder.appendingPathComponent(HandoffDrop.leftFile))
        }
        MidgarLog.info(
            "share: dropped \(copied) files, \(left.count) left, words \(!text.isEmpty)",
            category: .lifecycle)
        guard copied > 0 || !text.isEmpty || !left.isEmpty else {
            try? FileManager.default.removeItem(at: drop.folder)
            return say(String(localized: "There was nothing here Tailscode can take."))
        }
        guard let link = HandoffDrop.link(for: drop.id), openApp(link) else {
            return say(
                String(localized: "Saved. Open Tailscode to choose where it goes."), symbol: "checkmark.circle.fill",
                tint: .systemGreen)
        }
        finish()
    }

    private func say(
        _ text: String, symbol: String = "exclamationmark.triangle.fill", tint: UIColor = .systemOrange
    ) {
        mark.removeAllSymbolEffects()
        show(symbol: symbol, tint: tint)
        message.text = text
        done.isHidden = false
    }

    private func finish() {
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
