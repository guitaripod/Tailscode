import CodingAgentKit
import MidgarCore
import Photos
import QuickLook
import TailscodeCore
import UIKit

/// A file on a machine as something this device can keep: which it is, whose, and what is known of it.
struct DownloadSubject {
    let file: FileReference
    let profileID: String
    let name: String
    /// What it is called as the copy Apple's players and Photos read, for a file in a format they do not.
    var playableName: String?
    /// How large what would be fetched is, where the server has said.
    var size: Int?
    /// The file where this device has it already.
    var local: URL?

    var kind: MediaKind? { MediaKind.of(file) ?? MediaKind.of(path: name)?.kind }

    var landings: [DownloadLanding] {
        switch kind {
        case .video, .picture: return [.photos, .files, .share]
        case .audio, .model, .document, nil: return [.files, .share]
        }
    }

    /// Files gets the file as it is; Photos and the apps a share sheet offers get one they can read.
    func record(for landing: DownloadLanding) -> DownloadRecord {
        let isCopy = landing != .files && playableName != nil
        return DownloadRecord(
            profileID: profileID, file: file, name: isCopy ? playableName ?? name : name, landing: landing,
            form: isCopy ? .playable : .original)
    }
}

extension DownloadSubject {
    @MainActor
    init(_ file: FileReference, on profileID: String, ready: NamedMediaStore.Ready?) {
        let name = MediaTileReading.name(of: file)
        let shared = ready.map { NamedMediaStore.exportName(of: file, ready: $0) }
        self.init(
            file: file, profileID: profileID, name: name, playableName: shared == name ? nil : shared,
            size: ready?.size, local: ready.flatMap { $0.source.isFileURL ? $0.source : nil })
    }

    /// A file named by its path on a machine, as its file browser lists it.
    init(path: String, on profileID: String) {
        let file = ServerFile.reference(path: path, mime: MediaKind.of(path: path)?.mime, revision: nil)
        self.init(file: file, profileID: profileID, name: file.filename ?? path)
    }
}

/// What can be done with a file that is to be kept, or was: the one menu every place offers it by, the
/// questions asked before a large one starts, and the ways to it once it is here.
@MainActor
enum DownloadDesk {
    /// How large a file has to be before its end is worth asking to be told of outside the app.
    private static let worthTelling = 50 << 20

