import TailscodeCore
import UIKit

/// The air and the edges every row of a document shares, and the mark one wears when the file was
/// written again while it was being read.
class DocumentRowCell: UICollectionViewCell, RowGapCell {
    /// Where a row's words begin. A code block and a table bring insets of their own and stand on the
    /// same line.
    static let edge: CGFloat = 20
    static let step: CGFloat = 14
    private let mark = UIView()
    /// The row without the air above it.
    let area = UILayoutGuide()
    private lazy var areaTop = area.topAnchor.constraint(equalTo: contentView.topAnchor)

    var gapAbove: CGFloat = 0 {
        didSet { areaTop.constant = gapAbove }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.addLayoutGuide(area)
        NSLayoutConstraint.activate([
            areaTop, area.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            area.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            area.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])
        mark.backgroundColor = Theme.Color.accent
        mark.layer.cornerRadius = 1.5
        mark.alpha = 0
        mark.isUserInteractionEnabled = false
        contentView.addSubview(mark)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        mark.frame = CGRect(x: 7, y: gapAbove + 2, width: 3, height: max(0, bounds.height - gapAbove - 4))
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        mark.layer.removeAllAnimations()
        mark.alpha = 0
    }

    /// Shows for a while that this is what changed.
    func showChanged() {
        contentView.bringSubviewToFront(mark)
        mark.alpha = 1
        UIView.animate(withDuration: 1.2, delay: 5, options: [.curveEaseInOut, .allowUserInteraction]) { self.mark.alpha = 0 }
    }
}

/// Words that can be selected together: a section's, a quote's, or the facts a file opens with.
final class DocumentWordsCell: DocumentRowCell {
    static let reuseID = "DocumentWordsCell"

    private let ground = UIView()
    private let bar = UIView()
    private let head = UILabel()
    private let textView = UITextView()
    private var leading: NSLayoutConstraint!
    private var textLeading: NSLayoutConstraint!
    private var textTrailing: NSLayoutConstraint!
    private var textBottom: NSLayoutConstraint!
    private var textTop: NSLayoutConstraint!
    private var headTop: NSLayoutConstraint!
    private var textUnderHead: NSLayoutConstraint!
    private var words = NSAttributedString()
    private var isMarked = false
    var onLink: ((URL) -> Void)?
    var onQuote: ((String) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        ground.layer.cornerRadius = Theme.Radius.control
        ground.layer.cornerCurve = .continuous
        bar.layer.cornerRadius = 1.5
        textView.isEditable = false
        textView.isScrollEnabled = false
        textView.backgroundColor = .clear
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.adjustsFontForContentSizeCategory = false
        textView.delegate = self
        textView.linkTextAttributes = [.foregroundColor: Theme.Color.accent]
        head.numberOfLines = 0
        for view in [ground, bar, head, textView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }
        leading = ground.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.edge)
        textLeading = textView.leadingAnchor.constraint(equalTo: ground.leadingAnchor)
        textTrailing = textView.trailingAnchor.constraint(equalTo: ground.trailingAnchor)
        textTop = textView.topAnchor.constraint(equalTo: ground.topAnchor)
        textBottom = ground.bottomAnchor.constraint(equalTo: textView.bottomAnchor)
        headTop = head.topAnchor.constraint(equalTo: ground.topAnchor, constant: 12)
        textUnderHead = textView.topAnchor.constraint(equalTo: head.bottomAnchor, constant: 4)
        NSLayoutConstraint.activate([
            leading, textLeading, textTrailing, textTop, textBottom,
            ground.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.edge),
            ground.topAnchor.constraint(equalTo: area.topAnchor),
            ground.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: ground.leadingAnchor),
            bar.topAnchor.constraint(equalTo: ground.topAnchor),
            bar.bottomAnchor.constraint(equalTo: ground.bottomAnchor),
            bar.widthAnchor.constraint(equalToConstant: 3),
            head.leadingAnchor.constraint(equalTo: textView.leadingAnchor),
            head.trailingAnchor.constraint(equalTo: textView.trailingAnchor),
        ])
    }

    func configure(_ passage: DocumentPassage) {
        words = DocumentInk.words(passage)
        textView.attributedText = words
        isMarked = false
        leading.constant = Self.edge + CGFloat(passage.inset) * Self.step
        var callout: DocumentCallout?
        var isQuote = false
        var isBoxed = false
        switch passage.content {
        case .quote(let kind, _):
            callout = kind
            isQuote = true
            isBoxed = kind != nil
        case .facts: isBoxed = true
        default: break
        }
        bar.isHidden = !isQuote
        bar.backgroundColor = callout?.color ?? Theme.Color.separator
        ground.backgroundColor = callout.map { $0.color.withAlphaComponent(0.1) } ?? (isBoxed ? Theme.Color.secondaryBackground : .clear)
        textLeading.constant = isQuote ? 16 : isBoxed ? 14 : 0
        textTrailing.constant = isBoxed ? -14 : 0
        textBottom.constant = isBoxed ? 12 : 0
        textTop.constant = isBoxed ? 12 : 0
        head.isHidden = callout == nil
        textTop.isActive = callout == nil
        textUnderHead.isActive = callout != nil
        headTop.isActive = callout != nil
        head.attributedText = callout.map(Self.head)
        textView.accessibilityTraits = passage.anchor == nil ? [] : .header
    }

    private static func head(_ callout: DocumentCallout) -> NSAttributedString {
        let font = Theme.Ramp.font(.cardTitle)
        let out = NSMutableAttributedString()
        if let glyph = UIImage(systemName: callout.symbol, withConfiguration: UIImage.SymbolConfiguration(font: font, scale: .small))?
            .withTintColor(callout.color, renderingMode: .alwaysOriginal)
        {
            out.append(NSAttributedString(attachment: NSTextAttachment(image: glyph)))
            out.append(NSAttributedString(string: "  "))
        }
        out.append(NSAttributedString(string: callout.title))
        out.addAttributes([.font: font, .foregroundColor: callout.color], range: NSRange(location: 0, length: out.length))
        return out
    }

    /// Washes what a search found in these words, the one it stands at in full.
    func mark(_ ranges: [NSRange], current: Int?) {
        guard !ranges.isEmpty else {
            if isMarked { textView.attributedText = words }
            isMarked = false
            return
        }
        isMarked = true
        let marked = NSMutableAttributedString(attributedString: words)
        for (index, range) in ranges.enumerated() where NSMaxRange(range) <= marked.length {
            let isCurrent = index == current
            marked.addAttribute(
                .backgroundColor, value: isCurrent ? Theme.Color.findHit : Theme.Color.findHit.withAlphaComponent(0.3), range: range)
        }
        textView.attributedText = marked
    }

    /// Where some of its words stand, in the cell.
    func rect(of range: NSRange) -> CGRect? {
        guard let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
            let end = textView.position(from: start, offset: range.length),
            let span = textView.textRange(from: start, to: end)
        else { return nil }
        return textView.convert(textView.firstRect(for: span), to: self)
    }
}

