import TailscodeCore
import UIKit

extension VideoForgeViewController {
    func configureStage() {
        player.translatesAutoresizingMaskIntoConstraints = false
        stage.overlay.addSubview(player)
        NSLayoutConstraint.activate([
            player.topAnchor.constraint(equalTo: stage.overlay.topAnchor),
            player.bottomAnchor.constraint(equalTo: stage.overlay.bottomAnchor),
            player.leadingAnchor.constraint(equalTo: stage.overlay.leadingAnchor),
            player.trailingAnchor.constraint(equalTo: stage.overlay.trailingAnchor),
        ])
        player.onSilenced = { [weak self] in
            self?.muted = true
            self?.updateVerbs()
        }
        stage.onOpen = { [weak self] in self?.openStageClip() }
        stage.onRevealed = { [weak self] in self?.player.startOver() }
        column.onRemedy = { [weak self] _ in self?.remedyTapped() }
    }

    func configureDock() {
        promptView.delegate = self
        promptView.accessibilityLabel = ForgeField.prompt.label
        box.onClear = { [weak self] in self?.clearPrompt() }
        box.onHeight = { [weak self] in self?.view.setNeedsLayout() }
        box.enhance.onEnhance = { [weak self] in self?.enhancePressed() }
        promptView.onPictures = { [weak self] providers in self?.intake.take(providers) }
        intake.thumbs.onReady = { [weak self] in self?.updateStartFrom() }

        renderButton.addAction(
            UIAction { [weak self] _ in self?.renderTapped() }, for: .touchUpInside)
        renderButton.addGestureRecognizer(
            UILongPressGestureRecognizer(target: self, action: #selector(renderHeld)))
        enhancement.mode = .video
        enhancement.onStatusChange = { [weak self] status in
            guard let self else { return }
            self.enhanceOverlay?.render(status, original: self.enhancement.latestInput)
        }
        room = StudioRoom(self, stage: stage, verbs: verbs, rack: rack, dock: dock)
        rack.onStand = { [weak self] in self?.rackMoved() }
        rack.marked = { [weak self] in
            self?.stageEntry.flatMap { self?.stripSource.indexPath(for: .clip($0.id)) }
        }
    }

    func configureStripSource() {
        rack.grid.delegate = self
        rack.title(ForgeWords.recentTitle)
        let job = UICollectionView.CellRegistration<ImageJobTileCell, StripItem> {
            [weak self] cell, _, _ in
            guard let self else { return }
            let job = self.board.job
            var step: String?
            if job.samplerSteps > 0 {
                step = "\(min(job.samplerStep, job.samplerSteps))/\(job.samplerSteps)"
            }
            cell.apply(
                sketch: self.sketchImage, step: step, fraction: self.lineFractions().last,
                words: job.subtitle)
        }
        let clip = UICollectionView.CellRegistration<ForgeClipTileCell, StripItem> {
            [weak self] cell, _, item in
            guard let self, case .clip(let id) = item,
                let entry = self.board.history.first(where: { $0.id == id })
            else { return }
            cell.apply(
                entry, fallback: self.runner.endpoint, onStage: self.stageEntry?.id == id,
                gone: self.runner.isMissing(entry))
        }
        let note = UICollectionView.CellRegistration<ImageStripNoteCell, StripItem> {
            [weak self] cell, _, _ in
            guard let self else { return }
            cell.apply(words: self.historyNote ?? "", machine: ForgeWords.recentTitle)
        }
        stripSource = UICollectionViewDiffableDataSource<Int, StripItem>(collectionView: rack.grid) {
            view, indexPath, item in
            switch item {
            case .job: return view.dequeueConfiguredReusableCell(using: job, for: indexPath, item: item)
            case .clip: return view.dequeueConfiguredReusableCell(using: clip, for: indexPath, item: item)
            case .note: return view.dequeueConfiguredReusableCell(using: note, for: indexPath, item: item)
            }
        }
    }

    var historyNote: String? {
        board.sections.first(where: { $0.id == ForgeBoard.historyID })?.rows
            .first(where: { $0.kind == .note })?.title
    }

    /// The line along the stage's edge: one fraction per pass while the graph says which pass it
    /// is in, one fraction for the whole render otherwise, and none until there is a count — never
    /// a line sitting at zero.
    func lineFractions() -> [Double] {
        let job = board.job
        guard job.isBusy else { return [] }
        if let segments = job.passSegments { return segments.map(\.fraction) }
        if let fraction = job.fraction, fraction >= 0.005 { return [fraction] }
        return []
    }
}
