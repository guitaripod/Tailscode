import TailscodeCore
import UIKit

/// A Markdown document laid out to be read: one column no wider than is comfortable, a row for each
/// passage, and the place kept while the file under it is written again.
@MainActor
final class MarkdownReaderView: UIView {
    var onLink: ((String) -> Void)?
    var onQuote: ((String) -> Void)?
    var onPicture: ((UIImage, DocumentImage) -> Void)?

    private(set) var document = MarkdownDocument("")
    private let pictures: DocumentPictures
    private var passages: [DocumentPassage] = []
    private var byID: [String: DocumentPassage] = [:]
    private var opened = Set<String>()
    private var expandedCode = Set<String>()
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private var findings: [DocumentFinding] = []
    private var standing: Int?
    private lazy var find = UIFindInteraction(sessionDelegate: self)

    private lazy var list: UICollectionView = {
        let list = UICollectionView(frame: .zero, collectionViewLayout: Self.layout())
        list.backgroundColor = .clear
        list.alwaysBounceVertical = true
        list.keyboardDismissMode = .onDrag
        list.delegate = self
        list.register(DocumentWordsCell.self, forCellWithReuseIdentifier: DocumentWordsCell.reuseID)
        list.register(DocumentImageCell.self, forCellWithReuseIdentifier: DocumentImageCell.reuseID)
        list.register(DocumentFoldCell.self, forCellWithReuseIdentifier: DocumentFoldCell.reuseID)
        list.register(DocumentRuleCell.self, forCellWithReuseIdentifier: DocumentRuleCell.reuseID)
        list.register(CodeBlockCell.self, forCellWithReuseIdentifier: CodeBlockCell.reuseID)
        list.register(TableCell.self, forCellWithReuseIdentifier: TableCell.reuseID)
        return list
    }()

    var scrollView: UIScrollView { list }