extension DocumentWordsCell: UITextViewDelegate {
    func textView(
        _ textView: UITextView, primaryActionFor textItem: UITextItem, defaultAction: UIAction
    ) -> UIAction? {
        guard case .link(let url) = textItem.content else { return defaultAction }
        return UIAction { [weak self] _ in self?.onLink?(url) }
    }

    func textView(
        _ textView: UITextView, menuConfigurationFor textItem: UITextItem, defaultMenu: UIMenu
    ) -> UITextItem.MenuConfiguration? {
        guard case .link(let url) = textItem.content else { return nil }
        let address = TextBubbleCell.path(fromActionURL: url) ?? url.relativeString
        let copy = UIAction(title: Localized.text("Copy link"), image: UIImage(systemName: "link")) { _ in
            UIPasteboard.general.string = address
            Theme.Haptics.success()
        }
        return UITextItem.MenuConfiguration(menu: UIMenu(title: address, children: [copy]))
    }

    func textView(
        _ textView: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
    ) -> UIMenu? {
        guard onQuote != nil, range.length > 0 else { return nil }
        let quote = UIAction(title: Localized.text("Quote in message"), image: UIImage(systemName: "text.quote")) { [weak self] _ in
            guard let self else { return }
            self.onQuote?((self.textView.text as NSString).substring(with: range))
        }
        return UIMenu(children: [quote] + suggestedActions)
    }
}

/// A picture in a document, at its own shape and no wider than the words.
final class DocumentImageCell: DocumentRowCell {
    static let reuseID = "DocumentImageCell"

