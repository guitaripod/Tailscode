import CAdw
import CGtkShim
import Foundation
import TailscodeCore

/// `party-bench=<rounds>[:<rest ms>]`: how the model pill's party opens, as numbers. Each round
/// presses the pill the way a person does and stamps the call's own cost, the first painted frame
/// that holds the party, and the main thread's CPU up to it, then closes it and rests. The first
/// round is said apart from the ones after it, because an app that has never shown its party is
/// the one that opens slowest.
///
/// A popover has a surface of its own that shares the window's frame clock, so a frame of the
/// window can be painted before the party is in one. The party is on screen at the first
/// after-paint that follows its own surface being laid out.
enum PartyBench {
    static func run(rounds: Int, rest: UInt32, pill: DialPill) {
        guard let party = pill.party else {
            say("PARTY bench no party")
            return
        }
        let run = Run(rounds: max(1, rounds), rest: rest, pill: pill, party: party)
        Gtk.after(rest) { run.round(0) }
    }

    private struct Reading {
        var call = 0.0
        var first = 0.0
        var cpu = 0.0
    }

    private final class Run: @unchecked Sendable {
        let rounds: Int
        let rest: UInt32
        let pill: DialPill
        let party: PartyPopover
        var readings: [Reading] = []

        init(rounds: Int, rest: UInt32, pill: DialPill, party: PartyPopover) {
            self.rounds = rounds
            self.rest = rest
            self.pill = pill
            self.party = party
        }

        func round(_ index: Int) {
            guard index < rounds else {
                finish()
                return
            }
            let began = now()
            let cpu = threadCPU()
            pill.open()
            let call = now() - began
            PartyBench.onceDrawn(party.popover) { [self] in
                readings.append(Reading(call: call, first: now() - began, cpu: threadCPU() - cpu))
                Gtk.after(400) {
                    self.party.close()
                    Gtk.after(self.rest) { self.round(index + 1) }
                }
            }
        }

        private func finish() {
            if let first = readings.first { say(Self.line("first", [first])) }
            say(Self.line("after", Array(readings.dropFirst())))
            say("PARTY bench done rounds=\(rounds)")
        }

        private static func line(_ name: String, _ all: [Reading]) -> String {
            func at(_ values: [Double], _ share: Double) -> Double {
                let sorted = values.sorted()
                return sorted.isEmpty
                    ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]
            }
            let calls = all.map(\.call)
            let firsts = all.map(\.first)
            let cpus = all.map(\.cpu)
            return String(
                format:
                    "PARTY bench %@ rounds=%d call p50=%.1f max=%.1f first-paint p50=%.1f p95=%.1f max=%.1f main-cpu p50=%.1f max=%.1f",
                name, all.count, at(calls, 0.5), calls.max() ?? 0, at(firsts, 0.5), at(firsts, 0.95),
                firsts.max() ?? 0, at(cpus, 0.5), cpus.max() ?? 0)
        }
    }

    /// Calls back once, at the end of the first frame painted after the popover's surface was laid
    /// out.
    private static func onceDrawn(
        _ popover: UnsafeMutablePointer<GtkWidget>, then: @escaping @Sendable () -> Void
    ) {
        let box = Unmanaged.passRetained(Gtk.Box(then)).toOpaque()
        let watching = tailscode_on_native_painted(
            popover,
            { raw in
                guard let raw else { return }
                Unmanaged<Gtk.Box>.fromOpaque(raw).takeRetainedValue().work()
            }, box)
        guard watching == 0 else { return }
        Unmanaged<Gtk.Box>.fromOpaque(box).release()
        say("PARTY bench no surface")
    }

    private static func now() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e6 }

    private static func threadCPU() -> Double {
        var spent = timespec()
        clock_gettime(CLOCK_THREAD_CPUTIME_ID, &spent)
        return Double(spent.tv_sec) * 1000 + Double(spent.tv_nsec) / 1e6
    }

    private static func say(_ line: String) {
        FileHandle.standardOutput.write(Data((line + "\n").utf8))
        AppLog.write(.ui, line)
    }
}

extension MainWindow {
    /// The benches of the two model pickers: `party-bench` presses the pill, `chooser-bench` opens
    /// All models by itself, `chooser-bench-demo` over the demo catalog, and `browse-bench` opens
    /// it the way a person does, from the party that has been on screen for half a second.
    func benchPickers(_ verb: String, _ argument: String) {
        let parts = argument.split(separator: ":").compactMap { Int($0) }
        let rounds = parts.first ?? 10
        let rest = UInt32(parts.count > 1 ? parts[1] : 1000)
        switch verb {
        case "party-bench":
            guard let pill = activePane.dial else { return }
            PartyBench.run(rounds: rounds, rest: rest, pill: pill)
        case "browse-bench":
            guard let pill = activePane.dial, let party = pill.party else { return }
            ChooserBench.run(
                rounds: rounds, rest: rest,
                before: { ready in
                    pill.open()
                    Gtk.after(500) { ready() }
                }, open: { party.browseAll() })
        case "chooser-bench-demo":
            ChooserBench.run(rounds: rounds, rest: rest) { [weak self] in
                guard let self else { return }
                ModelChooserWindow.present(
                    sources: ModelChooserDemo.sources(), selected: ModelChooserDemo.selected,
                    parent: self.window, quotas: ModelChooserDemo.quotas(),
                    recents: ModelChooserDemo.recents
                ) { _ in }
            }
        default:
            ChooserBench.run(rounds: rounds, rest: rest) { [weak self] in
                self?.activePane.openModelChooser()
            }
        }
    }
}
