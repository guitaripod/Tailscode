import AppKit
import TailscodeCore

/// Every titled section of Settings folds away to its title, the way a disclosure group does on
/// the Mac: a chevron at the end of the header, the header itself pressable, and the fold
/// remembered per section under the same `tailscode.settings.folded.*` keys the Linux desktop
/// writes, so a page someone reads through often keeps only what they come back for open.
@MainActor
enum MacSettingsFold {
    /// What `MacDialogs.sectionHeader` marks its label with, so a page's sections are found after
    /// the page is built rather than declared twice.
    static let headerID = NSUserInterfaceItemIdentifier("settings-section")

    static func isFolded(_ key: String, byDefault: Bool) -> Bool {
        UserDefaults.standard.object(forKey: defaultsKey(key)) as? Bool ?? byDefault
    }

    static func setFolded(_ key: String, _ folded: Bool) {
        UserDefaults.standard.set(folded, forKey: defaultsKey(key))
    }

    private static func defaultsKey(_ key: String) -> String { "tailscode.settings.folded.\(key)" }

    /// Turns each section header of `column` into a header that folds the rows under it, up to
    /// the next header. The breath before the next header stays, so a folded page keeps its rhythm.
    static func apply(to column: NSStackView, prefix: String) {
        let views = column.arrangedSubviews
        var index = 0
        while index < views.count {
            guard let header = views[index] as? NSTextField, header.identifier == headerID else {
                index += 1
                continue
            }
            var next = index + 1
            var body: [NSView] = []
            while next < views.count, (views[next] as? NSTextField)?.identifier != headerID {
                body.append(views[next])
                next += 1
            }
            while let last = body.last, isSpacer(last) { body.removeLast() }
            if !body.isEmpty {
                install(header, body: body, in: column, key: "\(prefix).\(header.stringValue)")
            }
            index = next
        }
    }

    private static func install(_ header: NSTextField, body: [NSView], in column: NSStackView, key: String) {
        guard let position = column.arrangedSubviews.firstIndex(of: header) else { return }
        column.removeArrangedSubview(header)
        header.removeFromSuperview()
        let row = SectionHeaderRow(header: header, disclosure: Disclosure(key: key, body: body, foldedByDefault: false))
        column.insertArrangedSubview(row, at: position)
        guard !(column is FillingStack) else { return }
        let inset = column.edgeInsets.left + column.edgeInsets.right
        row.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -inset).isActive = true
    }

    /// A spacer is a plain view with nothing in it, which is what the pages put between sections.
    private static func isSpacer(_ view: NSView) -> Bool {
        type(of: view) == NSView.self && view.subviews.isEmpty
    }

    /// The fold itself: the chevron, the views it hides, and the key it is remembered under. A
    /// view something else had already hidden is left hidden when the section opens again.
    @MainActor
    final class Disclosure: NSObject {
        let button: NSButton
        private let key: String
        private var body: [NSView]
        private var hiddenByFold: [NSView] = []
        private(set) var isFolded = false

        init(key: String, body: [NSView], foldedByDefault: Bool) {
            self.key = key
            self.body = body
            button = NSButton()
            super.init()
            button.title = ""
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.target = self
            button.action = #selector(toggle)
            button.setContentHuggingPriority(.required, for: .horizontal)
            set(folded: MacSettingsFold.isFolded(key, byDefault: foldedByDefault), remember: false)
        }

        /// Lets a press anywhere on `view`, the header's title most of all, fold the section too.
        func pressable(_ view: NSView) {
            view.addGestureRecognizer(NSClickGestureRecognizer(target: self, action: #selector(toggle)))
            view.isKeyPart(.twin)
        }

        @objc func toggle() {
            set(folded: !isFolded, remember: true)
        }

        func set(folded: Bool, remember: Bool) {
            isFolded = folded
            if folded {
                hiddenByFold = body.filter { !$0.isHidden }
                hiddenByFold.forEach { $0.isHidden = true }
            } else {
                hiddenByFold.forEach { $0.isHidden = false }
                hiddenByFold = []
            }
            let words = folded ? Localized.text("Show this section") : Localized.text("Hide this section")
            button.image = NSImage(
                systemSymbolName: folded ? "chevron.right" : "chevron.down", accessibilityDescription: words)?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            button.contentTintColor = MacTheme.Color.secondaryLabel
            button.toolTip = words
            button.setAccessibilityLabel(words)
            if remember { MacSettingsFold.setFolded(key, folded) }
        }
    }

    /// A section's header with its chevron at the far end, holding the fold for as long as the
    /// page is shown.
    @MainActor
    final class SectionHeaderRow: NSStackView {
        let disclosure: Disclosure

        init(header: NSTextField, disclosure: Disclosure) {
            self.disclosure = disclosure
            super.init(frame: .zero)
            orientation = .horizontal
            distribution = .fill
            alignment = .centerY
            spacing = MacTheme.Spacing.s
            let filler = NSView()
            filler.setContentHuggingPriority(.init(1), for: .horizontal)
            for view in [header, filler, disclosure.button] { addArrangedSubview(view) }
            disclosure.pressable(header)
            disclosure.pressable(filler)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }
    }
}
