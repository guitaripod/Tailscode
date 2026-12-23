import Foundation

extension AppTheme {
    /// Above the weather, where everything is soft and nothing hurries. Night is a rose-dark sky
    /// dusted with glitter (sparkles, a few small hearts, a young moon on the horizon with a
    /// sparkle at its shoulder) over the tops of clouds the moon lights at their rims, and every
    /// signal is a gel pen that glows: pink is motion, so the prompt rule and a running turn are
    /// the theme's own colour, cherry is failure, honey asks to be read, mint names what the agent
    /// touched, and lilac is the standing mark. Day is candy floss under a rainbow: the same five
    /// as ink on blush, nothing glowing at noon, and a small heart where Far Reach keeps a second
    /// sun. Whatever the hour, what the agent delegated arrives wrapped, in dotted paper the colour
    /// of its card's edge.
    ///
    /// Pink motion and cherry failure are the two a diff crosses, so they are held apart by
    /// everything but hue as well: the pink is lighter and cooler, the cherry deeper and leaning
    /// to coral, and by day the pink goes toward fuchsia while the cherry stays red.
    public static let cloudNine = AppTheme(
        id: "cloudnine", name: "Cloud Nine",
        blurb: Localized.text("A glitter night above the clouds, and candy floss under a rainbow by day"),
        dark: Palette(
            name: "cloudnine", isDark: true,
            canvas: "#1c1020", canvasRaised: "#27172b", rule: "#3d2442",
            text: "#fde9f3", textDim: "#b896ad",
            accent: "#ff7cc2", accentDim: "#e45aa4",
            warn: "#ffcd5e", danger: "#ff5a4e",
            info: "#74e6c3", special: "#c7a2ff",
            codeBg: "#160c19", subagentBg: "#231530", findHit: "#5c2a52",
            ansi: [
                "#2c1b30", "#ff5a4e", "#74e6c3", "#ffcd5e",
                "#8ec5ff", "#ff7cc2", "#8fe9ef", "#ecd6e3",
                "#6e5470", "#ff8a80", "#a3f2da", "#ffe08f",
                "#b5d9ff", "#ffa6d6", "#b8f4f6", "#fff5fa",
            ],
            scenery: .glitterNight),
        light: Palette(
            name: "cloudnine-floss", isDark: false,
            canvas: "#fdeff5", canvasRaised: "#f8e2ec", rule: "#efcfdd",
            text: "#3a1f33", textDim: "#86607a",
            accent: "#b5157e", accentDim: "#99256b",
            warn: "#8a5600", danger: "#c42b2b",
            info: "#0b6d5a", special: "#6f3fc0",
            codeBg: "#f9e6ef", subagentBg: "#f6e5f2", findHit: "#f6c9de",
            ansi: [
                "#efcfdd", "#c42b2b", "#0b6d5a", "#8a5600",
                "#2d6fc4", "#b5157e", "#127a8a", "#86607a",
                "#b89aad", "#dc3f3f", "#14907a", "#a8700f",
                "#3f86de", "#d4389a", "#1a93a5", "#3a1f33",
            ],
            scenery: .candyFloss))
}

