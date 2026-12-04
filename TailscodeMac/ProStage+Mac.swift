import AppKit
import CodingAgentKit
import CodingAgentKitApple
import MidgarStage
import TailscodeCore

extension ProStage.Inks {
    /// The theme's colours as `appearance` resolves them: the theme picked in Settings, in the window's own light or
    /// dark.
    @MainActor
    init(_ appearance: NSAppearance) {
        self.init(
            accent: MidgarHeroColor(MacTheme.Color.accent, in: appearance),
            info: MidgarHeroColor(MacTheme.Color.info, in: appearance),
            special: MidgarHeroColor(MacTheme.Color.mark, in: appearance),
            surface: MidgarHeroColor(MacTheme.Color.canvasRaised, in: appearance),
            label: MidgarHeroColor(MacTheme.Color.label, in: appearance))
    }
}

extension ProStage.Subject {
    /// What the Pro window hangs: the servers saved on this Mac, the demo world's left out, each the agent it runs and
    /// the name the machine goes by, which for a MagicDNS name is its first label. The window has no gate of its own
    /// to lead with.
    @MainActor
    static var onThisMac: ProStage.Subject {
        let appearance = ThemePalette.appearance
        let machines = ServerDirectory.shared.savedProfiles
            .filter { !$0.id.hasPrefix(DemoWorld.profilePrefix) }
            .map { profile in
                ProStage.Machine(
                    id: profile.id, name: ForgeEndpoint(host: profile.name).shortName,
                    symbol: MacTheme.brandSymbol(profile.backend),
                    tint: MidgarHeroColor(MacTheme.Color.brand(profile.backend), in: appearance))
            }
        return ProStage.subject(gate: nil, machines: machines)
    }
}

extension MidgarHeroColor {
    /// `color` as `appearance` resolves it, kept inside sRGB. A colour with no sRGB form reads as mid grey.
    @MainActor
    init(_ color: NSColor, in appearance: NSAppearance) {
        var resolved: NSColor?
        appearance.performAsCurrentDrawingAppearance { resolved = color.usingColorSpace(.sRGB) }
        func clamp(_ value: CGFloat?) -> Double { Double(min(max(value ?? 0.5, 0), 1)) }
        self.init(
            red: clamp(resolved?.redComponent), green: clamp(resolved?.greenComponent),
            blue: clamp(resolved?.blueComponent))
    }
}
