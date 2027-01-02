import TailscodeCore
import UIKit

extension ImageStudioViewController {
    func updateChips() {
        let painter = PaintChip(studio.hand)
        let identity = ImageGenField.allCases.map { "\($0.rawValue)=\(slot.value(of: $0))" }
            .joined(separator: "|")
            + "|\(slot.aspectApplies)|\(painter.source)|\(painter.isLacking)|\(painter.isAway)|\(painter.named)"
            + "|\(slot.cutout)|\(slot.seed.chip)|\(slot.negative)|\(studio.canHoldSeed)"
            + "|\(traitCollection.preferredContentSizeCategory.rawValue)|\(traitCollection.horizontalSizeClass.rawValue)"
            + "|\(slot.cutoutApplies)|\(slot.negativeApplies)"
        updateStartFrom()
        guard identity != appliedChips else { return }
        appliedChips = identity
        var decisions: [UIView] = []
        if slot.shows(.aspect) { decisions.append(aspectChip()) }
        if slot.applies(.size) { decisions.append(sizeChip()) }
        if slot.applies(.detail), !tucksDetail { decisions.append(detailChip()) }
        let more = moreChip()
        decisions.append(hasMore ? more : StudioChip.mark(of: more))
        dock.chips.set(
            [painterChip(painter)] + decisions,
            fuller: tucksDetail && painter.named != painter.value ? painterChip(painter, named: true) : nil)
    }

    /// Whether the steps wait behind the last chip: on a narrow screen who paints, the shape and the size are the
    /// whole row, whoever paints.
    private var tucksDetail: Bool { traitCollection.horizontalSizeClass == .compact }

    private func chip(
        _ field: ImageGenField, value: String, accessibility: String? = nil, tint: UIColor? = nil,
        mark: UIImage? = nil
    ) -> UIButton {
        let button = StudioChip.button(label: field.label, value: value, tint: tint, mark: mark)
        if let accessibility { button.accessibilityLabel = accessibility }
        return button
    }

    /// Who paints. A press opens the list, because one press must never be what takes a picture out of the
    /// network, or to another machine.
    ///
    /// - Parameter named: whether it says which computer, which a wide screen's pill does in its place.
    private func painterChip(_ painter: PaintChip, named: Bool = false) -> UIButton {
        let isTroubled = painter.isLacking || painter.isAway
        let button = StudioChip.button(
            label: PaintWords.title, value: named ? painter.named : painter.value,
            tint: isTroubled ? Theme.Color.warning : painter.source == .cloud ? Theme.Color.accent : nil,
            mark: StudioChip.symbol(isTroubled ? "exclamationmark.triangle" : painter.symbol))
        if painter.source == .cloud {
            button.configuration?.background.backgroundColor = Theme.Color.accent.withAlphaComponent(0.18)
            button.configuration?.background.strokeColor = Theme.Color.accent.withAlphaComponent(0.7)
            button.configuration?.background.strokeWidth = 1
        }
        button.accessibilityLabel = painter.label
        button.accessibilityValue = painter.note
        button.menu = painterMenu
        button.preferredMenuElementOrder = .fixed
        button.showsMenuAsPrimaryAction = true
        return button
    }

    /// The list behind the chip, and behind the pill of a bar that has room for one.
    var painterMenu: UIMenu { ImageChip.painterMenu(for: studio) }

