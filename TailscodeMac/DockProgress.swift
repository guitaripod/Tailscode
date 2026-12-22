import AppKit
import TailscodeCore

/// The app's icon in the Dock while the Studio's machine works: the icon with a bar along its foot, and
/// how many are owed when it is more than one. With nothing out it is the plain icon again.
@MainActor
final class DockProgress {
    private var view: DockProgressView?

    func show(_ mark: StudioMark) {
        let tile = NSApp.dockTile
        tile.badgeLabel = mark.count > 0 ? "\(mark.count)" : nil
        if let progress = mark.progress {
            let shown = view ?? DockProgressView(frame: NSRect(origin: .zero, size: tile.size))
            shown.progress = progress
            view = shown
            if tile.contentView !== shown { tile.contentView = shown }
        } else if view != nil {
            view = nil
            tile.contentView = nil
        }
        tile.display()
    }
}

/// The icon and its bar, drawn to whatever size the tile is.
@MainActor
final class DockProgressView: NSView {
    var progress: Double = 0 {
        didSet { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage?.draw(in: bounds)
        let track = Self.track(in: bounds)
        let whole = NSBezierPath(
            roundedRect: track, xRadius: track.height / 2, yRadius: track.height / 2)
        NSColor.black.withAlphaComponent(0.55).setFill()
        whole.fill()
        let inner = track.insetBy(dx: track.height * 0.2, dy: track.height * 0.2)
        if progress > 0 {
            var done = inner
            done.size.width = max(inner.height, inner.width * min(1, progress))
            NSColor.white.setFill()
            NSBezierPath(
                roundedRect: done, xRadius: inner.height / 2, yRadius: inner.height / 2
            ).fill()
        }
        NSColor.white.withAlphaComponent(0.4).setStroke()
        whole.lineWidth = max(0.5, bounds.width / 256)
        whole.stroke()
    }

    /// Inside the icon's own rounded square, which macOS draws with a margin around it.
    static func track(in bounds: NSRect) -> NSRect {
        let side = min(bounds.width, bounds.height)
        return NSRect(
            x: bounds.midX - side * 0.31, y: bounds.minY + side * 0.17, width: side * 0.62,
            height: side * 0.09)
    }
}
