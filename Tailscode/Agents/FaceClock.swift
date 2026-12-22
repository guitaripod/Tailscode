import MidgarCore
import TailscodeCore
import UIKit

/// One face's next picture as it was asked for on the main thread, with everything it takes to
/// paint it anywhere else.
struct FaceOrder: @unchecked Sendable {
    let frame: FaceFrame
    /// Paints the character, or none when the one on screen still looks the same.
    let painter: FacePainter?
    /// Where in the face the character's picture stands.
    let place: CGRect
    let scale: CGFloat
    /// What the aura is painted on, when its drawing changed.
    let plate: FaceAuraPress.Plate?
    let showing: Int

    /// The character alone, for a face that cannot wait.
    func character() -> FacePicture {
        let image = painter.flatMap { painter in
            FaceAuraPress.image(size: place.size, scale: scale) { painter.paintFace(frame, front: false, alone: true, in: $0) }
        }
        return FacePicture(order: self, character: image, aura: nil)
    }

    func picture() -> FacePicture {
        var picture = character()
        picture.aura = plate.map { FaceAuraPress.picture(frame.aura, on: $0) }
        return picture
    }
}

/// A painted order.
struct FacePicture: @unchecked Sendable {
    let order: FaceOrder
    let character: CGImage?
    var aura: FaceAuraPress.Picture?
}

/// One display link for every living face on screen, at the tempo every mark in the app moves at,
/// running only while a face is in a window.
///
/// Each beat hangs the pictures the last one ordered, all in one go, and orders the next. Painting
/// happens off the main thread on the efficiency cores, and because a beat's pictures arrive
/// together the display is composed once for them all rather than whenever one is ready. A beat that
/// finds the last order still being painted asks for nothing, so a busy phone drops frames of its
/// faces before it drops frames of anything a finger is on.
@MainActor
final class FaceClock: NSObject {
    static let shared = FaceClock()

    private let faces = NSHashTable<AgentFaceView>.weakObjects()
    private let easel = DispatchQueue(label: "com.guitaripod.tailscode.faces", qos: .utility)
    private var link: CADisplayLink?
    private var tempo = Tempo.living
    /// How many beats in a row nobody wanted a picture.
    private var quiet = 0
    private var painting = false
    private var finished: [(face: AgentFaceView, picture: FacePicture)] = []
    /// How hot the phone is and whether it saves power, which decide how often a face is drawn.
    private var strain = Strain.now
    /// Whether the phone is saving power or at its limit, which every face answers by holding still.
    var isCalm: Bool { rate(for: .idle) == nil }

    /// How often the clock beats: at the tempo of every mark in the app, at the display's own rate only
    /// while a face transforms, and once nobody has seen a face for a second, as under the Colosseum,
    /// just often enough to notice one that is back.
    private enum Tempo {
        case living, hurried, dozing

        static let patience = 30

        var range: CAFrameRateRange {
            switch self {
            case .living: return .activityTempo
            case .hurried:
                return CAFrameRateRange(
                    minimum: 30, maximum: Float(FaceFrame.evolutionFrameRate), preferred: Float(FaceFrame.evolutionFrameRate))
            case .dozing: return CAFrameRateRange(minimum: 2, maximum: 6, preferred: 5)
            }
        }
    }

    private struct Strain: Equatable {
        let heat: ThermalState
        let savesPower: Bool

        static var now: Strain { Strain(heat: .ofDevice, savesPower: ProcessInfo.processInfo.isLowPowerModeEnabled) }
    }

    override init() {
        super.init()
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.strainMayHaveChanged() }
            }
        }
    }

    /// How often a face in `pose` is drawn on this phone now, or nil while faces hold still.
    func rate(for pose: FacePose) -> Double? {
        FaceMotion.frameRate(pose, heat: strain.heat, savesPower: strain.savesPower)
    }

    private func strainMayHaveChanged() {
        let now = Strain.now
        guard strain != now else { return }
        let wasCalm = isCalm
        strain = now
        MidgarLog.info(
            "faces: heat=\(now.heat) savesPower=\(now.savesPower) still=\(isCalm)", category: .performance)
        guard isCalm != wasCalm else { return }
        for face in faces.allObjects { face.stillnessChanged() }
    }

    func add(_ face: AgentFaceView) {
        faces.add(face)
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.runAtActivityTempo()
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func remove(_ face: AgentFaceView) {
        faces.remove(face)
        guard faces.allObjects.isEmpty else { return }
        link?.invalidate()
        link = nil
        tempo = .living
        quiet = 0
        finished = []
    }

    @objc private func tick(_ link: CADisplayLink) {
        hang()
        guard !painting else { return }
        quiet = order(at: link.targetTimestamp) ? 0 : quiet + 1
        keepTempo(link)
    }

    private func hang() {
        guard !finished.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (face, picture) in finished { face.hang(picture) }
        CATransaction.commit()
        finished = []
    }

    /// Has every face that wants one painted a picture, and says whether any did.
    private func order(at now: TimeInterval) -> Bool {
        let orders = faces.allObjects.compactMap { face in face.order(at: now).map { (face: face, order: $0) } }
        guard !orders.isEmpty else { return false }
        painting = true
        easel.async(qos: tempo == .hurried ? .userInitiated : .utility, flags: .enforceQoS) {
            let pictures = orders.map { (face: $0.face, picture: $0.order.picture()) }
            DispatchQueue.main.async { MainActor.assumeIsolated { FaceClock.shared.painted(pictures) } }
        }
        return true
    }

    private func painted(_ pictures: [(face: AgentFaceView, picture: FacePicture)]) {
        painting = false
        finished = pictures
    }

    private func keepTempo(_ link: CADisplayLink) {
        let faces = faces.allObjects
        let wanted: Tempo =
            faces.contains(where: \.evolving)
            ? .hurried : (quiet < Tempo.patience || faces.contains(where: \.isOnScreen) ? .living : .dozing)
        guard wanted != tempo else { return }
        tempo = wanted
        link.preferredFrameRateRange = wanted.range
    }
}
