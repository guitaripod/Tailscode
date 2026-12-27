import CodingAgentKit
import TailscodeCore
import TailscodeMetal
import UIKit

/// The Journal: a page for a day or a week of everything the person's agents did. The lake over it
/// is drawn from the page's own hours, the model in the device writes its sentences while it is
/// looked at, and everything counted is there from the first moment and stays there where nobody
/// writes. Words and order are Core's (`JournalBoard`); this screen decides only how they look.
final class JournalViewController: UIViewController {
    private var span: JournalSpan
    private let desk: JournalDesk
    private let demo: JournalDemo.State?
    private var reading: JournalReading?
    private var board: JournalBoard?
    private var openChapters: Set<String> = []
    private var openRows: Set<String> = []
    private var reader: Task<Void, Never>?
    private var isShown = false
    /// Whether the bar's buttons are drawn in ink, before iOS 26.
    private var isInked = false

    private let scroll = UIScrollView()
    private let content = UIView()
    private let stage = JournalLakeStage()
    private let story = JournalStoryView()
    private let blocks = UIStackView()
    private let rewrite = UIButton(configuration: .plain())
    private var views: [String: any JournalBlockView] = [:]
    private var stageHeight: NSLayoutConstraint?
    private let picker = UISegmentedControl(items: [JournalWords.day, JournalWords.week])
    private let refresher = UIRefreshControl()

    /// - Parameter demo: a made-up page in one of its states, for a picture or a check.
    init(span: JournalSpan = .today(), desk: JournalDesk = .shared, demo: JournalDemo.State? = nil) {
        self.span = span
        self.desk = desk
        self.demo = demo
        super.init(nibName: nil, bundle: nil)
        title = JournalWords.title
        hidesBottomBarWhenPushed = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    deinit { reader?.cancel() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.Color.groupedBackground
        navigationItem.largeTitleDisplayMode = .never
        setUpBar()
        setUpPage()
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(writerChanged), name: JournalDesk.didChange, object: nil)
        center.addObserver(self, selector: #selector(cameBack), name: UIApplication.didBecomeActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(wentAway), name: UIApplication.didEnterBackgroundNotification, object: nil)
        show(desk.held(span) ?? JournalReading(span: span, phase: .gathering))
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isShown = true
        stage.isUnseen = false
        dressBar()
        renew()
        if needsReading { read() }
    }

    /// Seven days end today: past midnight the page that did yesterday is another one.
    private func renew() {
        let next = span.renewed()
        guard next != span, demo == nil else { return }
        span = next
        board = nil
        show(desk.held(next) ?? JournalReading(span: next, phase: .gathering))
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isShown = false
        dressBar()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isShown = false
        stage.isUnseen = true
        reader?.cancel()
        reader = nil
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let isLow = traitCollection.verticalSizeClass == .compact
        let tall = isLow ? max(view.bounds.height * 0.72, 220) : min(max(view.bounds.height * 0.5, 330), 540)
        if stageHeight?.constant != tall.rounded() { stageHeight?.constant = tall.rounded() }
        stage.barHeight = view.safeAreaInsets.top
        let foot = view.safeAreaInsets.bottom + Theme.Spacing.xl
        if scroll.contentInset.bottom != foot { scroll.contentInset.bottom = foot }
        scroll.verticalScrollIndicatorInsets = UIEdgeInsets(top: view.safeAreaInsets.top, left: 0, bottom: view.safeAreaInsets.bottom, right: 0)
        dressBar()
    }

    /// The bar and the clock over it are read against the sky while they lie on it, and against
    /// the page once it has come up under them. Before iOS 26 its buttons have no glass to stand on,
    /// so over the sky they are drawn in ink instead of the accent.
    private func dressBar() {
        guard let bar = navigationController?.navigationBar else { return }
        let isOverSky = isShown && scroll.contentOffset.y < (stageHeight?.constant ?? 0) - view.safeAreaInsets.top - 60
        let style: UIUserInterfaceStyle = isOverSky && stage.isNight ? .dark : .unspecified
        if #available(iOS 26.0, *), scroll.topEdgeEffect.isHidden != isOverSky { scroll.topEdgeEffect.isHidden = isOverSky }
        if #unavailable(iOS 26.0), isInked != isOverSky {
            isInked = isOverSky
            bar.tintColor = isOverSky ? Theme.Color.label : nil
        }
        guard bar.overrideUserInterfaceStyle != style else { return }
        bar.overrideUserInterfaceStyle = style
        navigationController?.setNeedsStatusBarAppearanceUpdate()
    }

