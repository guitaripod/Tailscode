import MidgarCore
import UIKit

#if DEBUG
    /// `TAILSCODE_VIEWER_BENCH=<seconds>` opens the picture viewer over whatever is on screen and moves a
    /// page the way a hand does, a new zoom or a new place on every frame: a phone screenshot full of
    /// words, a photograph of 12 megapixels and a drawing of 48, each zoomed in and out for that long and
    /// then panned at three times its size. Each leg is one `VIEWER_BENCH` line in the `performance` log:
    /// the frames that came and the late ones, the main thread's time inside a frame, and the whole
    /// app's processor time. Any frame that kept the main thread over 8 ms is told by `TAILSCODE_SAMPLE`.
    /// What the graphics processor does meanwhile is read with `pymobiledevice3 developer dvt graphics`.
    ///
    /// `TAILSCODE_VIEWER_BENCH_WITHOUT=<names>` takes parts away to price them: `bars`, `text` (Live Text)
    /// and `under` (the screen the viewer stands over).
    @MainActor
    final class ViewerBench: NSObject {
        private static var running: ViewerBench?

        static func runIfRequested(in window: UIWindow) {
            let environment = ProcessInfo.processInfo.environment
            guard let seconds = environment["TAILSCODE_VIEWER_BENCH"].flatMap(Double.init), seconds > 0 else { return }
            let without = Set((environment["TAILSCODE_VIEWER_BENCH_WITHOUT"] ?? "").split(separator: ",").map(String.init))
            let bench = ViewerBench(window: window, seconds: seconds, without: without)
            running = bench
            Task { await bench.run() }
        }

        private enum Leg: String { case zoom, pan }

        private let window: UIWindow
        private let seconds: Double
        private let without: Set<String>
        private var link: CADisplayLink?
        private weak var page: UIScrollView?
        private var leg = Leg.zoom
        private var began = 0.0
        private var last = 0.0
        private var waits: [Double] = []
        private var work: [Double] = []
        private var pace = 0.0
        private var done: CheckedContinuation<Void, Never>?

        private init(window: UIWindow, seconds: Double, without: Set<String>) {
            self.window = window
            self.seconds = seconds
            self.without = without
        }

        private func run() async {
            try? await Task.sleep(for: .seconds(8))
            guard var top = window.rootViewController else { return }
            while let next = top.presentedViewController { top = next }
            for (name, size) in [("screenshot", CGSize(width: 1290, height: 2796)), ("photo", CGSize(width: 4032, height: 3024)),
                ("huge", CGSize(width: 8000, height: 6000))]
            {
                let data = await Self.picture(size)
                let item = GalleryImage(
                    id: name, file: .init(path: "/bench/\(name).jpg", mime: "image/jpeg", filename: "\(name).jpg"), localData: data)
                let viewer = ImageViewerViewController(items: [item], startIndex: 0, backend: nil)
                top.present(viewer, animated: false)
                try? await Task.sleep(for: .seconds(4))
                guard let page = Self.first(ImagePageCell.self, in: viewer.view).flatMap({ Self.first(UIScrollView.self, in: $0) })
                else {
                    say("\(name) no page")
                    return
                }
                strip(viewer, page)
                self.page = page
                for leg in [Leg.zoom, .pan] {
                    await move(leg)
                    say(line("\(name) \(leg.rawValue)"))
                    try? await Task.sleep(for: .milliseconds(600))
                }
                top.dismiss(animated: false)
                try? await Task.sleep(for: .seconds(1))
            }
            say("done")
        }

        private func strip(_ viewer: ImageViewerViewController, _ page: UIScrollView) {
            if without.contains("under") { viewer.presentingViewController?.view.isHidden = true }
            if without.contains("bars") {
                for view in viewer.view.subviews where view is UIVisualEffectView { view.isHidden = true }
            }
            if without.contains("text"), let picture = page.delegate?.viewForZooming?(in: page) {
                for interaction in picture.interactions { picture.removeInteraction(interaction) }
            }
        }

        private var cpuBegan = 0.0
        private var cpu = 0.0

        private func move(_ leg: Leg) async {
            guard let page else { return }
            self.leg = leg
            waits = []
            work = []
            page.delegate?.scrollViewWillBeginZooming?(page, with: page.delegate?.viewForZooming?(in: page))
            if leg == .pan { page.setZoomScale(3, animated: false) }
            await withCheckedContinuation { continuation in
                done = continuation
                began = CACurrentMediaTime()
                last = 0
                cpuBegan = Self.processCPU()
                let link = CADisplayLink(target: self, selector: #selector(tick))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                self.link = link
            }
            page.setZoomScale(page.minimumZoomScale, animated: false)
            page.delegate?.scrollViewDidEndZooming?(page, with: page.delegate?.viewForZooming?(in: page), atScale: 1)
        }

        @objc private func tick(_ link: CADisplayLink) {
            pace = link.targetTimestamp - link.timestamp
            if last > 0 { waits.append(link.timestamp - last) }
            last = link.timestamp
            let elapsed = CACurrentMediaTime() - began
            guard elapsed < seconds, let page else {
                link.invalidate()
                self.link = nil
                cpu = Self.processCPU() - cpuBegan
                done?.resume()
                done = nil
                return
            }
            let start = Self.threadCPU()
            let swing = (1 - cos(elapsed * 2 * .pi / 1.6)) / 2
            switch leg {
            case .zoom: page.setZoomScale(1 + 3 * swing, animated: false)
            case .pan:
                let room = CGSize(
                    width: max(0, page.contentSize.width - page.bounds.width),
                    height: max(0, page.contentSize.height - page.bounds.height))
                page.contentOffset = CGPoint(x: room.width * swing, y: room.height * (1 - cos(elapsed * 2 * .pi / 2.3)) / 2)
            }
            CATransaction.flush()
            let spent = Self.threadCPU() - start
            work.append(spent)
            if spent > 8 { MainSampler.shared?.report("viewer \(leg.rawValue)", since: CACurrentMediaTime() - spent / 1000) }
        }

        private func line(_ name: String) -> String {
            let late = waits.count { $0 > pace * 1.5 }
            let sorted = work.sorted()
            func at(_ share: Double) -> Double {
                sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]
            }
            return String(
                format: "%@ frames=%d late=%d worst=%.1f pace=%.1f frame-main p50=%.2f p95=%.2f max=%.2f app-cpu=%.0f ms/s heat=%d", name,
                waits.count, late, (waits.max() ?? 0) * 1000, pace * 1000, at(0.5), at(0.95), at(1), cpu / seconds,
                ProcessInfo.processInfo.thermalState.rawValue)
        }

        private static func first<Kind: UIView>(_ kind: Kind.Type, in view: UIView) -> Kind? {
            for child in view.subviews {
                if let found = child as? Kind ?? first(kind, in: child) { return found }
            }
            return nil
        }

        /// Words over colour, so both the reading of text and the drawing of pixels have work to do.
        private nonisolated static func picture(_ size: CGSize) async -> Data? {
            await Task.detached {
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                format.opaque = true
                return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.9) { context in
                    let side = size.width / 40
                    for row in 0...Int(size.height / side) {
                        for column in 0..<40 {
                            UIColor(hue: CGFloat((row * 7 + column * 3) % 40) / 40, saturation: 0.5, brightness: 0.35, alpha: 1).setFill()
                            context.fill(CGRect(x: CGFloat(column) * side, y: CGFloat(row) * side, width: side, height: side))
                        }
                    }
                    let look: [NSAttributedString.Key: Any] = [
                        .font: UIFont.monospacedSystemFont(ofSize: size.width / 45, weight: .regular), .foregroundColor: UIColor.white,
                    ]
                    for row in 0..<Int(size.height / (size.width / 30)) {
                        ("let frame\(row) = page.zoom(to: scale \(row * 37)) // steady" as NSString).draw(
                            at: CGPoint(x: size.width / 40, y: CGFloat(row) * size.width / 30), withAttributes: look)
                    }
                }
            }.value
        }

        private static func threadCPU() -> Double { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e6 }

        private static func processCPU() -> Double { Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)) / 1e6 }

        private func say(_ words: String) { MidgarLog.info("VIEWER_BENCH \(words)", category: .performance) }
    }
#endif
