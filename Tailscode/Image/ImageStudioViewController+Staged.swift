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
            case "write":
                let briefs = ProcessInfo.processInfo.environment["TAILSCODE_IMAGE_BRIEFS"] ?? "cat astronaut"
                Task { await writeOut(briefs.split(separator: "|").map(String.init)) }
            case "drop": dropVeil.show(true)
            case "sideways":
                view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) {
                    MidgarLog.info("sideways refused \($0)", category: .ui)
                }
            case "toast": notice(ImageGenLibraryWords.hiddenNotice, offer: StudioOffer(title: ImageGenWords.undoTitle) {})
            default: break
            }
        }

        /// Has each of `TAILSCODE_IMAGE_BRIEFS`, parted by a bar, written out through the button a person
        /// presses, and logs what came of it and how long it took.
        private func writeOut(_ briefs: [String]) async {
            for brief in briefs {
                beforeEnhance = nil
                setPrompt(brief)
                studio.rememberDraft(brief)
                try? await Task.sleep(for: .seconds(2))
                let began = ContinuousClock.now
                enhancePressed()
                while studio.enhancing { try? await Task.sleep(for: .milliseconds(20)) }
                try? await Task.sleep(for: .milliseconds(200))
                MidgarLog.info(
                    "WRITTEN [\(began.duration(to: .now))] [\(studio.helper?.name ?? "nobody")] \(brief) => \(promptView.text ?? "")",
                    category: .ui)
                try? await Task.sleep(for: .seconds(2))
            }
            MidgarLog.info("WRITTEN_END", category: .ui)
        }
    }
#endif