    private let picture = UIImageView()
    private let caption = UILabel()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var shape: NSLayoutConstraint?
    private var widest: NSLayoutConstraint!
    private var loading: Task<Void, Never>?
    private var source = ""
    var onOpen: ((UIImage) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        picture.contentMode = .scaleAspectFit
        picture.backgroundColor = Theme.Color.secondaryBackground
        picture.layer.cornerRadius = Theme.Radius.control
        picture.layer.cornerCurve = .continuous
        picture.clipsToBounds = true
        picture.isUserInteractionEnabled = true
        picture.addGestureRecognizer(PressGesture(target: self, action: #selector(open)))
        picture.accessibilityTraits = .image
        picture.isAccessibilityElement = true
        caption.font = Theme.Ramp.font(.panelDetail)
        caption.textColor = Theme.Color.secondaryLabel
        caption.numberOfLines = 0
        caption.textAlignment = .center
        let stack = UIStackView(arrangedSubviews: [picture, caption])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Theme.Spacing.s
        for view in [stack, spinner] { view.translatesAutoresizingMaskIntoConstraints = false }
        contentView.addSubview(stack)
        contentView.addSubview(spinner)
        widest = picture.widthAnchor.constraint(equalToConstant: 320)
        widest.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.edge),
            stack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.edge),
            stack.topAnchor.constraint(equalTo: area.topAnchor),
            stack.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            picture.widthAnchor.constraint(lessThanOrEqualTo: stack.widthAnchor),
            picture.heightAnchor.constraint(lessThanOrEqualToConstant: 720),
            widest,
            spinner.centerXAnchor.constraint(equalTo: picture.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: picture.centerYAnchor),
        ])
        reshape(height: 9, width: 16)
    }

    private func reshape(height: CGFloat, width: CGFloat) {
        shape?.isActive = false
        shape = picture.heightAnchor.constraint(equalTo: picture.widthAnchor, multiplier: height / max(width, 1))
        shape?.priority = .init(999)
        shape?.isActive = true
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        loading?.cancel()
        picture.image = nil
        source = ""
        onOpen = nil
    }

    /// `held` is the picture where it was fetched before, and `isMissing` that it was asked for and is
    /// not there; `fetch` is asked once otherwise, and `onLoaded` told when the row is another height.
    func configure(
        _ image: DocumentImage, held: UIImage?, isMissing: Bool, fetch: @escaping () async -> UIImage?,
        onLoaded: @escaping () -> Void
    ) {
        guard source != image.source || picture.image == nil else { return }
        source = image.source
        caption.isHidden = true
        picture.accessibilityLabel = image.alt.isEmpty ? MediaTileReading.kindWord(.picture) : image.alt
        if let held { return show(held) }
        if isMissing { return showMissing(image) }
        picture.isHidden = false
        reshape(height: 9, width: 16)
        widest.constant = 2000
        spinner.startAnimating()
        loading = Task { [weak self] in
            let made = await fetch()
            guard let self, !Task.isCancelled, self.source == image.source else { return }
            self.spinner.stopAnimating()
            if let made { self.show(made) } else { self.showMissing(image) }
            onLoaded()
        }
    }

    private func show(_ image: UIImage) {
        spinner.stopAnimating()
        picture.isHidden = false
        picture.image = image
        picture.backgroundColor = .clear
        widest.constant = max(image.size.width, 24)
        reshape(height: image.size.height, width: image.size.width)
    }

    private func showMissing(_ image: DocumentImage) {
        spinner.stopAnimating()
        picture.isHidden = true
        caption.isHidden = false
        caption.text = MediaTileReading.missing(image.alt.isEmpty ? (image.source as NSString).lastPathComponent : image.alt)
    }

    @objc private func open() {
        guard let image = picture.image else { return }
        onOpen?(image)
    }
}

/// The line a folded part of a document is opened by.
final class DocumentFoldCell: DocumentRowCell {
    static let reuseID = "DocumentFoldCell"

    private let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
    private let label = UILabel()
    private var leading: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        chevron.tintColor = Theme.Color.secondaryLabel
        chevron.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: Theme.Ramp.font(.rowMeta), scale: .medium)
        chevron.contentMode = .center
        label.numberOfLines = 0
        for view in [chevron, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(view)
        }
        leading = chevron.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.edge)
        NSLayoutConstraint.activate([
            leading,
            chevron.widthAnchor.constraint(equalToConstant: 16),
            chevron.centerYAnchor.constraint(equalTo: label.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: Theme.Spacing.s),
            label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.edge),
            label.topAnchor.constraint(equalTo: area.topAnchor, constant: 8),
            label.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -8),
            area.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        isAccessibilityElement = true
        accessibilityTraits = .button
        answersPointer(cornerRadius: Theme.Radius.control)
    }

    override var isHighlighted: Bool {
        didSet { contentView.alpha = isHighlighted ? 0.55 : 1 }
    }

    func configure(_ summary: String, isOpen: Bool, inset: Int) {
        label.attributedText = DocumentInk.inline(
            summary, font: Theme.Ramp.font(.cardTitle), ink: Theme.Color.label, style: NSParagraphStyle.default)
        leading.constant = Self.edge + CGFloat(inset) * Self.step
        chevron.transform = isOpen ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        accessibilityLabel = DocumentText.plain(summary)
        accessibilityValue = isOpen ? Localized.text("Expanded") : Localized.text("Collapsed")
    }
}

final class DocumentRuleCell: DocumentRowCell {
    static let reuseID = "DocumentRuleCell"

    override init(frame: CGRect) {
        super.init(frame: frame)
        let line = UIView()
        line.backgroundColor = Theme.Color.separator
        line.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: Self.edge),
            line.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -Self.edge),
            line.topAnchor.constraint(equalTo: area.topAnchor, constant: 8),
            line.bottomAnchor.constraint(equalTo: area.bottomAnchor, constant: -8),
            line.heightAnchor.constraint(equalToConstant: 1),
        ])
    }
}
