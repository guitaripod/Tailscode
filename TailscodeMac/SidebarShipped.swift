import AppKit
import CodingAgentKit
import CodingAgentKitApple
import TailscodeCore

extension SidebarViewController {
    /// What shipped that says the words, asked beside the every-conversation search and shown
    /// above it. The ledgers are held on this Mac, so these rows are there before the first server
    /// has answered the search under them; the person's own model, or Apple Intelligence on this
    /// Mac, then puts the commit they mean first. Words already read while they were typed are not
    /// read again.
    func runShippedSearch(_ query: String) {
        shippedPeek.hide()
        shippedLive.submit(query)
    }

    /// The words in the filter changed: the card under the box follows them, unless the calendar
    /// or the archive is what the list is showing.
    func followShipped(_ text: String) {
        guard calendarFocus == nil, !showingArchive, searchBoard == nil, !searchRunning else {
            shippedLive.stop()
            return
        }
        shippedLive.type(text)
    }

    func makeShippedLive() -> ShippedLive {
        ShippedLive(
            sources: { await MainActor.run { ShippedSearch.Source.fleet() } },
            places: {
                await MainActor.run {
                    YourModelSurvey.places(
                        profiles: ServerDirectory.shared.profiles,
                        painting: ImageGenDoor.current().endpoint, thisDevice: true)
                }
            },
            deliver: { [weak self] face in
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.showShippedFace(face) } }
            })
    }

    func wireShippedPeek() {
        shippedPeek.onOpen = { [weak self] profileID, sessionID in
            self?.openSearchResult(profileID: profileID, sessionID: sessionID)
        }
        shippedPeek.onMore = { [weak self] in self?.runTranscriptSearch() }
        shippedPeek.onOffer = { [weak self] yes in
            if yes { self?.shippedLive.accept() } else { self?.shippedLive.decline() }
        }
        shippedPeek.onInvite = { [weak self] yes in self?.answerShippedInvite(yes) }
    }

    /// A face from the search box's Shipped section: drawn in the results when words were
    /// submitted, and in the card under the box while they are typed.
    func showShippedFace(_ face: ShippedLive.Face) {
        guard shippedLive.isCurrent(face) else { return }
        let was = shippedPeek.isShown
        defer { if was != shippedPeek.isShown, visible.isEmpty { render() } }
        if searchRunning || searchBoard != nil {
            shippedPeek.hide()
            guard face.board != nil else { return }
            shippedBoard = face.board
            shippedReading = face.reading
            shippedOffer = face.offer
            shippedInvites = face.invites
            redrawSearch()
            return
        }
        shippedPeek.show(face, namesServer: Set(entries.map(\.profileID)).count > 1)
    }

    private func redrawSearch() {
        renderSearchRows()
    }

    /// The Shipped section's rows, leading the results. None while nothing is known, where no
    /// server can say what shipped, and where nothing matched: the search under it is the one
    /// that owes an answer about absence.
    func shippedRows() -> [SidebarRow] {
        guard let board = shippedBoard, board.answers, !board.rows.isEmpty else { return [] }
        let shown = Array(board.rows.prefix(ShippedSearch.rowLimit))
        var next: [SidebarRow] = [
            .shippedHeader(
                ShippedWords.header(count: shown.count, total: board.total, closest: board.closest),
                shippedNote(board))
        ]
        if let offer = shippedOffer {
            next.append(.shippedOffer(ShippedWords.offer(offer)))
        } else if shippedInvites {
            next.append(.shippedInvite)
        }
        let namesServer = Set(entries.map(\.profileID)).count > 1
        next.append(contentsOf: shown.map { .shipped($0, namesServer: namesServer) })
        if let caveat = board.caveat { next.append(.shippedNote(caveat)) }
        return next
    }

    private func shippedNote(_ board: ShippedDesk.Board) -> String? {
        if let shippedReading { return ShippedWords.reading(shippedReading) }
        if case .ranked(let writer, let place) = board.ranking {
            return ShippedWords.ranked(by: writer, place: place)
        }
        return nil
    }

    /// Files the offered model as the person's and has it read the results that are already up.
    func acceptShippedOffer() {
        shippedLive.accept()
    }

    func declineShippedOffer() {
        shippedLive.decline()
    }

    /// Yes opens Settings at Your model; not now is remembered and the line goes.
    func answerShippedInvite(_ yes: Bool) {
        if yes {
            onSetUpModel?()
        } else {
            shippedLive.declineInvite()
        }
    }

    func leaveShippedSearch() {
        shippedLive.stop()
        shippedBoard = nil
        shippedOffer = nil
        shippedReading = nil
        shippedInvites = false
    }

    /// One state of the card under the box drawn with nothing real in it
    /// (`--open shipped-peek[:state]`), for a picture and a check.
    func stagePeek(_ state: ShippedDemo.State) {
        let face = ShippedDemo.face(state)
        if searchRunning || searchBoard != nil { leaveTranscriptSearch(render: false) }
        searchField.stringValue = face.query
        filter = face.query
        shippedLive.stop()
        listNeedsRebuild = true
        render()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            MainActor.assumeIsolated {
                self?.shippedPeek.show(face, namesServer: true)
                self?.render()
            }
        }
    }

    /// One state of the section drawn with nothing real in it (`--open shipped[:state]`), for a
    /// picture, a check and a bench.
    func stageShipped(_ state: ShippedDemo.State) {
        let scene = ShippedDemo.scene(state)
        searchField.stringValue = scene.board.query
        filter = scene.board.query
        let entering = !searchRunning && searchBoard == nil
        searchRunning = false
        searchBoard = TranscriptSearch.Board(query: scene.board.query, rows: [], outcomes: [])
        shippedBoard = scene.board
        shippedReading = scene.reading
        shippedOffer = scene.offer
        shippedInvites = state == .invite
        if entering {
            listNeedsRebuild = true
            render()
        } else {
            redrawSearch()
        }
    }
}

