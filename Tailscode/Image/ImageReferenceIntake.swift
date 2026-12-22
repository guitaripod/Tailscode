import ImageIO
import MidgarCore
import PhotosUI
import TailscodeCore
import UIKit
import UniformTypeIdentifiers

/// Every way a picture to start from gets in, from any screen that starts from one.
///
/// The photo library, the camera, a file, the clipboard, a drop and the machine's own gallery are six
/// doors onto one gesture — hold this picture, the next render starts from it — so one object
/// owns the pickers and their delegates and the screen that presents it decides nothing but
/// where. Which doors are offered is read off the device: no camera on a simulator, no Paste
/// when the clipboard holds no picture, no gallery when the machine has none.
///
/// Whatever the door, the bytes are kept as they came and given a file, off the main thread, and
/// several are taken in the order they were handed over: the words address them by their place.
@MainActor
final class ImageReferenceIntake: NSObject {
    /// Draws on a picture that is held, where the screen can.
    var onMarkUp: ((ImageGenReference) -> Void)?

    private weak var presenter: UIViewController?
    private let studio: ImageStudio
    private let limit: Int
    private let hold: @MainActor ([String]) -> Void
    private let refuse: @MainActor () -> Void
    private let hasGallery: @MainActor () -> Bool
    private let onLibrary: () -> Void
    let thumbs = StudioReferenceThumbs()

    /// The largest picture taken in, so a drop of a raw photograph cannot stall the machine's upload:
    /// the same ceiling an attachment to a chat has.
    nonisolated private static let ceiling = 24 * 1024 * 1024

    /// The studio's own intake: pictures become references, up to what the encoder holds, and the
    /// gallery is the machine's own.
    init(presenter: UIViewController, studio: ImageStudio, onLibrary: @escaping () -> Void) {
        self.presenter = presenter
        self.studio = studio
        self.limit = ImageGenSlot.referenceLimit
        self.hold = { paths in
            for path in paths {
                if let known = studio.exhibit(atPath: path) {
                    studio.start(from: known)
                } else {
                    studio.attach(ImageGenReference(path: path))
                }
            }
        }
        self.refuse = { studio.say(ImageGenWords.unreadable) }
        self.hasGallery = { !studio.library.isEmpty }
        self.onLibrary = onLibrary
    }

    /// An intake for a decision that takes exactly one picture — the first frame of a clip — and
    /// hands its file to `deliver` rather than to the studio's references. Whether the gallery is
    /// offered is the caller's, because only the caller knows whether that gallery is on the machine
    /// that will use the picture.
    init(
        presenter: UIViewController, deliver: @escaping @MainActor (String) -> Void,
        refuse: @escaping @MainActor (String) -> Void, hasGallery: @escaping @MainActor () -> Bool,
        onLibrary: @escaping () -> Void
    ) {
        self.presenter = presenter
        self.studio = ImageStudio.shared
        self.limit = 1
        self.hold = { $0.first.map(deliver) }
        self.refuse = { refuse(ImageGenWords.unreadable) }
        self.hasGallery = hasGallery
        self.onLibrary = onLibrary
    }

    var available: [ImageGenReferenceSource] {
        ImageGenReferenceSource.allCases.filter { source in
            switch source {
            case .photos, .files: return true
            case .camera: return UIImagePickerController.isSourceTypeAvailable(.camera)
            case .clipboard: return UIPasteboard.general.hasImages
            case .library: return hasGallery()
            }
        }
    }

    func menu(references: [ImageGenReference]) -> UIMenu { UIMenu(children: rows(holding: references)) }

    /// What the slot opens: the ways in while nothing is held, and once something is, each picture
    /// under the number the words address it by, with what can be done to that one alone.
    func rows(holding references: [ImageGenReference]) -> [UIMenuElement] {
        let sources = ImageChip.sourceActions(available: available) { [weak self] source in
            self?.present(source)
        }
        guard !references.isEmpty else {
            return [UIMenu(title: ImageGenWords.attachTitle, options: .displayInline, children: sources)]
        }
        var rows: [UIMenuElement] = []
        if references.count < ImageGenSlot.referenceLimit {
            rows.append(
                UIMenu(
                    title: ImageGenWords.attachMoreTitle, image: UIImage(systemName: "photo.badge.plus"),
                    children: sources))
        }
        guard references.count > 1 else {
            return rows + [UIMenu(options: .displayInline, children: references.flatMap(verbs))]
        }
        let held = references.enumerated().map { index, reference in
            UIMenu(
                title: "\(ImageGenWords.referenceSlot(index + 1))  \(reference.chip)",
                image: thumbs.row(of: reference, in: studio.library), children: verbs(on: reference))
        }
        rows.append(UIMenu(title: ImageGenWords.addressHint, options: .displayInline, children: held))
        rows.append(
            UIAction(
                title: ImageGenWords.removeReference, subtitle: ImageGenWords.detachHint,
                image: UIImage(systemName: "trash"), attributes: .destructive
            ) { [weak self] _ in
                Theme.Haptics.tap()
                self?.studio.detachAll()
            })
        return rows
    }

    /// Reads the small copies of these ahead of the menu, which cannot wait for them once it is open.
    func warm(_ references: [ImageGenReference]) {
        for reference in references { _ = thumbs.row(of: reference, in: studio.library) }
    }

