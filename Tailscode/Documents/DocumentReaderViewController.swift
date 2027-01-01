import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

/// Reads a Markdown or an HTML file that lies on a machine: the words set as a page, or the page drawn
/// as it is. While it is open it follows the file, so a plan an agent is still writing grows under the
/// eye and keeps its place.
final class DocumentReaderViewController: UIViewController {
    private let place: DocumentPlace
    private var anchor: String?
    private var text: String?
    private var markdown: MarkdownReaderView?
    private var page: PageReaderView?
    private let source = UITextView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var showsSource = false
    private var isWide = false
    /// What the bar was last made for, so a file written again does not close a menu that is open.
    private var furnished: [Bool]?
    private var following: Task<Void, Never>?
    private lazy var pictures = DocumentPictures(place)
    /// Puts words of the document into the message, quoted.
    var onQuote: ((String) -> Void)?
    /// Puts the file's path into the message.
    var onName: ((String) -> Void)?
    var onClose: (() -> Void)?

    /// Where each document was left, while the app runs.
    private static var left: [String: MarkdownReaderView.Place] = [:]
    private var key: String { DocumentShelf.key(place.path, on: place.profileID) }

    init(_ place: DocumentPlace, anchor: String? = nil) {
        self.place = place
        self.anchor = anchor
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.background
        title = place.name
        navigationItem.largeTitleDisplayMode = .never
        source.isEditable = false
        source.isHidden = true
        source.alwaysBounceVertical = true
        source.backgroundColor = Theme.Color.background
        source.textContainerInset = UIEdgeInsets(top: 12, left: 14, bottom: 40, right: 14)
        source.isFindInteractionEnabled = true
        fill(source)
        spinner.hidesWhenStopped = true
        fill(spinner)
        furnish()
        if let held = DocumentShelf.shared.text(of: place.path, on: place.profileID) { take(held) }
        if text == nil { spinner.startAnimating() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("document", feature: true)
        follow()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        following?.cancel()
        following = nil
        if let spot = markdown?.place { Self.left[key] = spot }
    }

    private func fill(_ child: UIView) {
        child.frame = view.bounds
        child.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(child)
    }
}

#if DEBUG
    extension DocumentReaderViewController {
        var markdownForDebug: MarkdownReaderView? { markdown }
        var pageForDebug: PageReaderView? { page }
        func sourceForDebug() { toggleSource() }
        func wideForDebug() { toggleWidth() }
        func writeForDebug(_ words: String) {
            following?.cancel()
            take((text ?? "") + "\n\n" + words)
        }
    }
#endif

/// Having the file, and following it.
extension DocumentReaderViewController {
    /// A file larger than this is read once and then only when asked.
    private static let mostFollowed = 2 << 20

    /// Reads the file now and again every few seconds while it is looked at, at a pace the machine and
    /// the way to it do not notice.
    private func follow() {
        following?.cancel()
        following = Task { [weak self] in
            while !Task.isCancelled {
                let began = ContinuousClock.now
                guard let isFollowed = await self?.refresh() else { return }
                guard isFollowed else { return }
                let pause = max(.seconds(3), (ContinuousClock.now - began) * 8)
                try? await Task.sleep(for: pause)
                while !Task.isCancelled, UIApplication.shared.applicationState != .active { try? await Task.sleep(for: .seconds(1)) }
            }
        }
    }

    /// Reads the file once. Answers whether it is one to follow.
    private func refresh(asked: Bool = false) async -> Bool {
        do {
            let fresh = try await DocumentShelf.fetch(place.path, from: place.backend)
            guard !Task.isCancelled else { return false }
            if fresh != text {
                take(fresh)
                await DocumentShelf.shared.keep(fresh, of: place.path, on: place.profileID)
            } else if asked, let text {
                pictures.forgive()
                page?.show(text)
            }
            return fresh.utf8.count <= Self.mostFollowed
        } catch {
            guard !Task.isCancelled else { return false }
            let failure = DocumentFailure(error)
            guard text == nil else {
                if asked { ToastView(message: failure.words(place.name)).flash(in: view, above: view.safeAreaLayoutGuide.bottomAnchor) }
                return failure.isRetryable
            }
            show(failure)
            return false
        }
    }

