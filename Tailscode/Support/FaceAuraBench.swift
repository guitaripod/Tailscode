import MidgarCore
import TailscodeCore
import UIKit

#if DEBUG
    /// `TAILSCODE_BENCH_FACES=press|main[-rest]` measures what a dozen living faces cost on the
    /// device, in the `performance` log: once launch has settled, a sheet over the app hidden under
    /// it, ten seconds of the threads' CPU with nothing on it, then twelve faces at the row's size,
    /// two in each form, and ten seconds more once they settle. `press` paints their auras off the
    /// main thread as the app does, `main` paints them on it; `-rest` holds the faces at rest
    /// rather than at work.
    @MainActor
    enum FaceAuraBench {
        static let mode = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_FACES"]

        static func runIfRequested() {
            guard let mode else { return }
            FaceAuraPress.inline = mode.hasPrefix("main")
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
                guard let sheet = sheet() else { return }
                measure("empty") {
                    stage(on: sheet, working: !mode.hasSuffix("-rest"))
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3) { measure("faces") {} }
                }
            }
        }

        private static func measure(_ phase: String, then next: @escaping @MainActor () -> Void) {
            let before = HoldingMotesBench.threadSeconds()
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                let after = HoldingMotesBench.threadSeconds()
                let spent = after.map { ($0.key, $0.value - (before[$0.key] ?? 0)) }.filter { $0.1 > 0.002 }
                    .sorted { $0.1 > $1.1 }.prefix(5)
                MidgarLog.info(
                    "FACE_BENCH mode=\(mode ?? "") phase=\(phase) "
                        + spent.map { "\($0.0)=\(String(format: "%.1f", $0.1 * 10))%" }.joined(separator: " "),
                    category: .performance)
                next()
            }
        }

        private static func sheet() -> UIView? {
            guard
                let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                    .flatMap(\.windows).first(where: \.isKeyWindow)
            else { return nil }
            window.rootViewController?.view.isHidden = true
            let sheet = UIView(frame: window.bounds)
            sheet.backgroundColor = Theme.Color.background
            window.addSubview(sheet)
            return sheet
        }

        private static func stage(on sheet: UIView, working: Bool) {
            let makers: [BrandMark] = [.claude, .deepSeek, .gemini, .openAI, .mistral, .meta]
            let tiers = PowerTier.allCases
            for index in 0..<12 {
                let crest = AgentCrest(
                    agent: .openCode, name: "opencode", maker: makers[index % makers.count],
                    tier: tiers[index % tiers.count])
                let face = AgentFaceView(size: .row)
                face.translatesAutoresizingMaskIntoConstraints = true
                let column = CGFloat(index % 3), row = CGFloat(index / 3)
                face.frame = CGRect(x: 40 + column * 110, y: 120 + row * 120, width: 51, height: 51)
                sheet.addSubview(face)
                let icon = ActivityIcon(symbol: "circle.fill", glyph: "●", tone: .live, motion: .working)
                face.show(crest, icon: working ? icon : nil, seed: "bench\(index)")
            }
        }
    }
#endif
