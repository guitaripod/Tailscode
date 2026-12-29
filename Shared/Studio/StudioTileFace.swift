import CoreGraphics
import TailscodeCore

/// What the tile of a render wears while it is one: the newest sketch, or until there is one a symbol
/// for what it is waiting for; how far the sampler has got; and the bar under both.
struct StudioTileFace: Equatable {
    var sketch: CGImage?
    var symbol: String?
    var badge: String?
    var fraction: Double?
    var isFailed = false
    /// It has not come, and nothing is broken: a rule, or a wait.
    var isRefused = false
    /// It waits for a day or an hour and nothing is at work on it.
    var rests = false

    init(
        sketch: CGImage? = nil, symbol: String? = nil, badge: String? = nil, fraction: Double? = nil,
        isFailed: Bool = false, isRefused: Bool = false, rests: Bool = false
    ) {
        self.isRefused = isRefused
        self.rests = rests
        self.sketch = sketch
        self.symbol = symbol
        self.badge = badge
        self.fraction = fraction
        self.isFailed = isFailed
    }

    init(_ job: ImageGenJob, sketch: CGImage?) {
        guard job.isOut else {
            self.init(
                symbol: job.refusal?.symbol ?? "exclamationmark.triangle.fill", isFailed: true,
                isRefused: job.refusal != nil)
            return
        }
        var count: String?
        if let step = job.progress?.step, let steps = job.progress?.steps, steps > 0 {
            count = "\(min(step, steps))/\(steps)"
        }
        if count == nil, let left = job.remaining() { count = ForgeClock.words(left) }
        self.init(
            sketch: sketch, symbol: job.isPainting ? "paintbrush" : "clock", badge: count,
            fraction: job.reached(), rests: job.isPostponed())
    }
}
