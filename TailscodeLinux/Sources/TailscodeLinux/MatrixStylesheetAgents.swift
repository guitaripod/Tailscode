import CAdw
import Foundation
import TailscodeCore

extension MatrixStylesheet {
    /// The Colosseum and the card in the sidebar that leads to it. The world is dark at every hour, so
    /// what floats over it wears the theme's dark palette whatever the desk is set to; only the card
    /// stands in the desk's own light.
    func agentsRules() -> String {
        let dark = MatrixStylesheet(palette: MatrixTheme.palette(for: Preferences.themeID, dark: true), density: Preferences.chatDensity)
        return agentsEntryRules() + "\n" + dark.colosseumRules()
    }

    /// The world draws its own buttons, so the ones GTK lays over them draw nothing but the ring of a
    /// keyboard, and its window is clear until the world fills it: the globe grows over the desk.
    private func colosseumRules() -> String {
        """
        window.colosseum-window {
            background: none;
            box-shadow: none;
            border-radius: 0;
            outline: none;
        }
        window.colosseum-window.is-open { background-color: black; }
        button.colosseum-control {
            background: none;
            border: none;
            box-shadow: none;
            padding: 0;
            min-width: 0;
            min-height: 0;
            border-radius: 12px;
        }
        button.colosseum-control:focus-visible { outline: 2px solid \(accent); outline-offset: -2px; }
        @keyframes colosseum-home {
            0% { transform: scale(0.72); }
            45% { transform: scale(1.14); }
            100% { transform: scale(1); }
        }
        .colosseum-home { animation: colosseum-home 340ms ease-out 1; }
        .colosseum popover > contents, .colosseum popover > arrow {
            background-color: \(canvasRaised);
            border-color: alpha(\(text), 0.18);
            color: \(text);
        }
        .colosseum popover label { color: \(text); }
        .colosseum popover button:hover { background-color: alpha(\(text), 0.1); }
        \(closerLookRules())
        """
    }

    /// The closer look at one agent: a panel over a corner of the world.
    private func closerLookRules() -> String {
        """
        .colosseum-look {
            background-color: shade(\(canvas), 0.88);
            color: \(text);
            border: 1px solid alpha(\(text), 0.18);
            border-radius: 18px;
            box-shadow: 0 12px 32px alpha(black, 0.45);
        }
        .colosseum-look scrolledwindow, .colosseum-look viewport { background: none; }
        .colosseum-look entry {
            background: alpha(\(text), 0.07);
            color: \(text);
            border: 1px solid alpha(\(text), 0.2);
            box-shadow: none;
        }
        .colosseum-look button {
            \(t(.control)) padding: 6px 16px; border-radius: 10px; min-height: 0;
            color: \(text);
            background: alpha(\(text), 0.08);
            border: 1px solid alpha(\(text), 0.2);
            box-shadow: none;
        }
        .colosseum-look button:hover { background: alpha(\(text), 0.16); }
        .colosseum-look button.suggested-action { background: alpha(\(accent), 0.28); border-color: alpha(\(accent), 0.7); }
        .colosseum-look button.suggested-action:hover { background: alpha(\(accent), 0.42); }
        .colosseum-look button.agents-stop label { color: \(danger); }
        .colosseum-look button.agents-close {
            min-width: 26px; min-height: 26px; padding: 0; background: none; border: none; border-radius: 999px;
        }
        .colosseum-look button.agents-close:hover { background: alpha(\(text), 0.12); }
        .colosseum-look .agents-peek-title { \(t(.cardTitle)) }
        .colosseum-look .agents-peek-section { \(t(.sectionLabel)) color: \(textDim); }
        .colosseum-look .agents-doing { \(t(.headline)) }
        .colosseum-look .agents-told-title { \(t(.rowTitle)) font-weight: 600; }
        .colosseum-look .agents-told, .colosseum-look .agents-plan-current, .colosseum-look .agents-step,
        .colosseum-look .agents-child-words { \(t(.rowDetail)) }
        .colosseum-look .agents-said { \(t(.rowDetail)) color: \(textDim); border-left: 3px solid \(rule); padding-left: 10px; }
        .colosseum-look .agents-note { \(t(.rowDetail)) color: \(textDim); }
        .colosseum-look .agents-error { \(t(.rowDetail)) color: \(danger); }
        .colosseum-look .agents-meta, .colosseum-look .agents-meter-caption { \(t(.rowMeta)) color: \(textDim); }
        .colosseum-look .agents-elapsed { \(t(.rowStamp)) color: \(textDim); }
        .colosseum-look .agents-added { \(t(.rowStamp)) color: \(accent); font-weight: 700; }
        .colosseum-look .agents-removed { \(t(.rowStamp)) color: \(danger); font-weight: 700; }
        .colosseum-look .agents-mono { \(t(.toolOutput)) }
        .colosseum-look .agents-glyph { \(t(.rowTitle)) }
        .colosseum-look .glyph-running { color: \(accent); }
        .colosseum-look .glyph-needs { color: \(warn); }
        .colosseum-look .glyph-error { color: \(danger); }
        .colosseum-look .glyph-pending { color: \(textDim); }
        .colosseum-look .agents-object {
            \(t(.toolOutput))
            background-color: alpha(black, 0.28);
            border: 1px solid alpha(\(text), 0.14);
            border-radius: 8px;
            padding: 8px 10px;
        }
        .colosseum-look .agents-chip {
            \(t(.rowMeta))
            border: 1px solid \(rule);
            border-radius: 999px;
            padding: 2px 10px;
            background-color: alpha(\(text), 0.05);
        }
        .colosseum-look .agents-card {
            padding: 14px 16px;
            border-radius: 12px;
            border: 1px solid alpha(\(warn), 0.55);
            background-color: alpha(\(warn), 0.07);
        }
        .colosseum-look .agents-lead { \(t(.cardTitle)) color: \(warn); }
        .colosseum-look .agents-away { opacity: 0.55; }
        .colosseum-look .agents-child { padding: 2px 0; }
        .colosseum-look progressbar.agents-todos trough { min-height: 4px; background-color: alpha(\(text), 0.15); border-radius: 2px; }
        .colosseum-look progressbar.agents-todos progress { min-height: 4px; background-color: \(accent); border-radius: 2px; }
        .colosseum-look .agents-meter { padding: 10px 12px; border-radius: 10px; background-color: alpha(\(text), 0.05); }
        .colosseum-look .agents-meter-value { \(t(.cardTitle)) }
        """
    }
}