    private func setUpBar() {
        picker.selectedSegmentIndex = span.isWeek ? 1 : 0
        picker.addAction(UIAction { [weak self] _ in self?.turned() }, for: .valueChanged)
        picker.accessibilityLabel = JournalWords.title
        navigationItem.titleView = picker
        let share = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"), primaryAction: UIAction { [weak self] _ in self?.share() })
        share.accessibilityLabel = JournalWords.share
        navigationItem.rightBarButtonItems = [share]
        explain(.journal)
    }

    private func setUpPage() {
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.alwaysBounceVertical = true
        scroll.delegate = self
        scroll.showsVerticalScrollIndicator = true
        refresher.addAction(UIAction { [weak self] _ in self?.read() }, for: .valueChanged)
        refresher.tintColor = .white
        scroll.refreshControl = refresher
        view.fill(with: scroll)

        content.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(content)
        blocks.axis = .vertical
        blocks.spacing = 26
        rewrite.configuration = Theme.Glass.buttonConfiguration()
        rewrite.configuration?.title = JournalWords.rewrite
        rewrite.configuration?.image = UIImage(systemName: "apple.intelligence") ?? UIImage(systemName: "sparkles")
        rewrite.configuration?.imagePadding = 7
        rewrite.addAction(UIAction { [weak self] _ in self?.writeAgain() }, for: .primaryActionTriggered)
        rewrite.isHidden = true
        for part in [stage, story, blocks, rewrite] {
            part.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(part)
        }
        let column = UILayoutGuide()
        content.addLayoutGuide(column)
        let wide = column.widthAnchor.constraint(equalTo: content.widthAnchor, constant: -40)
        wide.priority = .init(999)
        let tall = stage.heightAnchor.constraint(equalToConstant: 380)
        stageHeight = tall
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            content.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            content.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stage.topAnchor.constraint(equalTo: content.topAnchor),
            stage.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stage.trailingAnchor.constraint(equalTo: content.trailingAnchor), tall,
            column.centerXAnchor.constraint(equalTo: content.centerXAnchor), wide,
            column.widthAnchor.constraint(lessThanOrEqualToConstant: 760),
            story.topAnchor.constraint(equalTo: stage.bottomAnchor, constant: -34),
            story.leadingAnchor.constraint(equalTo: column.leadingAnchor), story.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            blocks.topAnchor.constraint(equalTo: story.bottomAnchor, constant: 20),
            blocks.leadingAnchor.constraint(equalTo: column.leadingAnchor), blocks.trailingAnchor.constraint(equalTo: column.trailingAnchor),
            rewrite.topAnchor.constraint(equalTo: blocks.bottomAnchor, constant: 18),
            rewrite.leadingAnchor.constraint(equalTo: column.leadingAnchor),
            rewrite.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        stage.onNight = { [weak self] _ in self?.dressBar() }
        story.onStep = { [weak self] step in
            guard let self else { return }
            turn(to: span.stepped(by: step), towards: step)
        }
        story.onPick = { [weak self] source in self?.pickDay(from: source) }
    }
}

extension JournalViewController {
    /// Whether the page would gain by being read again: it is not whole, or the day goes on.
    private var needsReading: Bool {
        guard let reading else { return true }
        return reading.phase != .written || reading.page?.isLive == true
    }

    private func read(anew: Bool = false) {
        if let demo { return stageDemo(demo) }
        follow(desk, sources: GitPanelSources.sources(), anew: anew)
    }

    private func follow(_ desk: JournalDesk, sources: [ShippedSearch.Source], anew: Bool = false) {
        reader?.cancel()
        let span = span
        reader = Task { [weak self] in
            for await next in desk.read(span, sources: sources, anew: anew) {
                guard let self, !Task.isCancelled else { return }
                await take(next)
            }
            guard let self, !Task.isCancelled else { return }
            refresher.endRefreshing()
            reader = nil
        }
    }

