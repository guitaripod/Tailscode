import CodingAgentKit
import TailscodeCore
import UIKit

/// The one control a file is kept by, wherever it is shown: how large it is and an arrow, then a ring
/// that fills with how far it has come, then a tick. A press opens the menu of what can be done now.
final class DownloadPill: UIButton {
    enum Look {
        /// White over a dark ground, for a picture under it.
        case onPicture
        /// The same without words, for a tile too small for them.
        case onSmallPicture
        /// Ink on nothing, for a row.
        case inRow
    }

    private let look: Look
    private var subject: DownloadSubject?
    /// A download took it to another width than it is drawn at, for a row that lays it out once. Told a
    /// turn of the loop later, since a list may not be changed while it lays itself out.
    var onResized: (() -> Void)?

    init(_ look: Look) {
        self.look = look
        super.init(frame: .zero)
        showsMenuAsPrimaryAction = true
        preferredMenuElementOrder = .fixed
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
        menu = UIMenu(children: [
            UIDeferredMenuElement.offered { [weak self] show in
                show(self?.subject.map(DownloadDesk.menu) ?? [])
            }
        ])
        for name in [DownloadCenter.changed, DownloadCenter.moved] {
            NotificationCenter.default.addObserver(self, selector: #selector(turned), name: name, object: nil)
        }
        isHidden = true
        answersPointer(cornerRadius: 14)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Stands for a file, or for none.
    func show(_ subject: DownloadSubject?) {
        self.subject = subject
        isHidden = subject == nil
        render()
    }

    /// Whether something is going on that is worth seeing over a playing film.
    var isEngaged: Bool {
        subject.flatMap(DownloadDesk.standing).map { !$0.phase.isOver } ?? false
    }

    @objc private func turned() {
        guard window != nil, subject != nil else { return }
        render()
        guard onResized != nil, abs(intrinsicContentSize.width - bounds.width) > 1 else { return }
        Task { [weak self] in
            guard let self, self.window != nil else { return }
            self.onResized?()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { render() }
    }

    /// As large as a finger, whatever it is drawn as.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: min(0, (bounds.width - 44) / 2), dy: min(0, (bounds.height - 44) / 2)).contains(point)
    }

    private func render() {
        guard let subject else { return }
        let record = DownloadDesk.standing(subject)
        let reading = record.map(DownloadCenter.shared.reading)
        let words = Self.words(reading, size: subject.size)
        var config = UIButton.Configuration.plain()
        config.image = DownloadGlyph.image(reading, tint: tint(reading), side: glyphSide)
        config.imagePadding = 5
        if look != .onSmallPicture, let words {
            var title = AttributedString(words)
            title.font = Theme.Ramp.font(.rowStamp)
            config.attributedTitle = title
        }
        switch look {
        case .onPicture, .onSmallPicture:
            config.background.backgroundColor = UIColor.black.withAlphaComponent(0.6)
            config.cornerStyle = .capsule
            config.baseForegroundColor = .white
            config.contentInsets =
                look == .onPicture
                ? NSDirectionalEdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 10)
                : NSDirectionalEdgeInsets(top: 3, leading: 3, bottom: 3, trailing: 3)
        case .inRow:
            config.baseForegroundColor = Theme.Color.secondaryLabel
            config.imagePlacement = .trailing
            config.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 2)
        }
        configuration = config
        accessibilityLabel = Localized.text("Download %@", subject.name)
        accessibilityValue = reading.map(DownloadWords.spoken) ?? subject.size.map(DownloadWords.size)
    }

    private var glyphSide: CGFloat {
        switch look {
        case .onPicture: 16
        case .onSmallPicture: 14
        case .inRow: 22
        }
    }

    private func tint(_ reading: DownloadReading?) -> UIColor {
        guard look == .inRow else { return .white }
        switch reading?.record.phase {
        case .done?: return Theme.Color.success
        case .failed?: return Theme.Color.danger
        default: return Theme.Color.accent
        }
    }

    private static func words(_ reading: DownloadReading?, size: Int?) -> String? {
        guard let reading else { return size.map(DownloadWords.size) }
        switch reading.record.phase {
        case .asking, .finishing: return nil
        case .running, .paused: return reading.fraction.map(DownloadWords.percent)
        case .done, .failed: return (reading.record.total ?? size).map(DownloadWords.size)
        }
    }
}

/// The small mark of where a download stands.
@MainActor
enum DownloadGlyph {
    static func image(_ reading: DownloadReading?, tint: UIColor, side: CGFloat) -> UIImage? {
        guard let reading, let symbol = symbol(reading) else { return symbol("arrow.down.circle.fill", tint, side) }
        switch reading.record.phase {
        case .done, .failed: return self.symbol(symbol, tint, side)
        default: return ring(reading.fraction ?? 0, around: symbol, tint: tint, side: side + 4)
        }
    }

    private static func symbol(_ reading: DownloadReading) -> String? {
        switch reading.record.phase {
        case .asking, .running, .finishing: return "arrow.down"
        case .paused: return "pause.fill"
        case .done: return "checkmark.circle.fill"
        case .failed: return "exclamationmark.circle.fill"
        }
    }

    private static func symbol(_ name: String, _ tint: UIColor, _ side: CGFloat) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: side, weight: .semibold))?
            .withTintColor(tint, renderingMode: .alwaysOriginal)
    }

    /// Drawn anew twice a second at most, so it needs no layer that moves.
    static func ring(_ fraction: Double, around name: String, tint: UIColor, side: CGFloat) -> UIImage {
        let line: CGFloat = max(2, side * 0.11)
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let middle = CGPoint(x: side / 2, y: side / 2)
            let radius = (side - line) / 2
            let track = UIBezierPath(arcCenter: middle, radius: radius, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
            track.lineWidth = line
            tint.withAlphaComponent(0.28).setStroke()
            track.stroke()
            if fraction > 0 {
                let start = -CGFloat.pi / 2
                let fill = UIBezierPath(
                    arcCenter: middle, radius: radius, startAngle: start,
                    endAngle: start + 2 * .pi * CGFloat(min(1, max(0.02, fraction))), clockwise: true)
                fill.lineWidth = line
                fill.lineCapStyle = .round
                tint.setStroke()
                fill.stroke()
            }
            guard let mark = symbol(name, tint, side * 0.42) else { return }
            mark.draw(at: CGPoint(x: middle.x - mark.size.width / 2, y: middle.y - mark.size.height / 2))
        }.withRenderingMode(.alwaysOriginal)
    }
}
