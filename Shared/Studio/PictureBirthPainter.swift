import CoreGraphics
import Foundation
import MidgarCore
import QuartzCore
import TailscodeCore

/// Paints the frames of a `PictureBirth` one after another, away from the main thread, and keeps the
/// scene they are all made from.
private actor PictureBirthPress {
    private var birth: PictureBirth?
    private var size = CGSize.zero

    func frame(progress: Double, seed: UInt64, size: CGSize) -> CGImage? {
        if birth == nil || self.size != size {
            birth = PictureBirth(width: Int(size.width), height: Int(size.height))
            self.size = size
        }
        return birth.flatMap { Self.image(of: $0.frame(progress: progress, seed: seed)) }
    }

    func finished(_ size: CGSize) -> CGImage? { PictureBirth.picture(size) }

    private static func image(of surface: NeuralSurface) -> CGImage? { PictureBirth.image(of: surface) }
}

extension PictureBirth {
    /// The finished picture at a size.
    static func picture(_ size: CGSize) -> CGImage? {
        image(of: finished(width: Int(size.width), height: Int(size.height)))
    }

    fileprivate static func image(of surface: NeuralSurface) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let provider = CGDataProvider(data: Data(surface.bytes) as CFData)
        else { return nil }
        return CGImage(
            width: surface.width, height: surface.height, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: surface.bytesPerRow, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// The picture that stands for the wait, in a layer: it comes out of its noise as far as it is told to
/// and stirs in place while something is at work. It goes in steps, the way a model does, each fading
/// into the next, so a wait of half an hour is a frame every second and a half and nothing between.
///
/// With Reduce Motion on it shows each stage it is told of and never moves by itself.
@MainActor
final class PictureBirthPainter {
    let layer = CALayer()
    /// Whether anybody can see it. Nothing is painted for a layer that is covered or away.
    var isSeen = false {
        didSet { if isSeen != oldValue { isSeen ? run() : rest() } }
    }

    var isStill = false

    private static let steps = 22
    private static let stepPause: TimeInterval = 0.19
    private static let stirPause: TimeInterval = 1.5
    /// A frame is a mist or a picture about to be replaced, so it is painted small and shown large.
    private static let frameHeight: CGFloat = 520
    private static let finishedHeight: CGFloat = 1_400

    private let press = PictureBirthPress()
    private var shown = 0.0
    private var target = 0.0
    private var stirs = false
    private var isWhole = false
    private var seed: UInt64 = 1
    private var work: Task<Void, Never>?
    private var painted = CGSize.zero

    init() {
        layer.contentsGravity = .resizeAspectFill
        layer.masksToBounds = true
        layer.backgroundColor = CGColor(srgbRed: 0.16, green: 0.11, blue: 0.24, alpha: 1)
    }

    /// Goes on towards `progress` from wherever it is.
    func develop(to progress: Double, stirring: Bool) {
        guard target != progress || stirs != stirring else { return }
        target = progress
        stirs = stirring
        run()
    }

    /// Takes in the room it has now. A picture that is standing is painted again only when its shape is
    /// another.
    func fit(_ bounds: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = bounds
        CATransaction.commit()
        guard bounds.width > 0, bounds.height > 0, abs(shape(of: bounds.size) - shape(of: painted)) > 0.04 else { return }
        painted = bounds.size
        isWhole = false
        run()
    }

    private func shape(of size: CGSize) -> CGFloat { size.height > 0 ? size.width / size.height : 0 }

    private func size(height: CGFloat) -> CGSize {
        CGSize(width: (height * shape(of: painted)).rounded(), height: height)
    }

    private func rest() {
        work?.cancel()
        work = nil
    }

    private func run() {
        guard isSeen, painted.height > 0, work == nil else { return }
        work = Task { [weak self] in
            while !Task.isCancelled, let pause = await self?.step() {
                do { try await Task.sleep(for: .seconds(pause)) } catch { return }
            }
            guard !Task.isCancelled else { return }
            self?.work = nil
        }
    }

    /// Paints the next frame and says how long it stands, or nil once there is nothing left to change.
    private func step() async -> TimeInterval? {
        let still = isStill
        let goal = target
        let gap = goal - shown
        let stride = 1 / Double(Self.steps)
        let isThere = abs(gap) <= stride || still
        let next = isThere ? goal : shown + (gap > 0 ? stride : -stride * 2.4)
        if next >= 1 {
            guard !isWhole else { return nil }
            let height = min(Self.finishedHeight, painted.height * 3)
            guard let image = await press.finished(size(height: height)), !Task.isCancelled else { return nil }
            show(image, over: 0.5)
            shown = 1
            isWhole = true
            return target < 1 ? 0.5 : nil
        }
        seed &+= 1
        guard let image = await press.frame(progress: next, seed: still ? 1 : seed, size: size(height: Self.frameHeight)), !Task.isCancelled
        else { return nil }
        isWhole = false
        shown = next
        guard isThere else {
            show(image, over: Self.stepPause * 1.1)
            return Self.stepPause
        }
        show(image, over: still ? 0.3 : Self.stirPause * 0.8)
        if target != goal { return Self.stepPause }
        return stirs && !still ? Self.stirPause : nil
    }

    private func show(_ image: CGImage, over duration: TimeInterval) {
        if layer.contents != nil {
            let fade = CABasicAnimation(keyPath: "contents")
            fade.fromValue = layer.presentation()?.contents ?? layer.contents
            fade.toValue = image
            fade.duration = duration
            fade.preferredFrameRateRange = MidgarFrameRate.ambient.range()
            layer.add(fade, forKey: "contents")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }
}
