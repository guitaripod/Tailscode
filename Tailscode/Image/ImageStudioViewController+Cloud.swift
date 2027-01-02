import MidgarBoard
import MidgarBoardUI
import TailscodeCore
import UIKit

/// What only a screen can do about a picture in the cloud: ask, sell, take words back and write to me.
extension ImageStudioViewController {
    /// Answers the studio for as long as this screen is there. One that has gone answers nothing, and the picture
    /// is refused in words instead of waiting for a sheet nobody will see.
    func hearCloud() {
        studio.stepHandler = { [weak self] step in
            guard let self, self.isUp else { return false }
            self.take(step)
            return true
        }
    }

    private func take(_ step: CloudStep) {
        switch step {
        case .consent(let then):
            view.endEditing(true)
            CloudConsentViewController.present(over: self, agreed: then)
        case .more(let needs, let free, let home, let then):
            view.endEditing(true)
            CloudBalanceViewController.present(over: self, waiting: .init(needs: needs, free: free, home: home, go: then))
        case .words(let ask):
            recall(ask)
            promptView.becomeFirstResponder()
        case .mistake(let ask, let refusal): askToSend(ask, refusal)
        case .look: MidgarBugBoard.open(from: self, writing: CloudReport.look)
        case .page(let act): open(act)
        }
    }

    /// The page behind one of those who paint.
    private func open(_ act: PaintMenu.Act) {
        switch act {
        case .computer: presentMachine()
        case .findComputer: useComputer()
        case .balance:
            Theme.Haptics.tap()
            CloudBalanceViewController.present(over: self)
        case .deviceSetup:
            view.endEditing(true)
            presentDeviceSetup()
        case .engine, .device, .cloud: break
        }
    }

    /// Shows what it takes to have a computer, on the first page, which has the way back to the device where that
    /// paints.
    func useComputer() {
        Theme.Haptics.tap()
        wantsComputer = true
        slot.paintsInCloud ? studio.chooseMachine() : render(animated: true)
    }

    /// Sends me the words that were turned down, once the person said I may see them.
    private func askToSend(_ ask: ImageGenAsk, _ refusal: CloudRefusal) {
        guard let board = MidgarBugBoard.model else { return }
        let question = UIAlertController(
            title: CloudWords.mistakeQuestion, message: CloudWords.mistakeNote, preferredStyle: .alert)
        let send = UIAlertAction(title: CloudWords.reportSend, style: .default) { [weak self] _ in
            let ticket = board.send(MidgarBoardDraft(text: CloudReport.mistake(ask, refusal: refusal)), through: .menu)
            Theme.Haptics.success()
            self?.notice(ticket == nil ? CloudWords.reportFailed : CloudWords.reportSent)
        }
        question.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        question.addAction(send)
        question.preferredAction = send
        raise(question)
    }

    /// The rows a picture that is on this device and nowhere else has where one of a computer's is hidden: it is
    /// deleted, never put out of sight, and one the cloud made can be reported.
    ///
    /// - Parameter leaving: takes the person back to the studio first, from a viewer that stands over it.
    func ownRows(
        for exhibit: ImageGenExhibit, leaving: @escaping (@escaping () -> Void) -> Void = { $0() }
    ) -> [UIMenuElement] {
        guard case .made(let picture) = exhibit, picture.isOnlyHere else { return [] }
        var rows: [UIMenuElement] = []
        if picture.source == .cloud, CloudReportViewController.isPossible {
            rows.append(
                UIAction(title: CloudWords.reportTitle, image: UIImage(systemName: "exclamationmark.bubble")) {
                    [weak self] _ in leaving { self?.report(picture) }
                })
        }
        rows.append(
            UIAction(
                title: CloudWords.deleteTitle, image: UIImage(systemName: "trash"), attributes: .destructive
            ) { [weak self] _ in leaving { self?.askToDelete(exhibit) } })
        return rows
    }

    func report(_ picture: ImageGenPicture) {
        CloudReportViewController.present(picture, over: self) { [weak self] in self?.notice(CloudWords.reportSent) }
    }

    func askToDelete(_ exhibit: ImageGenExhibit) {
        let question = UIAlertController(
            title: CloudWords.deleteQuestion, message: CloudWords.deleteWarning, preferredStyle: .alert)
        question.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        question.addAction(
            UIAlertAction(title: CloudWords.deleteTitle, style: .destructive) { [weak self] _ in
                Theme.Haptics.tap()
                self?.studio.delete(exhibit)
            })
        raise(question)
    }
}

#if DEBUG
    extension ImageStudioViewController {
        /// One of the cloud's pages over the studio, for a run that only takes photographs.
        func pose(cloud page: String) {
            switch page {
            case "consent": CloudConsentViewController.present(over: self) {}
            case "balance": CloudBalanceViewController.present(over: self)
            case "waiting": CloudBalanceViewController.present(over: self, waiting: .init(needs: 1, free: {}, go: {}))
            case "report":
                guard case .made(let picture)? = studio.desk.exhibit else { return }
                report(picture)
            case "delete": studio.desk.exhibit.map(askToDelete)
            case "menu": menus(in: dock.chips).first?.performPrimaryAction()
            case "pill": pill.contextMenuInteraction.map { _ in pill.performPrimaryAction() }
            case "sizes": menus(in: dock.chips).dropFirst().first?.performPrimaryAction()
            case "writer":
                studio.rememberDraft("a lighthouse")
                takeWords()
                menus(in: box.enhance).first?.performPrimaryAction()
            default: break
            }
        }

        private func menus(in view: UIView) -> [UIButton] {
            if let button = view as? UIButton, button.showsMenuAsPrimaryAction { return [button] }
            return view.subviews.filter { !$0.isHidden }.flatMap(menus(in:))
        }
    }
#endif