    private func verbs(on reference: ImageGenReference) -> [UIMenuElement] {
        var rows: [UIMenuElement] = []
        if onMarkUp != nil {
            rows.append(
                UIAction(
                    title: StudioMarkupWords.title, subtitle: StudioMarkupWords.hint,
                    image: UIImage(systemName: StudioMarkupWords.symbol)
                ) { [weak self] _ in self?.onMarkUp?(reference) })
        }
        rows.append(
            UIAction(
                title: ImageGenWords.removeReference, image: UIImage(systemName: "xmark.circle"),
                attributes: .destructive
            ) { [weak self] _ in
                Theme.Haptics.tap()
                self?.studio.detach(reference.id)
            })
        return rows
    }

    func present(_ source: ImageGenReferenceSource) {
        Theme.Haptics.tap()
        switch source {
        case .photos: presentPhotos()
        case .camera: presentCamera()
        case .files: presentFiles()
        case .clipboard: take(UIPasteboard.general.itemProviders)
        case .library: onLibrary()
        }
    }

    /// The system's own photo picker: it runs outside the app, which is handed what was chosen and can
    /// see nothing else. The numbers it puts on the pictures are the places the words will use.
    private func presentPhotos() {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = limit
        config.selection = .ordered
        config.preferredAssetRepresentationMode = .compatible
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        presenter?.present(picker, animated: true)
    }

    private func presentCamera() {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { return }
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = self
        presenter?.present(picker, animated: true)
    }

    private func presentFiles() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
        picker.delegate = self
        picker.allowsMultipleSelection = limit > 1
        presenter?.present(picker, animated: true)
    }
}

/// Taking them in.
extension ImageReferenceIntake {
    /// Whether anything handed over is a picture, for whoever has to answer before it can be read.
    static func isPicture(_ provider: NSItemProvider) -> Bool { pictureType(of: provider) != nil }

    nonisolated private static func pictureType(of provider: NSItemProvider) -> String? {
        provider.registeredTypeIdentifiers.first { UTType($0)?.conforms(to: .image) == true }
    }

    /// Takes in pictures handed over together. What could not be read is left out, and said only when
    /// it was all of them.
    func take(_ providers: [NSItemProvider]) {
        let pictures = providers.compactMap { provider in
            Self.pictureType(of: provider).map { (provider, $0) }
        }.prefix(limit)
        guard !pictures.isEmpty else { return refuse() }
        let basket = Basket(waiting: pictures.count) { [weak self] in self?.settle($0) }
        for (index, picture) in pictures.enumerated() {
            let name = picture.0.suggestedName ?? "photo"
            picture.0.loadDataRepresentation(forTypeIdentifier: picture.1) { data, _ in
                let path = data.flatMap { Self.stage($0, named: name) }
                DispatchQueue.main.async { MainThread.call { basket.take(path, at: index) } }
            }
        }
    }

    /// The same for bytes already in hand.
    func take(_ read: @escaping @Sendable () -> (Data, String)?) {
        let basket = Basket(waiting: 1) { [weak self] in self?.settle($0) }
        Task {
            let path = await Task.detached(priority: .userInitiated) {
                read().flatMap { Self.stage($0.0, named: $0.1) }
            }.value
            basket.take(path, at: 0)
        }
    }

    private func settle(_ paths: [String]) {
        guard !paths.isEmpty else {
            MidgarLog.info("studio: nothing handed over could be read as a picture", category: .ui)
            return refuse()
        }
        Theme.Haptics.selection()
        hold(paths)
    }

    /// Gives a picture a file, under a name that ends in what it is. Bytes no picture can be read from
    /// are nobody's to start from.
    nonisolated private static func stage(_ data: Data, named name: String) -> String? {
        guard data.count <= ceiling, let source = CGImageSourceCreateWithData(data as CFData, nil),
            CGImageSourceGetCount(source) > 0
        else { return nil }
        let stem = (name as NSString).deletingPathExtension
        return ImageGenFiles.stage(data, named: stem + "." + ImageBytes.kind(of: data).ext)
    }

    /// The pictures as they arrive, each in its own time, kept in the order they were handed over.
    @MainActor
    private final class Basket {
        private var arrived: [Int: String] = [:]
        private var waiting: Int
        private let done: @MainActor ([String]) -> Void

        init(waiting: Int, done: @escaping @MainActor ([String]) -> Void) {
            self.waiting = waiting
            self.done = done
        }

        func take(_ path: String?, at index: Int) {
            arrived[index] = path
            waiting -= 1
            guard waiting == 0 else { return }
            done(arrived.sorted { $0.key < $1.key }.map(\.value))
        }
    }
}

extension ImageReferenceIntake: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty else { return }
        take(results.map(\.itemProvider))
    }
}

extension ImageReferenceIntake: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true)
        guard let image = info[.originalImage] as? UIImage else { return refuse() }
        take { image.jpegData(compressionQuality: 0.92).map { ($0, "photo.jpg") } }
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
    }
}

extension ImageReferenceIntake: UIDocumentPickerDelegate {
    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        let chosen = urls.prefix(limit)
        guard !chosen.isEmpty else { return }
        let basket = Basket(waiting: chosen.count) { [weak self] in self?.settle($0) }
        for (index, url) in chosen.enumerated() {
            Task {
                let path = await Task.detached(priority: .userInitiated) {
                    (try? Data(contentsOf: url)).flatMap { Self.stage($0, named: url.lastPathComponent) }
                }.value
                basket.take(path, at: index)
            }
        }
    }
}