extension MatrixStylesheet {
    /// The sidebar's Agents card and the "2 agents" chip of a working row. The card is a rounded
    /// surface with a soft gradient and a one pixel edge in the mood's own tone; under the pointer
    /// it lifts a little, pressed it dips, ringed for the keyboard. The amber light that breathes
    /// along a waiting card's edge is painted over it, inside the same rounded rectangle.
    func agentsEntryRules() -> String {
        return """
        .agents-entry-frame { border-radius: 12px; }
        button.agents-entry {
            padding: 8px 10px;
            min-height: 0;
            border-radius: 12px;
            border: 1px solid \(rule);
            box-shadow: 0 1px 0 alpha(\(text), 0.05);
            background-color: transparent;
            background-image: linear-gradient(180deg, alpha(\(text), 0.06), alpha(\(text), 0.015));
            transition: transform 140ms ease-out, box-shadow 160ms ease-out, border-color 200ms ease-out;
        }
        button.agents-entry:hover {
            transform: translateY(-1px);
            border-color: alpha(\(text), 0.4);
            box-shadow: 0 5px 12px alpha(\(text), 0.14);
        }
        button.agents-entry:active { transform: translateY(1px) scale(0.99); box-shadow: none; }
        button.agents-entry.agents-entry-working {
            border-color: alpha(\(accent), 0.45);
            background-image: linear-gradient(180deg, alpha(\(accent), 0.18), alpha(\(accent), 0.05));
        }
        button.agents-entry.agents-entry-working:hover {
            border-color: alpha(\(accent), 0.85);
            box-shadow: 0 5px 14px alpha(\(accent), 0.28);
        }
        button.agents-entry.agents-entry-needs {
            border-color: alpha(\(warn), 0.65);
            background-image: linear-gradient(180deg, alpha(\(warn), 0.22), alpha(\(warn), 0.06));
        }
        button.agents-entry.agents-entry-needs:hover {
            border-color: alpha(\(warn), 0.95);
            box-shadow: 0 5px 14px alpha(\(warn), 0.32);
        }
        button.agents-entry:focus-visible { outline: 2px solid \(accent); outline-offset: 2px; }
        .agents-entry-title { \(t(.rowTitle)) color: \(text); font-weight: 700; }
        .agents-entry-sentence { \(t(.toolDetail)) color: \(textDim); }
        .agents-entry-working .agents-entry-sentence { color: \(text); opacity: 0.8; }
        .agents-entry-needs .agents-entry-sentence { color: \(warn); font-weight: 600; }
        button.row-agents {
            padding: 0 7px;
            min-height: 0;
            min-width: 0;
            border-radius: 999px;
            border: 1px solid alpha(\(accent), 0.5);
            background-image: none;
            background-color: alpha(\(accent), 0.1);
            box-shadow: none;
        }
        button.row-agents:hover { background-color: alpha(\(accent), 0.24); border-color: \(accent); }
        button.row-agents:active { background-color: alpha(\(accent), 0.34); }
        .row-agents-label { \(t(.rowMeta)) color: \(accent); font-weight: 600; }
        """
    }
}
