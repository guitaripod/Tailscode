#if DEBUG
import CodingAgentKit
import Foundation
import MidgarCore
import TailscodeCore
import TailscodeOnDevice
import UIKit

/// What telling turns in short on the device's own model costs the device, measured on it.
///
/// `TAILSCODE_GIST_BENCH=<count>` has the model tell `count` turns back to back, resting
/// `TAILSCODE_GIST_BENCH_REST` times as long as each telling took before the next (0 by default:
/// the hardest the device could ever be asked, which the desk never does). `desk` paces it as the
/// desk does when every turn shown wants telling: the policy's rest for a cool or a warm device,
/// and nothing told while the device may not tell, which is logged as held. The turns are the long ones in the conversations copied into
/// `Documents/gist-bench/` (each a JSON array of messages as the bridge keeps them), or the demo's
/// long turn when there are none. Each telling logs a `GIST_BENCH` line with its time, tokens,
/// thermal state, the app's footprint, the system's free and file-backed memory and the battery,
/// and a `GIST_TOLD` line with what it wrote. The conversations are somebody's own, so a run
/// deletes them when it ends unless `TAILSCODE_GIST_BENCH_KEEP` is set.
@MainActor
enum GistDeviceBench {
    static func runIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard let count = environment["TAILSCODE_GIST_BENCH"].flatMap(Int.init), count > 0 else { return }
        let pace = environment["TAILSCODE_GIST_BENCH_REST"]
        let rest = pace == "desk" ? -1 : pace.flatMap(Double.init) ?? 0
        guard #available(iOS 26.0, *) else {
            MidgarLog.info("GIST_BENCH unavailable: iOS \(UIDevice.current.systemVersion)", category: .performance)
            return
        }
        UIDevice.current.isBatteryMonitoringEnabled = true
        Task.detached(priority: .userInitiated) { await run(count: count, rest: rest) }
    }

    private struct Turn: Sendable {
        let name: String
        let model: NeuralBrainModel
        let prompt: String?
        let answer: String?
    }

    @available(iOS 26.0, *)
    nonisolated private static func run(count: Int, rest: Double) async {
        let device = AppleGistModel(name: NeuralGistDeviceWords.appleIntelligence, place: "bench")
        for _ in 0..<50 where !device.isAvailable { try? await Task.sleep(for: .milliseconds(100)) }
        let turns = loadTurns()
        log("GIST_BENCH start available=\(device.isAvailable) context=\(device.contextSize) turns=\(turns.count) \(await state())")
        defer { if ProcessInfo.processInfo.environment["TAILSCODE_GIST_BENCH_KEEP"] == nil { removeTurns() } }
        guard device.isAvailable, !turns.isEmpty else { return }
        var total: Double = 0
        var held: Double = 0
        for index in 0..<count {
            if rest < 0 {
                let began = Date()
                while !device.mayTell { try? await Task.sleep(for: .seconds(5)) }
                let waited = Date().timeIntervalSince(began)
                if waited > 0.5 {
                    held += waited
                    log("GIST_BENCH held=\(Int(waited))s \(await state())")
                }
            }
            let turn = turns[index % turns.count]
            let steps = turn.model.steps.count
            let started = Date()
            let told = await device.tell { budget in
                NeuralGistAsk.makeParted(
                    account: turn.model.account(answer: turn.answer, prompt: turn.prompt), stepCount: steps,
                    running: false, prompt: turn.prompt, answer: turn.answer, budget: budget)
            }
            let took = Date().timeIntervalSince(started)
            total += took
            let gist = told.flatMap { $0.ask.read($0.text, writer: "bench", place: "") }
            let usage = device.lastUsage.map { "in=\($0.prompt) out=\($0.answer)" } ?? "in=? out=?"
            log(
                "GIST_BENCH i=\(index) turn=\(turn.name) steps=\(steps) took=\(String(format: "%.2f", took)) ok=\(gist != nil) stages=\(gist?.stages.count ?? 0) chars=\(told?.ask.user.count ?? 0) \(usage) \(await state())"
            )
            if let gist {
                let stages = gist.stages.map { "\($0.from)-\($0.to) \($0.says)" }.joined(separator: " / ")
                log("GIST_TOLD \(turn.name) \(gist.title) | \(gist.now) | \(stages)")
            }
            let pause = rest < 0 ? NeuralGistDevicePolicy.rest(afterTaking: took, warm: device.isWarm) : took * rest
            if pause > 0 { try? await Task.sleep(for: .seconds(pause)) }
        }
        log(
            "GIST_BENCH done tellings=\(count) busy=\(String(format: "%.1f", total))s held=\(Int(held))s \(await state())")
    }

    nonisolated private static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("gist-bench")
    }

    nonisolated private static func removeTurns() {
        guard FileManager.default.fileExists(atPath: folder.path) else { return }
        try? FileManager.default.removeItem(at: folder)
        log("GIST_BENCH removed the copied conversations")
    }

    nonisolated private static func loadTurns() -> [Turn] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var turns: [Turn] = []
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file), let messages = try? decoder.decode([ChatMessage].self, from: data)
            else { continue }
            for turn in NeuralTurns.partition(messages: messages, running: false) where turn.steps.count >= 40 {
                guard let first = messages.firstIndex(where: { turn.memberMessageIDs.contains($0.id) }) else { continue }
                let prompt = messages[..<first].last { $0.role == .user }?.text
                let wanted = Set(turn.answerPartIDs)
                var words: [String] = []
                for message in messages where turn.memberMessageIDs.contains(message.id) {
                    for part in message.parts where wanted.contains("\(message.id):\(part.id)") {
                        if case .text(let text) = part.kind { words.append(text) }
                    }
                }
                turns.append(
                    Turn(
                        name: String(file.lastPathComponent.prefix(6)) + "#\(turn.steps.count)",
                        model: NeuralBrainModel(turn: turn), prompt: prompt,
                        answer: words.isEmpty ? nil : words.joined(separator: "\n")))
            }
        }
        if turns.isEmpty, let model = NeuralTurns.partition(messages: NeuralDemo.largeTurn(steps: 174), running: false)
            .last.map({ NeuralBrainModel(turn: $0) })
        {
            turns.append(Turn(name: "demo#174", model: model, prompt: "Make the release build pass", answer: nil))
        }
        return turns
    }

    nonisolated private static func log(_ line: String) {
        MidgarLog.info(line, category: .performance)
    }

    /// The device as it stands: thermal state, the app's footprint, the system's free and
    /// file-backed memory (where a model the system maps from its own files lives), the battery and
    /// whether it is charging.
    private static func state() -> String {
        let info = ProcessInfo.processInfo
        let thermal = ["nominal", "fair", "serious", "critical"][min(info.thermalState.rawValue, 3)]
        let battery = UIDevice.current.batteryLevel
        let charging = UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full
        let memory = systemMemory()
        return
            "thermal=\(thermal) lowPower=\(info.isLowPowerModeEnabled) footprint=\(MemoryWatch.footprintMegabytes())MB sysFree=\(memory.free)MB sysFile=\(memory.file)MB sysCompressed=\(memory.compressed)MB battery=\(Int((battery * 100).rounded()))% charging=\(charging)"
    }

    private static func systemMemory() -> (free: Int, file: Int, compressed: Int) {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return (-1, -1, -1) }
        let page = Int(sysconf(_SC_PAGESIZE))
        let mb = { (pages: UInt32) in Int(pages) * page / 1_048_576 }
        return (mb(stats.free_count), mb(stats.external_page_count), mb(stats.compressor_page_count))
    }
}
#endif