    /// Shows a made-up page, or has it written by nobody at the pace a model writes.
    private func stageDemo(_ state: JournalDemo.State) {
        guard state == .writing else {
            refresher.endRefreshing()
            return show(JournalDemo.reading(state))
        }
        follow(JournalDemo.desk(), sources: [])
    }

    /// Lays a reading out, and draws its land, away from the interface's thread. A model hands over a word at a time,
    /// and a page is drawn no more often than an eye can tell: what comes between is let go of.
    private func take(_ next: JournalReading) async {
        let open = openChapters, device = Self.device
        let page = stage.holds(next) ? nil : next.page
        let (board, land) = await Task.detached(priority: .userInitiated) {
            (JournalBoard(next, open: open, device: device), page.map(JournalLake.init))
        }.value
        guard !Task.isCancelled, next.span == span else { return }
        show(next, board, land)
        try? await Task.sleep(for: .milliseconds(40))
    }

    private static var device: String {
        UIDevice.current.userInterfaceIdiom == .pad ? NeuralGistDeviceWords.thisIPad : NeuralGistDeviceWords.thisIPhone
    }

    private func show(_ next: JournalReading) {
        show(next, JournalBoard(next, open: openChapters, device: Self.device))
    }

    private func show(_ next: JournalReading, _ board: JournalBoard, _ land: JournalLake? = nil) {
        let was = reading
        reading = next
        stage.show(next, drawn: land)
        if let was, was.span == next.span, was.telling != next.telling, next.phase == .writing { stage.stroke() }
        guard board != self.board else { return }
        self.board = board
        let moves = isShown && view.window != nil && !scroll.isTracking && !scroll.isDecelerating && !UIAccessibility.isReduceMotionEnabled
        story.show(board)
        lay(board.blocks, moves: moves)
        rewrite.isHidden = !board.canRewrite
        navigationItem.rightBarButtonItems?.first?.isEnabled = board.canShare
        if moves {
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.view.layoutIfNeeded()
            }
        }
        if was?.phase == .writing, next.phase == .written, let words = next.telling?.headline {
            UIAccessibility.post(notification: .announcement, argument: words)
        }
        if next.phase != .gathering { refresher.endRefreshing() }
    }

    private func lay(_ next: [JournalBoard.Block], moves: Bool) {
        let ids = Set(next.map(\.id))
        for (id, view) in views where !ids.contains(id) {
            view.removeFromSuperview()
            views[id] = nil
        }
        var arrived: [UIView] = []
        for (index, block) in next.enumerated() {
            let view = views[block.id] ?? make(block)
            view.show(block)
            if views[block.id] == nil {
                views[block.id] = view
                blocks.insertArrangedSubview(view, at: index)
                arrived.append(view)
            } else if blocks.arrangedSubviews.indices.contains(index), blocks.arrangedSubviews[index] !== view {
                blocks.insertArrangedSubview(view, at: index)
            }
        }
        if moves, !arrived.isEmpty { enter(arrived) }
    }

    /// Brings new blocks in together, over one layout of the page however many they are.
    private func enter(_ arrived: [UIView]) {
        UIView.performWithoutAnimation { self.view.layoutIfNeeded() }
        for view in arrived {
            view.alpha = 0
            view.transform = CGAffineTransform(translationX: 0, y: 14)
        }
        UIView.animate(withDuration: 0.55, delay: 0.05, usingSpringWithDamping: 0.9, initialSpringVelocity: 0, options: .allowUserInteraction) {
            for view in arrived {
                view.alpha = 1
                view.transform = .identity
            }
        }
    }

    private func make(_ block: JournalBoard.Block) -> any JournalBlockView {
        switch block {
        case .names:
            let view = JournalNamesView()
            view.onPick = { [weak self] in self?.reveal($0) }
            return view
        case .notice:
            let view = JournalNoticeView()
            view.onAct = { [weak self] in self?.act($0) }
            return view
        case .figures: return JournalFiguresView()
        case .days:
            let view = JournalDaysView()
            view.onOpen = { [weak self] span in self?.turn(to: span, towards: 1) }
            return view
        case .projects:
            let view = JournalProjectsView()
            view.onOpen = { [weak self] in self?.openProject($0) }
            view.onMore = { [weak self] in self?.toggleChapter($0) }
            return view
        case .waiting, .chapter, .talks:
            let view = JournalChapterView()
            view.isRowOpen = { [weak self] in self?.openRows.contains($0) == true }
            view.onOpen = { [weak self] in self?.openChat($0) }
            view.onToggle = { [weak self] in self?.toggle($0) }
            view.onMore = { [weak self] in self?.toggleChapter($0) }
            return view
        case .foot: return JournalFootView()
        case .awaited: return JournalAwaitedView()
        }
    }
}

