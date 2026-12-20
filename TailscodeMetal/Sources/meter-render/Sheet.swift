#if os(macOS)
    import AppKit
    import CoreGraphics
    import Foundation
    import ImageIO
    import TailscodeCore
    import TailscodeMetal
    import UniformTypeIdentifiers

    /// Every state a meter can be in, drawn at a few instants side by side on the canvas it sits on,
    /// so a change to the shader can be looked at rather than imagined.
    struct Sheet {
        enum Scenario {
            case steady
            case entrance
            case rise(from: Double)
        }

        struct Specimen {
            let label: String
            let shape: MeterShape
            let length: Double
            let thickness: Double
            let fill: Double
            let tone: ContextFill.Tone
            let tailTone: ContextFill.Tone
            let marks: MeterMarks
            let scenario: Scenario
        }

        let renderer: MeterRenderer
        let light: Bool
        let calm: Bool
        let theme: UsageMeterTheme
        let scale: Double

        static let specimens: [Specimen] = [
            Specimen(
                label: "empty, tail", shape: .bar, length: 300, thickness: 6, fill: 0, tone: .quiet,
                tailTone: .quiet, marks: MeterMarks(tick: 0.3, tailEnd: 0.2), scenario: .steady),
            Specimen(
                label: "calm 12%", shape: .bar, length: 300, thickness: 6, fill: 0.12, tone: .quiet,
                tailTone: .quiet, marks: MeterMarks(tick: 0.4, tailEnd: 0.3), scenario: .steady),
            Specimen(
                label: "building 42%", shape: .bar, length: 300, thickness: 6, fill: 0.42,
                tone: .quiet, tailTone: .quiet, marks: MeterMarks(tick: 0.5), scenario: .steady),
            Specimen(
                label: "tight 72%", shape: .bar, length: 300, thickness: 6, fill: 0.72,
                tone: .attention, tailTone: .attention,
                marks: MeterMarks(tick: 0.55, tickApproximate: true, tailEnd: 0.96),
                scenario: .steady),
            Specimen(
                label: "critical 91%", shape: .bar, length: 300, thickness: 6, fill: 0.91,
                tone: .danger, tailTone: .danger, marks: MeterMarks(tick: 0.6, tailEnd: 1),
                scenario: .steady),
            Specimen(
                label: "wall", shape: .bar, length: 300, thickness: 6, fill: 1, tone: .danger,
                tailTone: .danger, marks: MeterMarks(tick: 0.8), scenario: .steady),
            Specimen(
                label: "rise 35→64%", shape: .bar, length: 300, thickness: 6, fill: 0.64,
                tone: .quiet, tailTone: .quiet, marks: MeterMarks(tick: 0.5),
                scenario: .rise(from: 0.35)),
            Specimen(
                label: "charge-up 58%", shape: .bar, length: 300, thickness: 6, fill: 0.58,
                tone: .quiet, tailTone: .quiet, marks: MeterMarks(), scenario: .entrance),
            Specimen(
                label: "glance 120pt", shape: .bar, length: 120, thickness: 6, fill: 0.66,
                tone: .attention, tailTone: .quiet, marks: MeterMarks(tick: 0.5),
                scenario: .steady),
            Specimen(
                label: "linux 10pt", shape: .bar, length: 300, thickness: 10, fill: 0.81,
                tone: .attention, tailTone: .attention, marks: MeterMarks(tick: 0.62, tailEnd: 0.99),
                scenario: .steady),
            Specimen(
                label: "hero ring 30%", shape: .ring, length: 104, thickness: 10, fill: 0.3,
                tone: .quiet, tailTone: .quiet, marks: MeterMarks(), scenario: .steady),
            Specimen(
                label: "hero ring 88%", shape: .ring, length: 104, thickness: 10, fill: 0.88,
                tone: .danger, tailTone: .quiet, marks: MeterMarks(), scenario: .steady),
            Specimen(
                label: "hero ring wall", shape: .ring, length: 104, thickness: 10, fill: 1,
                tone: .danger, tailTone: .quiet, marks: MeterMarks(), scenario: .steady),
            Specimen(
                label: "mini ring 64%", shape: .ring, length: 30, thickness: 3.5, fill: 0.64,
                tone: .quiet, tailTone: .quiet, marks: MeterMarks(), scenario: .steady),
        ]

        static let labelWidth = 104.0
        static let pad = 10.0

        var canvas: String { light ? "#ffffff" : "#1c1c1e" }

        func render(times: [Double], compact: Bool = false) -> CGImage? {
            let specimens = Self.specimens
            let column = 300 + Self.pad * 2
            let lead = compact ? 0 : Self.labelWidth
            let rows = specimens.map(height(of:))
            let width = lead + column * Double(times.count)
            let height = rows.reduce(0, +) + Self.pad * 2
            let pixelWidth = Int(width * scale)
            let pixelHeight = Int(height * scale)
            guard
                let context = CGContext(
                    data: nil, width: pixelWidth, height: pixelHeight, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                    bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
                        | CGBitmapInfo.byteOrder32Little.rawValue)
            else { return nil }
            let ground = PresenceRGB(hex: canvas)!
            context.setFillColor(
                CGColor(srgbRed: ground.red, green: ground.green, blue: ground.blue, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: pixelWidth, height: pixelHeight))
            var top = Self.pad
            for (index, specimen) in specimens.enumerated() {
                let rowHeight = rows[index]
                if !compact { label(specimen.label, at: top, height: rowHeight, in: context) }
                for (column_, time) in times.enumerated() {
                    let left = lead + column * Double(column_) + Self.pad
                    guard let image = picture(specimen, at: time) else { continue }
                    let size = size(of: specimen)
                    let x = left - size.pad
                    let y = top + (rowHeight - size.height) / 2 - size.pad
                    let rect = CGRect(
                        x: x * scale, y: Double(pixelHeight) - (y + size.height + size.pad * 2) * scale,
                        width: Double(image.width), height: Double(image.height))
                    context.draw(image, in: rect)
                }
                top += rowHeight
            }
            if !compact {
                for (column_, time) in times.enumerated() {
                    let left = lead + column * Double(column_) + Self.pad
                    text(
                        String(format: "t = %.2fs", time), at: CGPoint(x: left, y: 2),
                        size: 9, in: context, height: Double(pixelHeight))
                }
            }
            return context.makeImage()
        }

        private func height(of specimen: Specimen) -> Double {
            switch specimen.shape {
            case .bar: return 30
            case .ring: return specimen.length + 26
            }
        }

        private func size(of specimen: Specimen) -> (width: Double, height: Double, pad: Double) {
            switch specimen.shape {
            case .bar: return (specimen.length, specimen.thickness, 10)
            case .ring: return (specimen.length, specimen.length, 10)
            }
        }

        private func picture(_ specimen: Specimen, at time: Double) -> CGImage? {
            let size = size(of: specimen)
            let width = Int(((size.width + size.pad * 2) * scale).rounded())
            let height = Int(((size.height + size.pad * 2) * scale).rounded())
            let frame = frame(of: specimen, at: time)
            let draw = MeterDraw(
                shape: specimen.shape, scale: scale,
                body: CGRect(
                    x: size.pad * scale, y: size.pad * scale, width: size.width * scale,
                    height: size.height * scale),
                ringThickness: specimen.thickness * scale, tickOverhang: 4, frame: frame,
                marks: specimen.marks, look: look(of: specimen))
            return renderer.image(of: draw, width: width, height: height)
        }

        private func reading(_ specimen: Specimen, fill: Double) -> MeterReading {
            MeterReading(
                fill: fill,
                state: UsageBarStyle.state(fill: fill, tone: specimen.tone, tailTone: specimen.tailTone),
                hasTail: specimen.marks.tailEnd != nil)
        }

        /// The specimen's motion stepped from its scenario's start to `time` at sixty frames, as a
        /// display would step it.
        private func frame(of specimen: Specimen, at time: Double) -> MeterFrame {
            let start = 1000.0
            let id = specimen.label
            var motion: MeterMotion
            switch specimen.scenario {
            case .steady:
                motion = MeterMotion(id: id, reading: reading(specimen, fill: specimen.fill))
            case .entrance:
                motion = MeterMotion(id: id, reading: reading(specimen, fill: specimen.fill), from: 0)
            case .rise(let from):
                motion = MeterMotion(id: id, reading: reading(specimen, fill: from))
                _ = motion.frame(at: start, liveliness: liveliness)
                motion.set(reading(specimen, fill: specimen.fill), at: start)
            }
            var clock = start
            var frame = motion.frame(at: clock, liveliness: liveliness)
            while clock < start + time {
                clock = min(clock + 1.0 / 60, start + time)
                frame = motion.frame(at: clock, liveliness: liveliness)
            }
            return frame
        }

        private var liveliness: MeterLiveliness { calm ? .hushed : .live }

        private func look(of specimen: Specimen) -> MeterLook {
            let spectrum = UsageSpectrum(canvas: canvas, calm: calm, theme: theme)
            let style = UsageBarStyle(
                fill: specimen.fill, tone: specimen.tone, tailTone: specimen.tailTone)
            let track =
                light
                ? PresenceRGB(red: 60 / 255, green: 60 / 255, blue: 67 / 255)
                : PresenceRGB(red: 84 / 255, green: 84 / 255, blue: 88 / 255)
            return MeterLook(
                spectrum: spectrum, style: style, track: track, trackAlpha: light ? 0.29 : 0.6,
                ground: PresenceRGB(hex: canvas)!,
                tickInk: light ? PresenceRGB(red: 0, green: 0, blue: 0) : PresenceRGB(red: 1, green: 1, blue: 1))
        }

        private func label(_ words: String, at top: Double, height: Double, in context: CGContext) {
            text(
                words, at: CGPoint(x: Self.pad, y: top + height / 2 - 6), size: 10, in: context,
                height: Double(context.height))
        }

        private func text(
            _ words: String, at point: CGPoint, size: Double, in context: CGContext, height: Double
        ) {
            let color: NSColor = light ? .black : .white
            let string = NSAttributedString(
                string: words,
                attributes: [
                    .font: NSFont.monospacedSystemFont(ofSize: size * scale, weight: .regular),
                    .foregroundColor: color.withAlphaComponent(0.7),
                ])
            let line = CTLineCreateWithAttributedString(string)
            context.saveGState()
            context.textPosition = CGPoint(
                x: point.x * scale, y: height - (point.y + size) * scale)
            CTLineDraw(line, context)
            context.restoreGState()
        }

        static func write(_ image: CGImage, to url: URL) throws {
            guard
                let destination = CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { throw CocoaError(.fileWriteUnknown) }
            CGImageDestinationAddImage(destination, image, nil)
            guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        }
    }
#endif