#if DEBUG
    extension SidebarViewController {
        /// Types words into the search box a letter at a time, as a hand does, then submits them:
        /// the filter runs on every letter and the search on the last, which is the stretch a
        /// frame watch is asked about.
        func driveFind(_ words: String) {
            Task { [weak self] in
                var typed = ""
                for letter in words {
                    typed.append(letter)
                    self?.searchField.stringValue = typed
                    self?.filterChanged()
                    try? await Task.sleep(for: .milliseconds(70))
                }
                FrameWalk.shared.mark("submitted “\(words)”")
                self?.runTranscriptSearch()
            }
        }

        /// Types words into the search box a letter at a time and stops there, the way a person
        /// filters before deciding whether to press Return: what the card under the box does.
        func driveType(_ words: String) {
            Task { [weak self] in
                var typed = ""
                for letter in words {
                    typed.append(letter)
                    self?.searchField.stringValue = typed
                    self?.filterChanged()
                    try? await Task.sleep(for: .milliseconds(90))
                }
                FrameWalk.shared.mark("typed “\(words)”")
            }
        }

        /// What the section holds right now, in a line a script can read: the words, who ranked
        /// them, the model on offer, and the first rows with the model's sentence.
        var shippedSaid: String {
            guard let board = shippedBoard else { return "SHIPPED nothing" }
            let rows = board.rows.prefix(3).map {
                "[" + $0.commit.short + " " + ShippedWords.label($0.commit.subject, limit: 48)
                    + ($0.why.map { " | " + $0 } ?? "") + "]"
            }
            return "SHIPPED “\(board.query)” rows=\(board.rows.count)/\(board.total) closest=\(board.closest) "
                + "ranking=\(board.ranking) reading=\(shippedReading ?? "-") offer=\(shippedOffer?.label ?? "-") "
                + rows.joined(separator: " ")
        }

        /// Swaps the section between matching's order and the model's a number of times, four a
        /// second: the redraw a ranking causes, repeated often enough to be measured.
        func driveShippedFlip(_ times: Int) {
            Task { [weak self] in
                for round in 0..<max(1, times) {
                    self?.stageShipped(round.isMultiple(of: 2) ? .ranked : .plain)
                    try? await Task.sleep(for: .milliseconds(250))
                }
            }
        }
    }
#endif

/// How far a commit got, as a capsule beside its row's facts.
final class ShippedReachPill: NSView {
    private let label = NSTextField(labelWithString: "")
    private var reach = ShippedReach.pushed

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(label)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 1),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1.5),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(_ reach: ShippedReach) {
        self.reach = reach
        label.stringValue = reach.words
        label.font = MacTheme.Ramp.font(.panelFootnote)
        paint()
    }

    override func layout() {
        super.layout()
        layer?.cornerRadius = bounds.height / 2
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    /// Work that has not left its machine is the one reach that asks to be seen, so it is the one
    /// that is filled; the rest are an outline in the ink of what they say.
    private func paint() {
        let ink: NSColor
        switch reach {
        case .released: ink = MacTheme.Color.accent
        case .pushed, .kept: ink = MacTheme.Color.secondaryLabel
        case .local: ink = MacTheme.Color.warning
        }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderWidth = reach.needsNotice ? 0 : 1
            layer?.borderColor = ink.withAlphaComponent(0.55).cgColor
            layer?.backgroundColor = reach.needsNotice ? ink.withAlphaComponent(0.22).cgColor : nil
        }
        label.textColor = ink
    }
}

