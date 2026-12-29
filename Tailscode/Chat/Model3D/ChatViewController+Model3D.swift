import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

extension ChatViewController: Model3DHosting {
    var modelBackend: (any CodingAgentBackend)? { viewModel.backend }
    var modelDraft: String { composer.currentText }

    var modelFiles: [FileReference] {
        orderedIDs.compactMap { id in
            guard let row = rowsByID[id], row.role == .assistant, case .file(let file) = row.content,
                MediaKind.of(file) == .model
            else { return nil }
            return file
        }
    }

    /// Every cell listens for its own model.
    func modelSettled(_ key: String) {}

    func putInDraft(part: String) {
        let text = composer.currentText
        let before = text.utf16.index(text.startIndex, offsetBy: composer.caretOffset, limitedBy: text.endIndex)
            .flatMap { $0 > text.startIndex ? text[..<$0].last : nil }
        composer.insertText(Model3DMention.insertion(of: part, after: before))
    }

    func takeFromDraft(part: String) {
        let text = composer.currentText
        guard let range = Model3DMention.range(of: part, in: text) else { return }
        let start = text.utf16.distance(from: text.startIndex, to: range.lowerBound)
        composer.replace(start..<start + text.utf16.distance(from: range.lowerBound, to: range.upperBound), with: "")
    }

    func modelCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, _ file: FileReference, row: ChatRow
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: Model3DCell.reuseID, for: indexPath) as! Model3DCell
        cell.onFrame = { [weak self] file, held, spare in
            guard let self else { return spare ?? Model3DFrameView(isLarge: false) }
            let frame = self.modelDesk.frame(for: file, held: held, row: row.id, spare: spare)
            frame.onMenu = { [weak self, weak frame] in
                guard let self, let frame else { return nil }
                return Model3DMenu.card(file, on: frame) { [weak self, weak frame] in
                    guard let self, let frame else { return }
                    self.shareModel(file, from: frame)
                }
            }
            return frame
        }
        cell.onLeave = { [weak self] in self?.modelDesk.left($0) }
        cell.onRetry = { [weak self] file in
            Model3DShelf.shared.read(file, backend: self?.viewModel.backend, again: true)
        }
        cell.onResized = { [weak self] in self?.remeasureRow(row.id) }
        cell.configure(file: file, backend: viewModel.backend)
        #if DEBUG
            openModelForHarness(file)
        #endif
        return cell
    }

    /// The model's own file to the share sheet, fetched from its server under its own name.
    func shareModel(_ file: FileReference, from source: UIView) {
        let backend = viewModel.backend
        let name = MediaTileReading.name(of: file)
        Task { [weak self] in
            do {
                let folder = FileManager.default.temporaryDirectory
                    .appendingPathComponent("named-media-share", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let target = folder.appendingPathComponent(name)
                try await backend.fetchFile(file, to: target)
                guard let self else { return }
                ClipExport.share(target, from: self, source: source)
            } catch {
                MidgarLog.error("could not fetch \(name): \(error)", category: .ui)
                Theme.Haptics.error()
                self?.presentToast(Model3DReading.words(Model3DFailure(error), name: name))
            }
        }
    }
}

/// Where an open model stands.
extension ChatViewController {
    /// The narrowest page that is shared by a chat and a model, and the chat's part of it.
    private static let sharedWidth: CGFloat = 700
    private static let chatShare: CGFloat = 0.5

    private var hasRoomBeside: Bool {
        traitCollection.horizontalSizeClass == .regular && traitCollection.verticalSizeClass == .regular
            && view.bounds.width >= Self.sharedWidth
    }

    func stand(_ frame: Model3DFrameView, file: FileReference, held: Model3DShelf.Held) {
        let inspector = workspace?.inspector.isInstalled == true ? workspace?.inspector : nil
        let screen = Model3DViewController(frame, isPanel: inspector == nil && hasRoomBeside)
        screen.backend = viewModel.backend
        screen.onShare = { [weak self] file, source in self?.shareModel(file, from: source) }
        screen.onClose = { [weak self] in self?.modelDesk.close() }
        screen.onGone = { [weak self] in self?.modelDesk.closed() }
        openModel = screen
        if let inspector {
            inspector.show(screen)
        } else if hasRoomBeside {
            layBeside(screen)
        } else {
            layOver(screen)
        }
    }

    func standing(became file: FileReference, held: Model3DShelf.Held) { openModel?.relabel() }