    private func show(_ failure: DocumentFailure) {
        spinner.stopAnimating()
        var look = UIContentUnavailableConfiguration.empty()
        look.image = UIImage(systemName: failure.isRetryable ? "wifi.exclamationmark" : "doc.questionmark")
        look.text = place.name
        look.secondaryText = failure.sentence(place.name)
        if failure.isRetryable {
            look.button = .borderedProminent()
            look.button.title = String(localized: "Retry")
            look.buttonProperties.primaryAction = UIAction { [weak self] _ in
                self?.contentUnavailableConfiguration = nil
                self?.spinner.startAnimating()
                self?.follow()
            }
        }
        contentUnavailableConfiguration = look
    }

    private func take(_ fresh: String) {
        text = fresh
        contentUnavailableConfiguration = nil
        switch place.kind {
        case .markdown:
            Task {
                let read = await Task.detached(priority: .userInitiated) { MarkdownDocument(fresh) }.value
                guard fresh == text else { return }
                show(read)
            }
        case .page:
            spinner.stopAnimating()
            pageView().show(fresh)
            title = PageHead(fresh).title ?? place.name
        }
        if showsSource { paintSource() }
    }

    private func show(_ read: MarkdownDocument) {
        spinner.stopAnimating()
        let isFirst = markdown == nil
        let reader = markdown ?? makeMarkdown()
        reader.show(read)
        title = read.title ?? place.name
        if read.blocks.isEmpty, read.facts.isEmpty {
            var look = UIContentUnavailableConfiguration.empty()
            look.image = UIImage(systemName: "doc")
            look.text = Localized.text("This file is empty")
            contentUnavailableConfiguration = look
        }
        furnish()
        guard isFirst else { return }
        if let anchor {
            self.anchor = nil
            reader.go(to: anchor)
        } else if let spot = Self.left[key] {
            reader.restore(spot)
        }
    }

    private func makeMarkdown() -> MarkdownReaderView {
        let reader = MarkdownReaderView(pictures: pictures)
        reader.onLink = { [weak self] in self?.follow(link: $0) }
        reader.onPicture = { [weak self] in self?.open($0, $1) }
        if onQuote != nil { reader.onQuote = { [weak self] in self?.quote($0) } }
        fill(reader)
        view.bringSubviewToFront(source)
        setContentScrollView(reader.scrollView)
        markdown = reader
        return reader
    }

    private func pageView() -> PageReaderView {
        if let page { return page }
        let made = PageReaderView(place)
        made.onWeb = { [weak self] in self?.openOutside($0) }
        made.onDocument = { [weak self] in self?.follow(link: $0) }
        made.onAlert = { [weak self] in self?.ask($0, asks: $1, answer: $2) }
        fill(made)
        view.bringSubviewToFront(source)
        setContentScrollView(made.web.scrollView)
        page = made
        return made
    }
}

/// Where its links lead.
extension DocumentReaderViewController {
    private func follow(link: String) {
        switch DocumentLink.of(link, in: place.path) {
        case .anchor(let name)?: markdown?.go(to: name)
        case .document(let path, let anchor)?:
            if path == place.path {
                if let anchor { markdown?.go(to: anchor) }
                return
            }
            let next = DocumentReaderViewController(place.beside(path), anchor: anchor)
            next.onQuote = onQuote
            next.onName = onName
            next.onClose = onClose
            navigationController?.pushViewController(next, animated: true)
        case .file(let path)?: offer(path)
        case .web(let url)?: openOutside(url)
        case nil: break
        }
    }

    /// A file the reader cannot open itself can still be kept or named.
    private func offer(_ path: String) {
        let name = (path as NSString).lastPathComponent
        if MediaKind.of(path: path)?.kind == .picture {
            let item = GalleryImage(
                id: path, file: ServerFile.reference(path: path, mime: MediaKind.of(path: path)?.mime, revision: nil), localData: nil)
            return present(ImageViewerViewController(items: [item], startIndex: 0, backend: place.backend), animated: false)
        }
        let sheet = UIAlertController(title: name, message: path, preferredStyle: .actionSheet)
        sheet.addAction(
            UIAlertAction(title: String(localized: "Copy path"), style: .default) { _ in
                UIPasteboard.general.string = path
                Theme.Haptics.success()
            })
        if let onName {
            sheet.addAction(UIAlertAction(title: String(localized: "Add to message"), style: .default) { _ in onName(path) })
        }
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        present(sheet, animated: true)
    }

