import CodingAgentKit
import TailscodeCore
import UIKit

extension ChatViewController: PictureGalleryCellDelegate {
    func pictureGalleryCell(_ cell: PictureGalleryCell, didTapPictureAt index: Int) {
        let shelf = pictureShelf(of: cell)
        let items = galleryImages(on: shelf)
        guard !items.isEmpty, let rowID = rowID(of: cell, on: shelf) else { return }
        let start = items.firstIndex { $0.id == Self.pictureID(row: rowID, index: index) } ?? 0
        openViewer(items, at: start)
    }

    func pictureGalleryCell(
        _ cell: PictureGalleryCell, menuFor payload: ImagePayload, from view: UIView
    ) -> UIMenu {
        imageMenu(for: payload, from: view)
    }
}

extension ChatViewController: ImageBubbleCellDelegate {
    func imageBubbleCell(_ cell: ImageBubbleCell, didTap image: UIImage, from view: UIView) {
        let shelf = pictureShelf(of: cell)
        let items = galleryImages(on: shelf)
        let id = rowID(of: cell, on: shelf)
        let start = items.firstIndex { $0.id == id } ?? 0
        guard !items.isEmpty else { return }
        openViewer(items, at: start)
    }

    private func openViewer(_ items: [GalleryImage], at start: Int) {
        var companion = ImageViewerViewController.Companion()
        companion.album = pictureSource.map {
            PictureAlbum(messages: $0.messages, turnOpen: $0.turnOpen, scans: segmentMemo.scans)
        }
        companion.openFeed = { [weak self] turn in self?.openPictureFeed(turn) }
        present(
            ImageViewerViewController(
                items: items, startIndex: start, backend: viewModel.backend, homes: pictureHomes, companion: companion),
            animated: false)
    }

    /// Opens what the model saw in one turn, and follows it while the turn runs.
    func openPictureFeed(_ turn: String) {
        guard let feed = readPictureFeed(turn), feed.count > 0 else { return }
        let sheet = PictureFeedViewController.sheet(
            feed, backend: viewModel.backend, prompt: pictureSource?.messages.first { $0.id == turn }?.text)
        pictureFeedLine = nil
        pictureFeed = sheet.viewControllers.first as? PictureFeedViewController
        view.endEditing(true)
        present(sheet, animated: true)
    }

    private func readPictureFeed(_ turn: String) -> PictureFeed? {
        pictureSource.flatMap { TurnPictures.feed(turn: turn, in: $0.messages, turnOpen: $0.turnOpen) }
    }

    /// Hands the open feed its turn again when the transcript has moved on: only when the line that
    /// opens it says something new, so a word of an answer costs nothing.
    func refreshPictureFeed() {
        guard let screen = pictureFeed, screen.isOpenTurn,
            case .pictureFeed(let line)? = rowsByID["seen:" + screen.turn]?.content, line != pictureFeedLine
        else { return }
        pictureFeedLine = line
        readPictureFeed(screen.turn).map(screen.update)
    }

    func imageBubbleCell(_ cell: ImageBubbleCell, menuFor payload: ImagePayload) -> UIMenu {
        imageMenu(for: payload, from: cell)
    }

    /// What a long-press on a picture offers, named for the file it is a picture of.
    /// The same verbs, in Core's order, on a lone picture and on every tile of a strip.
    fileprivate func imageMenu(for payload: ImagePayload, from source: UIView) -> UIMenu {
        let own = PictureVerbs.touch(for: payload.file).filter { $0.errand == nil }.map { verb in
            UIAction(title: verb.title, image: UIImage(systemName: verb.symbol)) {
                [weak self, weak source] _ in
                guard let self, let source else { return }
                self.perform(verb, on: payload, from: source)
            }
        }
        let studio = StudioCourier.rows(StudioErrand.picture) { [weak self] errand in
            guard let self else { return }
            self.withWhole(payload) { chat, whole in
                StudioCourier.carry(whole, for: errand, over: chat) { [weak chat] in chat?.presentToast($0) }
            }
        }
        return UIMenu(title: payload.filename, children: own + [studio])
    }

