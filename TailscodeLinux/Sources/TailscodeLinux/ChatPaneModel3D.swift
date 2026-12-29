import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

/// The narrowest pane a model stands at the side of; in a slimmer one it stands under the transcript.
private let model3DSideWidth: Int32 = 820

extension ChatPane {
    /// The rows that show a model the shelf has learned of are drawn again.
    func modelSettled(_ key: String) {
        let shows: (TranscriptRow) -> Bool = { row in
            guard case .file(let file, let mine) = row.kind, !mine else { return false }
            return Model3DShelf.key(file) == key
        }
        guard !placeholderShown, renderedRows.contains(where: shows) else { return }
        holdScrollAnchor()
        replaceRows(where: shows)
    }

    func putInComposer(_ part: String) {
        let text = composerText()
        let before = Array(text.unicodeScalars).prefix(editor.cursor).last.map(Character.init)
        insertAtCaret(Model3DMention.insertion(of: part, after: before))
    }

    func takeFromComposer(_ part: String) {
        let text = composerText()
        guard let range = Model3DMention.range(of: part, in: text) else { return }
        let start = text.unicodeScalars.distance(from: text.startIndex, to: range.lowerBound)
        editor.delete(start..<start + text.unicodeScalars.distance(from: range.lowerBound, to: range.upperBound))
    }

    /// Stands a widget beside the transcript, or takes it away again: at its side where the pane is
    /// wide enough, under it where it is not.
    func stand(_ widget: UnsafeMutablePointer<GtkWidget>?) {
        guard let paned = transcriptPaned else { return }
        gtk_paned_set_end_child(op(paned), widget)
        guard widget != nil else { return }
        gtk_paned_set_resize_end_child(op(paned), 1)
        gtk_paned_set_shrink_end_child(op(paned), 0)
        turnTranscriptPaned(isFresh: true)
    }

    /// The pane changed its size with a model open.
    func turnTranscriptPaned(isFresh: Bool = false) {
        guard let paned = transcriptPaned, gtk_paned_get_end_child(op(paned)) != nil else { return }
        let width = gtk_widget_get_width(root)
        let way = width >= model3DSideWidth ? GTK_ORIENTATION_HORIZONTAL : GTK_ORIENTATION_VERTICAL
        let isTurned = isFresh || gtk_orientable_get_orientation(op(paned)) != way
        guard isTurned || models3D.owesShare else { return }
        models3D.owesShare = isTurned
        if isTurned { gtk_orientable_set_orientation(op(paned), way) }
        let room = way == GTK_ORIENTATION_HORIZONTAL ? width : gtk_widget_get_height(paned)
        gtk_paned_set_position(op(paned), room * 52 / 100)
    }
}

extension ChatPane {
    /// `model3d=<what>` in ``MainWindow/drive()``: `open=N` stands the Nth model of the transcript
    /// beside it, `close` puts it away, `turn=X,Y` turns the standing one by that share of its frame,
    /// `home` turns it back, `press=NAME` presses a part of it, `width=N` makes the window
    /// that wide, `play` starts or stops it, and `say` prints what stands.
    func driveModel3D(_ words: String) {
        let parts = words.split(separator: "=", maxSplits: 1).map(String.init)
        let value = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "open":
            let files = renderedRows.compactMap { row -> FileReference? in
                guard case .file(let file, _) = row.kind, MediaKind.of(file) == .model else { return nil }
                return file
            }
            guard let number = Int(value), files.indices.contains(number) else { return }
            models3D.open(files[number])
        case "close": models3D.close()
        case "turn":
            let numbers = value.split(separator: ",").compactMap { Double($0) }
            guard numbers.count == 2 else { return }
            models3D.standing?.turn(across: numbers[0], down: numbers[1])
        case "home": models3D.standing?.goHome()
        case "press": models3D.standing?.onTap?(value)
        case "width":
            guard let width = Int32(value), let window = gtk_widget_get_root(root) else { return }
            let held = UnsafeMutableRawPointer(window)
            gtk_window_set_default_size(ptr(held), width, gtk_widget_get_height(ptr(held)))
        case "play": models3D.standing.map { $0.play(!$0.isPlaying) }
        default:
            let view = models3D.standing
            let names = view?.partNames.joined(separator: ", ") ?? "-"
            FileHandle.standardOutput.write(
                Data("MODEL3D \(view.map { MediaTileReading.name(of: $0.file) } ?? "none") live=\(view?.isLive ?? false) \(view?.pulse ?? "") parts=\(names)\n".utf8))
        }
    }
}
