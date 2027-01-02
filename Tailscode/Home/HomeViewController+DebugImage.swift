#if DEBUG
    import TailscodeCore
    import UIKit

    /// The picture studio for a run that only takes photographs.
    extension HomeViewController {
        /// `TAILSCODE_IMAGE_STATE` puts one of Core's staged states on the studio with no machine behind it.
        /// `TAILSCODE_IMAGE_DEVICE` has the device among those who paint there.
        /// `TAILSCODE_OPEN_IMAGE` names a machine, a stand-in one as a rule, or `on-device` for the device
        /// itself, and what to ask it for:
        /// `TAILSCODE_IMAGE_PROMPT` with a line for each picture, and `TAILSCODE_IMAGE_EDIT` to start each
        /// from the one before it. `TAILSCODE_IMAGE_QUEUE` sends every line at once, so the later ones wait
        /// their turn in view. `TAILSCODE_CLOUD` has the cloud stand as somebody who is `new`, `free`, `pro`,
        /// `taste`, `none`, `closed`, `shut` or `full` finds it, and `TAILSCODE_CLOUD_PAGE` opens one of its pages
        /// over the studio: `consent`, `balance`, `waiting` for more with the free one still there, `report`,
        /// `delete`, the `menu` that says who paints, the same from the `pill`, the `sizes`
        /// or the `writer` who writes a brief out. `TAILSCODE_DEVICE_SETUP` opens the device's own setup at one of
        /// its stages (``DeviceSetupDesk/pose(_:)``), `live` with whatever it really stands at, `gone` to take the
        /// model away, or `fresh` to take it away and get it again.
        func openImageForVerification() {
            let environment = ProcessInfo.processInfo.environment
            environment["TAILSCODE_CLOUD"].flatMap { CloudDemo.standing(named: $0) }.map { CloudDesk.shared.pose($0) }
            if let stage = environment["TAILSCODE_DEVICE_SETUP"] {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    guard let self else { return }
                    if stage == "fresh" || stage == "gone" {
                        DeviceSetupDesk.shared.remove()
                    } else if stage != "live" {
                        DeviceSetupDesk.shared.pose(stage)
                    }
                    environment["TAILSCODE_IMAGE_PROMPT"].map(ImageStudio.shared.rememberDraft)
                    DeviceSetupViewController.present(over: self) { [weak self] words in
                        ImageStudio.shared.chooseDevice()
                        self?.paintSend(words)
                    }
                    guard stage == "fresh" else { return }
                    try? await Task.sleep(for: .seconds(4))
                    DeviceSetupDesk.shared.begin()
                }
                return
            }
            if environment["TAILSCODE_FIRST_PICTURE"] != nil, environment["TAILSCODE_OPEN_IMAGE"] == nil {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    self?.presentImage()
                }
                return
            }
            if let state = environment["TAILSCODE_IMAGE_STATE"] {
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    StudioDemo.apply(state, to: .shared)
                    environment["TAILSCODE_CLOUD"].flatMap { CloudDemo.standing(named: $0) }.map { CloudDesk.shared.pose($0) }
                    if state == "cloud" { ImageStudio.shared.choose(cloud: nil) }
                    guard environment["TAILSCODE_IMAGE_LANE"] == nil else { return }
                    self?.presentImage()
                    guard let page = environment["TAILSCODE_CLOUD_PAGE"] else { return }
                    try? await Task.sleep(for: .seconds(2))
                    self?.imageStudioOnScreen?.pose(cloud: page)
                }
                return
            }
            guard let host = environment["TAILSCODE_OPEN_IMAGE"] else { return }
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(3))
                await self?.openImage(on: host, environment)
            }
        }

        private var imageStudioOnScreen: ImageStudioViewController? {
            func first(in controller: UIViewController?) -> ImageStudioViewController? {
                guard let controller else { return nil }
                if let studio = controller as? ImageStudioViewController { return studio }
                return controller.children.lazy.compactMap(first(in:)).first
            }
            return first(in: (navigationController ?? self).presentedViewController)
        }

        private func openImage(on host: String, _ environment: [String: String]) async {
            let studio = ImageStudio.shared
            if host == "on-device" {
                studio.followDevice()
                studio.chooseDevice()
            } else if case .endpoint(let endpoint) = ImageGenEndpoint.read(host) {
                ImageGenStore.remember(endpoint)
                studio.adoptNamedMachine()
            }
            environment["TAILSCODE_IMAGE_ENGINE"].flatMap(ImageGenEngine.init(rawValue:)).map(studio.choose(engine:))
            environment["TAILSCODE_IMAGE_ASPECT"].flatMap(ImageGenAspect.init(rawValue:)).map(studio.choose(aspect:))
            updateImageMark()
            let words = environment["TAILSCODE_IMAGE_PROMPT"]
            if environment["TAILSCODE_IMAGE_LANE"] != nil {
                setLane(.image, animated: false)
                composerBar.setText(words ?? "")
                return
            }
            if environment["TAILSCODE_IMAGE_MISSING"] != nil {
                try? await Task.sleep(for: .seconds(5))
                ImageGenStore.record(
                    ImageGenSighting(
                        host: studio.endpoint.displayHost, reachable: true,
                        missingModels: ImageGenEngine.fast.files.map(\.path)))
            }
            presentImage()
            for line in (words ?? "").split(separator: "|") {
                if environment["TAILSCODE_IMAGE_EDIT"] != nil {
                    try? await Task.sleep(for: .seconds(3))
                    studio.desk.exhibit.map(studio.start(from:))
                }
                studio.submit(prompt: String(line))
                if environment["TAILSCODE_IMAGE_QUEUE"] != nil { continue }
                while studio.isPainting { try? await Task.sleep(for: .seconds(1)) }
            }
        }
    }
#endif