    func putAwayModel() {
        guard let screen = openModel else { return }
        openModel = nil
        if let inspector = workspace?.inspector, inspector.isInstalled, inspector.navigation.viewControllers.contains(screen) {
            return inspector.show(inspectorRoot())
        }
        guard let panel = modelPanel else {
            screen.onGone = nil
            return screen.dismiss(animated: true)
        }
        modelPanel = nil
        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            panel.view.alpha = 0
            panel.view.transform = CGAffineTransform(translationX: 40, y: 0)
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        } completion: { _ in
            panel.willMove(toParent: nil)
            panel.view.removeFromSuperview()
            panel.removeFromParent()
        }
    }

    /// The same model on a page of another shape.
    private func standAnew(_ frame: Model3DFrameView) {
        guard let file = frame.surface.file, let held = frame.surface.held, modelDesk.open === frame else { return }
        frame.removeFromSuperview()
        stand(frame, file: file, held: held)
    }

    private func layOver(_ screen: Model3DViewController) {
        screen.modalPresentationStyle = .fullScreen
        if let card = modelDesk.card(for: screen.model.surface.file) {
            screen.preferredTransition = .zoom { [weak card] _ in card }
        }
        frontmostPresented.present(screen, animated: true)
    }

    private func layBeside(_ screen: Model3DViewController) {
        let panel = screen
        modelPanel = panel
        addChild(panel)
        panel.view.translatesAutoresizingMaskIntoConstraints = false
        panel.view.layer.cornerRadius = Theme.Radius.bubble
        panel.view.layer.cornerCurve = .continuous
        panel.view.clipsToBounds = true
        view.addSubview(panel.view)
        let edge = Theme.Spacing.m
        NSLayoutConstraint.activate([
            panel.view.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: Theme.Spacing.xs),
            panel.view.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -max(edge, view.safeAreaInsets.bottom)),
            panel.view.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: edge / 2),
            panel.view.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -edge),
        ])
        panel.didMove(toParent: self)
        panel.view.alpha = 0
        UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            panel.view.alpha = 1
            self.view.setNeedsLayout()
            self.view.layoutIfNeeded()
        }
    }

    /// Gives the open model its part of the page on every layout pass, and moves it over the chat when
    /// the page has become too narrow to share. Answers whether the page is shared.
    func shareRoomWithModel() -> Bool {
        guard let panel = modelPanel else { return false }
        guard hasRoomBeside else {
            modelPanel = nil
            panel.willMove(toParent: nil)
            panel.view.removeFromSuperview()
            panel.removeFromParent()
            DispatchQueue.main.async { [weak self] in self?.standAnew(panel.model) }
            return false
        }
        let system = view.safeAreaInsets.right - additionalSafeAreaInsets.right
        let wanted = max(0, (view.bounds.width * (1 - Self.chatShare)).rounded() - system)
        if abs(additionalSafeAreaInsets.right - wanted) > 0.5 { additionalSafeAreaInsets.right = wanted }
        return true
    }

    #if DEBUG
        /// `TAILSCODE_MODEL=open|live|turn|play|press:NAME|room|close`, parted by commas, drives the last model of the chat once
        /// it is read, so a device nobody is holding shows it live, open, named or in the room. A filmed chat takes its steps
        /// from its scene (`FilmScenes.model`).
        private func openModelForHarness(_ file: FileReference) {
            let environment = ProcessInfo.processInfo.environment
            guard let what = environment["TAILSCODE_MODEL"], environment["TAILSCODE_FILM"] == nil, !Self.harnessOpened else { return }
            Self.harnessOpened = true
            Task { [weak self] in
                for _ in 0..<120 where Model3DShelf.shared.held(for: file) == nil {
                    try? await Task.sleep(for: .milliseconds(250))
                }
                try? await Task.sleep(for: .seconds(1.5))
                for step in what.split(separator: ",") {
                    self?.driveModel(String(step))
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }

        /// One step on the last model this device can draw.
        func driveModel(_ step: String) {
            guard let file = modelFiles.last(where: { Model3DShelf.shared.held(for: $0) != nil }) else { return }
            let shown = collectionView.visibleCells.compactMap { ($0 as? Model3DCell)?.model }
                .first { $0.surface.file.map(Model3DShelf.key) == Model3DShelf.key(file) }
            let surface = (modelDesk.open ?? shown)?.surface
            switch step.split(separator: ":").first.map(String.init) {
            case "open": modelDesk.open(file)
            case "live": surface?.wake()
            case "turn": surface?.nudge(across: 0.22, down: 0.05)
            case "spin": if let surface { Task { await Self.spin(surface) } }
            case "play": surface?.play(true)
            case "press": modelDesk.press(String(step.dropFirst(6)))
            case "room": openModel?.standInRoom()
            case "close": modelDesk.close()
            default: break
            }
            MidgarLog.info("harness model \(step)", category: .ui)
        }

        /// Turns the model for three seconds without a pause and logs how many frames it drew: the display's
        /// own rate when the drawing keeps up.
        private static func spin(_ surface: Model3DSurface) async {
            let (begun, before) = (CACurrentMediaTime(), surface.framesDrawn)
            while CACurrentMediaTime() - begun < 3 {
                surface.nudge(across: 0.006, down: 0)
                try? await Task.sleep(for: .milliseconds(3))
            }
            let rate = Double(surface.framesDrawn - before) / (CACurrentMediaTime() - begun)
            MidgarLog.info("harness model drew \(Int(rate.rounded())) frames a second", category: .performance)
        }

        nonisolated(unsafe) private static var harnessOpened = false
    #endif
}
