import CAdw
import Foundation
import TailscodeCore

extension MatrixStylesheet {
    /// What Settings draws that nothing else does: the theme cards and the type preview. The
    /// preview's samples are set from the same roles the window sets its own text from, which is
    /// the whole point of having one — a sample that drifted from the real thing would be a
    /// promise the slider could not keep.
    func settingsRules() -> String {
        let shell = String(format: "%.3f", Preferences.terminalScale)
        return """
        button.theme-swatch {
            padding: 6px 6px 8px 6px;
            border-radius: 14px;
            border: 2px solid transparent;
            background-image: none;
            background-color: transparent;
            box-shadow: none;
        }
        button.theme-swatch:hover { background-color: alpha(\(text), 0.05); }
        button.theme-swatch-selected { border-color: \(accent); background-color: alpha(\(accent), 0.08); }
        .theme-swatch-name { \(t(.panelLabel)) }
        .theme-shelf { \(t(.panelLabel)) font-weight: 600; margin-top: 4px; }
        .theme-caption { font-size: 0.9em; color: \(textDim); }
        .type-preview {
            background-color: \(canvasRaised);
            border: 1px solid alpha(\(textDim), 0.22);
            border-radius: 12px;
            padding: 14px 16px;
        }
        .type-sample-chat { \(t(.rowTitleStrong)) }
        .type-sample-chat-detail { \(t(.rowDetail)) color: \(textDim); }
        .type-sample-prompt { \(t(.prompt)) }
        .type-sample-answer { \(t(.answer)) }
        .type-sample-tool { \(t(.toolName)) }
        .type-sample-code { \(t(.code)) }
        .type-sample-shell { font-family: monospace; font-size: \(shell)rem; color: \(textDim); }
        .type-value { font-feature-settings: "tnum"; min-width: 44px; }
        .ironwit-source { font-size: 0.85em; color: \(textDim); }
        \(yourModelRules())
        \(settingsShellRules())
        """
    }

    /// The head of the Your model page and the card that shows what a model does. The light that runs down the
    /// commands moves opacity alone.
    private func yourModelRules() -> String {
        let steps = YourModelShow.lines.map { ".your-model-show.reading .line-\($0.id) { animation-delay: \($0.id * 130)ms; }" }
        return """
        .your-model-hero, .your-model-show {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 16px;
            padding: 20px 22px;
        }
        .your-model-body { color: \(textDim); }
        .your-model-fact { \(t(.panelDetail)) color: \(text); }
        .your-model-glyph { color: \(accent); }
        .your-model-here { \(t(.panelFootnote)) color: \(accent); font-weight: 700; }
        .your-model-caption { \(t(.panelFootnote)) color: \(textDim); }
        .your-model-log { padding-bottom: 12px; border-bottom: 1px solid \(rule); }
        .your-model-line { font-family: monospace; font-size: 0.86em; color: \(textDim); opacity: 0.72; }
        .your-model-title { \(t(.panelTitle)) color: \(text); }
        .your-model-now { color: \(text); }
        .your-model-told { transition: opacity 220ms ease-out; }
        .your-model-show.reading .your-model-told { opacity: 0.18; }
        .your-model-show.reading .your-model-line { animation: your-model-read 1170ms ease-in-out infinite; }
        \(steps.joined(separator: "\n"))
        .your-model-breath { animation: your-model-breath 1800ms ease-in-out infinite; }
        @keyframes your-model-breath {
            0% { opacity: 1; }
            50% { opacity: 0.5; }
            100% { opacity: 1; }
        }
        @keyframes your-model-read {
            0% { opacity: 0.3; }
            22% { opacity: 1; }
            60% { opacity: 0.3; }
            100% { opacity: 0.3; }
        }
        """
    }

    /// A hue as the colour the palette gives it. Neutral is the theme's quiet ink, or its full ink
    /// where tiles are lit, since a blade drawn in a dim grey would read as one switched off.
    func settingsHex(_ hue: SettingsHue, lit: Bool = false) -> String {
        switch hue {
        case .neutral: return lit ? text : textDim
        case .accent: return accent
        case .info: return info
        case .special: return special
        case .danger: return danger
        case .warn: return warn
        }
    }

