import TailscodeCore
import UIKit

extension VideoForgeViewController {
    var galleryIsHere: Bool {
        guard let endpoint = runner.endpoint else { return false }
        let library = ImageStudio.shared.library
        return !library.isEmpty
            && ImageGenEndpoint(sharing: endpoint).displayHost == library.endpoint.displayHost
    }

    /// What the slot wears: the picture the clip opens on, the last frame of the clip it continues
    /// (its poster until that is read), or the invitation to choose one. One decision, three
    /// sources, and it says which.
    private func startFromThumbnail(_ frame: ForgeFrame) -> UIImage? {
        if frame.isClipEnd { return board.continuing.flatMap { picture(of: $0, endFrame: true) } }
        return openingReference.flatMap { intake.thumbs.picture(of: $0, in: ImageStudio.shared.library) }
    }

    /// The picture the next clip opens on, by the name the picture lane knows it by. Nil for the end of
    /// another clip.
    var openingReference: ImageGenReference? {
        switch board.recipe.frame {
        case .file(let path): return ImageGenReference(path: path, kept: nil)
        case .kept(let name):
            return ImageStudio.shared.library.items.first { $0.annotatedName == name }
                .map { ImageGenReference(path: "", kept: $0) }
        case .clipEnd, nil: return nil
        }
    }

    func updateStartFrom() {
        let frame = board.recipe.frame
        startFrom.wear(
            frame.flatMap(startFromThumbnail),
            symbol: frame == nil ? StudioStartSlot.empty : (frame?.isClipEnd == true ? "film" : "photo"),
            holding: frame == nil ? 0 : 1)
        startFrom.menu = startFromMenu()
        startFrom.accessibilityLabel = ForgeField.frame.label
        startFrom.accessibilityValue =
            frame.map { "\(board.continuing?.title ?? $0.label), \($0.detail)" } ?? ForgeWords.frameUnset
        startFrom.accessibilityHint = ForgeWords.frameHint
    }

    /// The doors a first frame can come through: the pictures on this device, the camera, a file,
    /// the clipboard, the machine's own gallery — and the end of a clip already made, which
    /// continues it. Letting go of the frame is one row.
    private func startFromMenu() -> UIMenu {
        var children: [UIMenuElement] = ImageChip.sourceActions(available: intake.available) {
            [weak self] source in self?.intake.present(source)
        }
        let clips = board.history.filter { board.canContinue($0) }.prefix(3).map { entry in
            UIAction(
                title: ForgeWords.continueTitle(entry), subtitle: ForgeWords.continueHint,
                image: UIImage(systemName: "film")
            ) { [weak self] _ in
                guard let asset = entry.asset else { return }
                Theme.Haptics.selection()
                self?.runner.start(from: .clipEnd(asset))
            }
        }
        if !clips.isEmpty {
            children.append(UIMenu(title: "", options: .displayInline, children: clips))
        }
        if board.recipe.frame != nil {
            children.append(
                UIAction(
                    title: ForgeWords.noFrameTitle, image: UIImage(systemName: "xmark.circle"),
                    attributes: .destructive
                ) { [weak self] _ in
                    Theme.Haptics.tap()
                    self?.runner.start(from: nil)
                })
        }
        return UIMenu(title: ForgeField.frame.label, children: children)
    }

    func presentLibraryPicker() {
        let studio = ImageStudio.shared
        let picker = ImageLibraryPickerViewController(studio: studio) { [weak self] exhibit in
            guard let self,
                let opening = exhibit.opening(
                    on: self.runner.endpoint, from: studio.endpoint,
                    localPath: studio.localPath(of: exhibit), facts: studio.facts(of: exhibit))
            else { return }
            self.runner.start(from: opening.frame, width: opening.width, height: opening.height)
        }
        present(UINavigationController(rootViewController: picker), animated: true)
    }
}
