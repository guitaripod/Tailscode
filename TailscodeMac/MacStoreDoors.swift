import AppKit
import CoreImage
import TailscodeCore

/// The App Store doors a person opens on purpose from the Help menu, the Mac's counterpart of the
/// phone's `AppStoreLinks` rows: the review form (only on the copy the store sold), the listing
/// handed to the system's share menu beside one sentence saying what the app is, and the phone
/// app as a code to scan (`MacPhoneCodeWindow`). None of them counts toward or resets the review
/// policy: they are doors, not asks.
@MainActor
enum MacStoreDoors {
    static let appID = "6791660932"
    static let listing = URL(string: "https://apps.apple.com/app/id\(appID)")!

    #if TAILSCODE_MAS
        static let writeReview = URL(string: "macappstore://apps.apple.com/app/id\(appID)?action=write-review")!

        static func rate() {
            NSWorkspace.shared.open(writeReview)
        }
    #endif

    /// The line beside the link in a share, so the message is never a bare URL.
    static var sharePitch: String {
        Localized.text("Tailscode: Claude Code, Codex and your other coding agents, from your Mac and your phone.")
    }

    /// The system's own Share menu item, its submenu listing every service that can take the
    /// listing and its sentence.
    static func shareMenuItem() -> NSMenuItem {
        let item = NSSharingServicePicker(items: [sharePitch, listing]).standardShareMenuItem
        item.title = Localized.text("Share Tailscode")
        return item
    }

    /// The listing as a code a phone's camera reads, drawn crisp at `side` points for `scale`.
    static func listingCode(side: CGFloat, scale: CGFloat) -> NSImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(listing.absoluteString.utf8), forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let code = filter.outputImage else { return nil }
        let factor = max(1, (side * scale / code.extent.width).rounded(.down))
        let grown = code.samplingNearest().transformed(by: CGAffineTransform(scaleX: factor, y: factor))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let cgImage = context.createCGImage(grown, from: grown.extent) else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: side, height: side))
    }
}
