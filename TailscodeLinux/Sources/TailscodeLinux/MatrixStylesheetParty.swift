import CAdw
import Foundation
import TailscodeCore

extension MatrixStylesheet {
    /// The party: a field, the bar for what runs now, six cards and the rows under them, on a raised
    /// popover, and the panel a card opens. The house's hue reaches the ring, the glow and the
    /// in-use word through the same identity classes the pill's dot wears, so a model is one colour
    /// wherever it is drawn. A hover lands on the frame the pointer arrives and only fades on the
    /// way out: CSS takes a transition from the state being entered, so each `:hover` rule says
    /// `transition: none`.
    func partyRules() -> String {
        let tinted = MatrixTheme.modelIdentityPairs(for: palette).map { pair in
            """
            .party-card-use.\(pair.cls) {
                border-color: \(pair.hex);
                box-shadow: inset 0 0 0 1px \(pair.hex), 0 0 18px alpha(\(pair.hex), 0.38);
            }
            .party-note-word.\(pair.cls) { color: \(pair.hex); }
            """
        }.joined(separator: "\n")
        let heated = ModelTint.effortTiers.compactMap { tier -> String? in
            guard let hex = ModelTint.effortHex(tier, in: palette) else { return nil }
            return """
                button.party-rung-on.effort-\(tier) { background-color: alpha(\(hex), 0.18); }
                button.party-rung-on.effort-\(tier) .party-rung-word { color: \(hex); }
                button.party-menu-chip-on.effort-\(tier) { border-color: alpha(\(hex), 0.6); }
                button.party-menu-chip-on.effort-\(tier) .party-menu-chip-word { color: \(hex); }
                """
        }.joined(separator: "\n")
        return """
        .party-pop contents { padding: 0; border-radius: 18px; }
        entry.party-search {
            min-height: 36px;
            padding: 0 12px;
            border-radius: 11px;
            border: 1px solid \(rule);
            background-color: alpha(\(text), 0.05);
            box-shadow: none;
            color: \(text);
            font-size: 14px;
        }
        entry.party-search:focus-within { border-color: \(accent); background-color: alpha(\(text), 0.07); }
        .party-banner {
            padding: 7px 8px 7px 12px;
            border-radius: 10px;
            background-color: alpha(\(accent), 0.14);
            border: 1px solid alpha(\(accent), 0.45);
        }
        .party-banner-word { font-size: 13px; font-weight: 600; color: \(text); }
        button.party-banner-cancel {
            min-height: 0;
            padding: 3px 10px;
            border-radius: 7px;
            border: 1px solid \(rule);
            background-color: alpha(\(text), 0.06);
            background-image: none;
            box-shadow: none;
        }
        .party-banner-cancel-word { font-size: 12px; font-weight: 600; color: \(text); }
        .party-now {
            padding: 8px 8px 8px 12px;
            border-radius: 12px;
            background-color: alpha(\(text), 0.05);
            border: 1px solid \(rule);
        }
        .party-now-head, .party-section, .party-menu-head {
            font-size: 10px;
            font-weight: 700;
            letter-spacing: 0.09em;
            color: \(textDim);
        }
        .party-now-title { font-size: 14px; font-weight: 600; color: \(text); }
        .party-news {
            padding: 8px 6px 6px 8px;
            border-radius: 12px;
            background-image: linear-gradient(100deg, alpha(\(accent), 0.13), alpha(\(accent), 0.04));
            border: 1px solid alpha(\(accent), 0.38);
        }
        .party-news-spark { font-size: 11px; color: \(accent); }
        .party-news-row { padding: 5px 0 5px 4px; border-radius: 9px; }
        .party-news-row + .party-news-row { border-top: 1px solid alpha(\(text), 0.08); }
        .party-news-title { font-size: 13px; font-weight: 600; color: \(text); }
        .party-news-detail { font-size: 11px; color: \(textDim); }
        .party-news-gone .party-news-title { color: alpha(\(text), 0.75); }
        .party-news-gone .party-news-detail { color: \(danger); }
        button.party-news-go, button.party-news-quiet {
            min-height: 0;
            padding: 4px 11px;
            border-radius: 8px;
            background-image: none;
            box-shadow: none;
        }
        button.party-news-go { background-color: \(accent); border: 1px solid \(accent); }
        button.party-news-go:hover { background-color: alpha(\(accent), 0.85); }
        .party-news-go-word { font-size: 12px; font-weight: 700; color: \(palette.onAccent); }
        .model-new {
            font-size: 9.5px;
            font-weight: 800;
            letter-spacing: 0.08em;
            color: \(palette.onAccent);
            background-color: \(accent);
            border-radius: 5px;
            padding: 1px 5px;
        }
        .model-pulse {
            font-size: 9.5px;
            font-weight: 800;
            letter-spacing: 0.04em;
            color: \(palette.info);
            background-color: alpha(\(palette.info), 0.14);
            border-radius: 5px;
            padding: 1px 5px;
        }
        .intel-card {
            padding: 10px 11px;
            border-radius: 10px;
            background-color: alpha(\(palette.info), 0.07);
            border: 1px solid alpha(\(palette.info), 0.18);
        }
        .intel-heading { font-size: 11.5px; font-weight: 600; color: \(textDim); }
        .intel-label { font-size: 11px; color: \(textDim); }
        .intel-value { font-size: 12px; font-weight: 700; font-feature-settings: "tnum"; }
        .intel-theirs { font-size: 11px; color: \(textDim); font-feature-settings: "tnum"; }
        .intel-better { color: \(accent); }
        .intel-worse { color: \(palette.warn); }
        .intel-plain { color: \(text); }
        .intel-bar { min-height: 3px; border-radius: 2px; }
        .intel-bar.intel-better { background-color: alpha(\(accent), 0.85); }
        .intel-bar.intel-worse { background-color: alpha(\(palette.warn), 0.85); }
        .intel-bar.intel-plain { background-color: alpha(\(text), 0.6); }
        .intel-bar-theirs { background-color: alpha(\(textDim), 0.45); }
        .intel-tags { font-size: 11px; color: \(textDim); }
        .intel-tags.intel-retires { color: \(palette.warn); }
        .intel-source { font-size: 10.5px; color: alpha(\(textDim), 0.8); }
        button.intel-week { min-height: 0; padding: 1px 7px; border-radius: 6px; }
        .model-week-word { font-weight: 600; color: \(palette.info); }
        .intel-week-word { font-size: 11px; font-weight: 600; color: \(palette.info); }
        button.intel-board-row { min-height: 0; padding: 0; border-radius: 8px; }
        .intel-figure { font-size: 12px; font-weight: 700; color: \(textDim); font-feature-settings: "tnum"; }
        .intel-figure.intel-better { color: \(accent); }
        .intel-elsewhere { color: \(textDim); }
        .model-room-title { font-size: 15px; font-weight: 700; color: \(text); }
        .model-room-bar entry.model-search { min-height: 30px; border-radius: 9px; }
        .week-rail { border-left: 1px solid \(rule); background-color: alpha(\(text), 0.018); }
        .week-heading { font-size: 11px; font-weight: 800; letter-spacing: 0.1em; color: \(textDim); }
        .week-spot {
            padding: 14px;
            border-radius: 14px;
            background-image: linear-gradient(155deg, alpha(\(accent), 0.17), alpha(\(accent), 0.035));
            border: 1px solid alpha(\(accent), 0.30);
        }
        button.week-spot-open { padding: 0; min-height: 0; background: none; border-radius: 10px; box-shadow: none; }
        button.week-spot-open:hover .week-spot-title { color: \(accent); }
        .week-spot-mark { padding: 8px; border-radius: 11px; background-color: alpha(\(text), 0.07); }
        .week-kicker { font-size: 10px; font-weight: 800; letter-spacing: 0.12em; color: \(accent); }
        .week-spot-title { font-size: 19px; font-weight: 700; color: \(text); }
        .week-spot-reason { font-size: 12px; color: \(textDim); }
        button.week-take {
            background-image: none;
            background-color: \(accent);
            color: \(palette.onAccent);
            font-weight: 700;
            border: none;
            border-radius: 8px;
            box-shadow: none;
            padding: 4px 14px;
            min-height: 0;
        }
        button.week-take:hover { background-color: alpha(\(accent), 0.86); }
        button.week-take:focus-visible { outline: 2px solid alpha(\(accent), 0.55); outline-offset: 2px; }
        button.week-skip { color: \(textDim); padding: 4px 10px; min-height: 0; border-radius: 8px; }
        .intel-orders > button { min-height: 0; padding: 3px 8px; font-size: 12px; }
        .dial-news { font-size: 10px; color: \(accent); margin-left: -3px; margin-top: -3px; text-shadow: 0 0 5px alpha(\(accent), 0.85); }
        button.party-news-quiet { background-color: alpha(\(text), 0.06); border: 1px solid \(rule); }
        button.party-news-quiet:hover { background-color: alpha(\(text), 0.11); }
        .party-news-quiet-word { font-size: 12px; font-weight: 600; color: \(text); }
        button.party-news-close { min-height: 24px; min-width: 24px; padding: 0; border-radius: 7px; color: \(textDim); }
        .party-ladder {
            padding: 2px;
            border-radius: 9px;
            background-color: alpha(#000000, 0.22);
        }
        button.party-rung {
            min-height: 0;
            min-width: 0;
            padding: 4px 9px;
            border-radius: 7px;
            border: none;
            background: none;
            box-shadow: none;
        }
        button.party-rung:hover { background-color: alpha(\(text), 0.1); }
        button.party-rung:focus-visible { outline: 2px solid \(accent); outline-offset: -1px; }
        .party-rung-word { font-size: 12px; font-weight: 500; color: \(textDim); }
        button.party-rung-on { background-color: alpha(\(text), 0.14); }
        button.party-rung-on .party-rung-word { font-weight: 700; color: \(text); }
        .party-cell { padding: 0; }
        .party-card {
            padding: 10px 10px 9px 10px;
            min-height: 0;
            min-width: 0;
            border-radius: 14px;
            border: 1px solid \(rule);
            background-color: alpha(\(text), 0.04);
            background-image: none;
            box-shadow: none;
            outline: none;
            transition: border-color 120ms ease-out, background-color 120ms ease-out;
        }
        button.party-card:hover {
            border-color: alpha(\(text), 0.32);
            background-color: alpha(\(text), 0.07);
            transition: none;
        }
        button.party-card:focus-visible { outline: 2px solid \(accent); outline-offset: 1px; }
        button.party-card-hollow {
            border: 1.5px dashed alpha(\(text), 0.26);
            background-color: transparent;
        }
        button.party-card-hollow:hover { border-color: alpha(\(text), 0.55); transition: none; }
        button.party-card-asking { border-color: alpha(\(accent), 0.7); }
        button.party-card-asking:hover { background-color: alpha(\(accent), 0.16); transition: none; }
        .party-plus {
            min-width: 26px;
            min-height: 26px;
            border-radius: 999px;
            border: 1.5px solid alpha(\(text), 0.45);
            color: alpha(\(text), 0.75);
            font-size: 17px;
            font-weight: 300;
        }
        .party-hollow-word { font-size: 12px; font-weight: 500; color: \(textDim); }
        .party-title { font-size: 14px; font-weight: 600; color: \(text); }
        .party-place { font-size: 11px; font-weight: 400; color: \(textDim); }
        .party-card-there .party-place { color: alpha(\(text), 0.72); }
        .party-level { font-size: 11px; font-weight: 600; color: \(textDim); }
        .party-note-word { font-size: 10.5px; font-weight: 700; letter-spacing: 0.04em; }
        .party-note-warn { color: \(danger); }
        .party-key {
            font-family: monospace;
            font-size: 10px;
            font-weight: 600;
            color: \(textDim);
            padding: 0 5px;
            border-radius: 5px;
            border: 1px solid alpha(\(text), 0.2);
            background-color: alpha(\(text), 0.05);
        }
        button.party-more {
            min-width: 22px;
            min-height: 18px;
            padding: 0;
            border-radius: 6px;
            border: 1px solid alpha(\(text), 0.3);
            background-color: \(canvasRaised);
            background-image: none;
            box-shadow: none;
            color: \(text);
            opacity: 0;
            transition: opacity 90ms ease-out;
        }
        .party-cell:hover button.party-more, button.party-more:hover { opacity: 1; transition: none; }
        .party-more-glyph { font-size: 13px; font-weight: 700; }
        .party-card-away { opacity: 0.5; }
        .party-card-lifted {
            border-color: alpha(\(text), 0.55);
            background-color: \(canvasRaised);
            box-shadow: 0 12px 28px alpha(#000000, 0.55);
        }
        .party-card-drop { border-color: \(accent); background-color: alpha(\(accent), 0.14); }
        button.party-row {
            min-height: 0;
            padding: 6px 9px;
            border-radius: 9px;
            border: 1px solid transparent;
            background: none;
            box-shadow: none;
        }
        button.party-row:hover { background-color: alpha(\(text), 0.07); }
        button.party-row:focus-visible { outline: 2px solid \(accent); outline-offset: -1px; }
        button.party-row-on { background-color: alpha(\(accent), 0.16); border-color: alpha(\(accent), 0.5); }
        button.party-row-on:hover { background-color: alpha(\(accent), 0.2); }
        .party-row-title { font-size: 13px; font-weight: 600; color: \(text); }
        .party-row-running .party-row-title { color: \(accent); }
        .party-row-more { font-size: 10.5px; font-weight: 500; color: \(textDim); }
        .party-empty { font-size: 13px; color: \(textDim); }
        .party-hint { font-size: 11.5px; color: \(textDim); }
        .party-hint.party-note { font-weight: 600; color: \(accent); }
        button.party-all { padding: 3px 8px; min-height: 0; }
        .party-all-word { font-size: 12px; font-weight: 600; color: \(accent); }
        .party-head { font-size: 15px; font-weight: 700; color: \(text); }
        .party-menu contents { padding: 0; border-radius: 14px; }
        entry.party-menu-name {
            min-height: 32px;
            padding: 0 10px;
            border-radius: 9px;
            border: 1px solid \(rule);
            background-color: alpha(\(text), 0.05);
            box-shadow: none;
            color: \(text);
            font-size: 14px;
            font-weight: 600;
        }
        entry.party-menu-name:focus-within { border-color: \(accent); }
        button.party-menu-verb, button.party-menu-chip {
            min-height: 0;
            min-width: 0;
            border-radius: 8px;
            border: 1px solid \(rule);
            background-color: alpha(\(text), 0.05);
            background-image: none;
            box-shadow: none;
        }
        button.party-menu-verb { padding: 6px 8px; }
        button.party-menu-chip { padding: 4px 9px; }
        button.party-menu-verb:hover, button.party-menu-chip:hover { background-color: alpha(\(text), 0.12); }
        button.party-menu-verb:focus-visible, button.party-menu-chip:focus-visible, button.party-menu-choice:focus-visible {
            outline: 2px solid \(accent);
            outline-offset: -1px;
        }
        button.party-menu-primary { background-color: alpha(\(accent), 0.2); border-color: alpha(\(accent), 0.6); }
        button.party-menu-primary:hover { background-color: alpha(\(accent), 0.3); }
        button.party-menu-danger:hover { background-color: alpha(\(danger), 0.25); border-color: \(danger); }
        .party-menu-verb-word { font-size: 12.5px; font-weight: 600; color: \(text); }
        .party-menu-chip-word { font-size: 12px; font-weight: 500; color: \(textDim); }
        button.party-menu-chip-on { background-color: alpha(\(text), 0.16); border-color: alpha(\(text), 0.4); }
        button.party-menu-chip-on .party-menu-chip-word { font-weight: 700; color: \(text); }
        .party-menu flowboxchild { padding: 0; }
        \(heated)
        button.party-menu-choice {
            min-height: 0;
            padding: 6px 8px;
            border-radius: 8px;
            border: 1px solid transparent;
            background: none;
            box-shadow: none;
        }
        button.party-menu-choice:hover { background-color: alpha(\(text), 0.08); }
        button.party-menu-choice-on { background-color: alpha(\(accent), 0.12); border-color: alpha(\(accent), 0.4); }
        .party-menu-radio { font-size: 13px; color: \(textDim); }
        button.party-menu-choice-on .party-menu-radio { color: \(accent); }
        .party-menu-choice-word { font-size: 12.5px; font-weight: 600; color: \(text); }
        .party-menu-choice-detail { font-size: 11px; font-weight: 400; color: \(textDim); }
        .party-menu-mark {
            font-size: 10px;
            font-weight: 700;
            color: \(accent);
            padding: 0 6px;
            border-radius: 999px;
            border: 1px solid alpha(\(accent), 0.5);
        }
        button.party-menu-choice-away .party-menu-choice-word { color: \(textDim); }
        .model-inspector {
            border-left: 1px solid \(rule);
            background-color: alpha(\(text), 0.025);
        }
        .model-inspector flowboxchild { padding: 0; }
        .inspector-title { font-size: 17px; font-weight: 700; color: \(text); }
        .inspector-id { font-family: monospace; font-size: 11px; font-weight: 400; color: \(textDim); }
        button.inspector-id-button { min-height: 0; padding: 1px 4px; margin-left: -4px; border-radius: 5px; }
        button.inspector-id-button:hover { background-color: alpha(\(text), 0.08); }
        .inspector-facts {
            padding: 9px 4px;
            border-radius: 10px;
            border: 1px solid \(rule);
            background-color: alpha(\(text), 0.04);
        }
        .inspector-fact-value { font-size: 15px; font-weight: 700; color: \(text); }
        .inspector-fact-label { font-size: 10px; color: \(textDim); }
        .inspector-note { font-size: 11.5px; color: \(textDim); }
        .inspector-consequence { font-size: 12.5px; font-weight: 600; color: \(text); }
        .inspector-warn { font-size: 11.5px; color: \(danger); }
        .inspector-empty { font-size: 13px; color: \(textDim); }
        \(tinted)
        """
    }
}
