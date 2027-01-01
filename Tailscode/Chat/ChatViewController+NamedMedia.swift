import CodingAgentKit
import MidgarCore
import TailscodeCore
import UIKit

extension ChatViewController {
    /// The reuse identifier of the cell a named file stands as, or nil for a file drawn as words.
    static func namedMediaReuseID(_ file: FileReference) -> String? {
        if MediaMisses.isMissed(file) { return VideoTileCell.reuseID }
        switch MediaKind.of(file) {
        case .video?: return VideoTileCell.reuseID
        case .audio?: return AudioLineCell.reuseID
        case .model?: return Model3DCell.reuseID
        case .document?: return DocumentCardCell.reuseID
        default: return nil
        }
    }

    /// The cell a video or a song an agent named stands as, or nil for any other file.
    /// Whether a file is drawn as what it is: anything an agent named, and a video a person sent.
    static func showsMedia(_ file: FileReference, of role: MessageRole) -> Bool {
        role == .assistant || MediaKind.of(file) == .video
    }

    func namedMediaCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, _ file: FileReference,
        row: ChatRow
    ) -> UICollectionViewCell? {
        if MediaMisses.isMissed(file) {
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: VideoTileCell.reuseID, for: indexPath) as! VideoTileCell
            cell.showMissing(MediaTileReading.name(of: file))
            return cell
        }
        switch MediaKind.of(file) {
        case .video?:
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: VideoTileCell.reuseID, for: indexPath) as! VideoTileCell
            cell.onPlay = { [weak self] file in self?.playNamedVideo(file) }
            cell.onStudio = { [weak self] file, errand in self?.takeToStudio(file, for: errand) }
            cell.onRetry = { [weak self] file in
                NamedMediaStore.shared.read(file, backend: self?.viewModel.backend, force: true)
            }
            cell.onResized = { [weak self] in self?.remeasureRow(row.id) }
            cell.configure(
                file: file, backend: viewModel.backend, profileID: viewModel.contextID, mine: row.role == .user)
            #if DEBUG
                playForHarness(file, kind: .video)
            #endif
            return cell
        case .audio?:
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: AudioLineCell.reuseID, for: indexPath) as! AudioLineCell
            cell.onRetry = { [weak self] file in
                NamedMediaStore.shared.read(file, backend: self?.viewModel.backend, force: true)
            }
            cell.onResized = { [weak self] in self?.remeasureRow(row.id) }
            cell.configure(file: file, backend: viewModel.backend, profileID: viewModel.contextID)
            #if DEBUG
                playForHarness(file, kind: .audio)
            #endif
            return cell
        case .document?:
            return documentCell(collectionView, indexPath, file, row: row)
        case .model?:
            return modelCell(collectionView, indexPath, file, row: row)
        default:
            return nil
        }
    }

    /// The cell a turn's videos stand as when there is more than one.
    func videoStripCell(
        _ collectionView: UICollectionView, _ indexPath: IndexPath, _ files: [FileReference], row: ChatRow
    ) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(
            withReuseIdentifier: VideoStripCell.reuseID, for: indexPath) as! VideoStripCell
        cell.onPlay = { [weak self] file in self?.playNamedVideo(file) }
        cell.onStudio = { [weak self] file, errand in self?.takeToStudio(file, for: errand) }
        cell.onRetry = { [weak self] file in
            NamedMediaStore.shared.read(file, backend: self?.viewModel.backend, force: true)
        }
        cell.onOpenAll = { [weak self] in self?.toggleRail(row.id) }
        cell.configure(
            files: files, isOpen: railExpansion.isOpen(row.id), backend: viewModel.backend,
            profileID: viewModel.contextID)
        return cell
    }

    #if DEBUG
        /// `TAILSCODE_PLAY_NAMED=video|audio`: the first named file of that kind plays once it is
        /// read, so a device nobody is holding proves playback rather than only a first frame.
        private func playForHarness(_ file: FileReference, kind: MediaKind) {
            guard ProcessInfo.processInfo.environment["TAILSCODE_PLAY_NAMED"] == kind.rawValue,
                !Self.harnessPlayed
            else { return }
            Task { [weak self] in
                for _ in 0..<40 {
                    switch NamedMediaStore.shared.state(for: file) {
                    case .ready?: break
                    case .failed?: return
                    default:
                        try? await Task.sleep(for: .milliseconds(500))
                        continue
                    }
                    break
                }
                guard let self, !Self.harnessPlayed,
                    case .ready? = NamedMediaStore.shared.state(for: file)
                else { return }
                Self.harnessPlayed = true
                MidgarLog.info("harness plays \(MediaTileReading.name(of: file))", category: .ui)
                if kind == .video { self.playNamedVideo(file) } else { NamedMediaStore.shared.toggle(file) }
            }
        }

        nonisolated(unsafe) private static var harnessPlayed = false
    #endif

    /// The system player, at the size of the phone: scrubbing, AirPlay and Picture in Picture are
    /// all things it already has. A song playing in the chat stops first.
    func playNamedVideo(_ file: FileReference) {
        guard case .ready(let ready)? = NamedMediaStore.shared.state(for: file) else { return }
        NamedVideoTheatre.present(ready, file: file, profileID: viewModel.contextID, from: self)
    }

    /// Takes a clip to the Studio: its last frame at once, or a screen to choose a frame on.
    func takeToStudio(_ file: FileReference, for errand: StudioErrand) {
        guard case .ready(let ready)? = NamedMediaStore.shared.state(for: file) else { return }
        StudioCourier.carry(
            clip: ready.source, named: MediaTileReading.name(of: file), for: errand, over: self
        ) { [weak self] in self?.presentToast($0) }
    }
}
