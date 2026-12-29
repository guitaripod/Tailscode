import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// The pictures the next render starts from, and every way one gets there: a file, a drop, a paste,
/// or a picture already on the shelf.
extension DrawPane {
    /// The start-from slot lives at the dock's leading edge; files dropped on it or on the dock
    /// are starts.
    func buildSlot() {
        gtk_box_append(ptr(dock.slotHolder), slotView.widget)
        slotView.acceptDrops { [weak self] paths in
            Gtk.onMain { [weak self] in self?.attachFiles(paths) }
        }
        Gtk.acceptFileDrops(on: dock.root) { [weak self] paths in
            Gtk.onMain { [weak self] in self?.attachFiles(paths) }
        }
    }

    /// The slot wears the first picture the render starts from, with a count when there are more.
    func refreshSlot() {
        let references = slot.references
        slotView.apply(
            count: references.count, bits: references.first.map(startBits(for:)) ?? 0,
            tooltip: references.first.map(ImageGenWords.referenceHint) ?? StudioWords.startFromHint)
    }

    /// What the slot draws for a picture: its own pixels when they are held already, the shelf's
    /// small copy of one the machine keeps, which is larger than the slot, else its own, brought.
    private func startBits(for reference: ImageGenReference) -> UInt {
        let held = studio.pictures.bits(reference.id)
        if held != 0 { return held }
        if let kept = reference.kept, let small = studio.library.textures[kept.id], small != 0 {
            return small
        }
        return studio.bits(for: reference)
    }

    /// Where a picture to start from can come from, and which of the ones held can be let go of.
    /// Always the same meaning: hand the render one more picture to work from.
    func referenceRows() -> [(title: String, detail: String?, action: @Sendable () -> Void)] {
        let pane = Weak(self)
        var rows: [(title: String, detail: String?, action: @Sendable () -> Void)] = []
        let held = slot.references
        rows.append(
            (
                title: held.isEmpty ? ImageGenReferenceSource.files.title : ImageGenWords.attachMoreTitle,
                detail: held.isEmpty ? ImageGenWords.attachHint : ImageGenWords.attachMoreHint,
                action: { Gtk.onMain { pane.value?.offerReference() } }
            ))
        rows.append(
            (
                title: ImageGenReferenceSource.clipboard.title, detail: nil,
                action: { Gtk.onMain { pane.value?.pasteReference() } }
            ))
        for (index, reference) in held.enumerated() {
            let id = reference.id
            rows.append(
                (
                    title: "\(ImageGenWords.removeReference) \(ImageGenWords.referenceSlot(index + 1))",
                    detail: ImageGenWords.releaseHint(reference.called),
                    action: { Gtk.onMain { pane.value?.studio.detach(id) } }
                ))
        }
        return rows
    }

    /// Several at once: a person picking three pictures for one edit picks them in one gesture,
    /// and the order they picked is the order the words address them in.
    func offerReference() {
        guard slot.references.count < ImageGenSlot.referenceLimit else {
            return say(ImageGenDesk.Start.full(ImageGenSlot.referenceLimit).notice ?? "")
        }
        Gtk.openFiles(parent: hostWindow) { [weak self] paths in
            guard !paths.isEmpty else { return }
            Gtk.onMain { [weak self] in self?.attachFiles(paths) }
        }
    }

    /// Files as starts. One this studio already knows is started from where the machine keeps it, so
    /// a tile dragged onto the slot costs no upload.
    func attachFiles(_ paths: [String]) {
        let pictures = paths.filter { ImageBytes.isPicture(named: $0) }
        guard !pictures.isEmpty else {
            if !paths.isEmpty { say(ImageGenWords.unreadable) }
            return
        }
        for path in pictures {
            if let known = studio.exhibit(atPath: path) {
                studio.start(from: known)
            } else {
                studio.attach(ImageGenReference(path: path))
            }
        }
        focusPrompt()
    }

    /// The same on the stage, except that the picture on it can be let go of over itself: a drag that
    /// was thought better of is not an edit.
    func dropOnStage(_ paths: [String]) {
        let own = desk.exhibit.flatMap(studio.localPath(of:))
        attachFiles(paths.filter { $0 != own })
    }

    /// Ctrl+V in the words. Words are the text box's own to paste; a file or a picture is a start.
    func pasteIntoWords() -> Bool {
        guard Gtk.clipboardHoldsPicture else { return false }
        pasteReference()
        return true
    }

    /// A paste is an attach when a file manager or a screenshot tool put something on the
    /// clipboard: files first, then a picture, written once to a file the render can read.
    func pasteReference() {
        Gtk.readClipboard { [weak self] offer in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                if offer.paths.contains(where: { ImageBytes.isPicture(named: $0) }) {
                    return self.attachFiles(offer.paths)
                }
                guard let image = offer.images.first,
                    let path = ImageGenFiles.stage(image.data, named: "paste.\(image.fileExtension)")
                else { return self.say(Localized.text("The clipboard holds no picture")) }
                self.attachFiles([path])
            }
        }
    }
}
