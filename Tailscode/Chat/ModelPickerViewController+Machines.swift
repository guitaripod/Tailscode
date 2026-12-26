import TailscodeCore
import UIKit

extension ModelPickerViewController {
    /// The machine first, as a strip of tabs under the search field, and under the strip the one
    /// sentence a tab that is not this chat's server owes: that a pick there is a new chat. The
    /// strip is a row of capsules that scrolls sideways rather than a segmented control, because
    /// a server's name is a word somebody chose and a segment truncates it to nothing.
    func configureMachines() {
        above.axis = .vertical
        above.backgroundColor = Theme.Color.groupedBackground
        above.spacing = 2
        above.onResize = { [weak self] in self?.fitBand() }
        machineStrip.onPick = { [weak self] index in self?.pickMachine(index) }
        doorStrip.onPick = { [weak self] index in self?.pickDoor(index) }
        machineStrip.onInfo = { [weak self] index in self?.briefMachine(index) }
        doorStrip.onInfo = { [weak self] index in self?.briefDoor(index) }
        consequence.numberOfLines = 0
        consequence.adjustsFontForContentSizeCategory = true
        consequence.isAccessibilityElement = true
        let line = UIView()
        line.addSubview(consequence)
        consequence.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            consequence.topAnchor.constraint(equalTo: line.topAnchor),
            consequence.bottomAnchor.constraint(equalTo: line.bottomAnchor, constant: -Theme.Spacing.xs),
            consequence.leadingAnchor.constraint(equalTo: line.leadingAnchor, constant: Theme.Spacing.l),
            consequence.trailingAnchor.constraint(equalTo: line.trailingAnchor, constant: -Theme.Spacing.l),
        ])
        effortStrip.onSet = { [weak self] level in
            guard let self else { return }
            self.dial?.effort = level
            self.dial?.onEffort(level)
            self.chooser.setAim(
                self.dial.map { ChooserAim(effort: $0.effort, agentOptions: $0.agentOptions) })
            self.applySnapshot(keepingScroll: true)
            self.syncParty()
        }
        above.addArrangedSubview(effortStrip)
        syncEffort()
        strips.addArrangedSubview(machineStrip)
        strips.addArrangedSubview(doorStrip)
        stripsSideBySide = [
            machineStrip.hugsChips,
            machineStrip.widthAnchor.constraint(lessThanOrEqualTo: strips.widthAnchor, multiplier: 0.45),
        ]
        above.addArrangedSubview(strips)
        above.addArrangedSubview(line)
        above.translatesAutoresizingMaskIntoConstraints = true
        above.layer.zPosition = 1000
        bandMask.backgroundColor = UIColor.black.cgColor
        above.layer.mask = bandMask
        bandRoof.isUserInteractionEnabled = false
        bandRoof.backgroundColor = Theme.Color.groupedBackground
        bandRoof.layer.zPosition = 999
        collectionView.addSubview(bandRoof)
        collectionView.addSubview(above)
        bandEdge.isUserInteractionEnabled = false
        bandEdge.backgroundColor = Theme.Color.separator
        bandEdge.alpha = 0
        bandEdge.layer.zPosition = 1001
        collectionView.addSubview(bandEdge)
        arrangeBand()
        syncMachines()
    }

    /// The level of whatever opened the sheet, where it has one to set and the party over it is
    /// neither being filled nor arranged. While somebody searches it steps aside with the party, so
    /// what was typed is answered right under the field and over the keyboard.
    func syncEffort() {
        let shown = context == .party || isArranging || isSearching ? nil : dial
        if effortStrip.isHidden != (shown == nil) {
            UIView.performWithoutAnimation { effortStrip.isHidden = shown == nil }
        }
        guard let shown else { return }
        effortStrip.render(
            modelName: shown.modelName, chip: shown.chip, mark: shown.mark,
            context: context == .composer ? String(localized: "Next chat") : String(localized: "This chat"),
            options: shown.options, effort: shown.effort, modelID: shown.modelID)
    }

    func syncMachines() {
        let shown = chooser.showsMachines
        machineStrip.isHidden = !shown
        machineStrip.render(chooser.machines.map(ChipStripView.Chip.init), selected: chooser.machineIndex)
        syncDoors()
        let line = filling == nil ? chooser.shownMachine?.consequence(for: context.chooser) : nil
        consequence.superview?.isHidden = !(shown || context == .branch || context == .party) || line == nil
        consequence.attributedText = line.map {
            NSAttributedString(
                string: $0, attributes: Theme.Ramp.attributes(.rowNote, color: Theme.Color.warning))
        }
        consequence.accessibilityLabel = line
        view.setNeedsLayout()
        view.layoutIfNeeded()
        fitBand()
    }

    /// The doors under the machine: every door first, then each provider the machine reaches its
    /// models through, biggest first. Drawn only past one door.
    func syncDoors() {
        let shown = chooser.showsDoors
        doorStrip.isHidden = !shown
        guard shown else { return }
        let every = ChipStripView.Chip(
            title: String(localized: "All"), count: chooser.allDoorsCount,
            detail: String(localized: "Every provider in this list"), dot: nil)
        doorStrip.render(
            [every] + chooser.doors.map(ChipStripView.Chip.init), selected: chooser.doorIndex)
    }

    private func briefMachine(_ index: Int) {
        guard chooser.machines.indices.contains(index),
            let card = chooser.briefing(machine: chooser.machines[index].profileID)
        else { return }
        ChooserBriefingViewController.present(card, from: self)
    }

    private func briefDoor(_ index: Int) {
        guard index > 0, let door = chooser.doors[safe: index - 1],
            let card = chooser.briefing(door: door.providerID)
        else { return }
        ChooserBriefingViewController.present(card, from: self)
    }

    /// Opens on the machines that have agents rather than on the one the chat is on.
    func showAgents() {
        guard chooser.showAgents() else { return }
        syncMachines()
        applySnapshot()
        scrollToFocused()
    }

    func pickMachine(_ index: Int) {
        guard chooser.machines.indices.contains(index),
            chooser.setMachine(chooser.machines[index].profileID)
        else { return }
        Theme.Haptics.selection()
        keepingFilters {
            syncMachines()
            applySnapshot()
        }
    }

    func pickDoor(_ index: Int) {
        let door = index == 0 ? nil : chooser.doors[safe: index - 1]?.providerID
        guard index == 0 || door != nil, chooser.setDoor(door) else { return }
        Theme.Haptics.selection()
        keepingFilters {
            syncDoors()
            applySnapshot()
        }
    }

    func scrollToFocused() {
        guard let focused = chooser.focused, let indexPath = dataSource.indexPath(for: focused.id)
        else { return }
        collectionView.scrollToItem(at: indexPath, at: .centeredVertically, animated: false)
    }

    @objc func doorKey(_ command: UIKeyCommand) {
        guard let input = command.input, let digit = Int(input),
            let chord = KeyChord.canonical(keyval: UInt32(0x30 + digit), state: KeyChord.altMask),
            case .door(let index) = ModelChooser.command(for: chord)
        else { return }
        pickDoor(index.map { $0 + 1 } ?? 0)
    }

    @objc func machineKey(_ command: UIKeyCommand) {
        guard let input = command.input, let digit = Int(input),
            let chord = KeyChord.canonical(
                keyval: UInt32(0x30 + digit), state: KeyChord.controlMask),
            case .machine(let index) = ModelChooser.command(for: chord)
        else { return }
        pickMachine(index)
    }

    /// Where the screen is short — a phone on its side — the two strips share one line, machines
    /// first and only as wide as their chips, and the effort card lays itself flat.
    func arrangeBand() {
        let flat = traitCollection.verticalSizeClass == .compact
        strips.axis = flat ? .horizontal : .vertical
        strips.spacing = 0
        if flat {
            NSLayoutConstraint.activate(stripsSideBySide)
        } else {
            NSLayoutConstraint.deactivate(stripsSideBySide)
        }
        effortStrip.isFlat = flat
    }

    /// The band above the list is real chrome of a height nobody here knows ahead — the effort card,
    /// two strips of chips and a sentence that wraps — so the list leaves room for what it measured
    /// *now*, and again whenever the band changes size: a tab that turns a line on used to leave
    /// the list one line short, with the sentence drawn over the first heading.
    func fitBand() {
        guard isViewLoaded else { return }
        let showing = !(machineStrip.isHidden && doorStrip.isHidden && effortStrip.isHidden && partyLane.isHidden)
        above.isHidden = !showing
        let width = bandFrameWidth
        partyLane.fit(width: width)
        bandHeight =
            showing
            ? above.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height
            : 0
        let inset = showing ? bandHeight + Theme.Spacing.xs : 0
        let was = collectionView.contentInset.top
        defer { placeBand() }
        let moves = abs(was - inset) > 0.5
        guard moves || opensAtTop else { return }
        let atTop = opensAtTop || collectionView.contentOffset.y <= -collectionView.adjustedContentInset.top + 1
        if moves { collectionView.contentInset.top = inset }
        if atTop { collectionView.contentOffset.y = -collectionView.adjustedContentInset.top }
    }

    private var bandFrameWidth: CGFloat {
        let safe = collectionView.safeAreaInsets
        return max(0, collectionView.bounds.width - safe.left - safe.right)
    }

    /// What stays of the band once the list has scrolled: the strips that say which server and
    /// provider the rows are from. A phone on its side has no room for anything to stay.
    var bandPinned: CGFloat {
        guard bandHeight > 0, !strips.isHidden, !(machineStrip.isHidden && doorStrip.isHidden),
            traitCollection.verticalSizeClass != .compact
        else { return 0 }
        return max(0, bandHeight - strips.frame.minY)
    }

    /// How far the list scrolls before what stays of the band has met the bar.
    private var bandTravel: CGFloat { max(0, bandHeight - bandPinned) }

    /// How far down its own content the list is, from its rest at the top.
    private var bandScrolled: CGFloat { collectionView.contentOffset.y + collectionView.adjustedContentInset.top }

    /// Narrows the list from a strip that stands under the bar without moving the strip from under
    /// the finger: the new rows begin right below it. From the top the list stays at its top.
    private func keepingFilters(_ change: () -> Void) {
        let isPinned = bandPinned > 0 && bandScrolled >= bandTravel - 1
        change()
        collectionView.layoutIfNeeded()
        let rest = -collectionView.adjustedContentInset.top
        guard isPinned else {
            collectionView.contentInset.bottom = 0
            collectionView.contentOffset.y = rest
            return
        }
        let bars = collectionView.adjustedContentInset.top - collectionView.contentInset.top
        let foot = collectionView.adjustedContentInset.bottom - collectionView.contentInset.bottom
        let room = collectionView.bounds.height - bars - bandPinned - Theme.Spacing.xs - foot
        collectionView.contentInset.bottom = max(0, room - collectionView.contentSize.height)
        collectionView.contentOffset.y = rest + bandTravel
    }

    /// Where the band stands for where the list is, and nothing else: the party and the level are
    /// the head of the list and go up with it, and the strips stop under the bar and stay. It never
    /// comes back over the rows on the way up, where it took half a phone from whoever was looking
    /// for the row they had just passed. It lives in the list, so a finger on it scrolls the list.
    func placeBand() {
        guard isViewLoaded, above.superview === collectionView else { return }
        let bars = collectionView.adjustedContentInset.top - collectionView.contentInset.top
        let top = collectionView.contentOffset.y + bars
        let hidden = min(max(bandScrolled, 0), bandTravel)
        let y = bandScrolled <= bandTravel || bandPinned == 0 ? -collectionView.contentInset.top : top - hidden
        above.frame = CGRect(
            x: collectionView.safeAreaInsets.left, y: y, width: bandFrameWidth, height: bandHeight)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        bandMask.frame = CGRect(
            x: 0, y: hidden, width: bandFrameWidth, height: hidden < bandHeight ? bandHeight - hidden + 400 : 0)
        CATransaction.commit()
        above.isUserInteractionEnabled = hidden < bandHeight - 0.5
        placeRoof(over: top, shownShare: bandPinned > 0 ? 1 : bandHeight > 0 ? 1 - hidden / bandHeight : 0)
        placeEdge(under: y + bandHeight)
        let indicator = max(0, collectionView.contentInset.top - hidden)
        if abs(collectionView.verticalScrollIndicatorInsets.top - indicator) > 0.5 {
            collectionView.verticalScrollIndicatorInsets.top = indicator
        }
        if collectionView.subviews.last !== bandEdge {
            collectionView.bringSubviewToFront(above)
            collectionView.bringSubviewToFront(bandEdge)
        }
    }

    /// The line under the strips, once rows go under them.
    private func placeEdge(under foot: CGFloat) {
        let line = 1 / max(1, traitCollection.displayScale)
        bandEdge.frame = CGRect(x: 0, y: foot, width: collectionView.bounds.width, height: line)
        bandEdge.alpha = bandPinned > 0 ? min(max((bandScrolled - bandTravel) / 10, 0), 1) : 0
    }

    /// The room behind the bars, over a band that stands under them: plain, or a row on its way up
    /// would come out again above the band it has just gone under, a slice of it between the
    /// search field and the band. Where nothing of the band stays it thins as the band goes.
    private func placeRoof(over top: CGFloat, shownShare: CGFloat) {
        let height: CGFloat = 400
        bandRoof.frame = CGRect(x: 0, y: top - height, width: collectionView.bounds.width, height: height)
        bandRoof.alpha = shownShare
    }
}
