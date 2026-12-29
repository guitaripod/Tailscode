import AppKit
import CodingAgentKit
import TailscodeCore

/// The pictures of this pane's conversation, opened: one in the viewer, or a whole turn of them in the
/// feed.
extension TranscriptViewController {
    func wirePictures() {
        context.openImage = { [weak self] key, _ in
            guard let self else { return }
            ImageViewer.present(
                items: self.viewerItems(holding: key), startKey: key, host: self.view.window,
                fetch: { [weak self] reference, key in self?.fetchImage(reference, key: key) },
                companion: self.viewerCompanion(), toast: { [weak self] text in self?.onToast?(text) })
        }
        context.openFeed = { [weak self] turn in self?.openFeed(of: turn) }
        context.requestSmall = { [weak self] file in
            PictureSmall.shared.ask(file, from: self?.backend)
        }
    }

    /// The pictures one was pressed among: the conversation's, or those of the agent whose own
    /// transcript it stands in.
    private func viewerItems(holding key: String) -> [ImageViewer.Item] {
        let own = ImageViewer.items(in: lastFullRows)
        if own.contains(where: { $0.key == key }) { return own }
        let agents = context.subagentRows.values.lazy.map { ImageViewer.items(in: $0) }
        return agents.first { $0.contains { $0.key == key } } ?? own
    }

    private func viewerCompanion() -> ViewerCompanion {
        var companion = ViewerCompanion(stands: { [weak self] key in self?.canvas.pictureStand(under: key) })
        companion.album = PictureAlbum(messages: lastState?.messages ?? [], turnOpen: context.turnOpen)
        companion.openFeed = { [weak self] turn in self?.openFeed(of: turn) }
        companion.small = { PictureSmall.shared.picture($0.reference, rows: [$0.key]) }
        companion.askSmall = { [weak self] item in
            PictureSmall.shared.ask(item.reference, from: self?.backend)
        }
        return companion
    }

    func openFeed(of turn: String) {
        let own = TurnPictures.feed(turn: turn, in: lastState?.messages ?? [], turnOpen: context.turnOpen)
        guard let feed = own ?? context.agentFeeds[turn] else { return }
        PictureFeedSheet.shared.present(
            feed, owner: self, host: view.window,
            fetch: { [weak self] reference, key in self?.fetchImage(reference, key: key) },
            ask: { [weak self] file, leads in PictureSmall.shared.ask(file, from: self?.backend, leads: leads) },
            reading: PictureFeedSheet.Reading(
                prompt: lastState?.messages.first { $0.id == turn }?.text, staysHere: staysHere),
            toast: { [weak self] text in self?.onToast?(text) })
    }

    /// A feed opened from this pane while its turn is still at work grows as the turn does, and is
    /// told once when the turn ends.
    func refreshFeed(_ state: ConversationState, turnOpen: Bool) {
        let sheet = PictureFeedSheet.shared
        guard sheet.isUp(for: self), let feed = sheet.feed, feed.isOpen,
            let next = TurnPictures.feed(turn: feed.turn, in: state.messages, turnOpen: turnOpen)
        else { return }
        sheet.update(next)
    }
}