    /// The window around the pages: the sidebar and its tiles, the header that names the page,
    /// the mark in the page's hue beside each group's title, and the light a found row is lit by.
    private func settingsShellRules() -> String {
        let hues = SettingsHue.allCases
        let tiles = hues.map { ".settings-tile.\($0.cssClass) { background-color: \(settingsHex($0)); }" }
        let chosen = hues.map {
            ".settings-sidebar list.navigation-sidebar > row.\($0.cssClass):selected "
                + "{ background-color: alpha(\(settingsHex($0)), 0.16); }"
        }
        let marks = hues.map {
            ".settings-content preferencespage.\($0.cssClass) preferencesgroup > box > box.header label.heading, "
                + ".settings-content preferencesgroup.\($0.cssClass) > box > box.header label.heading "
                + "{ border-left-color: \(settingsHex($0)); }"
        }
        return """
        window.tailscode-settings, window.tailscode-updates { background-color: \(canvas); }
        .settings-sidebar { background-color: \(canvasRaised); }
        .settings-sidebar headerbar { background-color: transparent; border-bottom-color: transparent; }
        .settings-search { margin: 2px 12px 10px 12px; }
        .settings-sidebar list.navigation-sidebar { background-color: transparent; padding: 0 10px 12px 10px; }
        .settings-sidebar list.navigation-sidebar > row {
            border-radius: 10px;
            padding: 6px 10px 6px 7px;
            margin: 1px 0;
            min-height: 36px;
            transition: background-color 120ms ease-out, box-shadow 160ms ease-out;
        }
        .settings-sidebar list.navigation-sidebar > row:hover { background-color: alpha(\(text), 0.05); }
        .settings-sidebar-name { \(t(.rowTitle)) color: \(text); }
        .settings-tile {
            color: \(palette.onAccent);
            background-image: linear-gradient(to bottom, alpha(#ffffff, 0.22), alpha(#ffffff, 0) 72%);
            box-shadow: inset 0 0 0 1px alpha(#000000, 0.10), 0 1px 2px alpha(#000000, 0.24);
            transition: background-color 220ms ease-out, box-shadow 260ms ease-out, color 220ms ease-out;
        }
        .settings-tile-sidebar { min-width: 28px; min-height: 28px; border-radius: 8px; }
        .settings-tile-header { min-width: 24px; min-height: 24px; border-radius: 7px; }
        .settings-tile-result { min-width: 26px; min-height: 26px; border-radius: 7px; }
        .settings-tile-card { min-width: 34px; min-height: 34px; border-radius: 9px; }
        .settings-tile-hero { min-width: 56px; min-height: 56px; border-radius: 15px; }
        \(tiles.joined(separator: "\n"))
        \(chosen.joined(separator: "\n"))
        .settings-page-title { \(t(.panelTitle)) color: \(text); }
        .quota-unit-amount { color: \(text); font-size: 22px; font-weight: 700; font-feature-settings: "tnum"; }
        .settings-content preferencesgroup > box > box.header label.heading {
            padding-left: 9px;
            border-left: 3px solid \(textDim);
        }
        \(marks.joined(separator: "\n"))
        \(updatesRules())
        \(powerRules())
        .icon-stage { padding: 14px 18px; border-radius: 14px; background-color: \(canvasRaised); border: 1px solid \(rule); }
        .icon-cell { padding: 4px; border-radius: 12px; border: 2px solid transparent; background-image: none; }
        .icon-cell:hover { background-color: alpha(\(accent), 0.10); }
        .icon-cell-on { border-color: \(accent); background-color: alpha(\(accent), 0.14); }
        .icon-cell-name { color: \(textDim); font-size: 11px; }
        .icon-cell-on .icon-cell-name { color: \(text); }
        .avatar-stage { padding: 34px 18px 22px 18px; border-radius: 18px; border: 1px solid \(rule);
            background-image: radial-gradient(ellipse at 50% 100%, alpha(\(accent), 0.22), transparent 70%); background-color: \(canvasRaised); }
        .welcome-set-title { \(t(.panelTitle)) color: \(text); }
        button.welcome-set { padding: 18px 14px 12px 14px; font-weight: normal; border-radius: 14px; border: 2px solid \(rule); background-image: none; background-color: \(canvasRaised); }
        button.welcome-set:hover { background-color: alpha(\(accent), 0.08); }
        button.welcome-set-on { border-color: \(accent); }
        .welcome-set-name { \(t(.cardTitle)) color: \(text); }
        .welcome-set-line { \(t(.panelFootnote)) color: \(textDim); }
        .welcome-set-level { \(t(.panelFootnote)) font-weight: 700; }
        .welcome-set-check { color: \(textDim); font-size: 16px; }
        .welcome-set-on .welcome-set-check { color: \(accent); }
        .avatar-cell-worn { color: \(accent); font-size: 10px; }
        .avatar-check { color: \(accent); font-size: 17px; font-weight: 700; }
        .icon-cell-word { color: \(textDim); font-size: 24px; }
        .settings-content list.boxed-list > row.settings-found {
            background-color: alpha(\(accent), 0.22);
            box-shadow: inset 3px 0 0 \(accent);
        }
        .settings-content list.boxed-list > row.settings-fading {
            transition: background-color 900ms ease-out, box-shadow 900ms ease-out;
        }
        """
    }