extension JournalViewController {
    private func turned() {
        Theme.Haptics.selection()
        turn(to: span.turned(), towards: 0)
    }

    /// Goes to another page: the words leave the way they are pushed, and the land under the sky
    /// becomes the other day's.
    private func turn(to next: JournalSpan, towards step: Int) {
        guard next != span, next.isWithinReach() else { return }
        if step != 0 { Theme.Haptics.selection() }
        reader?.cancel()
        span = next
        openChapters = []
        openRows = []
        picker.selectedSegmentIndex = next.isWeek ? 1 : 0
        let parts = [story, blocks, rewrite]
        let still = UIAccessibility.isReduceMotionEnabled
        let push = CGFloat(step) * (view.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 28 : -28)
        UIView.animate(withDuration: still ? 0.1 : 0.16, delay: 0, options: .curveEaseIn) {
            for part in parts {
                part.alpha = 0
                if !still { part.transform = CGAffineTransform(translationX: push, y: 0) }
            }
        } completion: { [weak self] _ in
            guard let self, span == next else { return }
            blocks.arrangedSubviews.forEach { $0.removeFromSuperview() }
            views = [:]
            board = nil
            show(demo.map { _ in JournalDemo.reading(next.isWeek ? .week : .written) } ?? desk.held(next) ?? JournalReading(span: next, phase: .gathering))
            for part in parts where !still { part.transform = CGAffineTransform(translationX: -push, y: 0) }
            UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.92, initialSpringVelocity: 0, options: .allowUserInteraction) {
                for part in parts {
                    part.alpha = 1
                    part.transform = .identity
                }
            }
            if demo == nil { read() }
        }
        if scroll.contentOffset.y > stage.bounds.height { scroll.setContentOffset(.zero, animated: true) }
    }

    private func pickDay(from source: UIView) {
        let calendar = JournalCalendarViewController(span: span)
        calendar.onPick = { [weak self] day in
            guard let self else { return }
            let next: JournalSpan = span.isWeek ? .week(of: day) : .day(day)
            turn(to: next, towards: next.first < span.first ? -1 : 1)
        }
        calendar.modalPresentationStyle = .popover
        calendar.popoverPresentationController?.sourceView = source
        calendar.popoverPresentationController?.sourceRect = source.bounds
        calendar.popoverPresentationController?.delegate = calendar
        present(calendar, animated: true)
    }

    private func toggle(_ row: JournalBoard.Row) {
        Theme.Haptics.selection()
        if openRows.remove(row.id) == nil { openRows.insert(row.id) }
        redraw()
    }

    private func toggleChapter(_ id: String) {
        Theme.Haptics.selection()
        if openChapters.remove(id) == nil { openChapters.insert(id) }
        redraw()
    }

    /// A project out of the card of the small ones becomes a chapter over it, and comes to where
    /// it is read.
    private func openProject(_ id: String) {
        toggleChapter(id)
        view.layoutIfNeeded()
        guard let chapter = views["chapter/" + id] else { return }
        scroll(to: chapter)
        UIAccessibility.post(notification: .layoutChanged, argument: chapter)
    }

    private func scroll(to part: UIView) {
        let place = part.convert(part.bounds, to: scroll)
        let most = max(scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height, 0)
        let next = min(max(place.minY - view.safeAreaInsets.top - Theme.Spacing.xl, 0), most)
        scroll.setContentOffset(CGPoint(x: 0, y: next), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func redraw() {
        guard let reading else { return }
        board = nil
        show(reading)
    }

    /// Goes to the first chat a name is about.
    private func reveal(_ name: String) {
        let words = name.lowercased()
        let rows = blocks.arrangedSubviews.compactMap { $0 as? JournalChapterView }.flatMap(\.rows)
        let found = rows.first { $0.row?.title.lowercased().contains(words) == true }
            ?? rows.first { $0.row?.words.text.lowercased().contains(words) == true }
        guard let found else { return Theme.Haptics.tap() }
        Theme.Haptics.selection()
        scroll(to: found)
        found.beckon()
    }

    private func writeAgain() {
        Theme.Haptics.tap()
        read(anew: true)
        scroll.setContentOffset(.zero, animated: true)
    }

    private func act(_ act: JournalBoard.Notice.Act) {
        Theme.Haptics.tap()
        switch act {
        case .retry: read(anew: false)
        case .openSettings:
            if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        case .turn(let there): turn(to: there, towards: -1)
        case .addServer: PendingRoute.deliver(URL(string: "tailscode://settings/connections")!)
        }
    }

    private func openChat(_ row: JournalBoard.Row) {
        guard demo == nil else { return Theme.Haptics.tap() }
        let held = SessionListCache.live ?? SessionListCache.load()
        guard let entry = held.first(where: { $0.profileID == row.profileID && $0.session.id == row.sessionID }),
            let profile = ConnectionController.shared.machine(row.profileID),
            let backend = ConnectionController.shared.makeBackend(for: profile)
        else {
            if let url = SceneRouting.sessionURL(row.sessionID) { PendingRoute.deliver(url) }
            return
        }
        Theme.Haptics.selection()
        SessionSeenStore.markSeen(entry.session.id)
        let model =
            SessionActivity.shared.retainedViewModel(for: entry.session.id, contextID: entry.profileID)
            ?? ChatViewModel(
                backend: backend, session: entry.session, contextID: entry.profileID, serverName: entry.profileName)
        showConversation(ChatViewController(viewModel: model))
    }

    private func share() {
        guard let reading else { return }
        let sheet = UIActivityViewController(activityItems: [JournalWords.plain(reading)], applicationActivities: nil)
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItems?.first
        present(sheet, animated: true)
    }

    /// The model may write after it might not: a page that was left without its words goes on.
    @objc private nonisolated func writerChanged() {
        DispatchQueue.main.async { [weak self] in
            guard let self, isShown, demo == nil, case .plain = reading?.phase, desk.silence == nil else { return }
            read()
        }
    }

    @objc private func cameBack() {
        guard isShown, demo == nil, needsReading else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, isShown, reader == nil else { return }
            renew()
            read()
        }
    }

    @objc private func wentAway() {
        reader?.cancel()
        reader = nil
    }
}

