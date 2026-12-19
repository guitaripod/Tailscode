import AppKit
import CoreText
import MidgarStage
import TailscodeCore

/// `PhoneOffer`'s screens on the stage every Midgar app shares: the theme's dark colours as a
/// sidebar's ribbons with dust rising through them, and a hand of phones, one for each screen,
/// painted from `PhoneArt` off the main thread.
enum PhoneStage {
    /// The theme's colours as a dark appearance resolves them, for the card that is always dark.
    struct Inks: Sendable, Hashable {
        var stage: ProStage.Inks
        var success: MidgarHeroColor

        @MainActor
        init(_ appearance: NSAppearance) {
            stage = ProStage.Inks(appearance)
            success = MidgarHeroColor(MacTheme.Color.success, in: appearance)
        }

        var ground: MidgarHeroColor { ProTourCards.deepened(stage) }

        func color(_ ink: PhoneArt.Ink) -> MidgarHeroColor {
            switch ink {
            case .ground: mixed(stage.surface, Self.black, 0.62)
            case .shade: Self.shade
            case .label: stage.label
            case .accent: stage.accent
            case .info: stage.info
            case .special: stage.special
            case .success: success
            case .onAccent: Self.readable(on: stage.accent)
            }
        }

        /// Black or white, whichever reads better on `ink`.
        static func readable(on ink: MidgarHeroColor) -> MidgarHeroColor {
            let luminance = 0.2126 * ink.red + 0.7152 * ink.green + 0.0722 * ink.blue
            return luminance > 0.6 ? black : MidgarHeroColor(red: 1, green: 1, blue: 1)
        }

        var signature: String {
            [stage.accent, stage.info, stage.special, stage.surface, stage.label, success].map(ProStage.hex)
                .joined(separator: ",")
        }

        private func mixed(_ from: MidgarHeroColor, _ to: MidgarHeroColor, _ share: Double) -> MidgarHeroColor {
            MidgarHeroColor(
                red: from.red + (to.red - from.red) * share, green: from.green + (to.green - from.green) * share,
                blue: from.blue + (to.blue - from.blue) * share)
        }

        private static let black = MidgarHeroColor(red: 0, green: 0, blue: 0)
        private static let shade = MidgarHeroColor(red: 0.02, green: 0.02, blue: 0.03)
    }

    static func look(_ inks: Inks) -> MidgarHeroLook {
        var look = ProStage.sidebarLook(inks.stage, for: .symbol(ProStage.proSymbol))
        look.arrangement = .fan
        look.cardHeight = cardHeight
        return look
    }

    static func cardID(_ stop: PhoneOffer.Stop, inks: Inks) -> String {
        "phone.\(stop.rawValue).\(inks.signature)"
    }

    static func stop(of cardID: String) -> PhoneOffer.Stop? {
        let parts = cardID.split(separator: ".")
        guard parts.count > 1, parts[0] == "phone" else { return nil }
        return PhoneOffer.Stop(rawValue: String(parts[1]))
    }

    @concurrent
    static func cards(_ inks: Inks) async -> [MidgarHeroCard] {
        PhoneOffer.Stop.allCases.compactMap { stop in
            paint(stop, inks: inks).map {
                MidgarHeroCard(id: cardID(stop, inks: inks), image: $0, corner: PhoneArt.corner)
            }
        }
    }

    /// One phone, `scale` pixels to each of `PhoneArt`'s measures.
    static func paint(_ stop: PhoneOffer.Stop, inks: Inks, scale: CGFloat = paintScale) -> CGImage? {
        let size = CGSize(width: PhoneArt.width * scale, height: PhoneArt.height * scale)
        guard
            let context = CGContext(
                data: nil, width: Int(size.width.rounded()), height: Int(size.height.rounded()), bitsPerComponent: 8,
                bytesPerRow: 0, space: ProStage.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: scale, y: -scale)
        let painter = Painter(context: context, inks: inks)
        PhoneArt.marks(for: stop).forEach(painter.draw)
        return context.makeImage()
    }

    private static let cardHeight = 0.86
    private static let paintScale: CGFloat = 0.62

