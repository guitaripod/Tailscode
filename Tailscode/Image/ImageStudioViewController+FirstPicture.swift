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
    /// Puts the first setup over the Studio while there is nothing to paint with, or somebody asked for a
    /// computer, and takes it away once there is one or something else was chosen.
    func arrangeFirstPicture() {
        let isNeeded =
            isPosed || (!studio.isStaged && !studio.door.isOpen && (wantsComputer || slot.source == .machine))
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
        page.onExplain = { [weak self] in self?.explainFirstPicture() }
        page.onAsk = { [weak self] ask in self?.keep(ask) }
        page.asked = FirstPictureAsk.standing(in: slot.promptDraft)
        page.show(.looking)
        meanwhile?.cancelAll()
        meanwhile = nil
        page.pin(to: view)
        firstPicture = page
        view.endEditing(true)
        coverStudio(true)
        #if DEBUG
            if let staged = FirstPictureStage.named {
                heardFace = staged
                return page.show(staged.read(by: reader(of: staged)))
            }
        #endif
        Task { [weak self] in self?.isToldOfReady = await NotificationManager.authorizationStatus() == .authorized }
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
        wantsComputer = false
        page.onAsk = nil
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
        room.isUnderPage = covered
        isBarBare = covered
        sideBar.isHeldBack = covered
        refreshSideBar()
    }

    private func heard(_ face: FirstPicture) {
        guard let page = firstPicture else { return }
        guard face.phase == .ready, let endpoint = face.endpoint else {
            heardFace = face
            return page.show(face.read(by: reader(of: face)))
        }
        firstPictureLife.cancelAll()
        if let half = page.takeUnfinished() {
            keep(nil)
            studio.rememberDraft(half)
            takeWords()
        }
        FirstPictureSteps.begin()
        let ask = FirstPictureAsk.standing(in: slot.promptDraft)
        page.show(face.read(by: .here(asks: ask)))
        Theme.Haptics.success()
        MidgarLog.info("first picture: the machine is ready", category: .ui)
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            adopt(endpoint)
            if ask != nil, !SteerGate.showsLock { render(1) }
        }
    }

    /// - Parameter isChosen: whether the next picture is its own, which it is for somebody who set it up.
    private func adopt(_ endpoint: ForgeEndpoint, isChosen: Bool = true) {
        ForgeRunner.shared.use(ForgeRenderer(endpoint: endpoint))
        guard !isChosen else { return studio.adoptNamedMachine() }
        studio.adoptDoor()
        studio.recheckMachine()
    }

    private func reader(of face: FirstPicture) -> FirstPicture.Reader {
        .here(
            isTold: isToldOfReady && face.home.map(PushRegistrar.covers(profileID:)) == true,
            asks: FirstPictureAsk.standing(in: slot.promptDraft), device: studio.device,
            wantsComputer: wantsComputer)
    }

    /// Draws the page again as it now stands: the cloud was heard of, or it was asked for without it.
    func readFirstPictureAgain() {
        guard let page = firstPicture, let face = heardFace else { return }
        page.asked = FirstPictureAsk.standing(in: slot.promptDraft)
        page.show(face.read(by: reader(of: face)))
    }

    /// The model came further, which the first page says of the device on it.
    @objc func deviceSetupMoved() { readFirstPictureAgain() }

    /// Opens what it takes to paint on the device itself, and paints there what was asked for once it can.
    func presentDeviceSetup() {
        DeviceSetupViewController.present(over: self) { [weak self] words in
            self?.paintFirst(by: .device, hasWords: !words.isEmpty)
        }
    }

    /// Makes the first picture in the cloud or on the device. What was asked for goes there now; without that the
    /// box waits for words with the pen in it.
    ///
    /// - Parameter hasWords: whether the words in the box were asked for with it, whatever they are.
    private func paintFirst(by source: PaintSource, hasWords: Bool = false) {
        let hasAsked = hasWords || FirstPictureAsk.standing(in: slot.promptDraft) != nil
        let isSettingUp = heardFace?.phase == .working
        wantsComputer = false
        FirstPictureSteps.begin()
        source == .cloud ? studio.choose(cloud: nil) : studio.chooseDevice()
        if isSettingUp { followComputer(takesOver: true) }
        guard !hasAsked else { return render(1) }
        promptView.becomeFirstResponder()
    }

    /// Looks once for a computer that became ready while something else painted, and stays with one that is at it.
    /// Somebody who chose the device keeps it, with the computer beside it in the list.
    func lookForComputer() {
        guard slot.source != .machine, !studio.door.isOpen, meanwhile == nil else { return }
        followComputer(takesOver: !ImageGenStore.choseDevice())
    }

    /// A computer somebody has been setting up is what they wanted: once it is ready the next picture is its own.
    private func followComputer(takesOver: Bool) {
        let life = PaneLifetime()
        meanwhile = life
        FirstPictureGate.desk.follow(lifetime: life) { [weak self] face in
            DispatchQueue.main.async { [weak self] in
                MainThread.call { self?.heardMeanwhile(face, takesOver: takesOver) }
            }
        }
    }

    private func heardMeanwhile(_ face: FirstPicture, takesOver: Bool) {
        guard let meanwhile else { return }
        switch face.phase {
        case .looking, .working: return
        case .ready:
            guard let endpoint = face.endpoint else { return }
            MidgarLog.info("first picture: the computer is ready, and \(takesOver ? "paints from now on" : "is in the list")", category: .ui)
            adopt(endpoint, isChosen: takesOver)
            if takesOver { notice(FirstPictureWords.computerPaints(endpoint.shortName)) }
        case .offer, .trouble, .impossible: break
        }
        meanwhile.cancelAll()
        self.meanwhile = nil
    }

    /// Asks to send notifications as a wait begins that somebody will walk away from, if they never were asked.
    private func offerToTell() {
        guard !ConnectionController.shared.isDemoMode else { return }
        Task { [weak self] in
            var status = await NotificationManager.authorizationStatus()
            if status == .notDetermined {
                await NotificationManager.requestAuthorization(source: "first picture")
                status = await NotificationManager.authorizationStatus()
            }
            self?.isToldOfReady = status == .authorized
        }
    }

    private func explainFirstPicture() {
        FeatureGuideViewController.present(.studio, answers: FirstPictureAnswer.all(for: .here()), from: self)
    }

    private func addServer() {
        Theme.Haptics.tap()
        ServerAddition.request(from: self) { [weak self] in
            let mode: ServerSetupViewController.Mode = ConnectionController.shared.countedProfiles.isEmpty ? .firstRun : .addServer
            let setup = ServerSetupViewController(mode: mode)
            let nav = UINavigationController(rootViewController: setup)
            nav.navigationBar.prefersLargeTitles = true
            setup.navigationItem.leftBarButtonItem = UIBarButtonItem(
                systemItem: .close, primaryAction: UIAction { [weak nav] _ in nav?.dismiss(animated: true) })
            setup.onConnected = { [weak nav] in
                nav?.dismiss(animated: true)
                Task { await FirstPictureGate.desk.act(.lookAgain) }
            }
            self?.present(nav, animated: true)
        }
    }

    private func take(_ act: FirstPicture.Act) {
        switch act {
        case .setUp:
            Task { await FirstPictureGate.desk.act(act) }
            offerToTell()
        case .lookAgain: Task { await FirstPictureGate.desk.act(act) }
        case .cloud: paintFirst(by: .cloud)
        case .device: paintFirst(by: .device)
        case .setUpDevice: presentDeviceSetup()
        case .removeDevice: break
        case .computer:
            wantsComputer = true
            readFirstPictureAgain()
        case .addServer: addServer()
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
    private func keep(_ ask: FirstPictureAsk?) {
        if let ask { studio.follow(aspect: ask.idea?.aspect ?? .square) }
        FirstPictureSteps.ask(ask)
        studio.rememberDraft(ask?.words ?? "")
        takeWords()
        readFirstPictureAgain()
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
