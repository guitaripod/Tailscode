import MidgarCore
import TailscodeCore
import UIKit

/// The one `FirstPictureDesk` this process holds, over the setup desk every checklist shares.
@MainActor
enum FirstPictureGate {
    static let desk = FirstPictureDesk(setups: SetupGate.desk)

    /// Tells the first setup which servers there are to ask, read afresh each time it looks.
    static func introduceServers() {
        PictureServers.shared.configure {
            await MainActor.run {
                let controller = ConnectionController.shared
                return controller.profiles.compactMap { PictureServer(profile: $0, password: controller.password(for: $0.id)) }
            }
        }
    }
}

/// The Studio before there is anything to paint with.
extension ImageStudioViewController {
    /// Puts the first setup over the Studio while there is no machine to ask, and takes it away once there
    /// is one.
    func arrangeFirstPicture() {
        let isNeeded = isPosed || (!studio.door.isOpen && !studio.isStaged)
        guard isNeeded != (firstPicture != nil) else { return }
        isNeeded ? raiseFirstPicture() : putFirstPictureAway()
    }

    private var isPosed: Bool {
        #if DEBUG
            FirstPictureStage.named != nil
        #else
            false
        #endif
    }

    private func raiseFirstPicture() {
        let page = FirstPictureView(frame: view.bounds)
        page.onAct = { [weak self] act in self?.take(act) }
        page.onOwn = { [weak self] in self?.presentSetup() }
        page.onStop = { [weak self] source in self?.confirmStop(from: source) }
        page.onChoose = { id in Task { await FirstPictureGate.desk.choose(id) } }
        page.onIdea = { [weak self] idea in self?.keep(idea) }
        page.picked = FirstPictureIdea.asked(in: slot.promptDraft)?.id
        page.show(.looking)
        page.pin(to: view)
        firstPicture = page
        view.endEditing(true)
        coverStudio(true)
        #if DEBUG
            if let staged = FirstPictureStage.named { return page.show(staged) }
        #endif
        FirstPictureGate.desk.follow(lifetime: firstPictureLife) { [weak self] face in
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.heard(face) }
            }
        }
    }

    private func putFirstPictureAway() {
        guard let page = firstPicture else { return }
        firstPictureLife.cancelAll()
        firstPicture = nil
        coverStudio(false)
        UIView.animate(withDuration: 0.4, delay: 0, options: .curveEaseInOut) {
            page.alpha = 0
        } completion: { _ in
            page.removeFromSuperview()
        }
    }

    /// The bar's own controls are about a machine there is none of.
    private func coverStudio(_ covered: Bool) {
        for part in [stage, verbs, shelf.rack, dock] as [UIView] { part.accessibilityElementsHidden = covered }
        stage.isUnderPage = covered
        navigationItem.titleView = covered ? nil : pill
        navigationItem.leftBarButtonItem = covered ? nil : menuItem
        sideBar.isHeldBack = covered
        refreshSideBar()
    }

    private func heard(_ face: FirstPicture) {
        guard let page = firstPicture else { return }
        page.show(asksByItself ? face.asked : face)
        guard face.phase == .ready, let endpoint = face.endpoint else { return }
        firstPictureLife.cancelAll()
        Theme.Haptics.success()
        MidgarLog.info("first picture: the machine is ready", category: .ui)
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            ForgeRunner.shared.use(ForgeRenderer(endpoint: endpoint))
            studio.adoptDoor()
            studio.recheckMachine()
            if asksByItself { render(1) }
        }
    }

    /// Whether the picture chosen during the wait is asked for with no further press.
    private var asksByItself: Bool {
        FirstPictureIdea.asked(in: slot.promptDraft) != nil && !SteerGate.showsLock
    }

    private func take(_ act: FirstPicture.Act) {
        switch act {
        case .setUp, .lookAgain: Task { await FirstPictureGate.desk.act(act) }
        case .openServer(let id):
            guard let profile = ConnectionController.shared.profiles.first(where: { $0.id == id }) else { return }
            let detail = ServerDetailViewController(profile: profile)
            let nav = UINavigationController(rootViewController: detail)
            detail.navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .close, primaryAction: UIAction { [weak nav] _ in nav?.dismiss(animated: true) })
            present(nav, animated: true)
        }
    }

    private func confirmStop(from source: UIView) {
        let sheet = UIAlertController(
            title: FirstPictureWords.stopTitle, message: FirstPictureWords.stopBody, preferredStyle: .actionSheet)
        sheet.addAction(
            UIAlertAction(title: FirstPictureWords.stop, style: .destructive) { _ in
                Task { await FirstPictureGate.desk.stop() }
            })
        sheet.addAction(UIAlertAction(title: FirstPictureWords.goOn, style: .cancel))
        sheet.popoverPresentationController?.sourceView = source
        sheet.popoverPresentationController?.sourceRect = source.bounds
        present(sheet, animated: true)
    }

    /// The words of the first picture, waiting in the box for the machine that will paint it.
    private func keep(_ idea: FirstPictureIdea?) {
        if let idea { studio.follow(aspect: idea.aspect) }
        studio.rememberDraft(idea?.prompt ?? "")
        takeWords()
    }
}

#if DEBUG
    /// A face put on by hand (`TAILSCODE_FIRST_PICTURE`), so each can be photographed with no machine.
    enum FirstPictureStage {
        static var named: FirstPicture? {
            ProcessInfo.processInfo.environment["TAILSCODE_FIRST_PICTURE"].flatMap(FirstPicture.staged)
        }
    }
#endif