    /// The web opens where a web link opens. Anything else says where it goes first, because what a
    /// link is called is the document's to choose.
    private func openOutside(_ url: URL) {
        if ["http", "https"].contains(url.scheme?.lowercased()) { return WebLink.open(url, from: self) }
        let sheet = UIAlertController(
            title: String(localized: "Open outside Tailscode?"), message: url.absoluteString, preferredStyle: .alert)
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.addAction(UIAlertAction(title: String(localized: "Open"), style: .default) { _ in UIApplication.shared.open(url) })
        present(sheet, animated: true)
    }

    private func ask(_ message: String, asks: Bool, answer: @escaping (Bool) -> Void) {
        guard presentedViewController == nil, view.window != nil else { return answer(false) }
        let alert = UIAlertController(title: title, message: String(message.prefix(2000)), preferredStyle: .alert)
        if asks { alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in answer(false) }) }
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in answer(true) })
        present(alert, animated: true)
    }

    private func open(_ picture: UIImage, _ image: DocumentImage) {
        guard let data = picture.pngData() else { return }
        let name = (image.source as NSString).lastPathComponent
        let item = GalleryImage(
            id: image.source, file: FileReference(path: nil, mime: "image/png", url: nil, filename: name), localData: data)
        present(ImageViewerViewController(items: [item], startIndex: 0, backend: place.backend), animated: false)
    }

    private func quote(_ words: String) {
        let lines = words.split(separator: "\n", omittingEmptySubsequences: true).map { "> " + $0 }
        onQuote?("`\(place.path)`\n" + lines.joined(separator: "\n") + "\n\n")
    }
}

