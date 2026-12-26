#if DEBUG
    import MidgarCore
    import TailscodeCore
    import UIKit

    /// What a run that only takes photographs asks of the screen once it is up, so every part of it can be
    /// looked at without a finger driving it.
    extension ImageStudioViewController {
        func runStagedSteps() {
            guard !Self.stagedStepsRan else { return }
            Self.stagedStepsRan = true
            let environment = ProcessInfo.processInfo.environment
            if environment["TAILSCODE_IMAGE_MACHINE"] != nil { presentMachine() }
            if environment["TAILSCODE_IMAGE_FOCUS"] != nil {
                after(2) { $0.promptView.becomeFirstResponder() }
            }
            if environment["TAILSCODE_IMAGE_SCROLL"] == "library" {
                after(4) { [weak self] _ in self?.shelf.scrollToEnd() }
            }
            walk("TAILSCODE_IMAGE_STEPS") { [weak self] in self?.take($0) }
        }

        private static var stagedStepsRan = false

        /// One of the screens the studio opens, by name.
        private func take(_ step: String) {
            switch step {
            case "markup": stood.map(markUp)
            case "picker": presentLibraryPicker()
            case "machine": presentMachine()
            case "gallery": shelf.rack.setOpen(!shelf.rack.isOpen)
            case "gallerybench":
                let bench = StudioRackBench(shelf.rack)
                Task { await bench.run() }
            case "words": promptView.becomeFirstResponder()
            case "long":
                studio.rememberDraft(ImageGenBrief.examples[0].prompt)
                setPrompt(ImageGenBrief.examples[0].prompt)
            case "generate": renderTapped()
            case "stop": studio.stop()
            case "recall": enhancePressed()
            case "drop": dropVeil.show(true)
            case "sideways":
                view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) {
                    MidgarLog.info("sideways refused \($0)", category: .ui)
                }
            case "toast": notice(ImageGenLibraryWords.hiddenNotice, offer: StudioOffer(title: ImageGenWords.undoTitle) {})
            default: break
            }
        }
    }
#endif