    init(pictures: DocumentPictures) {
        self.pictures = pictures
        super.init(frame: .zero)
        list.frame = bounds
        list.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(list)
        addInteraction(find)
        dataSource = UICollectionViewDiffableDataSource(collectionView: list) { [weak self] list, indexPath, id in
            self?.cell(list, indexPath, id) ?? UICollectionViewCell()
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self, UITraitUserInterfaceStyle.self]) {
            (view: MarkdownReaderView, _: UITraitCollection) in
            DocumentInk.forget()
            view.redraw()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var canBecomeFirstResponder: Bool { true }

    /// The widest a line of prose is drawn: past it the eye loses the way back to the next line.
    private static let widest: CGFloat = 720

    private static func layout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { _, environment in
            let size = NSCollectionLayoutSize(widthDimension: .fractionalWidth(1), heightDimension: .estimated(120))
            let item = NSCollectionLayoutItem(layoutSize: size)
            let section = NSCollectionLayoutSection(group: .vertical(layoutSize: size, subitems: [item]))
            let side = max(0, (environment.container.effectiveContentSize.width - widest) / 2)
            section.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: side, bottom: 48, trailing: side)
            return section
        }
    }

    /// Shows a reading of the file. A newer one of the same file keeps the eye where it was and marks
    /// what is not what it said before.
    func show(_ document: MarkdownDocument) {
        let isFirst = passages.isEmpty
        let before = Set(byID.keys)
        let place = isFirst ? nil : self.place
        self.document = document
        rebuild()
        apply()
        list.layoutIfNeeded()
        guard !isFirst else { return }
        if let place { restore(place) }
        list.layoutIfNeeded()
        for cell in list.visibleCells {
            guard let index = list.indexPath(for: cell), !before.contains(passages[index.item].id) else { continue }
            (cell as? DocumentRowCell)?.showChanged()
        }
    }

    private func rebuild() {
        passages = document.passages(opened: opened)
        byID = Dictionary(uniqueKeysWithValues: passages.map { ($0.id, $0) })
    }

    private func apply(animated: Bool = false, redrawing: [String] = []) {
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(passages.map(\.id))
        let standing = Set(dataSource.snapshot().itemIdentifiers)
        snapshot.reconfigureItems(redrawing.filter { standing.contains($0) && byID[$0] != nil })
        dataSource.apply(snapshot, animatingDifferences: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    private func redraw() {
        let place = self.place
        var snapshot = dataSource.snapshot()
        guard snapshot.numberOfItems > 0 else { return }
        snapshot.reloadItems(snapshot.itemIdentifiers)
        dataSource.apply(snapshot, animatingDifferences: false)
        list.layoutIfNeeded()
        if let place { restore(place) }
    }

    private func cell(_ list: UICollectionView, _ indexPath: IndexPath, _ id: String) -> UICollectionViewCell {
        guard let passage = byID[id] else {
            return list.dequeueReusableCell(withReuseIdentifier: DocumentRuleCell.reuseID, for: indexPath)
        }
        let gap = gap(before: indexPath.item)
        let cell: UICollectionViewCell
        switch passage.content {
        case .words, .quote, .facts:
            let words = list.dequeueReusableCell(withReuseIdentifier: DocumentWordsCell.reuseID, for: indexPath) as! DocumentWordsCell
            words.onLink = { [weak self] in self?.follow($0) }
            words.onQuote = onQuote
            words.configure(passage)
            let found = findings.enumerated().filter { $0.element.passage == id }
            words.mark(found.map(\.element.range), current: found.firstIndex { $0.offset == standing })
            cell = words
        case .code(let language, let source):
            let code = list.dequeueReusableCell(withReuseIdentifier: CodeBlockCell.reuseID, for: indexPath) as! CodeBlockCell
            code.configure(CodeBlock(language: language, source: source), expanded: expandedCode.contains(id)) { [weak self] in
                self?.toggleCode(id)
            }
            cell = code
        case .table(let table):
            let drawn = list.dequeueReusableCell(withReuseIdentifier: TableCell.reuseID, for: indexPath) as! TableCell
            drawn.configure(table, width: min(list.bounds.width, Self.widest), key: "document." + id)
            cell = drawn
        case .image(let image):
            let picture = list.dequeueReusableCell(withReuseIdentifier: DocumentImageCell.reuseID, for: indexPath) as! DocumentImageCell
            picture.configure(
                image, held: pictures.image(image.source), isMissing: pictures.isMissing(image.source), fetch: { [pictures] in await pictures.fetch(image.source) }
            ) { [weak self] in self?.remeasure(id) }
            picture.onOpen = { [weak self] shown in
                if let link = image.link { self?.onLink?(link) } else { self?.onPicture?(shown, image) }
            }
            cell = picture
        case .fold(let summary, let isOpen):
            let fold = list.dequeueReusableCell(withReuseIdentifier: DocumentFoldCell.reuseID, for: indexPath) as! DocumentFoldCell
            fold.configure(summary, isOpen: isOpen, inset: passage.inset)
            cell = fold
        case .rule:
            cell = list.dequeueReusableCell(withReuseIdentifier: DocumentRuleCell.reuseID, for: indexPath)
        }
        (cell as? RowGapCell)?.gapAbove = gap
        return cell
    }

    /// The air above a row: a section stands apart from the one before it, and the rest keep the
    /// rhythm of paragraphs.
    private func gap(before index: Int) -> CGFloat {
        guard index > 0 else { return 0 }
        let line = Theme.Ramp.font(.answer).lineHeight
        if let level = passages[index].level { return line * (level < 3 ? 1.5 : 1.05) }
        if passages[index - 1].level != nil, case .words(let blocks) = passages[index - 1].content, blocks.count == 1 {
            return line * 0.5
        }
        if case .fold = passages[index].content { return 4 }
        return line * 0.72
    }

    private func remeasure(_ id: String) {
        var snapshot = dataSource.snapshot()
        guard snapshot.indexOfItem(id) != nil else { return }
        let place = self.place
        snapshot.reconfigureItems([id])
        dataSource.apply(snapshot, animatingDifferences: false)
        list.layoutIfNeeded()
        if let place, !list.isDragging, !list.isDecelerating { restore(place) }
    }

    private func toggleCode(_ id: String) {
        Theme.Haptics.tap()
        if expandedCode.remove(id) == nil { expandedCode.insert(id) }
        apply(redrawing: [id])
    }

    private func follow(_ url: URL) {
        onLink?(TextBubbleCell.path(fromActionURL: url) ?? url.relativeString)
    }
}

#if DEBUG
    extension MarkdownReaderView {
        func openFoldsForDebug() { openEveryFold() }
    }
#endif

/// Keeping and finding a place.
extension MarkdownReaderView {
    struct Place {
        let id: String
        let index: Int
        /// How far past the row's top the eye is.
        let past: CGFloat
    }

    private var top: CGFloat { list.contentOffset.y + list.adjustedContentInset.top }

    var place: Place? {
        let here = top
        let seen = list.indexPathsForVisibleItems.sorted()
        guard let first = seen.first(where: { (list.layoutAttributesForItem(at: $0)?.frame.maxY ?? 0) > here + 1 }),
            passages.indices.contains(first.item), let frame = list.layoutAttributesForItem(at: first)?.frame
        else { return nil }
        return Place(id: passages[first.item].id, index: first.item, past: here - frame.minY)
    }

    func restore(_ place: Place) {
        let index = passages.firstIndex { $0.id == place.id } ?? min(place.index, passages.count - 1)
        guard index >= 0 else { return }
        settle(at: index, past: place.past)
    }

    /// Puts a row at the top. Rows above it are measured as they are passed, so the way there is
    /// asked for again until it stands still.
    private func settle(at index: Int, past: CGFloat) {
        let path = IndexPath(item: index, section: 0)
        var last: CGFloat?
        for _ in 0..<6 {
            guard let frame = list.layoutAttributesForItem(at: path)?.frame else { return }
            let inset = list.adjustedContentInset
            let lowest = max(-inset.top, list.contentSize.height + inset.bottom - list.bounds.height)
            let wanted = min(max(frame.minY + past - inset.top, -inset.top), lowest)
            if let last, abs(last - wanted) < 0.5, abs(list.contentOffset.y - wanted) < 0.5 { return }
            last = wanted
            list.contentOffset = CGPoint(x: 0, y: wanted)
            list.layoutIfNeeded()
        }
    }

    /// Goes to a heading or a footnote, opening the folds it is inside of.
    @discardableResult
    func go(to anchor: String) -> Bool {
        let wanted = anchor.lowercased()
        let around = document.folds(around: wanted).subtracting(opened)
        if !around.isEmpty {
            opened.formUnion(around)
            rebuild()
            apply(redrawing: Array(around))
            list.layoutIfNeeded()
        }
        let index = passages.firstIndex { $0.anchor == wanted } ?? noteIndex(wanted)
        guard let index else { return false }
        settle(at: index, past: gap(before: index) - 14)
        UIAccessibility.post(notification: .layoutChanged, argument: list.cellForItem(at: IndexPath(item: index, section: 0)))
        return true
    }

    private func noteIndex(_ anchor: String) -> Int? {
        guard anchor.hasPrefix("fn-") else { return nil }
        return passages.firstIndex { passage in
            guard case .words(let blocks) = passage.content else { return false }
            return blocks.contains {
                if case .footnote(let label, _) = $0.kind { return "fn-" + DocumentText.anchor(label) == anchor }
                return false
            }
        }
    }

    /// The heading the eye is under, for the list of them.
    var section: String? {
        guard let place else { return nil }
        return passages.prefix(place.index + 1).last { $0.anchor != nil }?.anchor
    }
}

extension MarkdownReaderView: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        if case .fold = passages[indexPath.item].content { return true }
        return false
    }

    func collectionView(_ collectionView: UICollectionView, shouldHighlightItemAt indexPath: IndexPath) -> Bool {
        self.collectionView(collectionView, shouldSelectItemAt: indexPath)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        let id = passages[indexPath.item].id
        Theme.Haptics.selection()
        if opened.remove(id) == nil { opened.insert(id) }
        rebuild()
        apply(animated: true, redrawing: [id])
    }
}

