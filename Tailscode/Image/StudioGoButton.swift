import UIKit

/// The button that sends a brief, the same on the pictures' screen and on the clips'.
///
/// Where there is room its word stands beside its mark, at the size every other main button wears one.
/// On a phone the word is small under the mark, and on one line whatever the language makes of it: at
/// the largest text sizes the mark stands alone and the word is only spoken.
final class StudioGoButton: UIButton {
    static let height: CGFloat = 56
    private static let slim: CGFloat = 68
    private static let wide: CGFloat = 152
    /// The least width of screen a word beside the mark is worth its room on.
    private static let wideRoom: CGFloat = 620

    /// What a press costs, under the word: short on a phone and whole where there is width.
    struct Note: Equatable {
        let short: String
        let long: String
    }

    private var words = ""
    private var note: Note?
    private var spoken: String?
    private var symbol = ""
    private var isBusy = false
    /// There is something to send. Without it a press asks for the words instead, and the button looks it.
    private var isReady = true
    private var isRoomy = false
    private var isWide: Bool { isRoomy || fillsItsRow }
    private lazy var width = widthAnchor.constraint(equalToConstant: Self.slim)

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        width.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([width, heightAnchor.constraint(equalToConstant: Self.height)])
        sinks(self)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, ThemeIdentityTrait.self]) { (button: Self, _) in
            button.dress()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// - Parameters:
    ///   - spoken: what a screen reader says where the word on the button is short for more.
    ///   - isBusy: the button waits for what it was last pressed for, and turns where its mark was.
    ///   - isReady: there is something to send.
    ///   - note: what a press costs, which takes the place of the mark where there is room for only one of them.
    func say(
        _ words: String, symbol: String, note: Note? = nil, spoken: String? = nil, isBusy: Bool = false, isReady: Bool = true
    ) {
        guard
            configuration == nil || words != self.words || symbol != self.symbol || spoken != self.spoken || note != self.note
                || isBusy != self.isBusy || isReady != self.isReady
        else { return }
        self.isReady = isReady
        self.isBusy = isBusy
        self.words = words
        self.note = note
        self.spoken = spoken
        self.symbol = symbol
        dress()
    }

    /// The button has a row to itself, and is as wide as whoever placed it there makes it.
    var fillsItsRow = false {
        didSet {
            guard fillsItsRow != oldValue else { return }
            width.isActive = !fillsItsRow
            dress()
        }
    }

    /// Takes in how wide the screen is.
    func fit(_ room: CGFloat) {
        let next = room >= Self.wideRoom
        guard next != isRoomy else { return }
        isRoomy = next
        width.constant = next ? Self.wide : Self.slim
        dress()
    }

    private var saysItsWord: Bool { !traitCollection.preferredContentSizeCategory.isAccessibilityCategory }

    /// The price stands where the mark would, which only happens where the word is there to be priced.
    private var takesMarksPlace: Bool { note != nil && !isWide && saysItsWord }

    private func dress() {
        var config = Theme.Glass.buttonConfiguration(prominent: true)
        config.cornerStyle = .fixed
        config.background.cornerRadius = StudioDock.innerRadius
        if !isReady {
            config.baseBackgroundColor = Theme.Color.accent.withAlphaComponent(0.16)
            config.baseForegroundColor = Theme.Color.accent
        }
        config.imagePlacement = isWide ? .leading : .top
        config.imagePadding = isWide ? 6 : 3
        config.titleLineBreakMode = .byTruncatingTail
        config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4)
        config.image = takesMarksPlace ? nil : UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold))
        config.showsActivityIndicator = isBusy
        if saysItsWord {
            var title = AttributedString(words)
            if !isWide {
                config.titleTextAttributesTransformer = nil
                title.font = UIFontMetrics(forTextStyle: .caption1).scaledFont(
                    for: .systemFont(ofSize: 12, weight: .semibold), maximumPointSize: 14)
            }
            config.attributedTitle = title
            if let note {
                config.titleAlignment = isWide ? .leading : .center
                config.titlePadding = 1
                var line = AttributedString(isWide ? note.long : note.short)
                line.font = UIFontMetrics(forTextStyle: .caption2).scaledFont(
                    for: .systemFont(ofSize: 11, weight: .medium), maximumPointSize: 13)
                config.attributedSubtitle = line
                config.subtitleLineBreakMode = .byTruncatingTail
            }
        }
        configuration = config
        titleLabel?.adjustsFontSizeToFitWidth = true
        titleLabel?.minimumScaleFactor = 0.6
        subtitleLabel?.adjustsFontSizeToFitWidth = true
        subtitleLabel?.minimumScaleFactor = 0.7
        accessibilityLabel = spoken ?? words
        accessibilityValue = note?.long
    }
}