/// One commit and the conversation that made it: what changed on up to two lines, then how far
/// it got with when, in which chat and where, and last the model's sentence when it wrote one.
///
/// The lines are placed by frame and the row states its own height, because a result list
/// arrives all at once: eight rows of stacked, wrapping labels were forty milliseconds of
/// constraint solving in the frame they landed in, on a display that draws one every eight.
final class SidebarShippedCell: NSView {
    private static let inset: CGFloat = 4
    private static let edge: CGFloat = 6
    private static let gap: CGFloat = 3

    private let title = NSTextField(wrappingLabelWithString: "")
    private let pill = ShippedReachPill()
    private let detail = NSTextField(labelWithString: "")
    private let why = NSTextField(wrappingLabelWithString: "")
    private var height: NSLayoutConstraint!
    private var placedWidth: CGFloat = 0
    private var pillWords = ""

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        title.maximumNumberOfLines = 2
        why.maximumNumberOfLines = 3
        for label in [title, why] {
            label.isSelectable = false
            label.lineBreakMode = .byWordWrapping
            label.cell?.truncatesLastVisibleLine = true
        }
        detail.textColor = MacTheme.Color.secondaryLabel
        detail.lineBreakMode = .byTruncatingTail
        for view in [title, pill, detail, why] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = true
            view.autoresizingMask = []
            addSubview(view)
        }
        height = heightAnchor.constraint(equalToConstant: 44)
        height.isActive = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// What the row says, for a check: the commit, the facts under it and the model's sentence.
    var said: (title: String, reach: String, detail: String, why: String?) {
        (title.stringValue, pillWords, detail.stringValue, why.isHidden ? nil : why.stringValue)
    }

    /// - Parameter width: how wide the row will be drawn, so its height is right the first time
    ///   the table asks. Zero leaves the measuring to the first layout.
    func configure(with row: ShippedSearch.Row, namesServer: Bool, width: CGFloat = 0) {
        title.stringValue = ShippedWords.label(row.commit.subject)
        title.font = MacTheme.Ramp.font(.rowTitleStrong)
        title.textColor = MacTheme.Color.label
        let reach = ShippedReach(row.commit)
        pillWords = reach.words
        pill.configure(reach)
        detail.font = MacTheme.Ramp.font(.panelFootnote)
        detail.stringValue = ShippedWords.detail(row, namesServer: namesServer)
        why.font = MacTheme.Ramp.font(.panelFootnote)
        why.textColor = MacTheme.Color.mark
        why.stringValue = row.why ?? ""
        why.isHidden = row.why == nil
        toolTip = row.commit.short + "  " + row.commit.subject
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(ShippedWords.spoken(row, namesServer: namesServer))
        placedWidth = 0
        if width > 0 { place(in: width) }
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard bounds.width > 0, abs(bounds.width - placedWidth) > 0.5 else { return }
        let was = height.constant
        place(in: bounds.width)
        guard abs(height.constant - was) > 0.5, let table = enclosingTable else { return }
        let index = table.row(for: self)
        if index >= 0 { table.noteHeightOfRows(withIndexesChanged: IndexSet(integer: index)) }
    }

    private var enclosingTable: NSTableView? {
        var view = superview
        while let next = view {
            if let table = next as? NSTableView { return table }
            view = next.superview
        }
        return nil
    }

    /// Puts every line where it goes for a row this wide and says how tall that makes the row.
    private func place(in width: CGFloat) {
        placedWidth = width
        let inner = max(40, width - Self.inset * 2)
        var y = Self.edge
        let titleHeight = min(Self.measured(title, inner), Self.lineHeight(title) * 2)
        title.frame = NSRect(x: Self.inset, y: y, width: inner, height: titleHeight)
        y += titleHeight + Self.gap
        let pillSize = pill.fittingSize
        let detailHeight = ceil(detail.intrinsicContentSize.height)
        let factsHeight = max(pillSize.height, detailHeight)
        pill.frame = NSRect(
            x: Self.inset, y: y + (factsHeight - pillSize.height) / 2, width: pillSize.width,
            height: pillSize.height)
        detail.frame = NSRect(
            x: Self.inset + pillSize.width + 6, y: y + (factsHeight - detailHeight) / 2,
            width: max(0, inner - pillSize.width - 6), height: detailHeight)
        y += factsHeight
        if !why.isHidden {
            y += Self.gap
            let whyHeight = min(Self.measured(why, inner), Self.lineHeight(why) * 3)
            why.frame = NSRect(x: Self.inset, y: y, width: inner, height: whyHeight)
            y += whyHeight
        }
        y += Self.edge
        if abs(height.constant - y) > 0.5 { height.constant = y }
    }

    private static func measured(_ label: NSTextField, _ width: CGFloat) -> CGFloat {
        ceil(
            label.cell?.cellSize(
                forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)
            ).height ?? 0)
    }

    private static func lineHeight(_ label: NSTextField) -> CGFloat {
        guard let font = label.font else { return 16 }
        return ceil(font.ascender - font.descender + font.leading) + 1
    }
}