/// Where a search found its words.
struct DocumentFinding: Equatable {
    let passage: String
    let range: NSRange
}

/// Searching the document with the system's own bar.
extension MarkdownReaderView: UIFindInteractionDelegate {
    func findInteraction(_ interaction: UIFindInteraction, sessionFor view: UIView) -> UIFindSession? {
        DocumentFindSession(self)
    }

    func findInteraction(_ interaction: UIFindInteraction, didEnd session: UIFindSession) { clearFindings() }

    func startFinding() {
        becomeFirstResponder()
        find.presentFindNavigator(showingReplace: false)
    }

    func stopFinding() { find.dismissFindNavigator() }

    /// Looks through the whole document, folds and all, and stands at the first one below the eye.
    func search(_ query: String, options: NSString.CompareOptions, wholeWords: Bool) -> Int {
        guard !query.isEmpty else {
            clearFindings()
            return 0
        }
        openEveryFold()
        findings = passages.flatMap { passage in
            Self.ranges(of: query, in: Self.searched(passage), options: options, wholeWords: wholeWords)
                .map { DocumentFinding(passage: passage.id, range: $0) }
        }
        let here = place?.index ?? 0
        let order = Dictionary(uniqueKeysWithValues: passages.enumerated().map { ($0.element.id, $0.offset) })
        standing = findings.isEmpty ? nil : findings.firstIndex { order[$0.passage, default: 0] >= here } ?? 0
        showFindings()
        return findings.count
    }

    var standingFinding: Int? { standing }

    func step(_ direction: Int) {
        guard let at = standing, !findings.isEmpty else { return }
        standing = (at + direction + findings.count) % findings.count
        showFindings()
    }

