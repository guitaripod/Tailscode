import CoreGraphics
import Dispatch
import TailscodeCore

#if os(macOS)
    import AppKit

    typealias StudioImage = NSImage
#else
    import UIKit

    typealias StudioImage = UIImage
#endif

/// Where the studio the Mac and the phone share touches what each is made of.
@MainActor
enum StudioPlatform {
    static func feel(_ cue: HapticCue) {
        #if os(macOS)
            MacHaptics.shared.play(cue)
        #else
            if !StudioScreen.plays(cue) { HapticEngine.shared.play(cue) }
        #endif
    }

    /// Where the helper's paragraph is told of: the main thread, in the order it was written.
    nonisolated static let home: ImageGenRewriter.Home = { DispatchQueue.main.async(execute: $0) }

    /// Every machine a model of the person's is looked for on: this one where it is a desk, each a server
    /// was added for and the painter.
    static func modelPlaces() -> [YourModelSurvey.Place] {
        #if os(macOS)
            let (profiles, isDesk) = (ServerDirectory.shared.servers, true)
        #else
            let (profiles, isDesk) = (ConnectionController.shared.profiles, false)
        #endif
        return YourModelSurvey.places(
            profiles: profiles, painting: ImageGenDoor.current().endpoint, thisDevice: isDesk)
    }

    /// Whether a brief leaves its box once it is sent, as a message does, and comes back when the render
    /// is stopped. On a phone the box is a message box; on a desktop it is a page that stays written.
    static var emptiesSentBrief: Bool {
        #if os(macOS)
            false
        #else
            true
        #endif
    }

    /// What the pictures held ready for a stage may take in memory. A phone that goes over its share
    /// is not slowed down, it is closed.
    static var stageBytes: Int {
        #if os(macOS)
            200 * 1024 * 1024
        #else
            96 * 1024 * 1024
        #endif
    }

    /// The longest side a shelf's tile is decoded to, and what all of them may take in memory. A phone's
    /// gallery draws a tile at three pixels to a point and cuts it square, so it needs more than a rail does.
    nonisolated static var tileSide: CGFloat {
        #if os(macOS)
            256
        #else
            384
        #endif
    }

    static var tileBytes: Int {
        #if os(macOS)
            48 * 1024 * 1024
        #else
            80 * 1024 * 1024
        #endif
    }

    /// How long a clip brought here to be handed on is kept, and how much all of them may take.
    nonisolated static var clipDays: Double {
        #if os(macOS)
            7
        #else
            2
        #endif
    }

    nonisolated static var clipBytes: Int {
        #if os(macOS)
            1 << 30
        #else
            400 << 20
        #endif
    }

    /// The longest side a stage's picture is decoded to.
    nonisolated static var stageSide: CGFloat {
        #if os(macOS)
            2400
        #else
            2048
        #endif
    }
}

extension StudioImage {
    /// A decoded picture as the toolkit's own, one point to a pixel.
    nonisolated static func drawn(_ image: CGImage) -> StudioImage {
        #if os(macOS)
            NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        #else
            UIImage(cgImage: image)
        #endif
    }

    var bitmap: CGImage? {
        #if os(macOS)
            cgImage(forProposedRect: nil, context: nil, hints: nil)
        #else
            cgImage
        #endif
    }
}
