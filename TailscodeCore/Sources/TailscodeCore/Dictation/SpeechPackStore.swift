import Foundation

public typealias SpeechDownload = FilePackDownload

/// The language packs on this device, each with the voice detector all of them need. A pack nobody has dictated with for
/// four months goes, and so does the least recently used once they hold more than a few languages need.
public final class SpeechPackStore: Sendable {
    public typealias State = FilePackStore.State

    public static let shared = SpeechPackStore(
        folder: TailscodeFolder.support.appendingPathComponent("Dictation", isDirectory: true))
    static let keep: TimeInterval = 120 * 86_400
    static let cap = 260 << 20

    private let detector: PackFile
    private let store: FilePackStore

    var folder: URL { store.folder }

    init(folder: URL, detector: PackFile = SpeechPack.detector, fetcher: any FilePackFetching = FilePackDownloader()) {
        self.detector = detector
        store = FilePackStore(
            folder: folder, keep: Self.keep, cap: Self.cap, sharing: [detector], fetcher: fetcher, note: { DictationTrace.note($0) })
    }

    private func files(_ pack: SpeechPack) -> FilePack { FilePack(id: pack.id, files: [detector, pack.file]) }

    /// What is true of a pack now. The disk is asked each time, so a pack another copy of the app put in place,
    /// or one taken away by hand, is seen.
    public func state(of pack: SpeechPack) -> State { store.state(of: files(pack)) }

    /// The pack and the voice detector, when both are here.
    func paths(of pack: SpeechPack) -> (pack: URL, detector: URL)? { store.paths(of: files(pack)).map { ($0[1], $0[0]) } }

    /// Marks a pack as just listened with, so it is the last to go.
    func used(_ pack: SpeechPack) { store.used(files(pack)) }

    public func bytesOnDisk(of pack: SpeechPack) -> Int64 { store.bytesOnDisk(of: files(pack)) }

    /// Hears every change of every pack, by its id.
    @discardableResult
    public func watch(_ handler: @escaping @Sendable (String, State) -> Void) -> UUID { store.watch(handler) }

    public func unwatch(_ id: UUID) { store.unwatch(id) }

    /// Starts the download unless it runs or is done. A quiet one was not asked for, so it stays off networks
    /// that cost money or are saving data.
    public func install(_ pack: SpeechPack, quietly: Bool = false) { store.install(files(pack), quietly: quietly) }

    public func cancel(_ pack: SpeechPack) { store.cancel(files(pack)) }

    public func remove(_ pack: SpeechPack) { store.remove(files(pack)) }

    func prune(now: Date = Date()) { store.prune(now: now) }
}
