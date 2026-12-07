import Foundation
import TailscodeCore

extension MatrixStylesheet {
    /// The sidebar's calendar: round days tinted in four steps of the accent, counted against the
    /// person's own days, today ringed, the shown day inked in the text colour, and the list's own
    /// marks rolled up into a dot.
    func calendarRules() -> String {
        let alphas = palette.isDark ? [0.0, 0.16, 0.30, 0.48, 0.74] : [0.0, 0.22, 0.38, 0.58, 0.84]
        let steps = (1...4).map { level in
            ".cal-day.cal-l\(level), .cal-square.cal-l\(level), .cal-swatch.cal-l\(level) { background-color: alpha(\(accent), \(alphas[level])); }"
        }.joined(separator: "\n        ")
        return """
        .cal-arrangement > button { min-width: 0; min-height: 0; padding: 4px 6px; }
        .cal-arrangement > button:checked { color: \(accent); background-color: alpha(\(accent), 0.14); }
        .cal-panel { padding-bottom: 2px; border-bottom: 1px solid \(rule); }
        .cal-modes > button { \(t(.segment)) min-height: 0; padding: 2px 10px; }
        .cal-modes > button:checked { color: \(text); background-color: alpha(\(text), 0.12); }
        .cal-today-button { \(t(.segment)) min-height: 0; padding: 2px 10px; border-radius: 999px;
            color: \(accent); background-color: alpha(\(accent), 0.12); }
        .cal-today-button:disabled { color: alpha(\(textDim), 0.6); background-color: alpha(\(text), 0.06); }
        .cal-chevron { min-width: 0; min-height: 0; padding: 2px 6px; color: \(accent); }
        .cal-chevron:disabled { color: alpha(\(textDim), 0.45); }
        .cal-title-button > button { padding: 0 4px 0 0; min-height: 0; }
        .cal-title { \(t(.paneHeadline)) font-weight: 700; color: \(text); }
        .cal-title-year { \(t(.paneHeadline)) font-weight: 700; color: \(accent); }
        .cal-title-arrow { color: \(accent); -gtk-icon-size: 12px; }
        .cal-weekday { \(t(.badge)) color: \(textDim); }
        .cal-widen { \(t(.rowDetail)) color: \(accent); padding: 0 2px; min-height: 0; }
        .cal-widen:hover { text-decoration-line: underline; background: none; }
        .cal-day {
            min-width: 30px; min-height: 30px; padding: 0;
            border-radius: 999px; border: none; box-shadow: none;
            background-image: none; background-color: transparent;
            color: \(text);
        }
        .cal-number { \(t(.rowDetail)) font-feature-settings: "tnum"; }
        .cal-day:hover { box-shadow: inset 0 0 0 1px alpha(\(text), 0.30); }
        .cal-day.cal-l0 { background-color: alpha(\(text), 0.05); }
        \(steps)
        .cal-day.cal-future, .cal-day.cal-future:disabled { color: alpha(\(textDim), 0.55); background-color: transparent; }
        .cal-day.cal-deep { color: #ffffff; }
        .cal-day.cal-is-today { box-shadow: inset 0 0 0 2px \(accent); color: \(accent); }
        .cal-day.cal-is-today.cal-deep { color: #ffffff; }
        .cal-day.cal-chosen, .cal-day.cal-chosen:hover {
            background-color: \(text); color: \(canvas); box-shadow: none; font-weight: 700;
        }
        .cal-dot { min-width: 4px; min-height: 4px; border-radius: 2px; margin-bottom: 3px; }
        .cal-dot-unread { background-color: \(accent); }
        .cal-dot-wait { background-color: \(warn); }
        .cal-deep .cal-dot-unread { background-color: #ffffff; }
        .cal-chosen .cal-dot-unread { background-color: \(canvas); }
        .cal-year { padding: 2px 2px 8px 0; }
        .cal-year flowboxchild { padding: 0; min-width: 0; min-height: 0; }
        .cal-facts { \(t(.hint)) color: \(textDim); }
        .cal-mini-header { padding: 0 2px; min-height: 0; }
        .cal-mini-name { \(t(.rowDetail)) font-weight: 700; color: \(text); }
        .cal-mini-name.cal-mini-now { color: \(accent); }
        .cal-mini-count { \(t(.badge)) color: \(textDim); font-feature-settings: "tnum"; }
        .cal-square {
            min-width: 10px; min-height: 10px; padding: 0;
            border-radius: 3px; border: none; box-shadow: none;
            background-image: none; background-color: transparent;
        }
        .cal-square:hover { box-shadow: inset 0 0 0 1px alpha(\(text), 0.55); }
        .cal-square.cal-l0, .cal-swatch.cal-l0 { background-color: alpha(\(text), 0.06); }
        .cal-square.cal-is-today { box-shadow: inset 0 0 0 1.5px \(accent); }
        .cal-square.cal-chosen { box-shadow: inset 0 0 0 1.5px \(text); }
        .cal-swatch { border-radius: 3px; }
        .cal-legend { \(t(.badge)) color: \(textDim); }
        """
    }
}
