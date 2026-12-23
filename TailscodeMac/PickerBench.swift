import AppKit
import CodingAgentKit
import QuartzCore
import TailscodeCore

/// `--bench pickers[=<rounds>]`: how the two model pickers open, over a fleet of eight servers and
/// some nine hundred models. Each round lets both be made ready, as a chat at rest does, then
/// presses the pill's road to the party and the road to All models in a plain window, and reads the press's own cost on the main thread, the time until
/// the picker's window has drawn, and the time until it stands where it rests, first round apart
/// from the others. The window is ordered front, because a window nobody can see draws nothing;
/// `TAILSCODE_LIVE_SCREEN` names the display it goes on, for one a helper holds open.
@MainActor
enum PickerBench {
    private struct Reading {
        var cpu = 0.0
        var drawn = 0.0
        var rested = 0.0
    }

    static func run(rounds: Int) -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            await bench(rounds: max(2, rounds))
            exit(0)
        }
        app.run()
        exit(0)
    }

    /// The demo's machines grown to a fleet: every model repeated under names of its own, so the
    /// folding, the families and the sorting have as much to do as they do for a person with
    /// eight servers.
    private static func fleet() -> [ModelSource] {
        let demo = ModelChooserDemo.sources()
        return (0..<8).map { server in
            let base = demo[server % demo.count]
            let models = (0..<(server % 3 == 0 ? 8 : 5)).flatMap { copy in
                demo[0].models.map { model in
                    ModelInfo(
                        id: copy == 0 ? model.id : "\(model.id)-r\(copy)",
                        name: copy == 0 ? model.name : "\(model.name) R\(copy)",
                        providerID: model.providerID, capabilities: model.capabilities,
                        variants: model.variants)
                }
            }
            return ModelSource(
                profileID: server < demo.count ? base.profileID : "server-\(server)",
                name: server < demo.count ? base.name : "server \(server)", backend: base.backend,
                models: models, isCurrent: server == 0, allowsServerDefault: true,
                acceptsAnyModelID: false)
        }
    }

    private static func bench(rounds: Int) async {
        let sources = fleet()
        print("pickers: \(sources.count) servers, \(sources.map(\.models.count).reduce(0, +)) models")
        let window = NSWindow(
            contentRect: NSRect(x: 80, y: 80, width: 1_440, height: 900),
            styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 700, y: 40, width: 160, height: 28))
        window.contentView?.addSubview(anchor)
        if let name = ProcessInfo.processInfo.environment["TAILSCODE_LIVE_SCREEN"],
            let screen = NSScreen.screens.first(where: { $0.localizedName == name })
        {
            window.setFrameOrigin(NSPoint(x: screen.frame.minX + 40, y: screen.frame.minY + 40))
        }
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(800))
        let model = PartyPanelModel(inputs: {
            PartyInputs(
                sources: sources, model: ModelChooserDemo.selected, effort: "high", agentOptions: [],
                recent: ModelChooserDemo.recents)
        })
        let actions = PartyPanelActions(
            take: { _ in }, pick: { _ in }, setEffort: { _ in }, browse: { _ in })
        let kept = PartyPopover(model: model, actions: actions)
        let order: @MainActor () -> ModelChooserOrder? = {
            ModelChooserOrder(sources: sources, selected: ModelChooserDemo.selected) { _ in }
        }
        var party: [Reading] = []
        var chooser: [Reading] = []
        for _ in 0..<rounds {
            kept.standBy()
            ModelChooserStand.shared.foresee(on: window, after: .zero, order)
            try? await Task.sleep(for: .milliseconds(1_500))
            var closed = false
            party.append(
                await measure(
                    press: { kept.open(from: anchor, onClosed: { closed = true }) },
                    window: { kept.panel.window }))
            try? await Task.sleep(for: .milliseconds(300))
            kept.close()
            while !closed { try? await Task.sleep(for: .milliseconds(20)) }
            try? await Task.sleep(for: .milliseconds(300))
            var ended = false
            var sheet: ModelChooserSheet?
            chooser.append(
                await measure(
                    press: {
                        sheet = order().map { ModelChooserSheet.present($0, on: window) }
                        sheet?.onEnded = { ended = true }
                    }, window: { sheet?.room.window }))
            try? await Task.sleep(for: .milliseconds(300))
            sheet?.dismiss()
            while !ended { try? await Task.sleep(for: .milliseconds(20)) }
        }
        report("party first", [party[0]])
        report("party after", Array(party.dropFirst()))
        report("chooser first", [chooser[0]])
        report("chooser after", Array(chooser.dropFirst()))
    }

    /// One press: its own CPU with the layout and the drawing the frame needs, the wall clock to
    /// the end of that, and to the first moment nothing about the picker is still travelling.
    private static func measure(press: () -> Void, window: () -> NSWindow?) async -> Reading {
        var reading = Reading()
        let began = CACurrentMediaTime()
        let cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        press()
        window()?.displayIfNeeded()
        CATransaction.flush()
        reading.cpu = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1e6
        reading.drawn = (CACurrentMediaTime() - began) * 1000
        while CACurrentMediaTime() - began < 3 {
            if let shown = window(), shown.alphaValue >= 1, !isTravelling(shown) { break }
            try? await Task.sleep(for: .milliseconds(4))
        }
        reading.rested = (CACurrentMediaTime() - began) * 1000
        return reading
    }

    /// Whether anything in the picker's window still runs a motion that ends: a transform, a
    /// position or an opacity with no repeat.
    private static func isTravelling(_ window: NSWindow) -> Bool {
        guard let root = window.contentView?.superview?.layer ?? window.contentView?.layer else {
            return false
        }
        var pending = [root]
        while let layer = pending.popLast() {
            for key in layer.animationKeys() ?? [] {
                if let motion = layer.animation(forKey: key), motion.repeatCount == 0,
                    motion.repeatDuration == 0
                {
                    return true
                }
            }
            pending.append(contentsOf: layer.sublayers ?? [])
        }
        return false
    }

    private static func report(_ name: String, _ all: [Reading]) {
        func at(_ pick: (Reading) -> Double, _ share: Double) -> Double {
            let sorted = all.map(pick).sorted()
            return sorted.isEmpty
                ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]
        }
        print(
            String(
                format:
                    "PICKER bench %@ rounds=%d press-cpu p50=%.1f max=%.1f drawn p50=%.1f max=%.1f at-rest p50=%.1f max=%.1f",
                name, all.count, at(\.cpu, 0.5), at(\.cpu, 1), at(\.drawn, 0.5), at(\.drawn, 1),
                at(\.rested, 0.5), at(\.rested, 1)))
    }
}
