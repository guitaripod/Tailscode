import Foundation
import TailscodeCore

extension MatrixStylesheet {
    /// The peer cards in a lead's chat, the group row a crowd folds behind, and the composer's
    /// model list, chips and lines (docs/model-swarm.md §3, §7).
    func peerRules() -> String {
        return """
        .peer-card {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 12px;
            padding: 8px 12px 10px 10px;
        }
        .peer-card-waits { border: 2px solid \(warn); }
        .peer-card-settled .peer-name { color: \(text); }
        .peer-ball { font-size: 1.15rem; }
        .peer-ball-live { animation: peer-breathe 1400ms ease-in-out infinite alternate; }
        @keyframes peer-breathe {
            from { opacity: 0.55; }
            to { opacity: 1; }
        }
        .peer-name { color: \(text); font-weight: 700; \(t(.cardTitle)) }
        .peer-machine { color: \(textDim); \(t(.panelDetail)) }
        .peer-role {
            color: \(textDim);
            border: 1px solid \(rule);
            border-radius: 5px;
            padding: 0 5px;
            font-size: 0.72rem;
            font-weight: 600;
            letter-spacing: 0.04em;
        }
        .peer-clock { color: \(textDim); \(t(.panelDetail)) }
        .peer-clock-waits { color: \(warn); }
        .peer-stop {
            min-width: 22px; min-height: 22px; padding: 0;
            border-radius: 11px;
            color: \(textDim);
            background-color: alpha(\(text), 0.08);
            font-size: 0.6rem;
        }
        .peer-stop:hover { color: \(danger); background-color: alpha(\(danger), 0.14); }
        .peer-line { color: \(textDim); \(t(.toolDetail)) }
        .peer-failure { color: \(danger); \(t(.toolDetail)) }
        .peer-headline { color: \(text); \(t(.cardBody)) }
        .peer-todo { color: \(textDim); \(t(.panelDetail)) }
        .peer-todo-bar block.filled { background-color: \(accent); }
        .peer-todo-bar block.empty { background-color: alpha(\(text), 0.10); }
        .peer-todo-bar trough { min-height: 3px; }
        .peer-todo-bar block { min-height: 3px; border-radius: 2px; }
        .peer-ask {
            \(t(.code))
            color: \(text);
            background-color: \(palette.codeBg);
            border-radius: 8px;
            padding: 6px 10px;
        }
        .peer-deny, .peer-allow { min-height: 30px; border-radius: 9px; font-weight: 600; }
        .peer-deny { background-color: alpha(\(text), 0.10); color: \(text); }
        .peer-allow { background-color: \(info); color: white; }
        .peer-added { color: \(accent); \(t(.diff)) }
        .peer-removed { color: \(danger); \(t(.diff)) }
        .peer-check {
            border-radius: 6px;
            padding: 0 6px;
            background-color: alpha(\(text), 0.07);
            \(t(.panelDetail))
        }
        .peer-check-pass { color: \(accent); }
        .peer-check-concerns { color: \(warn); }
        .peer-check-fail { color: \(danger); }
        .peer-applied { color: \(accent); \(t(.panelDetail)) }
        .peer-applied-not { color: \(textDim); }
        .peer-file { color: \(text); \(t(.treePath)) }
        .peer-group {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 12px;
            padding: 8px 12px;
        }
        .peer-group-title { color: \(text); font-weight: 600; \(t(.cardTitle)) }
        .peer-asked-by {
            color: \(textDim);
            background-color: alpha(\(text), 0.05);
            border-bottom: 1px solid \(rule);
            padding: 4px 12px;
            \(t(.panelDetail))
        }
        .peer-task-bubble {
            color: \(text);
            background-color: alpha(\(text), 0.07);
            border-radius: 12px;
            padding: 8px 12px;
        }
        """
    }
}
