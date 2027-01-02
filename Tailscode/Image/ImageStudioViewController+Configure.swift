import TailscodeCore
import UIKit

extension ImageStudioViewController {
    func configureStage() {
        stage.onOpen = { [weak self] in self?.openStage() }
        column.onStarter = { [weak self] index in
            guard let self else { return }
            let starters = ImageGenBrief.starters(for: slot)
            guard starters.indices.contains(index) else { return }
            use(starters[index])
        }
        column.onRemedy = { [weak self] index in self?.remedyTapped(index) }
        stage.canStep = { [weak self] step in self?.canWalk(step) ?? false }
        stage.onStep = { [weak self] step in
            Theme.Haptics.selection()
            self?.walk(step)
        }
        stage.addInteraction(UIContextMenuInteraction(delegate: self))
        let drag = UIDragInteraction(delegate: self)
        drag.isEnabled = true
        stage.pictureView.addInteraction(drag)
    }

    func configureShelf() {
        shelf.onPick = { [weak self] id in
            Theme.Haptics.selection()
            self?.view.endEditing(true)
            self?.pick(id)
            self?.shelf.rack.setOpen(false)
        }
        shelf.onShow = { [weak self] id in
            guard let self, let item = self.studio.entry(id)?.item else { return }
            self.library.describe(item)
        }
        shelf.onRefresh = { [weak self] in self?.studio.refreshLibrary() }
        shelf.onLeaveHidden = { [weak self] in
            Theme.Haptics.selection()
            self?.studio.showHidden(false)
        }
        shelf.onOpen = { [weak self] id in self?.openTile(id) }
        shelf.menu = { [weak self] id in self?.tileMenu(id) }
        shelf.drag = { [weak self] id in self?.dragItems(for: id) ?? [] }
    }

    func configureDock() {
        configurePrompt()
        configureStartFrom()
        renderButton.addAction(
            UIAction { [weak self] _ in self?.renderTapped() }, for: .touchUpInside)
        renderButton.menu = renderMenu()
        room = StudioRoom(self, stage: stage, verbs: verbs, rack: shelf.rack, dock: dock)
        shelf.rack.onStand = { [weak self] in self?.shelf.rackMoved() }
        updateChips()
        updateRenderButton()
        updateEnhance()
    }

    private func configurePrompt() {
        promptView.delegate = self
        promptView.onPictures = { [weak self] providers in self?.intake.take(providers) }
        promptView.accessibilityLabel = ImageGenStudioWords.wordsTitle
        box.hint = slot.hint
        box.onClear = { [weak self] in self?.clearPrompt() }
        box.onHeight = { [weak self] in self?.view.setNeedsLayout() }
        box.enhance.onEnhance = { [weak self] in self?.enhancePressed() }
    }
}
