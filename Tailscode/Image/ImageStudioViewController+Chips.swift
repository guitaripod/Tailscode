import TailscodeCore
import UIKit

extension ImageStudioViewController {
    func updateChips() {
        let sighting = studio.sighting
        let identity = ImageGenField.allCases.map { "\($0.rawValue)=\(slot.value(of: $0))" }
            .joined(separator: "|")
            + "|\(slot.aspectApplies)|\(sighting?.readyEngines.map(\.rawValue).joined() ?? "?")"
            + "|\(slot.cutout)|\(slot.seed.chip)|\(slot.negative)|\(studio.canHoldSeed)"
            + "|\(traitCollection.preferredContentSizeCategory.rawValue)"
            + "|\(slot.cutoutApplies)|\(slot.negativeApplies)|\(slot.paintsInCloud)|\(studio.offersCloud)"
            + "|\(studio.hasMachine)|\(studio.isMachineAway)|\(CloudDesk.shared.told.map(CloudWords.left) ?? "")"
        updateStartFrom()
        guard identity != appliedChips else { return }
        appliedChips = identity
        var chips: [UIView] = [engineChip(sighting: sighting), aspectChip()]
        if slot.applies(.size) { chips.append(sizeChip()) }
        if slot.applies(.detail) { chips.append(detailChip()) }
        let more = moreChip()
        chips.append(hasMore ? more : StudioChip.mark(of: more))
        dock.chips.set(chips)
    }

    private func chip(
        _ field: ImageGenField, value: String, accessibility: String? = nil, tint: UIColor? = nil,
        mark: UIImage? = nil
    ) -> UIButton {
        let button = StudioChip.button(label: field.label, value: value, tint: tint, mark: mark)
        if let accessibility { button.accessibilityLabel = accessibility }
        return button
    }

    /// What paints. Where the cloud is offered a press opens the list, because one press must never be what
    /// takes a picture out of the network.
    private func engineChip(sighting: ImageGenSighting?) -> UIButton {
        guard !studio.offersCloud, !slot.paintsInCloud else { return painterChip(sighting: sighting) }
        let unavailable = slot.engineAvailable(given: sighting) == false
        let button = chip(
            .engine, value: slot.value(of: .engine), tint: unavailable ? Theme.Color.warning : nil)
        button.accessibilityLabel = "\(ImageGenField.engine.label), \(slot.value(of: .engine))"
        if unavailable, let sighting {
            button.accessibilityValue = ImageGenWords.engineUnavailable(
                slot.engine, missing: sighting.missing(for: slot.engine).count)
        }
        button.addAction(
            UIAction { [weak self] _ in
                Theme.Haptics.selection()
                self?.studio.advance(.engine)
            }, for: .touchUpInside)
        button.menu = ImageChip.engineMenu(slot: slot, sighting: sighting) { [weak self] engine in
            Theme.Haptics.selection()
            self?.studio.choose(engine: engine)
        }
        return button
    }

    private func painterChip(sighting: ImageGenSighting?) -> UIButton {
        let isCloud = slot.paintsInCloud
        let isMissing = slot.engineAvailable(given: sighting) == false
        let button = chip(
            .engine, value: slot.value(of: .engine),
            tint: isCloud ? Theme.Color.accent : isMissing ? Theme.Color.warning : nil,
            mark: isCloud ? StudioChip.symbol(CloudWords.symbol) : nil)
        if isCloud {
            button.configuration?.background.backgroundColor = Theme.Color.accent.withAlphaComponent(0.18)
            button.configuration?.background.strokeColor = Theme.Color.accent.withAlphaComponent(0.7)
            button.configuration?.background.strokeWidth = 1
            button.accessibilityValue = CloudWords.leaves
        } else if isMissing, let sighting {
            button.accessibilityValue = ImageGenWords.engineUnavailable(
                slot.engine, missing: sighting.missing(for: slot.engine).count)
        }
        button.menu = ImageChip.painterMenu(for: studio)
        button.preferredMenuElementOrder = .fixed
        button.showsMenuAsPrimaryAction = true
        return button
    }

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
        slot.seedApplies && slot.seed.isHeld || slot.cutout && slot.cutoutApplies
            || slot.negativeApplies && !slot.negative.trimmed().isEmpty
    }

    /// Everything the four decisions do not cover — the seed, painting on transparency, what to
    /// keep out, and the craft — in one chip that says which of them are in force, so a decision
    /// that is made is never hidden and a value is never cut to make room for it.
    private func moreChip() -> UIButton {
        var active: [String] = []
        if slot.seedApplies, slot.seed.isHeld { active.append(slot.seed.chip) }
        if slot.cutoutApplies, slot.cutout { active.append(ImageGenWords.cutoutTitle) }
        if slot.negativeApplies, !slot.negative.trimmed().isEmpty { active.append(ImageGenWords.avoidTitle) }
        let value = active.isEmpty ? slot.seed.chip : active.joined(separator: ", ")
        let button = StudioChip.button(
            label: ImageGenWords.moreTitle, value: value,
            tint: active.isEmpty ? nil : Theme.Color.accent)
        var children: [UIMenuElement] = []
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