    /// The screen in front, over whatever it presents.
    static var front: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return (scene?.keyWindow ?? scene?.windows.first)?.rootViewController?.frontmostPresented
    }

    static func showAll() {
        guard !DownloadsViewController.isInView else {
            NotificationCenter.default.post(name: DownloadCenter.changed, object: nil)
            return
        }
        guard let url = DownloadCardLink.url() else { return }
        front?.presentingViewController == nil
            ? PendingRoute.deliver(url)
            : front?.view.window?.rootViewController?.dismiss(animated: true) { PendingRoute.deliver(url) }
    }

    /// The download of the file that still has something to say: under way, stopped, or here.
    static func standing(_ subject: DownloadSubject) -> DownloadRecord? {
        guard let record = DownloadCenter.shared.latest(of: subject.file, on: subject.profileID) else { return nil }
        if record.phase == .done, record.landing != .photos, DownloadCenter.shared.shelf.place(of: record) == nil {
            return nil
        }
        return record
    }

    static func menu(for subject: DownloadSubject) -> [UIMenuElement] {
        guard let record = standing(subject) else { return [sized(subject)] }
        switch record.phase {
        case .asking, .running, .paused, .finishing: return [steering(record), listing()]
        case .failed: return [steering(record), sized(subject), listing()]
        case .done:
            let here = arrived(record)
            return (here.isEmpty ? [] : [UIMenu(options: .displayInline, children: here)]) + [sized(subject), listing()]
        }
    }

    /// Where it can go once its size is known: a listing or a mention names a file without it, so the
    /// server is asked as the menu opens, and one that is slow to say is not waited for.
    private static func sized(_ subject: DownloadSubject) -> UIMenuElement {
        var subject = subject
        subject.size = subject.size ?? standing(subject)?.total
        guard subject.size == nil, subject.local == nil else { return saving(subject) }
        return UIDeferredMenuElement.offered { [subject] show in
            var isShown = false
            @MainActor func give(_ size: Int?) {
                guard !isShown else { return }
                isShown = true
                var known = subject
                known.size = size
                show([saving(known)])
            }
            Task { give(await size(of: subject, as: subject.record(for: .files))) }
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                give(nil)
            }
        }
    }

    /// Where it can go, under how large it is and how much room there is.
    private static func saving(_ subject: DownloadSubject) -> UIMenu {
        let room = Localized.text("%@ free", DownloadWords.size(DownloadCenter.freeSpace))
        let title = [subject.size.map(DownloadWords.size), room].compactMap { $0 }.joined(separator: " · ")
        return UIMenu(
            title: title, options: .displayInline,
            children: subject.landings.map { landing in
                UIAction(
                    title: DownloadWords.verb(landing), image: UIImage(systemName: DownloadWords.symbol(landing))
                ) { _ in begin(subject, to: landing) }
            })
    }

    private static func steering(_ record: DownloadRecord) -> UIMenu {
        UIMenu(
            title: DownloadWords.line(DownloadCenter.shared.reading(record)), options: .displayInline,
            children: steps(record))
    }

    /// What can be done about a download that is not here yet.
    static func steps(_ record: DownloadRecord) -> [UIMenuElement] {
        let center = DownloadCenter.shared
        let id = record.id
        let cancel = UIAction(
            title: record.phase == .failed ? Localized.text("Remove") : Localized.text("Cancel"),
            image: UIImage(systemName: "xmark"), attributes: .destructive
        ) { _ in center.remove(id) }
        switch record.phase {
        case .asking, .running:
            return [
                UIAction(title: Localized.text("Pause"), image: UIImage(systemName: "pause")) { _ in center.pause(id) },
                cancel,
            ]
        case .paused:
            return [
                UIAction(title: Localized.text("Resume"), image: UIImage(systemName: "play")) { _ in center.resume(id) },
                cancel,
            ]
        case .failed:
            var steps = [
                UIAction(title: Localized.text("Try again"), image: UIImage(systemName: "arrow.clockwise")) { _ in
                    center.resume(id)
                }
            ]
            if record.failure == .photosRefused {
                steps.append(
                    UIAction(
                        title: DownloadWords.verb(.files), image: UIImage(systemName: DownloadWords.symbol(.files))
                    ) { _ in center.resume(id, landing: .files) })
            }
            return steps + [cancel]
        case .finishing, .done: return []
        }
    }

    /// What can be done with one that is here. Photos has it otherwise, and this app may only add to it.
    static func arrived(_ record: DownloadRecord) -> [UIMenuElement] {
        guard DownloadCenter.shared.shelf.place(of: record) != nil else { return [] }
        var ways = [
            UIAction(title: Localized.text("Open"), image: UIImage(systemName: "arrow.up.left.and.arrow.down.right")) { _ in
                front.map { open(record, from: $0) }
            },
            UIAction(title: Localized.text("Share"), image: UIImage(systemName: "square.and.arrow.up")) { _ in
                front.map { share(record, from: $0) }
            },
        ]
        if record.landing == .files {
            ways.append(
                UIAction(title: Localized.text("Show in Files"), image: UIImage(systemName: "folder")) { _ in
                    showInFiles(record)
                })
        }
        return ways
    }

    private static func listing() -> UIMenuElement {
        UIAction(title: Localized.text("Show downloads"), image: UIImage(systemName: "arrow.down.circle")) { _ in showAll() }
    }

    static func open(_ record: DownloadRecord, from presenter: UIViewController) {
        guard let file = DownloadCenter.shared.shelf.place(of: record) else { return gone(presenter) }
        CacheDiet.touch(file)
        let preview = DownloadPreviewController(file: file)
        presenter.present(preview, animated: true)
    }

    static func share(_ record: DownloadRecord, from presenter: UIViewController, source: UIView? = nil) {
        guard let file = DownloadCenter.shared.shelf.place(of: record) else { return gone(presenter) }
        CacheDiet.touch(file)
        ClipExport.share(file, from: presenter, source: source)
    }

    static func showInFiles(_ record: DownloadRecord? = nil) {
        let shelf = DownloadCenter.shared.shelf
        let place = record.flatMap(shelf.place) ?? shelf.downloads
        try? FileManager.default.createDirectory(at: shelf.downloads, withIntermediateDirectories: true)
        var link = URLComponents(url: place, resolvingAgainstBaseURL: false)
        link?.scheme = "shareddocuments"
        if let url = link?.url { UIApplication.shared.open(url) }
    }

    private static func gone(_ presenter: UIViewController) {
        StudioNotices.shared.tell(Localized.text("The file is no longer on this device."))
    }
}

