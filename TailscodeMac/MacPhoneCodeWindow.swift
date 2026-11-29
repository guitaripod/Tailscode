import AppKit
import TailscodeCore

/// The phone app handed over from the Help menu: the App Store listing as a code the phone's
/// camera reads, the sentence saying what the phone adds, and a button that copies the link for a
/// phone the camera cannot reach. Nothing opens it by itself. Held statically because a window
/// presented from a local variable is released while it is still on screen.
@MainActor
final class MacPhoneCodeWindow: NSWindowController {
    private static var current: MacPhoneCodeWindow?
    private static let codeSide: CGFloat = 220

    static func present() {
        let controller = current ?? MacPhoneCodeWindow()
        current = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    private init() {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 380, height: 420),
            styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = Localized.text("Tailscode on iPhone")
        window.isReleasedWhenClosed = false
        MacTheme.Chrome.adopt(window)
        super.init(window: window)
        window.contentView = Self.makeContent(scale: window.backingScaleFactor)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private static func makeContent(scale: CGFloat) -> NSView {
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .centerX
        column.spacing = MacTheme.Spacing.m
        column.edgeInsets = NSEdgeInsets(top: 24, left: 24, bottom: 20, right: 24)
        column.translatesAutoresizingMaskIntoConstraints = false

        column.addArrangedSubview(codePlate(scale: scale))

        let headline = NSTextField(wrappingLabelWithString: Localized.text("Your agents find you on your phone"))
        headline.font = MacTheme.Ramp.font(.headline)
        headline.alignment = .center
        column.addArrangedSubview(headline)
        headline.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -48).isActive = true
        column.setCustomSpacing(MacTheme.Spacing.xs, after: headline)

        let body = NSTextField(
            wrappingLabelWithString: Localized.text(
                "Scan with your iPhone's camera. When an agent stops to ask while you are away from this Mac, the question waits on your Lock Screen."))
        body.font = MacTheme.Ramp.font(.panelLabel)
        body.textColor = MacTheme.Color.secondaryLabel
        body.alignment = .center
        column.addArrangedSubview(body)
        body.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -48).isActive = true

        let copy = RowKit.ActionButton(title: Localized.text("Copy Link")) {
            RowKit.copyToClipboard(MacStoreDoors.listing.absoluteString)
        }
        copy.bezelStyle = .rounded
        column.addArrangedSubview(copy)

        let container = NSView()
        container.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: container.topAnchor),
            column.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            column.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        return container
    }

    /// The code on a white plate with a quiet zone, so a camera reads it on a dark theme too.
    private static func codePlate(scale: CGFloat) -> NSView {
        let plate = NSView()
        plate.wantsLayer = true
        plate.layer?.backgroundColor = NSColor.white.cgColor
        plate.layer?.cornerRadius = 14
        plate.translatesAutoresizingMaskIntoConstraints = false
        plate.setAccessibilityElement(true)
        plate.setAccessibilityRole(.image)
        plate.setAccessibilityLabel(Localized.text("Code for Tailscode on the App Store"))

        let code = NSImageView()
        code.image = MacStoreDoors.listingCode(side: codeSide, scale: scale)
        code.imageScaling = .scaleProportionallyUpOrDown
        code.translatesAutoresizingMaskIntoConstraints = false
        plate.addSubview(code)

        let inset: CGFloat = 16
        NSLayoutConstraint.activate([
            plate.widthAnchor.constraint(equalToConstant: codeSide + inset * 2),
            plate.heightAnchor.constraint(equalToConstant: codeSide + inset * 2),
            code.centerXAnchor.constraint(equalTo: plate.centerXAnchor),
            code.centerYAnchor.constraint(equalTo: plate.centerYAnchor),
            code.widthAnchor.constraint(equalToConstant: codeSide),
            code.heightAnchor.constraint(equalToConstant: codeSide),
        ])
        return plate
    }
}