/// The heading over what shipped, with who read the rows when the person's model did.
final class SidebarShippedHeaderCell: NSView {
    private let title = NSTextField(labelWithString: "")
    private let note = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        title.textColor = MacTheme.Color.secondaryLabel
        title.translatesAutoresizingMaskIntoConstraints = false
        title.setContentCompressionResistancePriority(.required, for: .horizontal)
        note.translatesAutoresizingMaskIntoConstraints = false
        note.lineBreakMode = .byTruncatingHead
        note.alignment = .right
        note.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(title)
        addSubview(note)
        NSLayoutConstraint.activate([
            title.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
            title.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            title.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            note.leadingAnchor.constraint(greaterThanOrEqualTo: title.trailingAnchor, constant: 8),
            note.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            note.firstBaselineAnchor.constraint(equalTo: title.firstBaselineAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var said: [String] { [title.stringValue] + (note.isHidden ? [] : [note.stringValue]) }

    func configure(title text: String, note said: String?) {
        title.stringValue = text.uppercased()
        title.font = MacTheme.Ramp.font(.sectionLabel)
        note.font = MacTheme.Ramp.font(.panelFootnote)
        note.textColor = MacTheme.Color.mark
        note.stringValue = said ?? ""
        note.isHidden = said == nil
    }
}

/// A model that is already running, offered once, above the rows it would read: the line says
/// which and where, the two presses are yes and not now, and what would be sent is one hover away.
final class SidebarShippedOfferCell: NSView {
    private let line = NSTextField(wrappingLabelWithString: "")
    private let accept = NSButton(title: ShippedWords.offerAction, target: nil, action: nil)
    private let decline = NSButton(title: ShippedWords.offerDismiss, target: nil, action: nil)
    private let ground = NSView()
    private var onAnswer: ((Bool) -> Void)?

    init() {
        super.init(frame: .zero)
        ground.wantsLayer = true
        ground.layer?.cornerRadius = MacTheme.Radius.control
        ground.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ground)
        line.isSelectable = false
        accept.bezelStyle = .rounded
        accept.controlSize = .small
        accept.bezelColor = MacTheme.Color.accent
        accept.tintProminence = .primary
        accept.keyEquivalent = ""
        accept.target = self
        accept.action = #selector(accepted)
        accept.toolTip = ShippedWords.offerHint
        decline.bezelStyle = .inline
        decline.isBordered = false
        decline.controlSize = .small
        decline.contentTintColor = MacTheme.Color.secondaryLabel
        decline.target = self
        decline.action = #selector(declined)
        let buttons = NSStackView(views: [accept, decline])
        buttons.orientation = .horizontal
        buttons.spacing = 10
        let column = NSStackView(views: [line, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            ground.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            ground.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            ground.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            ground.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),
            column.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: 8),
            column.trailingAnchor.constraint(lessThanOrEqualTo: ground.trailingAnchor, constant: -8),
            column.topAnchor.constraint(equalTo: ground.topAnchor, constant: 8),
            column.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -8),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var said: [String] { [String(line.stringValue.dropFirst(2)), accept.title, decline.title] }

    /// - Parameters:
    ///   - action: the yes button's words: a running model is let read, and a person with none is
    ///     asked to set one up.
    func configure(
        text: String, action: String = ShippedWords.offerAction, hint: String = ShippedWords.offerHint,
        onAnswer: ((Bool) -> Void)?
    ) {
        self.onAnswer = onAnswer
        accept.title = action
        accept.toolTip = hint
        line.stringValue = "\u{2726} " + text
        line.font = MacTheme.Ramp.font(.rowTitleStrong)
        line.textColor = MacTheme.Color.label
        accept.font = MacTheme.Ramp.font(.panelFootnote)
        decline.font = MacTheme.Ramp.font(.panelFootnote)
        paint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    private func paint() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ground.layer?.backgroundColor = MacTheme.Color.mark.withAlphaComponent(0.10).cgColor
        }
    }

    /// Presses one of the two buttons, for a check.
    func answer(_ yes: Bool) { (yes ? accept : decline).performClick(nil) }

    @objc private func accepted() { onAnswer?(true) }
    @objc private func declined() { onAnswer?(false) }
}

extension ShippedSearch.Source {
    /// Every server this Mac knows, as Shipped asks them.
    @MainActor
    static func fleet() -> [ShippedSearch.Source] {
        ServerDirectory.shared.profiles.compactMap { profile in
            ServerDirectory.shared.backend(for: profile).map {
                ShippedSearch.Source(
                    profileID: profile.id,
                    name: ServerLabel.display(name: profile.name, backend: profile.backend),
                    backend: $0)
            }
        }
    }
}
