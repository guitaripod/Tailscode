import AppKit
import TailscodeCore

/// The bridge from a theme's hex strings to the colours AppKit draws.
///
/// A token is one `NSColor` built with a dynamic provider, so it answers light and dark from the
/// *same* theme without anything holding it having to know which is in force. What AppKit has no
/// answer for is the second axis: there is no trait for "which theme", so a change of identity is
/// not something the toolkit can invalidate on its own. It is invalidated here, and the window then
/// restyles itself the same way it does for a change of type scale — the caches are dropped and the
/// rows are rebuilt, which is the only mechanism on this platform that reaches everything.
///
/// Every token names the system colour it stands in for. "System" is one of the choices, it is this
/// client's default, and under it nothing below ever runs: the app is exactly the AppKit app it was.
enum ThemePalette {
    private struct Key: Hashable {
        let slot: AnyKeyPath
        let theme: String
        var strength: Double = 1
    }

    nonisolated(unsafe) private static var colours: [Key: NSColor] = [:]
    nonisolated(unsafe) private static var palettes: [String: Palette] = [:]
    private static let lock = NSLock()

    static func palette(themeID: String, dark: Bool) -> Palette? {
        guard themeID != ThemeSelection.systemID else { return nil }
        let key = "\(themeID)/\(dark)"
        lock.lock()
        defer { lock.unlock() }
        if let hit = palettes[key] { return hit }
        let made = ThemeSelection.palette(themeID: themeID, dark: dark)
        palettes[key] = made
        return made
    }

    /// The palette in force, resolved under the window's own appearance — or whatever is being
    /// drawn in when there is no application to ask, which is how `--selftest` reaches it.
    static var current: Palette? {
        palette(themeID: ThemeSelection.themeID, dark: appearance.isDark)
    }

    static var appearance: NSAppearance {
        NSApp?.effectiveAppearance ?? NSAppearance.currentDrawing()
    }

    static func color(_ slot: KeyPath<Palette, String> & Sendable, system: NSColor) -> NSColor {
        let key = Key(slot: slot, theme: ThemeSelection.themeID)
        lock.lock()
        if let hit = colours[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let id = ThemeSelection.themeID
        let made = NSColor(name: nil) { appearance in
            guard let palette = palette(themeID: id, dark: appearance.isDark),
                let colour = NSColor(hex: palette[keyPath: slot])
            else { return system }
            return colour
        }
        lock.lock()
        colours[key] = made
        lock.unlock()
        return made
    }

    /// A slot at a share of its own strength, resolved again whenever the appearance turns.
    /// `withAlphaComponent` on a dynamic colour keeps only the side it was asked on, and sets the
    /// share outright where the system's own ink is already translucent.
    static func faded(
        _ slot: KeyPath<Palette, String> & Sendable, to strength: Double, system: NSColor
    ) -> NSColor {
        let whole = color(slot, system: system)
        guard strength < 1 else { return whole }
        let key = Key(slot: slot, theme: ThemeSelection.themeID, strength: strength)
        lock.lock()
        defer { lock.unlock() }
        if let hit = colours[key] { return hit }
        let made = NSColor(name: nil) { appearance in
            var ink = whole
            appearance.performAsCurrentDrawingAppearance {
                let plain = whole.usingColorSpace(.sRGB) ?? whole
                ink = plain.withAlphaComponent(plain.alphaComponent * CGFloat(strength))
            }
            return ink
        }
        colours[key] = made
        return made
    }

    /// The theme's own colour for a syntax role. Deriving one costs an OKLab walk against the code
    /// background and a dynamic provider is asked again on every draw, so the whole table is
    /// derived once per palette and kept, the same way the palettes themselves are.
    nonisolated(unsafe) private static var syntaxTables: [String: [SyntaxRole: String]] = [:]
    nonisolated(unsafe) private static var syntaxColours: [String: NSColor] = [:]

    static func syntax(_ role: SyntaxRole, on kind: DiffLineKind? = nil, system: NSColor) -> NSColor {
        let id = ThemeSelection.themeID
        let key = "\(id)/\(role.rawValue)/\(kind?.rawValue ?? "code")"
        lock.lock()
        if let hit = syntaxColours[key] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        let made = NSColor(name: nil) { appearance in
            guard let palette = palette(themeID: id, dark: appearance.isDark) else { return system }
            let ground =
                kind.flatMap { SyntaxPalette.diffLineBackground($0, in: palette) } ?? palette.codeBg
            let tableKey = "\(id)/\(palette.isDark)/\(kind?.rawValue ?? "code")"
            lock.lock()
            let table: [SyntaxRole: String]
            if let hit = syntaxTables[tableKey] {
                table = hit
            } else {
                table = SyntaxPalette.table(for: palette, on: ground)
                syntaxTables[tableKey] = table
            }
            lock.unlock()
            guard let hex = table[role], let colour = NSColor(hex: hex) else { return system }
            return colour
        }
        lock.lock()
        syntaxColours[key] = made
        lock.unlock()
        return made
    }

    /// The wash under one of a diff's changed lines. A theme derives it from its own accent and
    /// danger; "System" wears the platform's green and red as a low-alpha field, which survives
    /// light and dark on its own.
    static func diffBackground(_ kind: DiffLineKind, system: NSColor) -> NSColor {
        let id = ThemeSelection.themeID
        return NSColor(name: nil) { appearance in
            guard let palette = palette(themeID: id, dark: appearance.isDark) else { return system }
            guard let hex = SyntaxPalette.diffLineBackground(kind, in: palette),
                let colour = NSColor(hex: hex)
            else { return .clear }
            return colour
        }
    }

    /// A slot walked partway into another, for the register AppKit has and a palette does not.
    static func blended(
        _ slot: KeyPath<Palette, String> & Sendable, toward other: KeyPath<Palette, String> & Sendable,
        _ amount: Double, system: NSColor
    ) -> NSColor {
        let id = ThemeSelection.themeID
        return NSColor(name: nil) { appearance in
            guard let palette = palette(themeID: id, dark: appearance.isDark),
                let mixed = Contrast.blend(
                    palette[keyPath: slot], palette[keyPath: other], amount),
                let colour = NSColor(hex: mixed)
            else { return system }
            return colour
        }
    }

    /// Every token is rebuilt against the theme that is now current. The colours already handed
    /// out keep answering for the theme they were made under, which is exactly why the window has
    /// to rebuild what it drew with them.
    static func invalidate() {
        lock.lock()
        colours.removeAll(keepingCapacity: true)
        lock.unlock()
    }
}

extension NSColor {
    /// A colour from the six-digit hex a palette is written in. sRGB, because that is the space
    /// every published theme's numbers were measured in and `Contrast` scored them in.
    convenience init?(hex: String) {
        guard let channels = Contrast.channels(hex) else { return nil }
        self.init(
            srgbRed: CGFloat(channels.red), green: CGFloat(channels.green),
            blue: CGFloat(channels.blue), alpha: 1)
    }
}
