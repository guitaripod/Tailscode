import CodingAgentKit
import TailscodeCore
import UIKit

/// The documents a chat names: their cards, and the reader behind each.
extension ChatViewController {
    func documentCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, _ file: FileReference, row: ChatRow
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: DocumentCardCell.reuseID, for: indexPath) as! DocumentCardCell
        let path = file.path ?? ""
        let profileID = viewModel.contextID
        cell.onOpen = { [weak self] card in self?.openDocument(path, growingOutOf: card) }
        cell.onRetry = { [weak self] in
            DocumentShelf.shared.read(path, on: profileID, named: row.id, backend: self?.viewModel.backend, again: true)
        }
        cell.onResized = { [weak self] in self?.remeasureRow(row.id) }
        cell.onMenu = { [weak self] in self?.documentMenu(path) }
        cell.configure(path: path, profileID: profileID, isListed: standsAmongDocuments(row.id))
        DocumentShelf.shared.read(path, on: profileID, named: row.id, backend: viewModel.backend)
        return cell
    }

    /// Whether the row next to this one is a document too.
    private func standsAmongDocuments(_ id: String) -> Bool {
        guard let index = orderIndex(of: id) else { return false }
        return [index - 1, index + 1].contains { at in
            guard renderedIDOrder.indices.contains(at), case .file(let file)? = rowsByID[renderedIDOrder[at]]?.content else {
                return false
            }
            return MediaKind.of(file) == .document
        }
    }

    private func documentMenu(_ path: String) -> UIMenu {
        UIMenu(
            title: path,
            children: [
                UIAction(title: String(localized: "Copy path"), image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                    UIPasteboard.general.string = path
                    Theme.Haptics.success()
                    self?.presentToast(String(localized: "Path copied."))
                },
                UIAction(title: String(localized: "Add to message"), image: UIImage(systemName: "text.badge.plus")) { [weak self] _ in
                    self?.composer.appendPath(path)
                },
            ] + DownloadDesk.menu(for: DownloadSubject(path: path, on: viewModel.contextID)))
    }

    /// Opens a document beside the chat where there is a page for it, and over it everywhere else.
    func openDocument(_ path: String, growingOutOf card: UIView? = nil) {
        Theme.Haptics.tap()
        let reader = DocumentReaderViewController(
            DocumentPlace(
                path: path, profileID: viewModel.contextID, backend: viewModel.backend, project: viewModel.session.directory))
        let inspector = workspace?.inspector.isInstalled == true ? workspace?.inspector : nil
        let leave: (@escaping () -> Void) -> Void = { [weak self] then in
            if inspector != nil { return then() }
            self?.dismiss(animated: true, completion: then)
        }
        reader.onQuote = { [weak self] words in leave { self?.composer.insertText(words) } }
        reader.onName = { [weak self] path in leave { self?.composer.appendPath(path) } }
        guard let inspector else { return DocumentReaderViewController.present(reader, from: self, growingOutOf: card) }
        reader.onClose = { [weak self, weak inspector] in
            guard let self else { return }
            inspector?.show(self.inspectorRoot())
        }
        inspector.show(reader)
    }
}
