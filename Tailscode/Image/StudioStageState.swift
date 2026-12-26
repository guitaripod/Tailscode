import TailscodeCore
import UIKit

/// Everything the stage is told, in one value, so the view is handed a state rather than asked to
/// reach back into a studio. The image studio and the video forge describe themselves in the same
/// shape and one view draws both, so a picture and a clip are watched arriving the same way.
struct StudioStageState {
    enum Face: Equatable {
        case empty
        case waiting
        case painting
        case finished
        case failed
        case stopped
    }

    var face: Face = .empty
    /// What the machine is doing, or what stopped it.
    var sentence: String?
    /// Under that line while a render has nothing of its own to show yet: what is standing in for it,
    /// or that nobody has to stay and watch.
    var note: String?
    /// The render being watched, which gives the opening its character. Nil for a wait that is no render's.
    var render: String?
    /// How far the render is, 0...1, or nil while nobody can say.
    var progress: Double?
    /// The step its picture is at.
    var step = 0
    /// How many other renders are out besides it.
    var others = 0
    /// All of it is painted and the last of it is on its way here.
    var isRipening = false
    /// The finished thing just came out of the render that was being watched: it breaks through.
    var arrival: String?
    /// What stands on the stage, so its better pixels are told apart from another picture.
    var subject: String?
    /// The picture held on the stage: a finished one, or the one a failure stands over.
    var picture: UIImage?
    /// The machine's sketch of the picture so far.
    var sketch: UIImage?
    /// A picture whose colours light an otherwise empty stage.
    var light: CGImage?
    /// Height over width of the rectangle the render lands in, decided before it starts.
    var ratio: CGFloat = 1
    /// The words that made it and what it cost.
    var caption: String?
    var facts: String?
    var starters: [StudioStarter] = []
    var emptyTitle: String?
    var emptyBody: String?
    /// What can be done about the state it is in, the one worth a press without reading the rest first.
    var remedies: [String] = []
    /// The words are written and nothing is painted yet: the opening has the shape the render will have.
    var isFramed = false
    var spoken: String?
    var isOpenable = false
    /// A clip is playing in `overlay`.
    var overlayVisible = false
    /// How far the picture under the words is let go of.
    var dim: CGFloat = 0

    /// Whether something stands on the stage that a hand can take hold of.
    var holdsPicture: Bool {
        (picture != nil || overlayVisible) && (face == .finished || face == .failed || face == .stopped)
    }

    /// Whether a render is out and this is it.
    var isWorking: Bool { render != nil && (face == .waiting || face == .painting) }
}

/// Where a sketch becomes a bitmap. A frame arrives on the socket's queue and is decoded there,
/// ready to draw, so the main thread never pays for a decode between two refreshes — and a frame
/// larger than a sketch can honestly be is dropped rather than decoded, because the machine bounds
/// them to a few hundred pixels and anything bigger is not one.
enum StudioSketch {
    static let ceiling = 4 * 1024 * 1024

    static func decode(_ frame: ImageGenPreviewFrame) -> UIImage? {
        guard frame.bytes.count <= ceiling, let image = UIImage(data: frame.bytes) else { return nil }
        return image.preparingForDisplay() ?? image
    }
}
