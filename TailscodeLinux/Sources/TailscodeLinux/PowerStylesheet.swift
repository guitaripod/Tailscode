import CAdw
import Foundation
import TailscodeCore

/// Power's own part of the stylesheet: every shudder, breath and knock as a CSS animation sampled
/// from Core's timelines, so GTK plays them on its own frame clock with nothing asked of this client
/// per frame and a desk that turns animations off never sees them, and the names of the levels as
/// they are called out on the blow. It is made from power as the person has it set and kept in a
/// provider of its own, so a strength turned or a style changed reloads these few rules and never
/// the whole sheet.
enum PowerStylesheet {
    private nonisolated(unsafe) static var provider: UnsafeMutablePointer<GtkCssProvider>?
    private nonisolated(unsafe) static var worn: PowerSetting?

    /// Loads the rules for power as it is set now, in the theme and at the type size worn now.
    static func install() {
        let power = Power.current
        worn = power.setting
        if provider == nil, let display = gdk_display_get_default() {
            let made = gtk_css_provider_new()!
            gtk_style_context_add_provider_for_display(
                display, op(made), guint(GTK_STYLE_PROVIDER_PRIORITY_APPLICATION))
            provider = made
        }
        guard let provider else { return }
        gtk_css_provider_load_from_string(provider, rules(for: power, dark: MatrixTheme.palette.isDark))
    }

    /// The same when the setting has changed since they were loaded, for a moment about to play that
    /// cannot wait for `PowerWatch` to come round.
    static func settle() {
        guard provider != nil, worn != Power.current.setting else { return }
        install()
    }

    static func rules(for power: Power, dark: Bool) -> String {
        [quakes(power), shifts(power), jolts(power), names(power, dark: dark)].filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The class that shakes the prompt box while the power for `tier` gathers.
    static func quakeClass(_ tier: PowerTier) -> String { "aura-quake-\(tier)" }

    /// The class that makes the prompt box answer a level picked, `from` one tier `to` another.
    static func shiftClass(from: PowerTier, to: PowerTier) -> String { "aura-shift-\(from)-\(to)" }

    /// The class that knocks the window's content when `tier` lands with the agent's transformation.
    static func joltClass(_ tier: PowerTier) -> String { "aura-jolt-\(tier)" }

    /// The class that knocks it sooner, with the pick of a level.
    static func joltClass(from: PowerTier, to: PowerTier) -> String { "aura-jolt-\(from)-\(to)" }

    /// The class that lights a name in its level's own colours, over `.form-name`.
    static func nameClass(_ tier: PowerTier) -> String { "form-name-\(tier)" }

    private static func quakes(_ power: Power) -> String {
        PowerTier.lit.compactMap { tier -> String? in
            guard let quake = power.moment(from: .rest, to: tier)?.quake else { return nil }
            let name = quakeClass(tier)
            let frames = keyframes(steps: 40) { share in
                String(format: "translateX(%.2fpx)", quake.offset(at: quake.duration * share))
            }
            return ".\(name) { animation: \(name) \(milliseconds(quake.duration)) linear; }\n@keyframes \(name) { \(frames) }"
        }.joined(separator: "\n")
    }

    /// The box's answer to every pick there is, sampled from Core's one timeline of each
    /// (`PowerShift.stance`): its breath and, where the way up shakes it, its shudder.
    private static func shifts(_ power: Power) -> String {
        var sheet = Shared()
        everyPick(power) { from, to, shift in
            guard shift.swell.peak != 1 || shift.quake != nil else { return }
            let frames = keyframes(steps: 24) { share in
                let stance = shift.stance(at: shift.duration * share)
                return String(format: "translateX(%.2fpx) scale(%.4f)", stance.offset, stance.scale)
            }
            sheet.add(shiftClass(from: from, to: to), frames, timing: "\(milliseconds(shift.duration)) linear")
        }
        return sheet.text
    }

    /// Every knock on the window, each waiting for its blow before it plays, so a class put on at the
    /// start of the moment lands on it.
    private static func jolts(_ power: Power) -> String {
        var sheet = Shared()
        func add(_ name: String, _ jolt: PowerMoment.Jolt, at blow: Double) {
            let frames = keyframes(steps: 24) { share in
                String(format: "translateY(%.2fpx)", jolt.offset(since: jolt.duration * share))
            }
            sheet.add(name, frames, timing: "\(milliseconds(jolt.duration)) linear \(milliseconds(blow))")
        }
        for tier in PowerTier.lit {
            guard let move = power.moment(from: .rest, to: tier), let jolt = move.jolt else { continue }
            add(joltClass(tier), jolt, at: move.impact)
        }
        everyPick(power) { from, to, shift in
            guard let jolt = shift.jolt else { return }
            add(joltClass(from: from, to: to), jolt, at: shift.swellAt)
        }
        return sheet.text
    }

    /// Each level's name as it is called out under the lifted face: in its style's lettering and its
    /// own light with the glow round it, a shout rather than a label.
    private static func names(_ power: Power, dark: Bool) -> String {
        let called = PowerTier.lit.compactMap { tier in power.callout(tier, dark: dark).map { (tier, $0) } }
        guard let lettering = called.first?.1.lettering else { return "" }
        let cut = lettering.isSerif ? "font-family: serif; " : ""
        let face =
            ".form-name { \(TypeCSS.declarations(.tierName)) \(cut)font-style: \(lettering.isItalic ? "italic" : "normal"); "
            + "letter-spacing: \(String(format: "%.3f", lettering.tracking))em; }"
        let tiers = called.map { tier, callout in
            ".\(nameClass(tier)) { color: \(css(callout.ink, alpha: 1)); "
                + "text-shadow: 0 0 \(dark ? 10 : 4)px \(css(callout.glow, alpha: dark ? 0.9 : 0.35)); }"
        }
        return ([face] + tiers).joined(separator: "\n")
    }

    private static func everyPick(_ power: Power, _ body: (PowerTier, PowerTier, PowerShift) -> Void) {
        for from in PowerTier.allCases {
            for to in PowerTier.allCases {
                if let shift = power.shift(from: from, to: to, moved: true) { body(from, to, shift) }
            }
        }
    }

    private static func keyframes(steps: Int, _ transform: (Double) -> String) -> String {
        (0...steps).map { step in
            let share = Double(step) / Double(steps)
            return String(format: "%.1f%% { transform: ", share * 100) + transform(share) + "; }"
        }.joined(separator: " ")
    }

    private static func milliseconds(_ seconds: Double) -> String { "\(Int(seconds * 1000))ms" }

    private static func css(_ color: FaceRGB, alpha: Double) -> String {
        let channel = { (value: Double) in Int((min(1, max(0, value)) * 255).rounded()) }
        return "rgba(\(channel(color.red)), \(channel(color.green)), \(channel(color.blue)), \(alpha))"
    }

    /// Rules that move things alike share one set of keyframes, whoever first asked for it.
    private struct Shared {
        private var rules: [String] = []
        private var frames: [String: String] = [:]
        private var sheets: [String] = []

        mutating func add(_ name: String, _ body: String, timing: String) {
            let shared = frames[body] ?? name
            if frames[body] == nil {
                frames[body] = name
                sheets.append("@keyframes \(name) { \(body) }")
            }
            rules.append(".\(name) { animation: \(shared) \(timing); }")
        }

        var text: String { (rules + sheets).joined(separator: "\n") }
    }
}