    func clearFindings() {
        guard !findings.isEmpty else { return }
        findings = []
        standing = nil
        markVisible()
    }

    private func openEveryFold() {
        for _ in 0..<12 {
            let closed = passages.compactMap { passage -> String? in
                if case .fold(_, false) = passage.content { return passage.id }
                return nil
            }
            guard !closed.isEmpty else { return }
            opened.formUnion(closed)
            rebuild()
            apply(redrawing: closed)
        }
    }

    private static func searched(_ passage: DocumentPassage) -> String {
        switch passage.content {
        case .words, .quote, .facts: DocumentInk.words(passage).string
        default: passage.plain
        }
    }

    private static func ranges(
        of query: String, in text: String, options: NSString.CompareOptions, wholeWords: Bool
    ) -> [NSRange] {
        let text = text as NSString
        var found: [NSRange] = []
        var from = 0
        while from < text.length {
            let range = text.range(of: query, options: options, range: NSRange(location: from, length: text.length - from))
            guard range.location != NSNotFound, range.length > 0 else { break }
            if !wholeWords || isWhole(range, in: text) { found.append(range) }
            from = NSMaxRange(range)
        }
        return found
    }

    private static func isWhole(_ range: NSRange, in text: NSString) -> Bool {
        func isLetter(_ index: Int) -> Bool {
            guard index >= 0, index < text.length, let scalar = Unicode.Scalar(text.character(at: index)) else { return false }
            return CharacterSet.alphanumerics.contains(scalar)
        }
        return !isLetter(range.location - 1) && !isLetter(NSMaxRange(range))
    }

    private func showFindings() {
        if let standing {
            let finding = findings[standing]
            if case .code? = byID[finding.passage]?.content, expandedCode.insert(finding.passage).inserted {
                apply(redrawing: [finding.passage])
            }
            reveal(finding)
        }
        markVisible()
    }

    private func reveal(_ finding: DocumentFinding) {
        guard let index = passages.firstIndex(where: { $0.id == finding.passage }) else { return }
        let path = IndexPath(item: index, section: 0)
        if !list.indexPathsForVisibleItems.contains(path) { settle(at: index, past: gap(before: index) - 24) }
        guard let cell = list.cellForItem(at: path) as? DocumentWordsCell, let rect = cell.rect(of: finding.range) else { return }
        let seen = list.bounds.inset(by: list.adjustedContentInset).insetBy(dx: 0, dy: 24)
        let spot = cell.convert(rect, to: list)
        guard spot.minY < seen.minY || spot.maxY > seen.maxY else { return }
        let inset = list.adjustedContentInset
        let lowest = max(-inset.top, list.contentSize.height + inset.bottom - list.bounds.height)
        let wanted = spot.midY - inset.top - seen.height / 3
        list.setContentOffset(CGPoint(x: 0, y: min(max(wanted, -inset.top), lowest)), animated: false)
        list.layoutIfNeeded()
    }

    /// Washes the words found on the rows that are drawn; the others are washed as they come.
    private func markVisible() {
        for path in list.indexPathsForVisibleItems {
            guard passages.indices.contains(path.item), let cell = list.cellForItem(at: path) else { continue }
            let id = passages[path.item].id
            let found = findings.enumerated().filter { $0.element.passage == id }
            let current = found.firstIndex { $0.offset == standing }
            if let words = cell as? DocumentWordsCell {
                words.mark(found.map(\.element.range), current: current)
            } else {
                cell.contentView.layer.borderColor = Theme.Color.findHit.cgColor
                cell.contentView.layer.cornerRadius = current == nil ? 0 : Theme.Radius.card
                cell.contentView.layer.borderWidth = current == nil ? 0 : 2
            }
        }
    }
}

/// The system's find bar, asking the document.
private final class DocumentFindSession: UIFindSession {
    private weak var reader: MarkdownReaderView?
    private var count = 0

    init(_ reader: MarkdownReaderView) {
        self.reader = reader
        super.init()
        searchResultDisplayStyle = .currentAndTotal
    }

    override var resultCount: Int { count }
    override var highlightedResultIndex: Int { reader?.standingFinding ?? NSNotFound }

    override func performSearch(query: String, options: UITextSearchOptions?) {
        count = reader?.search(
            query, options: options?.stringCompareOptions ?? .caseInsensitive,
            wholeWords: options?.wordMatchMethod == .fullWord) ?? 0
    }

    override func highlightNextResult(in direction: UITextStorageDirection) {
        reader?.step(direction == .backward ? -1 : 1)
    }

    override func invalidateFoundResults() {
        count = 0
        reader?.clearFindings()
    }
}
