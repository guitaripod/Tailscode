import UIKit

/// A bar pinned edge to edge is right on a phone and wrong on a big window, where it
/// stretches past anything a hand or an eye can use. The rail gives a view two sets of
/// horizontal pins — the window's edges in compact width, the readable column in regular —
/// and swaps them as the window's own size class changes, so the composer and its chrome
/// stay aligned with the lists, which follow the same readable column through their layout.
@MainActor
final class ReadableRail {
    private let compact: [NSLayoutConstraint]
    private let regular: [NSLayoutConstraint]

    convenience init(_ view: UIView, in host: UIView) {
        self.init(
            host: host,
            compact: [
                view.leadingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: host.safeAreaLayoutGuide.trailingAnchor),
            ],
            regular: [
                view.leadingAnchor.constraint(equalTo: host.readableContentGuide.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: host.readableContentGuide.trailingAnchor),
            ])
    }

    init(host: UIView, compact: [NSLayoutConstraint], regular: [NSLayoutConstraint]) {
        self.compact = compact
        self.regular = regular
        host.registerForTraitChanges([UITraitHorizontalSizeClass.self]) {
            [weak self] (traited: UIView, _) in
            self?.apply(traited.traitCollection)
        }
        apply(host.traitCollection)
    }

    private func apply(_ traits: UITraitCollection) {
        let wide = traits.horizontalSizeClass == .regular
        NSLayoutConstraint.deactivate(wide ? compact : regular)
        NSLayoutConstraint.activate(wide ? regular : compact)
    }
}

extension UIView {
    /// The readable column with a margin of its own. The readable guide is the whole width of a
    /// view narrower than the readable width, which is what a pane beside a list is, so content
    /// pinned to it sits flush against the pane's edges; this keeps `padding` from each edge
    /// there and is the readable column itself wherever the window is wider.
    func paddedReadableGuide(
        padding: CGFloat = Theme.Spacing.l, within frame: UILayoutGuide? = nil
    ) -> UILayoutGuide {
        let guide = UILayoutGuide()
        addLayoutGuide(guide)
        let edges = frame
        let leadingEdge = edges?.leadingAnchor ?? leadingAnchor
        let trailingEdge = edges?.trailingAnchor ?? trailingAnchor
        let leading = guide.leadingAnchor.constraint(equalTo: readableContentGuide.leadingAnchor)
        let trailing = guide.trailingAnchor.constraint(equalTo: readableContentGuide.trailingAnchor)
        leading.priority = .init(999)
        trailing.priority = .init(999)
        NSLayoutConstraint.activate([
            guide.leadingAnchor.constraint(greaterThanOrEqualTo: leadingEdge, constant: padding),
            guide.trailingAnchor.constraint(lessThanOrEqualTo: trailingEdge, constant: -padding),
            leading, trailing,
        ])
        return guide
    }
}

extension UICollectionViewCompositionalLayout {
    /// The list layout every screen uses, kept to the readable column once the window is
    /// regular-width — a row that spans a 13-inch window is a line nobody can read.
    static func readableList(
        using config: UICollectionLayoutListConfiguration
    ) -> UICollectionViewCompositionalLayout {
        readableList { _ in config }
    }

    /// The same layout when a section needs a configuration of its own, such as a card that is
    /// not a row.
    static func readableList(
        configurationForSection configuration: @escaping (Int) -> UICollectionLayoutListConfiguration
    ) -> UICollectionViewCompositionalLayout {
        UICollectionViewCompositionalLayout { index, environment in
            Self.readableSection(using: configuration(index), environment: environment)
        }
    }

    static func readableSection(
        using config: UICollectionLayoutListConfiguration,
        environment: NSCollectionLayoutEnvironment
    ) -> NSCollectionLayoutSection {
        let section = NSCollectionLayoutSection.list(using: config, layoutEnvironment: environment)
        if environment.traitCollection.horizontalSizeClass == .regular {
            section.contentInsetsReference = .readableContent
        }
        return section
    }
}

extension UICollectionLayoutListConfiguration {
    /// A list in the platform's own colour is a pane of white or black laid over whatever ground
    /// the screen behind it wears, which is how a themed window ends up with a cream header over a
    /// white list. The ground belongs to the screen, so a list starts out transparent and the
    /// screen's `view.backgroundColor` shows through it.
    static func themed(_ appearance: Appearance) -> UICollectionLayoutListConfiguration {
        var config = UICollectionLayoutListConfiguration(appearance: appearance)
        config.backgroundColor = .clear
        return config
    }
}
