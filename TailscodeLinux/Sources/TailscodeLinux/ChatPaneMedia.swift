import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

extension ChatPane {
    /// The server whose files this chat names.
    var mediaServer: ConnectionProfile? {
        guard let id = entry?.profileID else { return nil }
        return host?.fleetProfiles().first { $0.id == id }
    }

    /// A press on a named video's tile or a song's button, or a hand on a song's bar: the video
    /// plays where its tile stands (and the sheet is the second press's business), the song plays,
    /// pauses or moves where it is. A file not yet read, or read and failed, is read again.
    func playMedia(_ reference: FileReference, key: String, at fraction: Double? = nil) {
        let deck = MediaDeck.shared
        guard let kind = MediaKind.of(reference), kind.isPlayed else { return }
        guard case .ready(let ready)? = deck.state(key, url: reference.url) else {
            deck.read(reference, key: key, backend: backend, server: mediaServer, force: true)
            return
        }
        let name = MediaTileReading.name(of: reference)
        switch kind {
        case .video:
            deck.startInline(
                key: key, name: name, source: ready.source, duration: ready.duration,
                playhead: reference.url ?? key, owner: ObjectIdentifier(self))
        case .audio:
            deck.toggleAudio(key, name: name, owner: ObjectIdentifier(self), at: fraction)
        case .picture, .model, .document:
            break
        }
    }

    /// The same clip on the viewer's sheet, opened at the second its tile reached: the tile stands
    /// down and the sheet's playhead memory carries on from there. Opened to choose a frame, it stands
    /// still at that second.
    func openMedia(_ reference: FileReference, key: String, isChoosing: Bool = false) {
        let deck = MediaDeck.shared
        guard let kind = MediaKind.of(reference), kind == .video else { return }
        guard case .ready(let ready)? = deck.state(key, url: reference.url) else {
            deck.read(reference, key: key, backend: backend, server: mediaServer, force: true)
            return
        }
        let at = deck.handSheet()
        ClipSheet.present(
            name: MediaTileReading.name(of: reference), source: ready.source,
            duration: ready.duration, playhead: reference.url ?? key, at: at, isChoosing: isChoosing,
            failed: { Gtk.onMain { MediaDeck.shared.forget(key) } },
            notice: { [weak self] text in Gtk.onMain { [weak self] in self?.setNotice(text) } })
    }

    /// What a clip offers where it stands: played large, kept, and taken to the Studio.
    func presentClipMenu(_ reference: FileReference, key: String, bits: UInt, x: Double, y: Double) {
        guard let raw = UnsafeMutableRawPointer(bitPattern: bits), MediaKind.of(reference) == .video else { return }
        func row(
            _ title: String, _ detail: String? = nil, _ act: @escaping @Sendable (ChatPane) -> Void
        ) -> (title: String, detail: String?, action: @Sendable () -> Void) {
            (title: title, detail: detail, action: { [weak self] in
                Gtk.onMain { [weak self] in self.map(act) }
            })
        }
        Gtk.contextMenu(
            on: ptr(raw), x: x, y: y,
            sections: [
                [
                    row(Localized.text("Play")) { $0.openMedia(reference, key: key) },
                    row(Localized.text("Save to Downloads")) { $0.keepClip(reference, key: key) },
                ],
                StudioErrand.clip.map { errand in
                    row(errand.title, errand.hint) { $0.take(reference, key: key, for: errand) }
                },
            ])
    }

    /// Takes a clip to the Studio: its last frame at once, or the sheet it is held still on while one is
    /// chosen.
    func take(_ reference: FileReference, key: String, for errand: StudioErrand) {
        withClip(reference, key: key) { pane, ready in
            guard errand != .frame else { return pane.openMedia(reference, key: key, isChoosing: true) }
            pane.host?.toast(StudioParcelWords.fetching)
            StudioCourier.carry(
                clip: ready.source, named: MediaTileReading.name(of: reference), for: errand
            ) { [weak pane] refusal in
                refusal.map { pane?.host?.toast($0) }
            }
        }
    }

    private func keepClip(_ reference: FileReference, key: String) {
        withClip(reference, key: key) { pane, ready in
            ClipSheet.keep(ready.source, named: MediaTileReading.name(of: reference)) { [weak pane] text in
                Gtk.onMain { [weak pane] in pane?.host?.toast(text) }
            }
        }
    }

    /// Does something with a clip this desk can already read, or asks for it and says so.
    private func withClip(
        _ reference: FileReference, key: String, _ act: (ChatPane, MediaDeck.Ready) -> Void
    ) {
        guard case .ready(let ready)? = MediaDeck.shared.state(key, url: reference.url) else {
            MediaDeck.shared.read(reference, key: key, backend: backend, server: mediaServer, force: true)
            host?.toast(PictureDesk.stillLoading)
            return
        }
        act(self, ready)
    }

    /// A picture a reply named turned out not to be there: the rows are built again, and it stands
    /// as one quiet line where its tile was.
    func mediaMissed() {
        guard let state = lastState else { return }
        if lease != nil {
            feed.rebuild(state)
        } else if !isParked {
            apply(state: state, rows: paneRows(for: state))
        }
    }
}
