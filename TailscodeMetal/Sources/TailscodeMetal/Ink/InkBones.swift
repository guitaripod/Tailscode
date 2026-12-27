#if canImport(UIKit) || canImport(AppKit)
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif
import MidgarCore
import QuartzCore

/// The room a card will take before anybody knows what is on it: bars where the words will stand,
/// with one light that passes over all of them. The system's compositor moves the light.
@MainActor
public final class InkBones: LakeBaseView {
    public struct Bone: Equatable, Sendable {
        /// Where it stands, in shares of the width and points down.
        public let left: CGFloat
        public let width: CGFloat
        public let top: CGFloat
        public let height: CGFloat
        /// Points from the left before the share counts.
        public let inset: CGFloat

        public init(left: CGFloat, width: CGFloat, top: CGFloat, height: CGFloat, inset: CGFloat = 0) {
            self.left = left
            self.width = width
            self.top = top
            self.height = height
            self.inset = inset
        }
    }

    private let bones: [Bone]
    private let tall: CGFloat
    private let holder = CALayer()
    private let light = CAGradientLayer()
    /// Whether nothing moves, for a person who asked the system for less motion.
    public var isStill = false { didSet { if isStill != oldValue { wake() } } }
    public var ink: CGColor? { didSet { holder.sublayers?.forEach { $0.backgroundColor = ink } } }

    public init(_ bones: [Bone], height: CGFloat) {
        self.bones = bones
        tall = height
        super.init(frame: .zero)
        #if canImport(UIKit)
            isUserInteractionEnabled = false
            isAccessibilityElement = false
            layer.addSublayer(holder)
        #else
            wantsLayer = true
            layerContentsRedrawPolicy = .never
            layer?.addSublayer(holder)
        #endif
        for _ in bones { holder.addSublayer(CALayer()) }
        light.startPoint = CGPoint(x: 0, y: 0.5)
        light.endPoint = CGPoint(x: 1, y: 0.5)
        light.colors = [0.42, 1, 0.42].map { CGColor(gray: 0, alpha: $0) }
        light.locations = [-0.4, -0.2, 0]
        holder.mask = light
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not available") }

    public override var intrinsicContentSize: CGSize {
        #if canImport(UIKit)
            CGSize(width: UIView.noIntrinsicMetric, height: tall)
        #else
            CGSize(width: NSView.noIntrinsicMetric, height: tall)
        #endif
    }

    private func place() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        holder.frame = bounds
        light.frame = holder.bounds
        for (bone, layer) in zip(bones, holder.sublayers ?? []) {
            let room = max(bounds.width - bone.inset, 0)
            layer.frame = CGRect(
                x: bone.inset + room * bone.left, y: bone.top, width: bone.width > 1 ? bone.width : room * bone.width, height: bone.height)
            layer.cornerRadius = min(bone.height / 2, 10)
            layer.cornerCurve = .continuous
        }
        CATransaction.commit()
    }

    /// The system drops what runs forever while a view is out of its window or the app is behind.
    public func wake() {
        light.removeAnimation(forKey: "pass")
        guard !isStill, window != nil else { return }
        let pass = CABasicAnimation(keyPath: "locations")
        pass.fromValue = [-0.4, -0.2, 0.0]
        pass.toValue = [1.0, 1.2, 1.4]
        pass.duration = 1.7
        pass.repeatCount = .infinity
        pass.preferredFrameRateRange = MidgarFrameRate.drift.range(on: self)
        light.add(pass, forKey: "pass")
    }

    #if canImport(UIKit)
        public override func layoutSubviews() {
            super.layoutSubviews()
            place()
        }

        public override func didMoveToWindow() {
            super.didMoveToWindow()
            wake()
        }
    #else
        public override var isFlipped: Bool { true }
        public override func hitTest(_ point: NSPoint) -> NSView? { nil }

        public override func layout() {
            super.layout()
            place()
        }

        public override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            wake()
        }
    #endif

    /// Six figures, three abreast.
    public static func figures() -> InkBones {
        let bones = (0..<6).flatMap { index -> [Bone] in
            let left = CGFloat(index % 3) / 3, top = CGFloat(index / 3) * 58
            return [
                Bone(left: left, width: 0.17, top: top + 2, height: 22), Bone(left: left, width: 0.22, top: top + 32, height: 9),
            ]
        }
        return InkBones(bones, height: 104)
    }

    /// Chats, each with its sign and the lines beside it.
    public static func rows(_ count: Int) -> InkBones {
        let bones = (0..<count).flatMap { index -> [Bone] in
            let top = CGFloat(index) * 72
            return [
                Bone(left: 0, width: 34, top: top + 4, height: 34),
                Bone(left: 0, width: index.isMultiple(of: 2) ? 0.94 : 0.82, top: top + 5, height: 11, inset: 46),
                Bone(left: 0, width: index.isMultiple(of: 2) ? 0.46 : 0.58, top: top + 27, height: 9, inset: 46),
            ]
        }
        return InkBones(bones, height: CGFloat(count) * 72 - 28)
    }
}
#endif