    private func perform(_ verb: PictureVerb, on payload: ImagePayload, from source: UIView) {
        switch verb {
        case .saveToPhotos: withWhole(payload) { $0.saveToPhotos($1) }
        case .copy:
            withWhole(payload) { _, whole in
                ImageExport.copy(whole)
                Theme.Haptics.success()
            }
        case .saveToFiles: withWhole(payload) { [weak source] in $0.exportToFiles($1, from: source ?? $0.view) }
        case .share: withWhole(payload) { [weak source] in $0.shareImage($1, from: source ?? $0.view) }
        case .copyLink:
            UIPasteboard.general.string = payload.webURL?.absoluteString
            Theme.Haptics.success()
        case .openInBrowser: payload.webURL.map(openWebLink)
        case .open, .saveToDownloads, .copyPath, .editInStudio, .animateInStudio: break
        }
    }

    /// Runs `act` with the picture's own file, fetched first when the tile was drawn from a small
    /// copy. A fetch long enough to be noticed says so, and one that fails hands over nothing.
    func withWhole(_ payload: ImagePayload, _ act: @escaping (ChatViewController, ImagePayload) -> Void) {
        let backend = viewModel.backend
        let word = Task { [weak self] in
            try await Task.sleep(for: .milliseconds(400))
            self?.presentToast(Localized.text("Fetching…"))
        }
        Task { [weak self] in
            let whole = await AttachmentImageStore.shared.whole(payload, using: backend)
            word.cancel()
            guard let self else { return }
            guard let whole else {
                Theme.Haptics.error()
                self.presentToast(String(localized: "Couldn't load \(payload.filename)"))
                return
            }
            act(self, whole)
        }
    }

    /// Every picture in the conversation, in the order it was said, so the
    /// viewer can swipe across the whole chat from whichever one was tapped. A strip contributes
    /// each of its pictures, named by the strip's row and the picture's place in it.
    fileprivate func galleryImages(
        on shelf: (list: UICollectionView, ids: [String], rows: [String: ChatRow])
    ) -> [GalleryImage] {
        shelf.ids.flatMap { id -> [GalleryImage] in
            let rowsByID = shelf.rows
            if case .image(let file)? = rowsByID[id]?.content {
                return [GalleryImage(id: id, file: file, localData: nil)]
            }
            if case .pictures(let files)? = rowsByID[id]?.content {
                return files.enumerated().map { index, file in
                    GalleryImage(id: Self.pictureID(row: id, index: index), file: file, localData: nil)
                }
            }
            guard id.hasPrefix("pending:"), id.contains(":img"),
                let echo = viewModel.pendingSends.first(where: {
                    id.hasPrefix("pending:\($0.id.uuidString):img")
                }),
                let index = Int(id.components(separatedBy: ":img").last ?? ""),
                echo.pictures.indices.contains(index)
            else { return [] }
            let attachment = echo.pictures[index]
            return [
                GalleryImage(
                    id: id,
                    file: FileReference(
                        path: nil, mime: attachment.mime,
                        url: "pending:\(echo.id.uuidString):\(index)",
                        filename: attachment.filename),
                    localData: attachment.data)
            ]
        }
    }

    fileprivate func rowID(
        of cell: UICollectionViewCell, on shelf: (list: UICollectionView, ids: [String], rows: [String: ChatRow])
    ) -> String? {
        shelf.list.indexPath(for: cell).flatMap { shelf.ids.indices.contains($0.item) ? shelf.ids[$0.item] : nil }
    }

    fileprivate static func pictureID(row: String, index: Int) -> String { "\(row)#\(index)" }

    /// The row a gallery picture is drawn in and its place among that row's pictures: a lone
    /// picture is its row, a strip's picture is its row and a number.
    private func pictureAddress(_ id: String, in rowsByID: [String: ChatRow]) -> (row: String, index: Int) {
        if rowsByID[id] != nil { return (id, 0) }
        guard let mark = id.lastIndex(of: "#"), let index = Int(id[id.index(after: mark)...]) else {
            return (id, 0)
        }
        return (String(id[..<mark]), index)
    }