    /// Draws marks on a context already turned to count from the top left.
    private struct Painter {
        let context: CGContext
        let inks: Inks

        func draw(_ mark: PhoneArt.Mark) {
            switch mark {
            case .fill(let box, let radius, let ink, let alpha):
                context.setFillColor(color(ink, alpha))
                context.addPath(rounded(rect(box), radius))
                context.fillPath()
            case .outline(let box, let radius, let ink, let alpha, let width):
                context.setStrokeColor(color(ink, alpha))
                context.setLineWidth(width)
                let inset = rect(box).insetBy(dx: width / 2, dy: width / 2)
                context.addPath(rounded(inset, max(radius - width / 2, 0)))
                context.strokePath()
            case .stroke(let spots, let ink, let alpha, let width):
                guard let first = spots.first else { return }
                context.setStrokeColor(color(ink, alpha))
                context.setLineWidth(width)
                context.setLineCap(.round)
                context.setLineJoin(.round)
                context.move(to: point(first))
                spots.dropFirst().forEach { context.addLine(to: point($0)) }
                context.strokePath()
            case .shape(let spots, let ink, let alpha):
                guard let first = spots.first else { return }
                context.setFillColor(color(ink, alpha))
                context.move(to: point(first))
                spots.dropFirst().forEach { context.addLine(to: point($0)) }
                context.closePath()
                context.fillPath()
            case .wash(let ink, let strength, let depth):
                clipped {
                    gradient(ink, strength) { context.drawLinearGradient($0, start: .zero, end: CGPoint(x: 0, y: depth), options: []) }
                }
            case .glow(let spot, let radius, let ink, let alpha):
                clipped {
                    gradient(ink, alpha) {
                        context.drawRadialGradient(
                            $0, startCenter: point(spot), startRadius: 0, endCenter: point(spot), endRadius: radius,
                            options: [])
                    }
                }
            case .clock(let text, let size, let box):
                write(text, size: size, in: rect(box))
            }
        }

        private func color(_ ink: PhoneArt.Ink, _ alpha: Double) -> CGColor {
            ProStage.color(inks.color(ink), alpha: alpha)
        }

        private func rect(_ box: PhoneArt.Box) -> CGRect {
            CGRect(x: box.x, y: box.top, width: box.width, height: box.height)
        }

        private func point(_ spot: PhoneArt.Spot) -> CGPoint {
            CGPoint(x: spot.x, y: spot.y)
        }

        private func rounded(_ rect: CGRect, _ radius: Double) -> CGPath {
            let fits = max(min(radius, rect.width / 2, rect.height / 2), 0)
            return CGPath(roundedRect: rect, cornerWidth: fits, cornerHeight: fits, transform: nil)
        }

        /// Light that keeps to the screen, under the bezel's rounded corners.
        private func clipped(_ draw: () -> Void) {
            context.saveGState()
            context.addPath(rounded(rect(PhoneArt.screen), 52))
            context.clip()
            draw()
            context.restoreGState()
        }

        private func gradient(_ ink: PhoneArt.Ink, _ strength: Double, _ draw: (CGGradient) -> Void) {
            let colors = [color(ink, strength), color(ink, 0)] as CFArray
            guard let gradient = CGGradient(colorsSpace: ProStage.colorSpace, colors: colors, locations: [0, 1]) else {
                return
            }
            draw(gradient)
        }

        /// The clock in the system's light face, set upright on a context that counts downwards.
        private func write(_ text: String, size: Double, in box: CGRect) {
            let attributes: [NSAttributedString.Key: Any] = [
                NSAttributedString.Key(kCTFontAttributeName as String): NSFont.systemFont(ofSize: size, weight: .light),
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color(.label, 0.95),
            ]
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
            var ascent: CGFloat = 0
            var descent: CGFloat = 0
            let wide = CGFloat(CTLineGetTypographicBounds(line, &ascent, &descent, nil))
            context.saveGState()
            context.translateBy(x: box.midX - wide / 2, y: box.midY + (ascent - descent) / 2)
            context.scaleBy(x: 1, y: -1)
            context.textPosition = .zero
            CTLineDraw(line, context)
            context.restoreGState()
        }
    }
}