    /// The Power page: its stage, a window in miniature on a band of its own over the controls, and
    /// the words and the share on an area's row.
    private func powerRules() -> String {
        """
        .power-stage { padding: 14px 18px 12px 18px; border-bottom: 1px solid \(rule); }
        .power-stage-card {
            background-color: \(canvas);
            border: 1px solid \(rule);
            border-radius: \(Int(PowerStage.corners))px;
        }
        .power-stage-list { background-color: \(canvasRaised); border-right: 1px solid \(rule); padding: 10px 8px; }
        .power-stage-row { background-color: alpha(\(accent), 0.13); border-radius: 9px; padding: 9px 10px; }
        .power-stage-other { padding: 9px 13px; opacity: 0.6; }
        .power-stage-mark { min-width: 20px; min-height: 20px; border-radius: 999px; background-color: alpha(\(text), 0.12); }
        .power-stage-bar { padding: 9px 14px; border-bottom: 1px solid \(rule); }
        .power-stage-words { background-color: alpha(\(text), 0.13); border-radius: 999px; }
        .power-stage-box { background-color: \(canvasRaised); padding: 7px 7px 7px 12px; }
        .power-stage-hint { color: \(textDim); \(t(.panelFootnote)) }
        .power-stage-level { color: \(textDim); \(t(.hint)) }
        .power-stage-name { \(t(.hint)) font-weight: 700; }
        .power-stage-send { min-height: 26px; padding: 0 14px; }
        .power-stage-pick { min-height: 28px; }
        .power-row-title { color: \(text); \(t(.rowTitle)) }
        .power-row-detail { color: \(textDim); \(t(.panelDetail)) }
        .power-share { color: \(textDim); \(t(.rowMeta)) font-feature-settings: "tnum"; }
        """
    }

    /// Software Updates, dressed as a page of Settings: a hero card holding the window's tile, and
    /// a card per machine ringed in the hue of where its software stands.
    private func updatesRules() -> String {
        let rings = SettingsHue.allCases.map {
            ".updates-card.\($0.cssClass) { border-color: alpha(\(settingsHex($0, lit: true)), 0.34); }"
        }
        return """
        .updates-hero {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 14px;
            padding: 16px 18px;
        }
        .updates-card { border-radius: 12px; padding: 14px 16px; }
        .updates-machine { \(t(.rowTitleStrong)) color: \(text); }
        .updates-where { \(t(.panelDetail)) color: \(textDim); }
        \(rings.joined(separator: "\n"))
        """
    }

    /// What Settings adds under a theme with scenery: the page stands in the same sky as the
    /// conversation (the sky rule names it beside the canvas), its cards float on it, and where
    /// the signals are blades every tile is a crystal that ignites on the page in front.
    func settingsSceneryRules(glow: Double) -> String {
        guard glow > 0 else { return "" }
        let near = SceneryCSS.points(glow * 0.6)
        let far = SceneryCSS.points(glow * 1.2)
        let hues = SettingsHue.allCases
        let crystals = hues.map { hue -> String in
            let hex = settingsHex(hue, lit: true)
            return """
            .settings-tile.\(hue.cssClass) {
                background-color: alpha(\(hex), 0.13);
                background-image: radial-gradient(circle at 50% 30%, alpha(\(hex), 0.34), alpha(\(hex), 0) 76%);
                color: \(SceneryCSS.core(of: hex));
                box-shadow: inset 0 0 0 1px alpha(\(hex), 0.78), 0 0 7px alpha(\(hex), 0.32);
            }
            .settings-sidebar list.navigation-sidebar > row:selected .settings-tile.\(hue.cssClass),
            .settings-content-header .settings-tile.\(hue.cssClass),
            .updates-hero .settings-tile.\(hue.cssClass) {
                background-color: \(hex);
                background-image: radial-gradient(circle at 50% 28%, alpha(#ffffff, 0.55), alpha(#ffffff, 0) 74%);
                color: \(palette.onAccent);
                box-shadow: inset 0 0 0 1px \(SceneryCSS.core(of: hex)),
                    0 0 \(near) alpha(\(hex), 0.95), 0 0 \(far) alpha(\(hex), 0.45);
            }
            .settings-sidebar list.navigation-sidebar > row.\(hue.cssClass):selected {
                background-color: alpha(\(hex), 0.09);
                box-shadow: inset 2px 0 0 \(SceneryCSS.core(of: hex)),
                    inset 10px 0 14px -8px alpha(\(hex), 0.70);
            }
            """
        }
        return """
        .settings-content-header { background-color: alpha(\(canvasRaised), 0.78); }
        .settings-sidebar { box-shadow: inset -1px 0 0 alpha(\(accent), 0.20); }
        .updates-hero, window.tailscode-updates .usage-card { background-color: alpha(\(canvasRaised), 0.90); }
        .settings-content list.boxed-list {
            background-color: alpha(\(canvasRaised), 0.90);
            box-shadow: 0 0 0 1px alpha(\(accent), 0.16), 0 10px 30px alpha(#000000, 0.45);
        }
        .settings-search:focus-within { box-shadow: 0 0 \(far) alpha(\(accent), 0.35); }
        window.tailscode-settings switch:checked {
            box-shadow: 0 0 \(near) alpha(\(accent), 0.85), 0 0 \(far) alpha(\(accent), 0.30);
        }
        \(crystals.joined(separator: "\n"))
        """
    }
}