extension Scenery {
    /// A rose-dark night: dust, ordinary stars, sparkles with a little light of their own and a
    /// rare heart in blush, under a rose wash from the moon's side and a violet one from the
    /// other; a young moon on the horizon with a sparkle at its shoulder; two banks of cloud at
    /// the foot, lit at their rims. The blades are gel pens, lit, and what the agent delegated
    /// comes wrapped.
    public static let glitterNight = Scenery(
        field: StarField(
            layers: [
                StarField.Layer(
                    tile: 401, count: 44, radius: 0.4...0.65, alpha: 0.1...0.26, halo: 0,
                    seed: 0xC10D),
                StarField.Layer(
                    tile: 557, count: 26, radius: 0.55...0.95, alpha: 0.22...0.5, halo: 0,
                    seed: 0x9A11),
                StarField.Layer(
                    tile: 683, count: 17, radius: 2.4...4.5, alpha: 0.42...0.72, halo: 0.3,
                    seed: 0x5BA2, glint: .sparkle),
                StarField.Layer(
                    tile: 863, count: 8, radius: 2.6...3.8, alpha: 0.28...0.48, halo: 0,
                    seed: 0x4EA7, glint: .heart, tints: ["#ffc9e3", "#ffd9ec", "#f2d4ff"]),
            ],
            tints: ["#fff4fa", "#fff4fa", "#fff4fa", "#fff4fa", "#fff0d1", "#eadcff"]),
        washes: [
            SkyWash(x: 0.86, y: 0.04, reach: 0.6, color: "#d6408f", alpha: 0.11),
            SkyWash(x: 0.1, y: 0.98, reach: 0.55, color: "#7b3fd0", alpha: 0.09),
        ],
        horizon: [
            HorizonBody(
                .crescent(face: "#fff3e3", glow: "#ffb3d9", lit: 0.42), x: 92, rise: 12,
                radius: 8.5, alpha: 0.96),
            HorizonBody(
                .glint(.sparkle, face: "#fff8fc", glow: "#ffd1ea"), x: 121, rise: 18,
                radius: 4.4, alpha: 0.92),
            HorizonBody(
                .glint(.sparkle, face: "#fff8fc", glow: "#ffd1ea"), x: 112, rise: 5,
                radius: 2.4, alpha: 0.72),
        ],
        ground: [
            .clouds(
                CloudBank(
                    tile: 739, billows: 13, radius: 40...78, base: 170, seed: 0xC1A0,
                    color: "#d9b8ff", alpha: 0.05, crest: "#9a76c4")),
            .clouds(
                CloudBank(
                    tile: 1019, billows: 14, radius: 52...98, base: 96, seed: 0xC1A1,
                    color: "#ffb8dc", alpha: 0.075, crest: "#c486b0")),
        ],
        bladeGlow: 8, projection: Projection(.polkaDots, share: 0.07), castShadow: 0)

    /// Candy floss at noon: a bright light from the leading corner, a pink haze from the other
    /// and a breath of blue at the foot; a pastel rainbow on the horizon with a small heart
    /// floating at its end; two banks of floss at the foot, lilac behind and pink in front,
    /// lit white along their tops. The blades are ink, and the wrapping is still dotted.
    public static let candyFloss = Scenery(
        washes: [
            SkyWash(x: 0.12, y: 0, reach: 0.65, color: "#fffafc", alpha: 0.6),
            SkyWash(x: 0.85, y: 0.1, reach: 0.8, color: "#ffc2df", alpha: 0.1),
            SkyWash(x: 0.5, y: 1, reach: 0.9, color: "#c9d8ff", alpha: 0.08),
        ],
        horizon: [
            HorizonBody(
                .bow(
                    bands: ["#ffb8c9", "#ffd2b0", "#fff0b3", "#c9f0d2", "#c6e2ff", "#dccbff"],
                    band: 3.2),
                x: 100, rise: -6, radius: 30, alpha: 0.92),
            HorizonBody(
                .glint(.heart, face: "#ffa6cf", glow: "#ffd6e8"), x: 141, rise: 15, radius: 4.6,
                alpha: 0.9),
        ],
        ground: [
            .clouds(
                CloudBank(
                    tile: 811, billows: 12, radius: 42...82, base: 176, seed: 0xF105,
                    color: "#b9a2ff", alpha: 0.07, crest: "#ffffff")),
            .clouds(
                CloudBank(
                    tile: 1093, billows: 14, radius: 54...100, base: 100, seed: 0xF106,
                    color: "#ff8cc6", alpha: 0.09, crest: "#ffffff")),
        ],
        bladeGlow: 0, projection: Projection(.polkaDots, share: 0.06), castShadow: 0)
}
