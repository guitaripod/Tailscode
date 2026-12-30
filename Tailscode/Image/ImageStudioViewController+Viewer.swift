import CodingAgentKit
import TailscodeCore
import UIKit

/// Every picture on the shelf at full size, in the chat's own gallery: a picture this app made deserves
/// the same zoom, the same Live Text and the same ways out as one the agent handed over.
extension ImageStudioViewController {
    func openStage() {
        guard let exhibit = stood else { return }
        Theme.Haptics.tap()
        shelf.rack.setOpen(false, animated: false)
        open(exhibit)
    }

    func openTile(_ id: String) {
        guard let exhibit = studio.entry(id)?.exhibit else { return }
        open(exhibit)
    }

    /// Opens the viewer on a picture, with the rest of the shelf as its other pages. Opened from the
    /// stage it flies out of it and takes it along: closing it leaves there whatever was being looked
    /// at. Opened from a tile it comes out of the tile and leaves the stage alone.
    func open(_ exhibit: ImageGenExhibit) {
        let shelved = studio.entries.compactMap(\.exhibit)
        let exhibits = shelved.contains { $0.id == exhibit.id } ? shelved : [exhibit]
        let pages = Dictionary(exhibits.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let takesStage: Bool
        if case .showing(let shown) = desk.stage { takesStage = shown.id == exhibit.id } else { takesStage = false }
        var companion = ImageViewerViewController.Companion()
        companion.name = { [weak self] page in pages[page].flatMap { self?.studio.fileName(of: $0) } }
        companion.menu = { [weak self] page, leaving in
            pages[page].flatMap { self?.viewerMenu(for: $0, leaving: leaving) }
        }
        companion.small = { [weak self] page in
            guard let self, let shown = pages[page] else { return nil }
            if let held = self.studio.small(for: shown) ?? self.studio.bitmap(for: shown) { return UIImage(cgImage: held) }
            return await StudioTileCell.small(item: shown.item, path: self.studio.localPath(of: shown), from: self.library)
        }
        if takesStage {
            companion.turned = { [weak self] page in
                guard let self, let shown = pages[page] else { return }
                self.studio.show(shown)
                self.view.layoutIfNeeded()
            }
        }
        let viewer = ImageViewerViewController(
            items: exhibits.map { shown in
                let name = studio.fileName(of: shown)
                return GalleryImage(
                    id: shown.id,
                    file: FileReference(
                        path: shown.id, mime: "image/" + (name as NSString).pathExtension,
                        url: "studio:" + shown.id, filename: name),
                    localData: nil)
            },
            startIndex: exhibits.firstIndex { $0.id == exhibit.id } ?? 0, backend: nil,
            homes: { [weak self] page in
                guard let self else { return nil }
                return takesStage ? self.stageHome(of: page) : self.shelf.home(of: page)
            },
            companion: companion,
            fetch: { [weak self] page in
                guard let shown = pages[page.id] else { return nil }
                return await self?.bytes(of: shown)
            })
        present(viewer, animated: true)
    }

    /// The stage as the place a page came from and goes back to, while it is showing that one.
    private func stageHome(of page: String) -> PictureHome? {
        guard case .showing(let exhibit) = desk.stage, exhibit.id == page else { return nil }
        let picture = stage.pictureView
        let image = studio.bitmap(for: exhibit) ?? studio.small(for: exhibit)
        return PictureHome(
            view: picture, pixels: picture.bounds, cornerRadius: stage.pictureCorner,
            image: image.map(UIImage.init(cgImage:)))
    }

    /// A page's own bytes, and the stage's size of them kept while they are here, so leaving on that
    /// page finds the stage already holding it.
    private func bytes(of exhibit: ImageGenExhibit) async -> Data? {
        if let item = exhibit.item { library.describe(item) }
        let data: Data?
        if let path = studio.localPath(of: exhibit) {
            data = await Task.detached(priority: .userInitiated) {
                FileManager.default.contents(atPath: path)
            }.value
        } else if let item = exhibit.item {
            data = await library.original(of: item)
        } else {
            data = nil
        }
        guard let data else { return nil }
        let bitmap = await Task.detached(priority: .userInitiated) { ImageStudio.stageBitmap(data) }.value
        if let bitmap { studio.keep(bitmap, as: exhibit.id) }
        return data
    }

    /// What a page offers beyond the viewer's own controls. Whatever makes or changes something leaves
    /// the viewer first, because the studio is where it happens.
    private func viewerMenu(
        for exhibit: ImageGenExhibit, leaving: @escaping (@escaping () -> Void) -> Void
    ) -> UIMenu {
        func section(_ actions: [ImageGenAction]) -> UIMenu {
            UIMenu(
                options: .displayInline,
                children: actions.map { action in
                    UIAction(
                        title: studio.title(of: action, on: exhibit) ?? action.phoneTitle,
                        image: UIImage(systemName: action.symbol)
                    ) { [weak self] _ in leaving { self?.perform(action, on: exhibit) } }
                })
        }
        func going(_ title: String, _ symbol: String, _ act: @escaping () -> Void) -> UIAction {
            UIAction(title: title, image: UIImage(systemName: symbol)) { _ in leaving(act) }
        }
        let on = UIMenu(
            options: .displayInline,
            children: section([.reference]).children + [
                going(ForgeWords.animateTitle, "film") { [weak self] in self?.animate(exhibit) },
                going(StudioMarkupWords.title, StudioMarkupWords.symbol) { [weak self] in
                    self?.markUp(exhibit)
                },
            ])
        let best = studio.maxTitle(of: exhibit).map { title in
            going(title, CloudWords.maxSymbol) { [weak self] in self?.studio.paintInMax(exhibit) }
        }
        let making = section(studio.hasWords(exhibit) ? [.again, .several, .recall] : []).children
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: Array(making.prefix(1)) + (best.map { [$0] } ?? []) + making.dropFirst()),
            UIMenu(options: .displayInline, children: otherPainterRows(exhibit, leaving: leaving)),
            on,
            UIMenu(options: .displayInline, children: copyRows(exhibit)),
            exhibit.cloud == nil
                ? section([desk.isHidden(exhibit) ? .unhide : .hide]) : cloudSection(for: exhibit, leaving: leaving),
        ])
    }

    private func cloudSection(
        for exhibit: ImageGenExhibit, leaving: @escaping (@escaping () -> Void) -> Void
    ) -> UIMenu {
        var rows: [UIMenuElement] = []
        if case .made(let picture) = exhibit, CloudReportViewController.isPossible {
            rows.append(
                UIAction(title: CloudWords.reportTitle, image: UIImage(systemName: "exclamationmark.bubble")) {
                    [weak self] _ in leaving { self?.report(picture) }
                })
        }
        rows.append(
            UIAction(title: CloudWords.deleteTitle, image: UIImage(systemName: "trash"), attributes: .destructive) {
                [weak self] _ in leaving { self?.askToDelete(exhibit) }
            })
        return UIMenu(options: .displayInline, children: rows)
    }
}

/// The viewer under the keys of the screen it was opened from, which keeps the focus while it is up: Space
/// closes what Space opened, and the rest is what the viewer's own controls do.
extension ImageViewerViewController {
    func offers(_ key: StudioKey) -> Bool {
        switch key {
        case .open, .close, .previousTile, .nextTile, .save, .copy: return presentedViewController == nil
        default: return false
        }
    }

    func perform(_ key: StudioKey) {
        switch key {
        case .open, .close: dismissViewer()
        case .previousTile: turn(by: -1)
        case .nextTile: turn(by: 1)
        case .save: save()
        case .copy: copyImage()
        default: break
        }
    }
}
