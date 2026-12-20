import Foundation
import MidgarCore
import TailscodeCore
import TailscodeMetal
import UIKit

#if DEBUG
    /// `TAILSCODE_BENCH_METERS=1` (with `--demo --usage`) measures what the live meters cost on the
    /// device, in the `performance` log: ten seconds with every meter on the board moving, then ten
    /// with every one held still, each giving the stage's own ticks, draws, main-thread time and GPU
    /// time and the whole process's CPU, so the difference between the two is what the motion
    /// costs.
    @MainActor
    enum MeterBench {
        static let isOn = ProcessInfo.processInfo.environment["TAILSCODE_BENCH_METERS"] != nil
        private static let window: Double = 10

        static func runIfRequested() {
            guard isOn else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 6) {
                measure("live", liveliness: nil) {
                    measure("still", liveliness: .still) {
                        MeterStage.shared.forcedLiveliness = nil
                        MeterStage.shared.wake()
                    }
                }
            }
        }

        private static func measure(
            _ name: String, liveliness: MeterLiveliness?, then next: @escaping @MainActor () -> Void
        ) {
            let stage = MeterStage.shared
            stage.forcedLiveliness = liveliness
            stage.refreshStillness()
            stage.wake()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                stage.resetStats()
                let cpu = HoldingMotesBench.cpuSeconds()
                let main = HoldingMotesBench.threadSeconds()["main", default: 0]
                let start = ContinuousClock.now
                DispatchQueue.main.asyncAfter(deadline: .now() + window) {
                    let wall = HoldingMotesBench.milliseconds(since: start) / 1000
                    let stats = stage.stats
                    let process = (HoldingMotesBench.cpuSeconds() - cpu) / wall * 100
                    let mainShare =
                        (HoldingMotesBench.threadSeconds()["main", default: 0] - main) / wall * 100
                    let perDraw = stats.draws > 0 ? stats.busy / Double(stats.draws) * 1e6 : 0
                    let gpuPerBatch = stats.gpuBatches > 0 ? stats.gpu / Double(stats.gpuBatches) * 1e6 : 0
                    MidgarLog.info(
                        "METER_BENCH \(name): meters=\(stage.enlistedCount) ticks=\(stats.ticks) "
                            + "draws=\(stats.draws) batches=\(stats.batches) "
                            + String(
                                format:
                                    "stage=%.2f%% of main, %.1f µs a meter drawn, gpu %.1f µs a batch; main thread %.1f%%, process cpu %.1f%% over %.1fs",
                                stats.busy / wall * 100, perDraw, gpuPerBatch, mainShare, process, wall),
                        category: .performance)
                    next()
                }
            }
        }
    }
#endif