    /// Where a picture of this conversation stands right now, asked by the viewer each time it
    /// needs to know: when it opens out of a tile and when it puts a picture back.
    var pictureHomes: (String) -> PictureHome? {
        { [weak self] id in
            guard let self else { return nil }
            let shelf = self.pictureShelf(of: nil)
            let address = self.pictureAddress(id, in: shelf.rows)
            guard let item = shelf.ids.firstIndex(of: address.row),
                let cell = shelf.list.cellForItem(at: IndexPath(item: item, section: 0)) as? PictureHoming
            else { return nil }
            return cell.pictureHome(at: address.index)
        }
    }

    func saveToPhotos(_ payload: ImagePayload) {
        Task { [weak self] in
            switch await ImageExport.saveToPhotos(payload) {
            case .saved:
                Theme.Haptics.success()
                self?.presentToast(String(localized: "Saved to Photos"))
            case .denied:
                Theme.Haptics.warning()
                self?.presentToast(
                    String(localized: "Allow photo access in Settings to save pictures."))
            case .failed:
                Theme.Haptics.error()
                self?.presentToast(String(localized: "Couldn't save to Photos"))
            }
        }
    }

    private func exportToFiles(_ payload: ImagePayload, from source: UIView) {
        guard let url = ImageExport.temporaryFile(payload) else {
            presentToast(String(localized: "Couldn't export the picture."))
            return
        }
        let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        picker.popoverPresentationController?.sourceView = source
        picker.popoverPresentationController?.sourceRect = source.bounds
        present(picker, animated: true)
    }

    private func shareImage(_ payload: ImagePayload, from source: UIView) {
        let item: Any = ImageExport.temporaryFile(payload) ?? payload.image
        let sheet = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = source
        sheet.popoverPresentationController?.sourceRect = source.bounds
        present(sheet, animated: true)
    }
}

extension ChatViewController: TextBubbleCellDelegate {
    func textBubbleCell(_ cell: TextBubbleCell, took act: CleanMark.Choice.Act, onCleanMark address: URL) {
        takeCleanMark(act, at: address)
    }

    func textBubbleCell(_ cell: TextBubbleCell, didTapLink url: URL) {
        if let row = Self.promptFoldRow(url) {
            togglePromptFold(row)
            return
        }
        if let path = TextBubbleCell.path(fromActionURL: url) {
            if DocumentKind.of(path: path) != nil { return openDocument(path) }
            presentPathActions(path, from: cell)
            return
        }
        if let chat = PeerChatRef.sessionID(in: url) {
            openLinkedChat(chat)
            return
        }
        openWebLink(url)
    }

    /// Every link here originates in model or tool output, and the markdown
    /// renderer preserves both an arbitrary label and an arbitrary scheme — so
    /// a transcript can present "docs" over `sms:`, `facetime:` or another
    /// app's deep link. Web links open in the app that claims them or in-app; anything else has to be
    /// confirmed against its real destination before it leaves the app.
    func openWebLink(_ url: URL) {
        switch url.scheme?.lowercased() {
        case "http", "https":
            WebLink.open(url, from: self)
        default:
            confirmExternalOpen(url)
        }
    }

    private func confirmExternalOpen(_ url: URL) {
        let sheet = UIAlertController(
            title: String(localized: "Open outside Tailscode?"),
            message: url.absoluteString, preferredStyle: .alert)
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.addAction(
            UIAlertAction(title: String(localized: "Open"), style: .default) { _ in
                UIApplication.shared.open(url)
            })
        sheet.addAction(
            UIAlertAction(title: String(localized: "Copy link"), style: .default) { [weak self] _ in
                UIPasteboard.general.string = url.absoluteString
                self?.presentToast(String(localized: "Link copied."))
            })
        present(sheet, animated: true)
    }

    private func presentPathActions(_ path: String, from source: UIView) {
        Theme.Haptics.tap()
        let sheet = UIAlertController(title: path, message: nil, preferredStyle: .actionSheet)
        sheet.addAction(
            UIAlertAction(title: String(localized: "Copy path"), style: .default) { [weak self] _ in
                UIPasteboard.general.string = path
                Theme.Haptics.success()
                self?.presentToast(String(localized: "Path copied."))
            })
        sheet.addAction(
            UIAlertAction(title: String(localized: "Add to message"), style: .default) {
                [weak self] _ in
                self?.composer.appendPath(path)
            })
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = source
        sheet.popoverPresentationController?.sourceRect = source.bounds
        present(sheet, animated: true)
    }
}