    /// The aspect chip stands down while a reference is held: both editors take the size from the
    /// picture they start from, and a chip that changes nothing must not look like one that does.
    private func aspectChip() -> UIButton {
        guard slot.aspectApplies else {
            let button = chip(.aspect, value: ImageGenWords.aspectOriginal)
            button.isEnabled = false
            button.accessibilityLabel = ImageGenWords.aspectFollowsReference
            return button
        }
        let pixels = slot.aspect.pixels(slot.size)
        let button = chip(
            .aspect, value: slot.value(of: .aspect),
            mark: StudioChip.shape(CGFloat(pixels.height) / CGFloat(max(pixels.width, 1))))
        button.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.selection()
                self?.studio.advance(.aspect)
            }, for: .touchUpInside)
        button.menu = ImageChip.aspectMenu(slot: slot) { [weak self] aspect in
            Theme.Haptics.selection()
            self?.studio.choose(aspect: aspect)
        }
        return button
    }

    private func sizeChip() -> UIButton {
        let button = chip(
            .size, value: slot.value(of: .size),
            accessibility: slot.paintsInCloud ? nil : "\(ImageGenField.size.label), \(slot.aspect.label(slot.size))")
        button.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.selection()
                self?.studio.advance(.size)
            }, for: .touchUpInside)
        guard !slot.paintsInCloud else {
            button.menu = ImageChip.cloudSizeMenu(for: studio)
            button.showsMenuAsPrimaryAction = true
            return button
        }
        button.menu = ImageChip.sizeMenu(slot: slot) { [weak self] size in
            Theme.Haptics.selection()
            self?.studio.choose(size: size)
        }
        return button
    }

    private func detailChip() -> UIButton {
        let button = chip(
            .detail, value: slot.value(of: .detail),
            accessibility: "\(ImageGenField.detail.label), \(slot.detail.detail)",
            mark: StudioChip.symbol(ImageGenField.detail.symbol))
        button.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.selection()
                self?.studio.advance(.detail)
            }, for: .touchUpInside)
        button.menu = ImageChip.detailMenu(slot: slot) { [weak self] detail in
            Theme.Haptics.selection()
            self?.studio.choose(detail: detail)
        }
        return button
    }

    /// Whether anything behind the last chip was decided.
    private var hasMore: Bool {
        showsTuckedDetail || slot.seedApplies && slot.seed.isHeld || slot.cutout && slot.cutoutApplies
            || slot.negativeApplies && !slot.negative.trimmed().isEmpty
    }

    /// Whether steps other than the ordinary ones were chosen, on a screen that has no chip of theirs.
    private var showsTuckedDetail: Bool { tucksDetail && slot.applies(.detail) && slot.detail != .standard }

    /// Everything the chips before it do not cover — the steps on a narrow screen, the seed, painting on
    /// transparency, what to keep out, and the craft — in one chip that says which of them are in force, so a
    /// decision that is made is never hidden and a value is never cut to make room for it.
    private func moreChip() -> UIButton {
        var active: [String] = []
        if showsTuckedDetail { active.append(slot.value(of: .detail)) }
        if slot.seedApplies, slot.seed.isHeld { active.append(slot.seed.chip) }
        if slot.cutoutApplies, slot.cutout { active.append(ImageGenWords.cutoutTitle) }
        if slot.negativeApplies, !slot.negative.trimmed().isEmpty { active.append(ImageGenWords.avoidTitle) }
        let value = active.isEmpty ? slot.seed.chip : active.joined(separator: ", ")
        let button = StudioChip.button(
            label: ImageGenWords.moreTitle, value: value,
            tint: active.isEmpty ? nil : Theme.Color.accent)
        var children: [UIMenuElement] = []
        if tucksDetail, slot.applies(.detail) {
            let steps = ImageChip.detailMenu(slot: slot) { [weak self] detail in
                Theme.Haptics.selection()
                self?.studio.choose(detail: detail)
            }
            steps.subtitle = slot.detail.detail
            children.append(steps)
        }
        if slot.cutoutApplies {
            children.append(
                UIAction(
                    title: ImageGenWords.cutoutTitle, subtitle: ImageGenWords.cutoutHint,
                    image: UIImage(systemName: "square.on.square.dashed"),
                    state: slot.cutout ? .on : .off
                ) { [weak self] _ in
                    guard let self else { return }
                    Theme.Haptics.selection()
                    self.studio.setCutout(!self.slot.cutout)
                })
        }
        if slot.seedApplies { children.append(
            UIAction(
                title: ImageGenStudioWords.holdSeedTitle,
                subtitle: ImageGenStudioWords.holdSeedDetail(seed: slot.seed),
                image: UIImage(systemName: slot.seed.isHeld ? "lock.fill" : "die.face.5"),
                attributes: studio.canHoldSeed ? [] : .disabled,
                state: slot.seed.isHeld ? .on : .off
            ) { [weak self] _ in
                Theme.Haptics.selection()
                self?.studio.toggleSeedHold()
            }) }
        if slot.negativeApplies {
            let holding = !slot.negative.trimmed().isEmpty
            children.append(
                UIAction(
                    title: ImageGenWords.avoidTitle,
                    subtitle: holding ? slot.negative.ellipsized(to: 40) : ImageGenWords.avoidHint,
                    image: UIImage(systemName: "nosign"), state: holding ? .on : .off
                ) { [weak self] _ in
                    Theme.Haptics.tap()
                    self?.presentAvoid()
                })
        }
        children.append(
            ImageChip.craftMenu { [weak self] example in self?.use(example) })
        button.menu = UIMenu(children: children)
        button.showsMenuAsPrimaryAction = true
        button.accessibilityLabel = "\(ImageGenWords.moreTitle), \(value)"
        return button
    }
}