extension JournalViewController: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        stage.follow(offset: scrollView.contentOffset.y)
        dressBar()
    }
}

/// A calendar over the page, for a day further back than a step or two.
final class JournalCalendarViewController: UIViewController, UICalendarSelectionSingleDateDelegate, UIPopoverPresentationControllerDelegate {
    var onPick: ((ChatDay) -> Void)?
    private let span: JournalSpan

    init(span: JournalSpan) {
        self.span = span
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = CGSize(width: 340, height: 380)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        let calendar = UICalendarView()
        calendar.calendar = .journal
        calendar.locale = .current
        let today = Date()
        let first = Calendar.journal.date(byAdding: .day, value: -JournalSpan.reach, to: today) ?? today
        calendar.availableDateRange = DateInterval(start: first, end: today)
        let choice = UICalendarSelectionSingleDate(delegate: self)
        let day = span.first
        choice.selectedDate = DateComponents(calendar: .journal, year: day.year, month: day.month, day: day.day)
        calendar.selectionBehavior = choice
        calendar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(calendar)
        NSLayoutConstraint.activate([
            calendar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            calendar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 8),
            calendar.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -8),
        ])
    }

    func dateSelection(_ selection: UICalendarSelectionSingleDate, didSelectDate dateComponents: DateComponents?) {
        guard let year = dateComponents?.year, let month = dateComponents?.month, let day = dateComponents?.day else { return }
        dismiss(animated: true) { [onPick] in onPick?(ChatDay(year: year, month: month, day: day)) }
    }

    func adaptivePresentationStyle(
        for controller: UIPresentationController, traitCollection: UITraitCollection
    ) -> UIModalPresentationStyle { .none }
}

#if DEBUG
    extension JournalViewController {
        func tourSun(to share: Double) { stage.tourSun(to: share) }
        func tourScroll(to offset: Double) { scroll.setContentOffset(CGPoint(x: 0, y: offset), animated: false) }
    }
#endif
