import TailscodeCore
import UIKit

/// How the Studio comes up on a phone or an iPad: over whatever the picture was in, so Done goes back
/// there, or back to the front where it is up already.
@MainActor
extension StudioCourier {
    typealias Say = @MainActor (String) -> Void

    static func carry(
        _ picture: ImagePayload, for errand: StudioErrand, over presenter: UIViewController,
        say: @escaping Say
    ) {
        carry(picture.exportData, named: picture.exportFilename, for: errand, over: presenter, say: say)
    }

    /// Takes a picture's bytes to the lane of `errand`. What cannot be read is said through `say`, where
    /// it was asked for, and nothing opens.
    static func carry(
        _ data: Data, named name: String, for errand: StudioErrand, over presenter: UIViewController,
        say: @escaping Say
    ) {
        Theme.Haptics.tap()
        Task { [weak presenter] in
            let parcel = await parcel(of: data, named: name, for: errand)
            arrive(with: parcel, or: StudioParcelWords.unreadable, over: presenter, say: say)
        }
    }

    /// Takes a clip to the Studio: its last frame at once, or a screen to choose a frame on.
    static func carry(
        clip source: URL, named name: String, for errand: StudioErrand, over presenter: UIViewController,
        say: @escaping Say
    ) {
        guard errand != .frame else { return chooseFrame(of: source, named: name, over: presenter) }
        Theme.Haptics.tap()
        say(StudioParcelWords.fetching)
        Task { [weak presenter] in
            let parcel = await parcel(clip: source, named: name, for: errand)
            arrive(with: parcel, or: StudioParcelWords.noFrame, over: presenter, say: say)
        }
    }

    /// Takes a file that is attached and not sent yet, picture or clip.
    static func carry(
        attached data: Data, named name: String, mime: String, for errand: StudioErrand,
        over presenter: UIViewController, say: @escaping Say
    ) {
        guard StudioErrand.clip.contains(errand) else {
            return carry(data, named: name, for: errand, over: presenter, say: say)
        }
        Task { [weak presenter] in
            let source = await Task.detached(priority: .userInitiated) {
                AttachedClip.keep(data, named: name, mime: mime)
            }.value
            guard let presenter else { return }
            guard let source else { return say(StudioParcelWords.noFrame) }
            carry(clip: source, named: name, for: errand, over: presenter, say: say)
        }
    }

    /// Takes a file that waits beside a box. One the upload desk keeps is read from where it lies.
    static func carry(
        attached file: PendingAttachment, for errand: StudioErrand, over presenter: UIViewController,
        say: @escaping Say
    ) {
        guard let kept = file.file else {
            return carry(
                attached: file.data, named: file.name, mime: file.mime, for: errand, over: presenter, say: say)
        }
        guard StudioErrand.clip.contains(errand) else {
            Task { [weak presenter] in
                let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: kept) }.value
                guard let presenter else { return }
                carry(data ?? Data(), named: file.name, for: errand, over: presenter, say: say)
            }
            return
        }
        carry(clip: kept, named: file.name, for: errand, over: presenter, say: say)
    }

    /// Opens a clip to choose a frame of it, standing still at `seconds`.
    static func chooseFrame(
        of source: URL, named name: String, at seconds: Double? = nil, over presenter: UIViewController
    ) {
        Theme.Haptics.tap()
        let picker = ClipFrameViewController(source: source, name: name, at: seconds)
        picker.onTake = { [weak presenter] picker, parcel in
            picker.dismiss(animated: true) {
                presenter.map { open(parcel, over: $0) }
            }
        }
        presenter.frontmostPresented.present(
            UINavigationController(rootViewController: picker), animated: true)
    }

    /// The rows a menu offers for them, in a run of their own.
    static func rows(_ errands: [StudioErrand], act: @escaping @MainActor (StudioErrand) -> Void) -> UIMenu {
        UIMenu(
            options: .displayInline,
            children: errands.map { errand in
                UIAction(
                    title: errand.title, subtitle: errand.hint, image: UIImage(systemName: errand.symbol)
                ) { _ in act(errand) }
            })
    }

    static func open(_ parcel: StudioParcel, over presenter: UIViewController) {
        StudioNavigationController.open(parcel.lane, over: presenter).take(parcel)
    }

    private static func arrive(
        with parcel: StudioParcel?, or reason: String, over presenter: UIViewController?, say: Say
    ) {
        guard let presenter, presenter.viewIfLoaded?.window != nil else { return }
        guard let parcel else {
            Theme.Haptics.error()
            return say(reason)
        }
        open(parcel, over: presenter)
    }
}