/// Asking, before anything is fetched.
extension DownloadDesk {
    /// Starts it once nothing stands in the way: Photos has been asked, there is room, and a large file
    /// over a network that is paid for by the byte is what the person wants.
    static func begin(_ subject: DownloadSubject, to landing: DownloadLanding) {
        Theme.Haptics.tap()
        Task {
            if landing == .photos {
                guard await mayAddToPhotos(subject) else { return }
            }
            let record = subject.record(for: landing)
            let size = await size(of: subject, as: record)
            if let size, let shortage = shortage(size) { return refuse(shortage) }
            if let size, subject.local == nil, DownloadCenter.shared.isCostly, size >= DownloadRoom.largeOnCellular {
                guard await wantsOverCellular(record.name, size) else { return }
            }
            DownloadCenter.shared.begin(record, local: subject.local)
            if (size ?? 0) >= worthTelling { await offerNotices() }
        }
    }

    private static func size(of subject: DownloadSubject, as record: DownloadRecord) async -> Int? {
        if let size = subject.size { return size }
        guard subject.local == nil, record.form == .original,
            let source = try? await DownloadRequests.source(of: record)
        else { return nil }
        return try? await DownloadRequests.size(of: source).total
    }

    private static func shortage(_ size: Int) -> Int? {
        guard case .short(let bytes) = DownloadRoom.verdict(total: size, held: 0, free: DownloadCenter.freeSpace)
        else { return nil }
        return bytes
    }

    private static func refuse(_ shortage: Int) {
        let alert = UIAlertController(
            title: DownloadWords.failure(.noSpace),
            message: DownloadWords.short(by: shortage, free: DownloadCenter.freeSpace), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: Localized.text("OK"), style: .default))
        front?.present(alert, animated: true)
    }

    /// Asks whether that much may come over a network that is paid for by the byte.
    static func wantsOverCellular(_ name: String, _ size: Int) async -> Bool {
        await withCheckedContinuation { answer in
            let alert = UIAlertController(
                title: Localized.text("Download %@ without Wi-Fi?", DownloadWords.size(size)), message: name,
                preferredStyle: .alert)
            alert.addAction(
                UIAlertAction(title: Localized.text("Cancel"), style: .cancel) { _ in answer.resume(returning: false) })
            let go = UIAlertAction(title: Localized.text("Download"), style: .default) { _ in
                answer.resume(returning: true)
            }
            alert.addAction(go)
            alert.preferredAction = go
            guard let front else { return answer.resume(returning: false) }
            front.present(alert, animated: true)
        }
    }

    /// Asked while the app is in front, since the file lands when it may not be.
    private static func mayAddToPhotos(_ subject: DownloadSubject) async -> Bool {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        if status == .authorized || status == .limited { return true }
        Theme.Haptics.warning()
        let alert = UIAlertController(
            title: Localized.text("Photos access is off"),
            message: Localized.text("Tailscode needs permission to add this to your photo library."),
            preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: Localized.text("Cancel"), style: .cancel))
        alert.addAction(
            UIAlertAction(title: DownloadWords.verb(.files), style: .default) { _ in begin(subject, to: .files) })
        alert.addAction(
            UIAlertAction(title: Localized.text("Open Settings"), style: .default) { _ in
                NotificationManager.openSystemSettings()
            })
        front?.present(alert, animated: true)
        return false
    }

    /// A download worth leaving the app for is the moment to ask whether its end may be told.
    private static func offerNotices() async {
        guard await NotificationManager.authorizationStatus() == .notDetermined else { return }
        await NotificationManager.requestAuthorization(source: "download")
    }
}

/// A file that landed, in the system's own viewer, which reads far more kinds than this app draws.
final class DownloadPreviewController: QLPreviewController, QLPreviewControllerDataSource {
    private let file: URL

    init(file: URL) {
        self.file = file
        super.init(nibName: nil, bundle: nil)
        dataSource = self
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem {
        file as NSURL
    }
}
