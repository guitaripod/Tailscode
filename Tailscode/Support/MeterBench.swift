import Foundation
import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

#if DEBUG
    /// `TAILSCODE_BENCH_METERS=1` (with `--demo --usage`) measures what the live meters cost on the
    /// device, in the `performance` log: ten seconds with every meter on the board moving (even on a
    /// device whose settings hold them still, which the line reports), then ten with every one held
    /// still, each giving the stage's own ticks, draws, main-thread time and GPU
    /// time and the whole process's CPU, so the difference between the two is what the motion
    /// costs.
    @MainActor
    enum MeterBench {
        static let isOn = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_METERS"] != nil
        private static let window: Double = 10

        static func runIfRequested() {
            guard isOn else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                MeterStage.shared.measuresGPU = true
                measure("live", liveliness: .live) {
                    measure("still", liveliness: .still) {
                        MeterStage.shared.measuresGPU = false
                        MeterStage.shared.forcedLiveliness = nil
                    }
                }
            }
        }

        private static func measure(
            _ name: String, liveliness: MeterLiveliness?, then next: @escaping @MainActor () -> Void
        ) {
            let stage = MeterStage.shared
            stage.refreshStillness()
            let held = stage.isHoldingStill
            stage.forcedLiveliness = liveliness
            stage.wake()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                stage.resetStats()
                let cpu = HoldingMotesBench.cpuSeconds()
                let threads = HoldingMotesBench.threadSeconds()
                let main = threads["main", default: 0]
                let start = ContinuousClock.now
                DispatchQueue.main.asyncAfter(deadline: .now() + window) {
                    let wall = HoldingMotesBench.milliseconds(since: start) / 1000
                    let stats = stage.stats
                    let process = (HoldingMotesBench.cpuSeconds() - cpu) / wall * 100
                    let mainShare =
                        (HoldingMotesBench.threadSeconds()["main", default: 0] - main) / wall * 100
                    let perDraw = stats.draws > 0 ? stats.busy / Double(stats.draws) * 1e6 : 0
                    let gpuPerBatch = stats.gpuBatches > 0 ? stats.gpu / Double(stats.gpuBatches) * 1e6 : 0
                    let each = Double(max(stats.draws, 1))
                    MidgarLog.info(
                        "METER_BENCH \(name): meters=\(stage.enlistedCount) system holds still=\(held) ticks=\(stats.ticks) "
                            + "draws=\(stats.draws) batches=\(stats.batches) "
                            + String(
                                format:
                                    "stage=%.2f%% of main, %.1f µs a meter drawn, gpu %.1f µs a batch; main thread %.1f%%, process cpu %.1f%% over %.1fs",
                                stats.busy / wall * 100, perDraw, gpuPerBatch, mainShare, process, wall),
                        category: .performance)
                    MidgarLog.info(
                        "METER_BENCH \(name) split: "
                            + String(
                                format:
                                    "prepare %.1f µs a tick (seen %.1f), drawable %.1f µs, encode %.1f µs, %.0f pixels a meter drawn; ",
                                stats.prepare / Double(max(stats.ticks, 1)) * 1e6,
                                stats.visibility / Double(max(stats.ticks, 1)) * 1e6,
                                stats.acquire / each * 1e6, stats.encode / each * 1e6,
                                Double(stats.pixels) / each)
                            + busiest(since: threads, over: wall),
                        category: .performance)
                    next()
                }
            }
        }

        /// The five threads that took the most CPU since `before`, each as a share of `wall`.
        private static func busiest(since before: [String: Double], over wall: Double) -> String {
            HoldingMotesBench.threadSeconds()
                .map { ($0.key, ($0.value - before[$0.key, default: 0]) / wall * 100) }
                .sorted { $0.1 > $1.1 }
                .prefix(5)
                .map { String(format: "%@ %.1f%%", $0.0, $0.1) }
                .joined(separator: ", ")
        }
    }
#endif