/// Its bar: the way out, the contents, and everything else in one menu.
extension DocumentReaderViewController {
    private func furnish() {
        let hasContents = (markdown?.document.outline.count ?? 0) > 1
        guard furnished != [hasContents, showsSource] else { return }
        furnished = [hasContents, showsSource]
        if navigationController?.viewControllers.first === self || onClose != nil && navigationController == nil {
            navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.close() })
        }
        let more = UIBarButtonItem(
            image: UIImage(systemName: "ellipsis"),
            menu: UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] show in show(self?.actions() ?? []) }]))
        more.accessibilityLabel = Localized.text("More")
        var items = [more]
        if hasContents {
            let contents = UIBarButtonItem(
                image: UIImage(systemName: "list.bullet"),
                menu: UIMenu(
                    title: Localized.text("Contents"),
                    children: [UIDeferredMenuElement.uncached { [weak self] show in show(self?.contents() ?? []) }]))
            contents.accessibilityLabel = Localized.text("Contents")
            contents.isEnabled = !showsSource
            items.append(contents)
        }
        navigationItem.rightBarButtonItems = items
    }

    private func close() {
        if let onClose { onClose() } else { dismiss(animated: true) }
    }

    /// The headings worth listing: the one that names the whole document is in the bar already.
    private func chapters(_ outline: [DocumentHeading]) -> [DocumentHeading] {
        guard let first = outline.first, outline.dropFirst().allSatisfy({ $0.level > first.level }) else { return outline }
        return Array(outline.dropFirst())
    }

    private func contents() -> [UIMenuElement] {
        guard let markdown else { return [] }
        let outline = chapters(markdown.document.outline)
        let here = markdown.section
        let highest = outline.map(\.level).min() ?? 1
        return outline.map { heading in
            let indent = String(repeating: "\u{2003}", count: min(heading.level - highest, 4))
            return UIAction(title: indent + heading.title, state: heading.anchor == here ? .on : .off) { [weak self] _ in
                Theme.Haptics.selection()
                self?.markdown?.go(to: heading.anchor)
            }
        }
    }

    private func actions() -> [UIMenuElement] {
        guard text != nil else { return [] }
        let find = UIAction(title: String(localized: "Find"), image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in
            self?.startFinding()
        }
        let source = UIAction(
            title: Localized.text("Show source"), image: UIImage(systemName: "chevron.left.forwardslash.chevron.right"),
            state: showsSource ? .on : .off
        ) { [weak self] _ in self?.toggleSource() }
        var view: [UIMenuElement] = [find, source]
        if place.kind == .page, !showsSource {
            view.append(
                UIAction(
                    title: Localized.text("Desktop width"), image: UIImage(systemName: "desktopcomputer"), state: isWide ? .on : .off
                ) { [weak self] _ in self?.toggleWidth() })
        }
        view.append(
            UIAction(title: String(localized: "Reload"), image: UIImage(systemName: "arrow.clockwise")) { [weak self] _ in
                Task { [weak self] in _ = await self?.refresh(asked: true) }
            })
        var hand: [UIMenuElement] = [
            UIAction(title: Localized.text("Copy text"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                UIPasteboard.general.string = self?.text
                Theme.Haptics.success()
            },
            UIAction(title: String(localized: "Copy path"), image: UIImage(systemName: "folder")) { [weak self] _ in
                UIPasteboard.general.string = self?.place.path
                Theme.Haptics.success()
            },
            UIAction(title: String(localized: "Share"), image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
                self?.share(asPDF: false)
            },
        ]
        if place.kind == .page {
            hand.append(
                UIAction(title: Localized.text("Share as PDF"), image: UIImage(systemName: "doc.richtext")) { [weak self] _ in
                    self?.share(asPDF: true)
                })
        }
        if let onName {
            let path = place.path
            hand.append(
                UIAction(title: String(localized: "Add to message"), image: UIImage(systemName: "text.badge.plus")) { _ in onName(path) })
        }
        return [
            UIMenu(options: .displayInline, children: view), UIMenu(options: .displayInline, children: hand),
            UIMenu(options: .displayInline, children: [UIAction.explain(.files, from: self)]),
        ]
    }

    private func startFinding() {
        if showsSource {
            source.becomeFirstResponder()
            source.findInteraction?.presentFindNavigator(showingReplace: false)
        } else {
            markdown?.startFinding()
            page?.startFinding()
        }
    }

    private func toggleWidth() {
        isWide.toggle()
        page?.setWide(isWide)
    }

    private func toggleSource() {
        showsSource.toggle()
        markdown?.stopFinding()
        if showsSource { paintSource() }
        source.isHidden = !showsSource
        markdown?.isHidden = showsSource
        page?.isHidden = showsSource
        setContentScrollView(showsSource ? source : markdown?.scrollView ?? page?.web.scrollView)
        furnish()
    }

    private func paintSource() {
        guard let text else { return }
        let spot = source.contentOffset
        source.attributedText = CodeBlockCell.highlightedCode(text, language: place.kind == .markdown ? "markdown" : "html")
        source.contentOffset = spot
    }

    private func share(asPDF: Bool) {
        Task { [weak self] in
            guard let self, let text = self.text else { return }
            let name = (self.place.name as NSString).deletingPathExtension
            let file: URL?
            if asPDF {
                file = await self.page?.pdf().flatMap { DocumentExport.file($0, name: name + ".pdf") }
            } else {
                file = DocumentExport.file(Data(text.utf8), name: self.place.name)
            }
            guard let file else { return }
            let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
            sheet.popoverPresentationController?.barButtonItem = self.navigationItem.rightBarButtonItem
            self.present(sheet, animated: true)
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(title: String(localized: "Find"), action: #selector(findPressed), input: "f", modifierFlags: .command),
            UIKeyCommand(title: String(localized: "Close"), action: #selector(closePressed), input: "w", modifierFlags: .command),
        ]
    }

    @objc private func findPressed() { startFinding() }
    @objc private func closePressed() { close() }
}

extension DocumentReaderViewController {
    /// The reader over whatever is on screen, grown out of the card it was opened from when there is
    /// one.
    static func present(
        _ reader: DocumentReaderViewController, from presenter: UIViewController, growingOutOf card: UIView? = nil
    ) {
        let navigation = UINavigationController(rootViewController: reader)
        navigation.modalPresentationStyle = .fullScreen
        if let card { navigation.preferredTransition = .zoom { [weak card] _ in card } }
        presenter.frontmostPresented.present(navigation, animated: true)
    }
}
