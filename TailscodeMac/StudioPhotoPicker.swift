import AppKit
import PhotosUI
import TailscodeCore

/// The Mac's photo library as a place to start a picture from, which is where most of the pictures
/// people edit are. It is the system's own picker: it runs outside the app, which is handed what was
/// chosen and can see nothing else, so no permission is asked for.
@MainActor
final class StudioPhotoPicker: NSObject, PHPickerViewControllerDelegate {
    /// The one that is up. Nothing else holds it while the picker is.
    private static var standing: StudioPhotoPicker?

    private let picked: @MainActor ([StudioDrop]) -> Void

    private init(picked: @escaping @MainActor ([StudioDrop]) -> Void) {
        self.picked = picked
    }

    /// Raises the picker over the window somebody is working in, for as many pictures as there is room
    /// for, and hands over what they chose in the order they chose it: the words of an edit address
    /// its pictures by their place.
    static func present(
        limit: Int = ImageGenSlot.referenceLimit, on window: NSWindow? = NSApp.keyWindow,
        then picked: @escaping @MainActor ([StudioDrop]) -> Void
    ) {
        guard let host = window?.contentViewController else { return }
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = limit
        configuration.selection = .ordered
        configuration.preferredAssetRepresentationMode = .compatible
        let picker = PHPickerViewController(configuration: configuration)
        let source = StudioPhotoPicker(picked: picked)
        picker.delegate = source
        standing = source
        host.presentAsSheet(picker)
    }

    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        nonisolated(unsafe) let providers = results.map(\.itemProvider)
        MainThread.call {
            picker.dismiss(nil)
            finish(with: providers)
        }
    }

    private func finish(with providers: [NSItemProvider]) {
        Self.standing = nil
        guard !providers.isEmpty else { return }
        let basket = Basket(waiting: providers.count, picked: picked)
        for (index, provider) in providers.enumerated() {
            let name = provider.suggestedName ?? "photo"
            _ = provider.loadDataRepresentation(for: .image) { data, _ in
                DispatchQueue.main.async {
                    MainThread.call { basket.take(data.map { .pixels($0, named: name) }, at: index) }
                }
            }
        }
    }

    /// The pictures as they arrive, each in its own time, kept in the order they were chosen.
    @MainActor
    private final class Basket {
        private var arrived: [Int: StudioDrop] = [:]
        private var waiting: Int
        private let picked: @MainActor ([StudioDrop]) -> Void

        init(waiting: Int, picked: @escaping @MainActor ([StudioDrop]) -> Void) {
            self.waiting = waiting
            self.picked = picked
        }

        func take(_ drop: StudioDrop?, at index: Int) {
            arrived[index] = drop
            waiting -= 1
            guard waiting == 0 else { return }
            picked(arrived.sorted { $0.key < $1.key }.map(\.value))
        }
    }
}
