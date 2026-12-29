import MidgarCore
import TailscodeCore
import UIKit

/// The pills the person put over Home's box, after the ones a message cannot do without.
extension HomeViewController {
    func configureBar() {
        arrangeBar()
        NotificationCenter.default.addObserver(
            self, selector: #selector(barChanged), name: ComposerBarStore.didChange, object: nil)
    }

    @objc private func barChanged() { arrangeBar() }

    private func arrangeBar() {
        composerBar.pills.carry(ComposerBarStore.bar(on: .home).shown(on: .home)) { item in
            BarPillMenu.menu(for: item.id, on: .home) { [weak self] in self?.editBar() }
        }
        offerBar()
    }

    /// Shows the pills that can do something where the message is going, asked again whenever that changes.
    func offerBar() {
        let abilities = abilities, asksLater = asksLater
        composerBar.pills.offer { item in
            switch item.button {
            case .photos: return abilities.vision
            case .camera: return abilities.camera
            case .file: return abilities.attachments
            case .askLater: return asksLater
            default: return true
            }
        }
    }

    func homeComposer(_ bar: HomeComposerBar, didPress item: BarItem, from chip: ChatChip) {
        MidgarLog.info("bar: \(item.button?.rawValue ?? "words") pressed on Home", category: .ui)
        guard let button = item.button else {
            Theme.Haptics.tap()
            composerBar.insertText(item.title)
            composerBar.focus()
            return
        }
        switch button {
        case .photos: presentPhotoPicker()
        case .camera: presentCamera()
        case .file: presentDocumentPicker()
        case .paste: pasteFromClipboard()
        case .askLater: askLater(text: composerBar.currentText)
        case .actions: presentActions()
        case .studio: presentStudio()
        case .schedules: pushSchedules()
        case .usage: pushUsage()
        case .colosseum: AgentsPresenter.present(from: self, out: chip)
        default: break
        }
    }

    func homeComposerDidAskToEditBar(_ bar: HomeComposerBar) { editBar() }

    func editBar() { BarEditorViewController.present(.home, from: self) }
}
