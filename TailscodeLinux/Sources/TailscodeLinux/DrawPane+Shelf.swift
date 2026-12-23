import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension DrawPane {
    /// The shelf: what is on its way, this session's pictures and what the machine has made, newest
    /// first. It is the same view in the rail and in the strip; this wires it to the studio.
    func buildShelf() {
        let pane = Weak(self)
        shelf.thumbnail = { id in pane.value?.thumbnailBits(for: id) ?? 0 }
        shelf.onChoose = { id in pane.value?.choose(tile: id) }
        shelf.onRefresh = { Gtk.onMain { pane.value?.studio.library.refresh() } }
        shelf.onWant = { ids in
            Gtk.onMain { pane.value?.wantThumbnails(ids) }
        }
        shelf.dragPath = { id in
            pane.value?.entry(for: id)?.exhibit.flatMap { pane.value?.studio.localPath(of: $0) }
        }
        shelf.onHover = { id in
            Gtk.onMain {
                guard let item = pane.value?.entry(for: id)?.item else { return }
                pane.value?.studio.library.prefetchOriginal(item)
            }
        }
        shelf.onMenu = { id, widget, x, y in
            pane.value?.presentTileMenu(for: id, on: widget, x: x, y: y)
        }
        shelf.onRemove = { id in
            Gtk.onMain { pane.value?.remove(tile: id) }
        }
    }

    func entry(for id: String) -> StudioShelfEntry? {
        entries.first { $0.id == id }
    }

    /// What the shelf holds now and which of it is on the stage. Read before anything is drawn,
    /// because the empty stage wears the newest of it too.
    func readShelf() {
        entries = StudioShelf.merge(desk: desk, machine: studio.library.items)
        selectedTile = StudioShelf.selection(in: entries, desk: desk)
    }

    /// Everything the shelf draws: a tile for each entry, which one is on the stage, and the
    /// sentence a machine that cannot list says in place of a silent empty shelf.
    func refreshShelf() {
        let library = studio.library
        let machine = studio.endpoint.shortName
        var sentence: String?
        if let failure = library.failure, library.items.isEmpty {
            sentence = failure.reason(machine: machine)
        } else if library.items.isEmpty, entries.isEmpty {
            sentence = library.loading
                ? ImageGenLibraryWords.loading
                : "\(ImageGenLibraryWords.emptyTitle). \(ImageGenLibraryWords.emptyBody)"
        }
        let pane = Weak(self)
        shelf.describe(
            heading: desk.showsHidden
                ? ImageGenLibraryWords.hiddenHeading(desk.hiddenCount)
                : ImageGenLibraryWords.heading(machine: machine),
            count: library.items.isEmpty
                ? nil
                : ImageGenLibraryWords.line(count: library.items.count, staleSince: library.staleSince),
            note: sentence,
            plainlyEmpty: library.failure == nil && !library.loading && !desk.showsHidden,
            way: desk.showsHidden
                ? StudioRemedy(title: ImageGenLibraryWords.showShelf) {
                    Gtk.onMain { pane.value?.studio.showHidden(false) }
                } : nil)
        shelf.update(tiles: entries.map(tile(for:)), selection: selectedTile)
    }

    /// One tile's words: the picture's own, or where its render has got to, with the age and size
    /// the pointer finds on hover and the way out.
    private func tile(for entry: StudioShelfEntry) -> StudioTile {
        switch entry.source {
        case .job(let job):
            return tile(for: job, id: entry.id)
        case .session(let picture):
            return StudioTile(
                id: entry.id, isUnseen: entry.isUnseen,
                words: StudioWords.shelfTileLabel(
                    words: picture.prompt, facts: ImageGenFacts.line(for: picture)),
                tooltip: hoverLine(age: picture.madeAt, bytes: Self.fileSize(picture.path)))
        case .machine(let item, let made):
            let facts = studio.library.facts[item.id]
            let words = made?.prompt ?? ImageGenFacts.caption(for: facts)
            let line = made.map { ImageGenFacts.line(for: $0) } ?? ImageGenFacts.line(for: facts)
            return StudioTile(
                id: entry.id, isUnseen: entry.isUnseen,
                words: StudioWords.shelfTileLabel(words: words, facts: line),
                tooltip: hoverLine(age: facts?.modifiedAt ?? made?.madeAt, bytes: facts?.bytes))
        }
    }

    /// A picture that is not here yet: how far along it is, or why it will not come.
    private func tile(for job: ImageGenJob, id: String) -> StudioTile {
        let step = job.progress.flatMap { progress -> String? in
            guard job.isPainting, let step = progress.step, let steps = progress.steps, steps > 0
            else { return nil }
            return "\(min(step, steps))/\(steps)"
        }
        return StudioTile(
            id: id, inFlight: job.isOut, isFailed: job.failure != nil, badge: step,
            progress: job.isPainting ? job.bar : nil,
            glyph: job.failure != nil ? "!" : job.isPainting ? "…" : "◷",
            words: StudioWords.shelfTileLabel(words: job.ask.prompt, facts: job.line()),
            tooltip: "\(job.line())\n\(job.ask.prompt.ellipsized(to: 160))")
    }

    /// The age and size of a picture, and how to take it out of here — which is what hovering a
    /// tile is for.
    private func hoverLine(age: Date?, bytes: Int?) -> String {
        var parts: [String] = []
        if let age { parts.append(ImageGenLibraryWords.ago(age)) }
        if let bytes { parts.append(ImageGenFacts.size(bytes)) }
        parts.append(StudioWords.dragOutHint)
        return parts.joined(separator: " · ")
    }

    private static func fileSize(_ path: String) -> Int? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int
    }

    /// The decoded picture a tile draws, from whoever holds it: a render's own sketch, or what it
    /// was asked to change until it has sent one; the machine's thumbnail for a picture it kept, or
    /// this session's copy until that decodes.
    func thumbnailBits(for id: String) -> UInt {
        guard let entry = entry(for: id) else { return 0 }
        switch entry.source {
        case .job(let job):
            return studio.sketch(of: job)
        case .session(let picture):
            return studio.bits(for: .made(picture))
        case .machine(let item, let made):
            if let bits = studio.library.textures[item.id], bits != 0 { return bits }
            return made.map { studio.bits(for: .made($0)) } ?? 0
        }
    }

    /// The shelf says which tiles are near the eye; the library decodes exactly those thumbnails,
    /// and keeps the machine's newest for the stage's backdrop and whatever is on the stage.
    func wantThumbnails(_ ids: [String]) {
        var keep: Set<String> = []
        if let first = entries.first(where: { $0.job == nil })?.item { keep.insert(first.id) }
        if let shown = desk.exhibit?.libraryID { keep.insert(shown) }
        studio.library.want(ids.compactMap { entry(for: $0)?.item?.id }, keeping: keep)
    }

    /// A render moved a step: its tile's words and count change, and no other tile is touched.
    func updateJobTiles() {
        for job in desk.jobs {
            let id = job.expectedItem.id
            guard let held = entry(for: id), held.job != nil else { continue }
            shelf.set(tile: tile(for: job, id: id))
        }
    }

    /// Puts a tile on the stage: the picture it holds, or the render it is waiting for.
    func choose(tile id: String) {
        guard let entry = entry(for: id) else { return }
        selectedTile = id
        if let job = entry.job {
            studio.watch(job)
        } else if let exhibit = entry.exhibit {
            studio.show(exhibit)
        }
    }

    /// The Delete key on a tile: a render still out is taken back, one that failed is put away, and
    /// a picture is taken off the shelf here, which can be undone.
    private func remove(tile id: String) {
        guard let entry = entry(for: id) else { return }
        if let job = entry.job {
            if job.isOut { studio.stop(job) } else { studio.putAway(job) }
        } else if let exhibit = entry.exhibit, !desk.isHidden(exhibit) {
            studio.hide(exhibit)
        }
    }

    /// What a tile offers on a right click. It acts on the picture under the pointer and leaves the
    /// stage alone, so looking at one while tidying the others is not interrupted.
    func presentTileMenu(
        for id: String, on widget: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double
    ) {
        guard let entry = entry(for: id) else { return }
        if let job = entry.job {
            present(sections(for: job), on: widget, x: x, y: y)
        } else if let exhibit = entry.exhibit {
            studio.library.describe(exhibit)
            present(sections(for: exhibit, onStage: false), on: widget, x: x, y: y)
        }
    }

    func present(
        _ sections: [[StudioVerb]], on widget: UnsafeMutablePointer<GtkWidget>, x: Double, y: Double
    ) {
        Gtk.contextMenu(
            on: widget, x: x, y: y,
            sections: sections.map { run in
                run.map { verb in
                    (title: "\(verb.glyph)  \(verb.title)", detail: Optional(verb.menuHint),
                     action: { Gtk.onMain { verb.perform() } })
                }
            })
    }

    /// The pill, from what the machine last answered — never from a guess.
    func refreshMachine() {
        machine.apply(
            StudioMachinePill.image(
                machine: studio.endpoint.shortName, sighting: studio.sighting, engine: slot.engine,
                painting: desk.isWaiting))
    }
}

extension DrawLibrary {
    /// Reads the head of a kept picture that is about to be asked something about.
    func describe(_ exhibit: ImageGenExhibit) {
        if case .kept(let item) = exhibit { describe(item) }
    }
}
