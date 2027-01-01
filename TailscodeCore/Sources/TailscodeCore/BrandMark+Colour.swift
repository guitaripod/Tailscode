import Foundation

/// The colour a character is drawn in.
extension BrandMark {
    /// The character's own colour where no family speaks for it, or nothing for one drawn in the
    /// page's ink (the kettle, the diver, the chest). The colours are the characters' and never a
    /// company's: a beacon's red, a bell's green bronze, ice for the igloo. They keep clear of the
    /// fire a character stands in the way the families' do (`ModelTint.authoredHex`).
    func ownHex(isDark: Bool) -> String? {
        if let chess { return chess.army.hex(isDark: isDark) }
        if let lantern { return lantern.paper.hex(isDark: isDark) }
        switch self {
        case .nova: return isDark ? "#74fefd" : "#4fd1e8"
        case .hunyuan: return "#ee6420"
        case .nvidia: return isDark ? "#e3e9f3" : "#a9b4c6"
        case .perplexity: return isDark ? "#e4d6ff" : "#b7a7d9"
        case .sakana: return "#ff5a2b"
        case .stepFun: return "#f2592f"
        case .upstage: return isDark ? "#fff0cf" : "#e6b566"
        case .baidu: return isDark ? "#b7f0fb" : "#6fb1d1"
        case .byteDance: return isDark ? "#fffbd6" : "#ffd84d"
        case .morph: return "#ff9db8"
        case .ling: return "#ff4534"
        case .fireworks: return "#8ff8cc"
        case .openRouter: return "#ff5d55"
        case .ohMyPi: return "#b06cff"
        case .kiro: return "#ff4fc3"
        case .cerebras: return isDark ? "#e6e6fb" : "#a3aec2"
        case .together: return isDark ? "#c8f4ff" : "#9edcf5"
        case .deepInfra: return "#ff6a3a"
        case .huggingFace: return "#ff4a36"
        case .cloudflare: return "#f25dea"
        case .vercel: return "#5ef2b0"
        case .bedrock: return isDark ? "#d0f8d8" : "#c9b08f"
        case .vertexAI: return isDark ? "#7ef25a" : "#8be36b"
        case .novita: return "#ff5440"
        case .appleIntelligence: return isDark ? "#ffe3c4" : "#e6b27c"
        default: return nil
        }
    }

    /// The colour the mark is drawn in on a canvas, held to the contrast every other fact on that
    /// canvas keeps, or nil where the mark wears the canvas's own ink.
    public func hex(onCanvas canvas: String, isDark: Bool) -> String? {
        if let family { return ModelTint.hex(family, onCanvas: canvas, isDark: isDark) }
        return ownHex(isDark: isDark).map { Contrast.adjusted($0, on: canvas, ratio: Contrast.readable) ?? $0 }
    }

    public func hex(in palette: Palette) -> String? {
        hex(onCanvas: palette.canvas, isDark: palette.isDark)
    }
}
