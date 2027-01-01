import LinkPresentation
import TailscodeCore
import UIKit

/// The setup page on its way to the computer. AirDrop gets the bare address, which a Mac opens in its browser at once;
/// whatever carries words gets a sentence with the address in it.
@MainActor
enum SetupShare {
    /// - Parameter sent: the page left this device, by whatever road.
    static func present(from presenter: UIViewController, source: UIView, sent: @escaping () -> Void) {
        guard let address = URL(string: SetupHandoff.pageURL) else { return }
        let sheet = UIActivityViewController(
            activityItems: [SetupAddressItem(address: address), SetupMessageItem()], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = source
        sheet.popoverPresentationController?.sourceRect = source.bounds
        sheet.completionWithItemsHandler = { _, completed, _, _ in
            if completed { sent() }
        }
        presenter.present(sheet, animated: true)
    }

    fileprivate nonisolated static func takesTheAddressAlone(_ activity: UIActivity.ActivityType?) -> Bool {
        switch activity {
        case .airDrop, .copyToPasteboard, .addToReadingList: return true
        default: return false
        }
    }
}

private nonisolated final class SetupAddressItem: NSObject, UIActivityItemSource {
    private let address: URL

    init(address: URL) { self.address = address }

    func activityViewControllerPlaceholderItem(_ sheet: UIActivityViewController) -> Any { address }

    func activityViewController(
        _ sheet: UIActivityViewController, itemForActivityType activity: UIActivity.ActivityType?
    ) -> Any? {
        SetupShare.takesTheAddressAlone(activity) ? address : nil
    }

    func activityViewControllerLinkMetadata(_ sheet: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.originalURL = address
        metadata.url = address
        metadata.title = SetupHandoff.previewTitle
        return metadata
    }
}

private nonisolated final class SetupMessageItem: NSObject, UIActivityItemSource {
    func activityViewControllerPlaceholderItem(_ sheet: UIActivityViewController) -> Any { SetupHandoff.message }

    func activityViewController(
        _ sheet: UIActivityViewController, itemForActivityType activity: UIActivity.ActivityType?
    ) -> Any? {
        SetupShare.takesTheAddressAlone(activity) ? nil : SetupHandoff.message
    }

    func activityViewController(
        _ sheet: UIActivityViewController, subjectForActivityType activity: UIActivity.ActivityType?
    ) -> String {
        SetupHandoff.previewTitle
    }
}
