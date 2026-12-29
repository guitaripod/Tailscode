#if DEBUG
    import CodingAgentKit
    import CodingAgentKitApple
    import CryptoKit
    import MidgarCore
    import TailscodeCore
    import UIKit

    /// Drives real downloads, and poses every state of one, for a check or a screenshot.
    ///
    /// - `TAILSCODE_DOWNLOAD_HOST` and `TAILSCODE_DOWNLOAD_PASSWORD` name a server for this launch alone: it
    ///   is kept in memory, never among the saved ones. `TAILSCODE_DOWNLOAD_FROM` is the address of a saved
    ///   one to use instead.
    /// - `TAILSCODE_DOWNLOAD=files:/a.bin,photos:/b.mp4` starts these from it.
    /// - `TAILSCODE_DOWNLOADS_SUM=1` logs the SHA-256 of what came, where the app can still read it, with
    ///   spaces, since the log takes an unbroken one for a secret.
    /// - `TAILSCODE_DOWNLOADS_CLEAR=/a/folder` takes every download from under that folder off the ledger,
    ///   and what it left in Files with it.
    /// - `TAILSCODE_DOWNLOADS_POSE=all` fills the list with one of each state, none of them real; `=0,3` picks
    ///   some by their place in ``poses(now:)``, and `=0>6` turns the first pick into the second after 8 s.
    /// - `TAILSCODE_DOWNLOADS_OPEN=1` opens the list, `TAILSCODE_DOWNLOADS_BROWSE=/a/folder` that folder of the
    ///   server in the file browser.
    @MainActor
    enum DownloadDebug {
        private static let ownProfileID = "download-check"
        private static var summed: Set<String> = []
        private static let environment = ProcessInfo.processInfo.environment

        static func runIfRequested() {
            if let host = environment["TAILSCODE_DOWNLOAD_HOST"].flatMap(URL.init(string:)) {
                ConnectionController.shared.addDebugProfile(
                    ConnectionProfile(id: ownProfileID, name: "Download check", backend: .claudeCode, baseURL: host))
                ConnectionController.shared.setOverridePassword(
                    environment["TAILSCODE_DOWNLOAD_PASSWORD"], for: ownProfileID)
            }
            if let pose = environment["TAILSCODE_DOWNLOADS_POSE"] { strike(pose) }
            NotificationCenter.default.addObserver(
                forName: DownloadCenter.changed, object: nil, queue: .main
            ) { _ in MainThread.call { sumWhatCame() } }
            let wishes = (environment["TAILSCODE_DOWNLOAD"] ?? "").split(separator: ",").map(String.init)
            Task {
                try? await Task.sleep(for: .seconds(2))
                if let folder = environment["TAILSCODE_DOWNLOADS_CLEAR"] { clear(folder) }
                for wish in wishes { begin(wish) }
                if let folder = environment["TAILSCODE_DOWNLOADS_BROWSE"] { browse(folder) }
                if environment["TAILSCODE_DOWNLOADS_OPEN"] != nil {
                    URL(string: "tailscode://downloads").map(PendingRoute.deliver)
                }
            }
        }

        private static func strike(_ pose: String) {
            let all = poses()
            func picked(_ list: Substring) -> [DownloadReading] {
                list == "all" ? all : list.split(separator: ",").compactMap { Int($0) }.map { all[$0] }
            }
            let turns = pose.split(separator: ">")
            guard let first = turns.first.map(picked) else { return }
            DownloadCenter.shared.pose(first)
            guard turns.count == 2, let old = first.first, let new = picked(turns[1]).first else { return }
            Task {
                let hold = DownloadCenter.awake("pose")
                try? await Task.sleep(for: .seconds(8))
                DownloadCenter.shared.pose([DownloadReading(new.record.posed(as: old.id))])
                hold?.release()
            }
        }

        private static func begin(_ wish: String) {
            let parts = wish.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let landing = DownloadLanding(rawValue: parts[0]) else { return }
            let host = environment["TAILSCODE_DOWNLOAD_FROM"]
            let saved = ConnectionController.shared.profiles.first { host != nil && $0.baseURL.host == host }
            DownloadDesk.begin(DownloadSubject(path: parts[1], on: saved?.id ?? ownProfileID), to: landing)
        }

        private static func browse(_ folder: String) {
            let connections = ConnectionController.shared
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            guard let profile = connections.profiles.first(where: { $0.id == ownProfileID }),
                let backend = connections.makeBackend(for: profile) as? any FileBrowsingBackend,
                let root = windows.first?.rootViewController
            else { return }
            let browser = FileBrowserViewController(backend: backend, profileID: profile.id, path: folder)
            root.frontmostPresented.present(UINavigationController(rootViewController: browser), animated: true)
        }

        private static func clear(_ folder: String) {
            let center = DownloadCenter.shared
            for record in center.records where record.file.path?.hasPrefix(folder) == true {
                if let place = center.shelf.place(of: record) { try? FileManager.default.removeItem(at: place) }
                center.remove(record.id)
                MidgarLog.info("download \(record.id): cleared", category: .downloads)
            }
        }

        private static func sumWhatCame() {
            guard environment["TAILSCODE_DOWNLOADS_SUM"] != nil else { return }
            for record in DownloadCenter.shared.records where record.phase == .done && record.landing != .photos {
                guard let place = DownloadCenter.shared.shelf.place(of: record), summed.insert(record.id).inserted
                else { continue }
                Task.detached(priority: .utility) {
                    let sum = (try? digest(of: place)) ?? "unreadable"
                    MidgarLog.info("download \(record.id): sha256 \(sum)", category: .downloads)
                }
            }
        }

        nonisolated private static func digest(of file: URL) throws -> String {
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            var hash = SHA256()
            while let part = try autoreleasepool(invoking: { try handle.read(upToCount: 4 << 20) }), !part.isEmpty {
                hash.update(data: part)
            }
            return hash.finalize().map { String(format: "%02x", $0) }.joined(separator: " ")
        }

        private static func poses(now: Date = Date()) -> [DownloadReading] {
            func record(
                _ name: String, _ landing: DownloadLanding, _ phase: DownloadPhase, total: Int, held: Double,
                _ failure: DownloadFailure? = nil
            ) -> DownloadRecord {
                var record = DownloadRecord(
                    profileID: ownProfileID, file: FileReference(path: "/films/\(name)", url: "/files/raw"), name: name,
                    landing: landing, askedAt: now.addingTimeInterval(-60))
                record.total = total
                record.pieceSize = DownloadPieces.size(for: total)
                let count = DownloadPieces(total: total, size: record.pieceSize).count
                record.pieces = Array(0..<Int(Double(count) * held))
                record.phase = phase
                record.failure = failure
                if phase.isOver { record.endedAt = now.addingTimeInterval(-30) }
                record.isSeen = true
                return record
            }
            let film = record("the-night-train-4k.mp4", .photos, .running, total: 1_716_000_000, held: 0.42)
            let model = record("weights-q8.gguf", .files, .running, total: 8_540_000_000, held: 0.08)
            let waits = record("dataset.tar.zst", .files, .running, total: 640_000_000, held: 0.7)
            return [
                DownloadReading(film, received: 748_000_000, rate: 23_400_000),
                DownloadReading(model, received: 702_000_000, rate: 11_900_000),
                DownloadReading(waits, received: 452_000_000, isQuiet: true),
                DownloadReading(record("drone-take-07.mov", .photos, .paused, total: 912_000_000, held: 0.55)),
                DownloadReading(record("backup.sqlite", .files, .failed, total: 420_000_000, held: 0.3, .unreachable)),
                DownloadReading(record("portrait.mp4", .photos, .failed, total: 88_000_000, held: 1, .photosRefused)),
                DownloadReading(record("trailer.mp4", .photos, .done, total: 214_000_000, held: 1)),
            ]
        }
    }

    extension DownloadRecord {
        /// The same under another's id, so what stood for that one turns into this.
        fileprivate func posed(as id: String) -> DownloadRecord {
            var record = DownloadRecord(
                id: id, profileID: profileID, file: file, name: name, landing: landing, form: form, askedAt: askedAt)
            record.total = total
            record.pieceSize = pieceSize
            record.pieces = pieces
            record.phase = phase
            record.failure = failure
            record.endedAt = endedAt
            return record
        }
    }
#endif
