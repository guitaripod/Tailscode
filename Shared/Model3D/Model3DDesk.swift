import CodingAgentKit
import Foundation
import TailscodeCore

/// What a chat does for the models in it.
@MainActor
protocol Model3DHosting: AnyObject {
    var modelBackend: (any CodingAgentBackend)? { get }
    /// The message being written.
    var modelDraft: String { get }
    /// The models the conversation shows, first to last.
    var modelFiles: [FileReference] { get }
    func putInDraft(part: String)
    func takeFromDraft(part: String)
    /// Stands the open model where the chat has room for it: beside the conversation, or over it.
    func stand(_ frame: Model3DFrameView, file: FileReference, held: Model3DShelf.Held)
    /// Another model stands open than the one its head was written for.
    func openModelStands()
    func putAwayModel()
    /// The shelf learned something of the model with this key.
    func modelSettled(_ key: String)
}

/// The 3D models of one chat: a card for each in the transcript, and the one that is open.
///
/// One card is live at a time. Its frame is kept here and handed to the row whenever the row is built
/// again, so a streamed word never puts a turned model back. The open one stays while the agent works,
/// and a new version takes its place without moving the eye.
@MainActor
final class Model3DDesk {
    private weak var host: (any Model3DHosting)?
    private var live: (row: String, frame: Model3DFrameView)?
    private(set) var open: Model3DFrameView?
    private weak var opener: Model3DFrameView?
    private var following: Model3DFollowing?
    private var named: Set<String> = []
    private let listening = Listening()
    private var leaving: Task<Void, Never>?

    init(_ host: any Model3DHosting) {
        self.host = host
        listening.token = NotificationCenter.default.addObserver(
            forName: Model3DShelf.didChange, object: nil, queue: .main
        ) { [weak self] note in
            let key = note.userInfo?[Model3DShelf.keyInfo] as? String
            Self.onMain {
                if let key { self?.host?.modelSettled(key) }
                self?.openNewer()
            }
        }
    }

    private final class Listening: @unchecked Sendable {
        var token: (any NSObjectProtocol)?
        deinit { token.map { NotificationCenter.default.removeObserver($0) } }
    }

    nonisolated private static func onMain(_ body: @MainActor () -> Void) {
        #if os(macOS)
            MainThread.call(body)
        #else
            MainActor.assumeIsolated { body() }
        #endif
    }

    /// The frame a row shows its model in: the live one when it is this row's, or `spare`, or a new one.
    func frame(
        for file: FileReference, held: Model3DShelf.Held, row: String, spare: Model3DFrameView?
    ) -> Model3DFrameView {
        if let live, live.row == row, live.frame.surface.file.map(Model3DShelf.key) == Model3DShelf.key(file) {
            return live.frame
        }
        let isTaken = spare.map { $0 === live?.frame } ?? true
        let frame = isTaken ? made(isLarge: false) : spare!
        frame.surface.backend = host?.modelBackend
        frame.surface.show(file, held: held)
        frame.surface.onWake = { [weak self, weak frame] in
            guard let self, let frame else { return }
            if let live = self.live, live.frame !== frame { live.frame.surface.sleep() }
            self.live = (row, frame)
        }
        frame.relabel()
        return frame
    }

    /// A row let go of its frame. The live one waits a moment for the row to be built again.
    func left(_ frame: Model3DFrameView) {
        guard live?.frame === frame else { return frame.surface.sleep() }
        leaving?.cancel()
        leaving = Task { [weak self, weak frame] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, let frame, !Task.isCancelled, frame.window == nil, self.live?.frame === frame else { return }
            frame.surface.sleep()
            self.live = nil
        }
    }

    private func made(isLarge: Bool) -> Model3DFrameView {
        let frame = Model3DFrameView(isLarge: isLarge)
        frame.surface.backend = host?.modelBackend
        frame.surface.name(named)
        frame.surface.onLive = { [weak self, weak frame] in
            guard let self else { return }
            self.draftMoved(self.host?.modelDraft ?? "")
            frame?.cameToLife()
            if frame === self.open { self.host?.openModelStands() }
        }
        frame.onPart = { [weak self, weak frame] part in
            guard let self, let frame else { return }
            self.press(part, in: frame)
        }
        frame.onOpen = { [weak self, weak frame] in
            guard let file = frame?.surface.file else { return }
            self?.opener = frame
            self?.open(file)
        }
        return frame
    }

    /// The card a model was opened from, or its live one, while it is on the screen.
    func card(for file: FileReference?) -> Model3DFrameView? {
        [opener, live?.frame].compactMap { $0 }.first { frame in
            frame.window != nil && frame.surface.file.map(Model3DShelf.key) == file.map(Model3DShelf.key)
        }
    }

    func press(_ part: String) {
        guard let frame = open ?? live?.frame else { return }
        press(part, in: frame)
    }

    private func press(_ part: String, in frame: Model3DFrameView) {
        guard let host else { return }
        let wasIn = Model3DMention.isIn(host.modelDraft, part)
        if wasIn { host.takeFromDraft(part: part) } else { host.putInDraft(part: part) }
        frame.say(wasIn ? Model3DReading.removed(part) : Model3DReading.added(part), isDone: true)
    }

    /// The words in the box changed: the parts they name stay lit.
    func draftMoved(_ words: String) {
        guard words.contains("`") || !named.isEmpty else { return }
        let frames = [live?.frame, open].compactMap { $0 }
        let names = Set(frames.flatMap(\.surface.partNames))
        named = words.contains("`") ? names.filter { Model3DMention.isIn(words, $0) } : []
        for frame in frames { frame.surface.name(named) }
    }

    func open(_ file: FileReference) {
        guard let host, let held = Model3DShelf.shared.held(for: file) else { return }
        following = Model3DFollowing(file, among: host.modelFiles)
        if let open {
            return become(file, held: held, in: open)
        }
        let frame = made(isLarge: true)
        frame.surface.show(file, held: held)
        frame.relabel()
        open = frame
        live?.frame.surface.sleep()
        host.stand(frame, file: file, held: held)
        frame.surface.wake()
    }

    /// The open model is gone from the screen.
    func closed() {
        open?.surface.sleep()
        open = nil
        following = nil
    }

    func close() {
        guard open != nil else { return }
        host?.putAwayModel()
        closed()
    }

    /// The conversation moved: an open model gives way to a newer version of itself.
    func transcriptMoved() { openNewer() }

    private func openNewer() {
        guard let open, let host, let newer = following?.newer(in: host.modelFiles) else { return }
        guard let held = Model3DShelf.shared.held(for: newer) else {
            return Model3DShelf.shared.read(newer, backend: host.modelBackend)
        }
        following?.move(to: newer)
        become(newer, held: held, in: open)
    }

    /// Another model stands where the open one stood. While the one before it is still on the screen the head
    /// keeps its words, and reads them anew as the new one comes to life.
    private func become(_ file: FileReference, held: Model3DShelf.Held, in open: Model3DFrameView) {
        open.surface.become(file, held: held)
        guard !open.surface.isLive else { return }
        host?.openModelStands()
        open.surface.wake()
    }

    /// The chat let go of its conversation.
    func leave() {
        close()
        live?.frame.surface.sleep()
        live = nil
        named = []
    }
}
