import Foundation

/// An effort's heat, and the class the stylesheet keeps it under.
extension ModelTint {
    public static func effortHex(_ effort: String, in palette: Palette) -> String? {
        effortHex(effort, onCanvas: palette.canvas)
    }

    public static func effortHex(_ effort: String, onCanvas canvas: String) -> String? {
        authoredEffortHex(effort).map { published($0, on: canvas) }
    }

    /// The effort's heat, authored once for every desk: minimal and low are the same cold slate —
    /// both mean "quickly" — and the scale ends at vermilion because max is the hottest a *level*
    /// goes. Ultracode is not on the scale; it has ``rainbow(letters:onCanvas:)``. An effort word
    /// nobody authored a heat for answers nil and keeps the quiet register. The colour follows the
    /// word's tier (`EffortVocabulary`), so a local model's think wears medium's teal and its
    /// nothink the slate under low.
    public static func authoredEffortHex(_ effort: String) -> String? {
        guard let tier = ModelDial.rank(effort) else { return nil }
        switch tier {
        case ...1: return "#8494a6"
        case 2: return "#3aa8a0"
        case 3: return "#d9a13c"
        case 4: return "#ee8434"
        default: return "#f25c3f"
        }
    }

    public static func effortClass(_ effort: String) -> String? {
        if ModelDial.isPower(effort) { return "effort-ultracode" }
        guard let tier = ModelDial.rank(effort) else { return nil }
        return "effort-" + effortTiers[max(0, min(effortTiers.count - 1, tier - 1))]
    }

    /// The tiers the stylesheet authors classes for, keyed by their canonical names — every word
    /// folds into its tier's class, the floor under low into low's, because they share its slate
    /// and a class per synonym is noise.
    public static let effortTiers = ["low", "medium", "high", "xhigh", "max"]
}
