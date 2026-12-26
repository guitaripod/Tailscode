import TailscodeCore
import UIKit

extension ModelPickerViewController {
    func row(for id: String) -> ModelChooserRow? { rowsByID[id] }

    /// One list configuration lays out every section the same way, so a footer asked for once — the
    /// sentence under the last group that explains the grouping — is asked for under all of them,
    /// and a section that answers with nothing takes the collection view down with it. The layout is
    /// built a section at a time instead: a heading where a section has one, the footer only at the
    /// end, and the data source then always has a view to hand back.
    private func listSection(
        at index: Int, environment: NSCollectionLayoutEnvironment
    ) -> NSCollectionLayoutSection {
        var config = UICollectionLayoutListConfiguration.themed(.insetGrouped)
        config.headerMode = sectionTitle(at: index).isEmpty ? .none : .supplementary
        config.footerMode = index == sectionIDs.count - 1 ? .supplementary : .none
        config.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            self?.pinActions(at: indexPath)
        }
        config.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            self?.partyActions(at: indexPath)
        }
        let section = NSCollectionLayoutSection.list(using: config, layoutEnvironment: environment)
        section.contentInsets.top = 0
        section.contentInsets.bottom = index == sectionIDs.count - 1 ? Theme.Spacing.l : Self.sectionGap
        return section
    }

    private func sectionTitle(at index: Int) -> String {
        guard sectionIDs.indices.contains(index) else { return "" }
        let id = sectionIDs[index]
        if id == Self.mastersSectionID { return MasterWords.mastersSection }
        return chooser.sections.first { $0.id == id }?.title ?? ""
    }

    /// What stands between one group and the heading of the next.
    private static let sectionGap: CGFloat = 6

    /// The room over and under a row's words: a row is as tall as its star needs to be pressed.
    private static let rowMargin: CGFloat = 4

    /// A heading close over its own rows, still tall enough to be pressed where it folds.
    private static func snug(_ content: inout UIListContentConfiguration) {
        content.directionalLayoutMargins.top = 8
        content.directionalLayoutMargins.bottom = 6
    }

    func configureCollectionView() {
        let layout = UICollectionViewCompositionalLayout { [weak self] index, environment in
            let section =
                self?.listSection(at: index, environment: environment)
                ?? .list(
                    using: UICollectionLayoutListConfiguration.themed(.insetGrouped),
                    layoutEnvironment: environment)
            if environment.traitCollection.horizontalSizeClass == .regular {
                section.contentInsetsReference = .readableContent
            }
            return section
        }
        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .onDrag
        view.addSubview(collectionView)

        let cell = UICollectionView.CellRegistration<SurfaceListCell, String> {
            [weak self] cell, _, id in
            guard let self else { return }
            if id == Self.masterNoteID {
                var content = UIListContentConfiguration.cell()
                content.text = self.expertNote
                content.textProperties.font = Theme.Ramp.font(.panelFootnote)
                content.textProperties.color = Theme.Color.secondaryLabel
                content.textProperties.numberOfLines = 0
                content.image = UIImage(systemName: "arrow.turn.down.right")
                content.imageProperties.tintColor = Theme.Color.accent
                cell.contentConfiguration = content
                cell.accessories = []
                cell.indentationLevel = 0
                return
            }
            if let master = self.master(for: id) {
                var content = cell.defaultContentConfiguration()
                content.text = master.master.name
                content.textProperties.font = Theme.Ramp.font(.rowTitle)
                content.secondaryText = MasterWords.chooserDetail(master.machine)
                content.secondaryTextProperties.color = Theme.Color.secondaryLabel
                content.image = MasterStyle.mark(master, side: 26, traits: cell.traitCollection)
                content.imageToTextPadding = Theme.Spacing.m
                content.directionalLayoutMargins.top = Self.rowMargin
                content.directionalLayoutMargins.bottom = Self.rowMargin
                cell.contentConfiguration = content
                cell.indentationLevel = 0
                cell.accessories = [.disclosureIndicator()]
                cell.accessibilityLabel = "\(master.master.name), \(MasterWords.chooserDetail(master.machine))"
                return
            }
            guard let row = self.row(for: id) else { return }
            var content = cell.defaultContentConfiguration()
            content.attributedText = Self.title(row)
            content.textProperties.font = Theme.Ramp.font(row.isSelected ? .rowTitleStrong : .rowTitle)
            content.image = Self.face(row)
            content.imageProperties.tintColor = row.mark.map { Theme.Color.brandMark($0.mark) }
            content.imageProperties.reservedLayoutSize = CGSize(width: Self.faceSide, height: Self.faceSide)
            content.imageToTextPadding = Theme.Spacing.m
            content.secondaryAttributedText = Self.subtitle(
                row, shown: self.chooser.machine, figures: self.chooser.figures(for: row))
            content.secondaryTextProperties.numberOfLines = 0
            content.textProperties.numberOfLines = 0
            content.textToSecondaryTextVerticalPadding = 1
            content.directionalLayoutMargins.top = Self.rowMargin
            content.directionalLayoutMargins.bottom = Self.rowMargin
            if row.wall != nil, !row.isSelected {
                content.textProperties.color = Theme.Color.tertiaryLabel
            }
            cell.accessibilityLabel = Self.spoken(row, figures: self.chooser.figures(for: row))
            cell.contentConfiguration = content
            cell.indentationLevel = row.isNested ? 1 : 0
            cell.accessories = [
                self.marks(row, room: self.view.bounds.width * 0.42)
            ]
        }

        let header = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] view, _, indexPath in
            guard let self, let id = self.dataSource.sectionIdentifier(for: indexPath.section) else { return }
            if id == Self.mastersSectionID {
                var content = UIListContentConfiguration.header()
                content.text = MasterWords.mastersSection.uppercased()
                content.textProperties.font = Theme.Ramp.font(.sectionLabel)
                Self.snug(&content)
                view.contentConfiguration = content
                view.gestureRecognizers?.forEach(view.removeGestureRecognizer)
                view.accessibilityTraits = .header
                return
            }
            guard let section = self.chooser.sections.first(where: { $0.id == id }) else { return }
            self.configureHeader(view, section: section)
        }

        let footer = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionFooter
        ) { [weak self] view, _, _ in
            var content = UIListContentConfiguration.footer()
            content.text = self?.footerText()
            view.contentConfiguration = content
        }

        dataSource = UICollectionViewDiffableDataSource(collectionView: collectionView) {
            collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: cell, for: indexPath, item: id)
        }
        dataSource.supplementaryViewProvider = { collectionView, kind, indexPath in
            guard kind == UICollectionView.elementKindSectionHeader else {
                return collectionView.dequeueConfiguredReusableSupplementary(
                    using: footer, for: indexPath)
            }
            return collectionView.dequeueConfiguredReusableSupplementary(using: header, for: indexPath)
        }
    }

    /// A heading's face: the chevron says whether it is open. A supplementary view is not an item,
    /// so a diffable snapshot never reconfigures it — a fold that changed the rows under a heading
    /// left the chevron pointing the old way until the heading scrolled off and back. The face is
    /// therefore written from one place, and a fold rewrites every heading on screen through it.
    private func configureHeader(_ view: UICollectionViewListCell, section: ModelChooserSection) {
            var content = UIListContentConfiguration.header()
            content.text = section.title.isEmpty ? nil : section.title.uppercased()
            content.textProperties.font = Theme.Ramp.font(.sectionLabel)
            let isLook = section.id == ModelChooser.lookID
            content.secondaryText =
                section.title.isEmpty ? nil : isLook ? Localized.text("From OpenRouter") : section.detail
            content.secondaryTextProperties.font = Theme.Ramp.font(.rowMeta)
            content.prefersSideBySideTextAndSecondaryText = true
            content.secondaryTextProperties.color = Theme.Color.secondaryLabel
            let fold =
                section.canCollapse && !isLook
                ? UIImage(
                    systemName: section.isCollapsed ? "chevron.right" : "chevron.down",
                    withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold))
                : nil
            let mark = section.title.isEmpty ? nil : section.mark
            if let mark {
                content.image = BrandMarkImage.image(mark, side: Self.headingMarkSide)
                content.imageProperties.tintColor = Theme.Color.brandMark(mark.mark)
                content.imageToTextPadding = Theme.Spacing.s
            }
            Self.snug(&content)
            view.contentConfiguration = content
            view.gestureRecognizers?.forEach(view.removeGestureRecognizer)
            guard !isLook else { return configureLookHeader(view) }
            view.accessories = fold.map { [Self.foldAccessory($0)] } ?? []
            view.accessibilityTraits = section.canCollapse ? .button : []
            view.accessibilityHint =
                section.canCollapse
                ? String(localized: "Opens or folds this family") : nil
            view.accessibilityValue =
                section.canCollapse
                ? (section.isCollapsed ? String(localized: "Folded") : String(localized: "Open")) : nil
            guard section.canCollapse else { return }
            view.addGestureRecognizer(
                SectionTapRecognizer(section: section.id) { [weak self] id in
                    guard let self, self.chooser.toggleSection(id) else { return }
                    Theme.Haptics.selection()
                    self.applySnapshot(keepingScroll: true)
                })
    }

    private static let headingMarkSide: CGFloat = 15

    /// The heading of the week's suggestion ends in a cross and not a chevron: folding it is saying no
    /// to it, and a press on the words beside the cross does nothing.
    private func configureLookHeader(_ view: UICollectionViewListCell) {
        let skip = SlopButton(type: .system)
        skip.setImage(
            UIImage(
                systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)),
            for: .normal)
        skip.tintColor = Theme.Color.secondaryLabel
        skip.accessibilityLabel = String(localized: "Don't suggest it")
        skip.addAction(UIAction { [weak self] _ in self?.skipSuggestion() }, for: .touchUpInside)
        view.accessories = [
            .customView(
                configuration: .init(
                    customView: skip, placement: .trailing(displayed: .always), reservedLayoutWidth: .custom(12)))
        ]
        view.accessibilityTraits = .header
        view.accessibilityHint = nil
        view.accessibilityValue = nil
    }

    /// The chevron of a heading, at its end after the count, so the marks and the words of every
    /// heading stand on one edge whether it folds or not.
    private static func foldAccessory(_ image: UIImage) -> UICellAccessory {
        let view = UIImageView(image: image)
        view.tintColor = Theme.Color.secondaryLabel
        view.contentMode = .center
        return .customView(
            configuration: .init(
                customView: view, placement: .trailing(displayed: .always),
                reservedLayoutWidth: .custom(12)))
    }

    func refreshVisibleHeaders() {
        for indexPath in collectionView.indexPathsForVisibleSupplementaryElements(
            ofKind: UICollectionView.elementKindSectionHeader)
        {
            guard
                let view = collectionView.supplementaryView(
                    forElementKind: UICollectionView.elementKindSectionHeader, at: indexPath)
                    as? UICollectionViewListCell,
                let id = dataSource.sectionIdentifier(for: indexPath.section),
                let section = chooser.sections.first(where: { $0.id == id })
            else { continue }
            configureHeader(view, section: section)
        }
    }

    /// The name, with the letters the query landed on weighted inside it — the row says why the
    /// ranking put it here.
    static func title(_ row: ModelChooserRow) -> NSAttributedString {
        let text = NSMutableAttributedString(string: row.title)
        guard !row.highlight.isEmpty else { return text }
        let characters = Array(row.title)
        for offset in row.highlight where offset < characters.count {
            let start = String(characters[0..<offset]).utf16.count
            let length = String(characters[offset]).utf16.count
            text.addAttributes(
                [
                    .foregroundColor: Theme.Color.accent,
                    .font: Theme.Ramp.font(.rowTitleStrong),
                ], range: NSRange(location: start, length: length))
        }
        return text
    }

    static let faceSide: CGFloat = 18

    /// The row's face: its maker's own mark, or its door's on a line under a model; without one
    /// the family's dot, who answers, exactly as the pill and the quick menu wear it, and a hollow
    /// circle where nobody has been chosen yet.
    static func face(_ row: ModelChooserRow) -> UIImage {
        if let mark = row.mark { return BrandMarkImage.image(mark, side: faceSide) }
        if let chip = row.chip { return EffortMeterView.dotImage(Theme.Color.modelIdentity(chip)) }
        return UIImage(
            systemName: "circle",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 8, weight: .semibold))?
            .withTintColor(Theme.Color.tertiaryLabel, renderingMode: .alwaysOriginal)
            ?? UIImage()
    }

    /// One line under the name, said the same way on every row: what settles which model it is,
    /// where it runs when that is news, and what a pick would do to the level when it would move it.
    static func subtitle(
        _ row: ModelChooserRow, shown: String, figures: ModelRowFigures? = nil
    ) -> NSAttributedString? {
        let font = Theme.Ramp.font(.rowDetail)
        let text = NSMutableAttributedString()
        func add(_ part: String, _ color: UIColor) {
            if text.length > 0 {
                text.append(
                    NSAttributedString(
                        string: " · ",
                        attributes: [.font: font, .foregroundColor: Theme.Color.tertiaryLabel]))
            }
            text.append(NSAttributedString(string: part, attributes: [.font: font, .foregroundColor: color]))
        }
        if row.isNew {
            text.append(
                NSAttributedString(
                    string: Localized.text("New").uppercased(),
                    attributes: [
                        .font: UIFont.systemFont(ofSize: font.pointSize * 0.85, weight: .heavy),
                        .foregroundColor: Theme.Color.accent, .kern: 0.6,
                    ]))
        } else if let pulse = row.pulse {
            text.append(
                NSAttributedString(
                    string: pulse.word.uppercased(),
                    attributes: [
                        .font: UIFont.monospacedDigitSystemFont(ofSize: font.pointSize * 0.85, weight: .heavy),
                        .foregroundColor: Theme.Color.info, .kern: 0.4,
                    ]))
        }
        if let wall = row.wall { add(QuotaSurface.rowNote(wall), Theme.Color.danger) }
        if !row.detail.isEmpty {
            add(Self.unbroken(figures?.trimming(row.detail) ?? row.detail), Theme.Color.secondaryLabel)
        }
        if let place = row.place, row.profileID != shown || !row.isElsewhere {
            add(place, Theme.Color.info)
        }
        if let hint = row.reading?.hint { add(hint.replacingOccurrences(of: " ", with: "\u{00A0}"), Theme.Color.label) }
        return text.length > 0 ? text : nil
    }

    /// A detail that wraps between its facts and not inside a model's id, which reads as another id
    /// once it is cut at a hyphen.
    private static func unbroken(_ detail: String) -> String {
        detail.replacingOccurrences(of: "  ·  ", with: " · ")
            .replacingOccurrences(of: " +", with: "\u{00A0}+")
            .replacingOccurrences(of: "-", with: "\u{2060}-\u{2060}")
    }

    /// Under the last group: what the catalog amounts to, and — only when a row has other
    /// providers to open — the one sentence about the chevron.
    private func footerText() -> String? {
        if let reading = chooser.serverReading { return reading }
        if chooser.isNarrowed { return chooser.summary }
        guard chooser.canExpandAny else { return chooser.catalogSummary }
        return chooser.catalogSummary + "\n"
            + String(localized: "The chevron opens the other providers that run it.")
    }

    /// The whole row in words. A narrow screen has room for two marks and drops the rest, which is
    /// the right trade for the eye and the wrong one for a reader who cannot see the row at all —
    /// so everything the row knows is spoken whether or not it fitted.
    private static func spoken(_ row: ModelChooserRow, figures: ModelRowFigures?) -> String {
        var parts = [row.title]
        if row.isNew { parts.append(Localized.text("Newer than models you use")) }
        if let pulse = row.pulse { parts.append(pulse.spoken) }
        if !row.detail.isEmpty { parts.append(figures?.trimming(row.detail) ?? row.detail) }
        if let wall = row.wall { parts.append(QuotaSurface.bannerBody(wall)) }
        if let figures { parts.append(figures.spoken) }
        parts += row.facts.map(\.label)
        if let word = row.reading?.word { parts.append(word) }
        if let hint = row.reading?.hint { parts.append(hint) }
        if row.pinning.isPinned { parts.append(String(localized: "Pinned")) }
        if row.isSelected { parts.append(String(localized: "Currently chosen")) }
        return parts.joined(separator: ". ")
    }

    /// The pin: one decision about the pair a row would run — the model at the level it would be
    /// worked at — muted until it is made. A swipe, the menu and this star are the same action,
    /// and every listing of the same model wears the same state.
    func star(_ row: ModelChooserRow) -> UIView? {
        guard !row.isAuto, !row.isLiteral, row.pinning.preset != nil else { return nil }
        let pinned = row.pinning.isPinned
        let button = SlopButton(type: .system)
        button.setImage(
            UIImage(
                systemName: pinned ? "star.fill" : "star",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 14, weight: .medium)),
            for: .normal)
        button.tintColor = pinned ? Theme.Color.accent : Theme.Color.tertiaryLabel
        button.frame = CGRect(x: 0, y: 0, width: 34, height: RowMarksView.height)
        button.accessibilityLabel =
            pinned ? String(localized: "Unpin") : String(localized: "Pin pair")
        button.addAction(UIAction { [weak self] _ in self?.togglePin(row) }, for: .touchUpInside)
        return button
    }

    private func pinActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let id = dataSource.itemIdentifier(for: indexPath), let row = row(for: id),
            row.pinning.preset != nil
        else { return nil }
        let pinned = row.pinning.isPinned
        let action = UIContextualAction(
            style: .normal,
            title: pinned ? String(localized: "Unpin") : String(localized: "Pin pair")
        ) { [weak self] _, _, done in
            self?.togglePin(row)
            done(true)
        }
        action.backgroundColor = Theme.Color.accent
        action.image = UIImage(systemName: pinned ? "star.slash" : "star.fill")
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func partyActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard context != .party, let id = dataSource.itemIdentifier(for: indexPath),
            let row = row(for: id), row.pinning.preset != nil
        else { return nil }
        let action = UIContextualAction(
            style: .normal, title: String(localized: "Add to party")
        ) { [weak self] _, _, done in
            self?.addToParty(row)
            done(true)
        }
        action.backgroundColor = Theme.Color.info
        action.image = UIImage(systemName: "plus.circle.fill")
        return UISwipeActionsConfiguration(actions: [action])
    }

    /// The model at the level a pick of this row would run at, into the first hollow slot; with
    /// six held, a short list asks which one makes room.
    func addToParty(_ row: ModelChooserRow) {
        guard let preset = row.pinning.preset else { return }
        PartyAdding.add(
            preset, home: row.profileID,
            cards: { [weak self] in
                guard let self else { return [] }
                return PartyReading.cards(
                    slots: ModelParty.slots(), sources: self.chooser.sources,
                    model: self.chooser.selected, effort: self.dial?.effort,
                    agentOptions: self.dial?.agentOptions ?? [])
            }, from: self,
            say: { [weak self] message in
                guard let self else { return }
                ToastView(message: message).flash(
                    in: self.view, above: self.view.safeAreaLayoutGuide.bottomAnchor, duration: 1.8)
            })
    }

    func togglePin(_ row: ModelChooserRow) {
        guard let preset = row.pinning.preset else { return }
        let pinned = chooser.togglePin(row: row)
        Theme.Haptics.success()
        applySnapshot(keepingScroll: true)
        let said = ModelPresetCycle.said(preset, modelName: row.title)
        ToastView(
            message: pinned ? String(localized: "Pinned: \(said)") : String(localized: "Unpinned: \(said)")
        ).flash(in: view, above: view.safeAreaLayoutGuide.bottomAnchor, duration: 1.8)
    }

    func peekReading(for row: ModelChooserRow) -> ModelPeekReading? {
        guard !row.isAuto, let selection = row.selection,
            let candidate = row.candidate ?? chooser.candidates.first(where: { $0.carries(selection) })
        else { return nil }
        return ModelPeekReading.of(
            candidate, selected: chooser.selected, effort: dial?.effort,
            agentOptions: dial?.agentOptions ?? [],
            agent: chooser.sources.first { $0.profileID == candidate.profileID }?.backend,
            contextTokens: dial?.contextTokens, quotas: order.quotas, intel: chooser.intelCard(for: row))
    }
}
