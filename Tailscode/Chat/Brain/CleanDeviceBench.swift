#if DEBUG
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore
import TailscodeOnDevice
import UIKit
import os

/// What Clean costs the device at each stop, measured on it, in phases a power trace can tell
/// apart: a quiet baseline, then for each stop the rules over every reply many times over, then
/// the device's model over every reply once, each phase between quiet gaps and marked with a
/// signpost and a `CLEAN_PHASE` line carrying its wall-clock start and end.
///
/// `TAILSCODE_CLEAN_BENCH=<rule passes>` starts it; `TAILSCODE_CLEAN_BENCH_GAP` is the quiet
/// between phases in seconds (20 by default) and `TAILSCODE_CLEAN_BENCH_LEVELS` the stops by id
/// (every stop past Every word by default). The replies are `Documents/clean-bench/replies.json`,
/// a JSON array of strings copied there for the run, or the settings sample when there is none.
/// Every model answer logs a `CLEAN_BENCH` line (seconds, tokens, verdict, words before and after,
/// questions and facts kept). The replies are somebody's own, so a run deletes them when it ends
/// unless `TAILSCODE_CLEAN_BENCH_KEEP` is set.
@MainActor
enum CleanDeviceBench {
    static func runIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard let passes = environment["TAILSCODE_CLEAN_BENCH"].flatMap(Int.init), passes > 0 else { return }
        let gap = environment["TAILSCODE_CLEAN_BENCH_GAP"].flatMap(Double.init) ?? 20
        let levels =
            environment["TAILSCODE_CLEAN_BENCH_LEVELS"].map { $0.split(separator: ",").compactMap { CleanLevel(id: String($0)) } }
            ?? CleanLevel.allCases.filter { $0 > .everyWord }
        guard #available(iOS 26.0, *) else {
            MidgarLog.info("CLEAN_BENCH unavailable: iOS \(UIDevice.current.systemVersion)", category: .performance)
            return
        }
        UIDevice.current.isBatteryMonitoringEnabled = true
        UIApplication.shared.isIdleTimerDisabled = true
        Task.detached(priority: .userInitiated) {
            await run(passes: passes, gap: gap, levels: levels)
            await MainActor.run { UIApplication.shared.isIdleTimerDisabled = false }
        }
    }

    nonisolated private static let signposter = OSSignposter(subsystem: "com.tailscode.clean", category: "bench")

    @available(iOS 26.0, *)
    nonisolated private static func run(passes: Int, gap: Double, levels: [CleanLevel]) async {
        let device = AppleGistModel(name: NeuralGistDeviceWords.appleIntelligence, place: "bench")
        for _ in 0..<50 where !device.isAvailable { try? await Task.sleep(for: .milliseconds(100)) }
        let replies = loadReplies()
        let recipe = CleanRecipe.standard
        let words = replies.map(CleanText.words).reduce(0, +)
        log("CLEAN_BENCH start available=\(device.isAvailable) replies=\(replies.count) words=\(words) passes=\(passes) gap=\(Int(gap)) \(await state())")
        defer { if ProcessInfo.processInfo.environment["TAILSCODE_CLEAN_BENCH_KEEP"] == nil { removeReplies() } }
        guard !replies.isEmpty else { return }
        try? await Task.sleep(for: .seconds(gap))
        await phase("idle", count: 0) { try? await Task.sleep(for: .seconds(max(gap, 30))) }
        for level in levels {
            try? await Task.sleep(for: .seconds(gap))
            var after = 0
            await phase("rules-\(level.id)", count: passes * replies.count) {
                for _ in 0..<passes {
                    for reply in replies { after += CleanDesk.rules(reply, level: level, recipe: recipe).wordsAfter }
                }
            }
            log("CLEAN_RULES level=\(level.id) wordsBefore=\(words) wordsAfter=\(after / max(passes, 1))")
            guard device.isAvailable, level >= .edited else { continue }
            try? await Task.sleep(for: .seconds(gap))
            var accepted = 0
            var modelSeconds = 0.0
            var tokensIn = 0
            var tokensOut = 0
            await phase("model-\(level.id)", count: replies.count) {
                for (index, reply) in replies.enumerated() {
                    let measured = await CleanDesk.shared.measure(reply, level: level, recipe: recipe, with: device)
                    let shown = measured.model ?? measured.rules
                    if measured.model != nil { accepted += 1 }
                    modelSeconds += measured.seconds
                    let promptTokens = measured.answer?.promptTokens ?? -1
                    let answerTokens = measured.answer?.answerTokens ?? -1
                    tokensIn += max(promptTokens, 0)
                    tokensOut += max(answerTokens, 0)
                    let kept = factsKept(reply, in: shown)
                    log(
                        "CLEAN_BENCH level=\(level.id) i=\(index) took=\(String(format: "%.2f", measured.seconds)) verdict=\(measured.verdict.replacingOccurrences(of: " ", with: "_")) words=\(shown.wordsBefore)->\(shown.wordsAfter) rulesWords=\(measured.rules.wordsAfter) questions=\(shown.decisions.count) facts=\(kept.kept)/\(kept.all) in=\(promptTokens) out=\(answerTokens) \(await state())"
                    )
                }
            }
            log(
                "CLEAN_MODEL level=\(level.id) asked=\(replies.count) accepted=\(accepted) seconds=\(String(format: "%.1f", modelSeconds)) in=\(tokensIn) out=\(tokensOut)"
            )
        }
        try? await Task.sleep(for: .seconds(gap))
        await phase("idle-end", count: 0) { try? await Task.sleep(for: .seconds(max(gap, 30))) }
        log("CLEAN_BENCH done \(await state())")
    }

    /// Runs one phase between two `CLEAN_PHASE` lines and inside one signpost interval, so a power
    /// trace's timeline is cut by the wall clock the lines carry.
    nonisolated private static func phase(_ name: String, count: Int, _ work: () async -> Void) async {
        let id = signposter.makeSignpostID()
        let interval = signposter.beginInterval("phase", id: id, "\(name, privacy: .public)")
        let started = Date()
        log("CLEAN_PHASE begin \(name) at=\(started.timeIntervalSince1970) \(await state())")
        await work()
        let ended = Date()
        signposter.endInterval("phase", interval)
        log(
            "CLEAN_PHASE end \(name) at=\(ended.timeIntervalSince1970) seconds=\(String(format: "%.3f", ended.timeIntervalSince(started))) count=\(count) \(await state())"
        )
    }

    /// How many of the reply's numbers, paths and links the shown version still carries, in its
    /// words or its questions.
    nonisolated private static func factsKept(_ source: String, in shown: CleanResult) -> (kept: Int, all: Int) {
        let before = CleanFacts(source)
        let after = CleanFacts(shown.text + "\n" + shown.decisions.map(\.question).joined(separator: "\n"))
        let wanted = before.numbers.union(before.files).union(before.links)
        let present = after.numbers.union(after.files).union(after.links)
        return (wanted.intersection(present).count, wanted.count)
    }

    nonisolated private static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("clean-bench")
    }

    nonisolated private static func removeReplies() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.removeItem(at: folder)
        log("CLEAN_BENCH removed the copied replies")
    }

    nonisolated private static func loadReplies() -> [String] {
        let file = folder.appendingPathComponent("replies.json")
        guard let data = try? Data(contentsOf: file), let replies = try? JSONDecoder().decode([String].self, from: data),
            !replies.isEmpty
        else { return [CleanTranscript.sample] }
        return replies
    }

    nonisolated private static func log(_ line: String) {
        MidgarLog.info(line, category: .performance)
    }

    private static func state() -> String {
        let info = ProcessInfo.processInfo
        let thermal = ["nominal", "fair", "serious", "critical"][min(info.thermalState.rawValue, 3)]
        let battery = UIDevice.current.batteryLevel
        let charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        return
            "thermal=\(thermal) lowPower=\(info.isLowPowerModeEnabled) footprint=\(MemoryWatch.footprintMegabytes())MB battery=\(Int((battery * 100).rounded()))% charging=\(charging)"
    }
}
#endif
