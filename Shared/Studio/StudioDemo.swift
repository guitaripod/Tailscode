import Foundation
import ImageIO
import TailscodeCore
import UniformTypeIdentifiers

#if os(macOS)
    import AppKit

    private typealias DemoColor = NSColor
#else
    import UIKit

    private typealias DemoColor = UIColor
#endif

/// Core's staged states of the Studio with this device's pixels in them. The pictures are drawn here with
/// Core Graphics, so nothing crosses a network and nothing a person made is touched: the shelf is a
/// cache for a machine that exists only on this screen, and the preference store is never written.
@MainActor
enum StudioDemo {
    /// The names `--open studio:<state>` and `TAILSCODE_IMAGE_STATE` understand.
    static var states: [String] { ImageGenDemo.State.allCases.map(\.rawValue) }

    static func apply(_ state: String, to studio: ImageStudio) {
        let name = state.split(separator: ":").first.map(String.init) ?? state
        let staged = ImageGenDemo.State(rawValue: name) ?? .empty
        if let standing = CloudDemo.standing(behind: staged) { CloudDesk.shared.pose(standing) }
        let scene = ImageGenDemo.scene(staged) { drawing in
            write(picture(drawing), named: "picture-\(drawing)")
        }
        studio.stage(
            desk: scene.desk, sighting: scene.sighting,
            sketches: scene.sketches.mapValues { bokeh(seed: $0, width: 360, height: 240, soft: true) },
            bitmaps: scene.made.mapValues(picture), library: scene.hasMachine ? seededLibrary() : nil,
            refused: scene.refused.map { StudioRefused(ask: $0, seeds: [481_723]) }, rewrite: scene.rewrite,
            hasMachine: scene.hasMachine, device: scene.hasDevice ? .ready : posedDevice)
    }

    /// `TAILSCODE_IMAGE_DEVICE` puts the device in the list of any of them: `absent`, `arriving`, `stopped`,
    /// `memory`, `chip` or `system`, and as one that paints with anything else.
    static var posedDevice: DeviceStanding? {
        switch ProcessInfo.processInfo.environment["TAILSCODE_IMAGE_DEVICE"] {
        case nil: return nil
        case "absent": return .absent
        case "arriving": return .arriving(0.42)
        case "stopped": return .stopped
        case "memory": return .unable(.memory)
        case "chip": return .unable(.chip)
        case "system": return .unable(.system("iOS 27"))
        default: return .ready
        }
    }

    private static func picture(_ drawing: Int) -> CGImage { bokeh(seed: drawing, width: 1200, height: 800) }

    /// The machine's folder as a cache the library reads before it asks anybody: a listing, the
    /// head of each file and a small copy of each picture, for a host that exists only here.
    private static func seededLibrary() -> ImageLibrary {
        let endpoint = ImageGenDemo.endpoint
        let cache = ImageGenLibraryCache(endpoint: endpoint)
        let now = Date()
        let kept = ImageGenDemo.listing(now: now)
        for (index, file) in kept.enumerated() {
            if let data = png(picture(index)) {
                try? data.write(to: cache.originalURL(file.item), options: .atomic)
            }
            if let data = png(bokeh(seed: index, width: 256, height: 171)) {
                try? data.write(to: cache.thumbnailURL(file.item, format: .webp), options: .atomic)
            }
            cache.store(file.facts, for: file.item)
        }
        cache.store(listing: kept.map(\.item), at: now)
        return ImageLibrary(endpoint: endpoint)
    }

    static func write(_ image: CGImage, named name: String) -> String? {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-studio-demo", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name + ".png")
        guard let data = png(image), (try? data.write(to: url, options: .atomic)) != nil else { return nil }
        return url.path
    }

    static func png(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard
            let destination = CGImageDestinationCreateWithData(
                data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }

    /// A field of soft light: a gradient with overlapping translucent discs, a different one for
    /// every seed. `soft` smooths it further, which is what a sampler's early sketch looks like.
    static func bokeh(seed: Int, width: Int, height: Int, soft: Bool = false) -> CGImage {
        let space = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let hues: [(CGFloat, CGFloat)] = [
            (0.06, 0.62), (0.5, 0.55), (0.92, 0.6), (0.64, 0.55), (0.2, 0.6), (0.08, 0.7), (0.62, 0.35),
        ]
        let (hue, saturation) = hues[seed % hues.count]
        func colour(_ h: CGFloat, _ s: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            DemoColor(hue: h.truncatingRemainder(dividingBy: 1), saturation: s, brightness: b, alpha: a).cgColor
        }
        let gradient = CGGradient(
            colorsSpace: space,
            colors: [colour(hue + 0.05, saturation, 0.35), colour(hue, saturation * 0.8, 0.85)] as CFArray,
            locations: [0, 1])!
        context.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: CGFloat(height)), end: CGPoint(x: 0, y: 0), options: [])
        var generator = SeededGenerator(seed: UInt64(seed + 1) &* 0x9E37_79B9_7F4A_7C15)
        let count = soft ? 7 : 16
        for _ in 0..<count {
            let radius = CGFloat.random(in: 0.08...(soft ? 0.34 : 0.26), using: &generator) * CGFloat(min(width, height))
            let x = CGFloat.random(in: 0...1, using: &generator) * CGFloat(width)
            let y = CGFloat.random(in: 0...1, using: &generator) * CGFloat(height)
            context.setFillColor(
                colour(hue + CGFloat.random(in: -0.04...0.08, using: &generator), saturation * 0.7, CGFloat.random(in: 0.55...0.95, using: &generator), soft ? 0.5 : 0.32))
            context.fillEllipse(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        }
        return context.makeImage()!
    }
}

/// A generator that answers the same numbers for the same seed, so a demo picture is the same
/// picture every time it is drawn.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed == 0 ? 0x1234_5678 : seed }

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}
