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
        .peer-face-live { animation: peer-breathe 1400ms ease-in-out infinite alternate; }
        @keyframes peer-breathe {
            from { opacity: 0.55; }
            to { opacity: 1; }
        }
        .voice-row, .voice-row.flat { padding: 2px 8px 2px 0; min-height: 0; background: none; border-radius: 10px; }
        button.voice-row:hover { background-color: \(canvasRaised); }
        .voice-name { color: \(text); \(t(.cardTitle)) }
        .voice-mark {
            min-width: 14px; min-height: 14px; border-radius: 999px; border: 2px solid \(canvas);
            font-size: 9px; font-weight: 700; color: \(canvas); background-color: \(textDim);
        }
        .voice-live { background-color: \(accent); }
        .voice-attention { background-color: \(warn); }
        .voice-danger { background-color: \(danger); }
        .voice-quiet { background-color: \(rule); color: \(text); }
        .voice-moves { animation: peer-breathe 1400ms ease-in-out infinite alternate; }
        .chat-face { border: 1.5px solid transparent; border-radius: 999px; padding: 1.5px; }
        .chat-face-working { border-color: \(accent); }
        .chat-thread {
            min-width: 28px; min-height: 12px;
            background-image: linear-gradient(to right, alpha(\(text), 0.30), alpha(\(text), 0.30));
            background-size: 100% 1.5px;
            background-position: center;
            background-repeat: no-repeat;
        }
        .chat-thread-live {
            background-image:
                radial-gradient(circle at center, \(text) 0, \(text) 18%, alpha(\(accent), 0.75) 30%, transparent 66%),
                linear-gradient(to right, alpha(\(accent), 0.45), alpha(\(accent), 0.45));
            background-size: 12px 12px, 100% 1.5px;
            background-position: -12px center, center;
            background-repeat: no-repeat, no-repeat;
            animation: chat-thread-run 1300ms cubic-bezier(0.45, 0, 0.55, 1) infinite;
        }
        @keyframes chat-thread-run {
            from { background-position: -12px center, center; }
            to { background-position: 28px center, center; }
        }
        .chat-ask-question {
            color: \(textDim);
            border-left: 2px solid \(rule);
            padding-left: 10px;
            \(t(.cardBody))
        }
        .peer-asker { padding: 2px 6px; min-height: 0; }
        .peer-asker-words { color: \(textDim); \(t(.panelDetail)) }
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
        .peer-outcome { color: \(textDim); \(t(.panelDetail)) }
        .peer-outcome-failed { color: \(danger); }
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
        .peer-chip-line { color: \(textDim); \(t(.panelDetail)) }
        .peer-chip-line-strong { color: \(text); font-weight: 600; }
        .peer-row-dim { opacity: 0.45; }
        .peer-row-refused { color: \(danger); }
        .peer-row-limited { color: \(warn); }
        .peer-chip-line-refused { color: \(danger); }
        .peer-party-name { color: \(text); \(t(.panelDetail)) }
        .peer-party-where { color: \(textDim); font-size: 0.72rem; }
        .peer-slot { color: \(textDim); \(t(.panelDetail)) }
        .peer-section { color: \(textDim); font-size: 0.72rem; font-weight: 600; letter-spacing: 0.06em; }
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
        .peer-lines { margin-bottom: 2px; }
        .peer-chip {
            min-height: 0;
            padding: 0 7px;
            margin: 0 1px -5px 1px;
            border-radius: 999px;
            background-color: alpha(\(text), 0.07);
            border: 1px solid transparent;
            box-shadow: none;
        }
        .chat-chip { border-radius: 11px 11px 11px 2px; padding-left: 2px; }
        .peer-chip:hover { background-color: alpha(\(text), 0.12); }
        .peer-chip-selected { border-color: \(accent); background-color: alpha(\(accent), 0.14); }
        .peer-chip-flash { background-color: alpha(\(accent), 0.30); }
        .peer-face-dot { font-size: 1.1rem; }
        .peer-chip-name { color: \(text); font-weight: 600; }
        .peer-chip-machine, .peer-chip-copies { color: \(textDim); font-size: 0.8rem; }
        .peer-popover > contents { padding: 6px; }
        .peer-list { min-width: 340px; }
        .peer-party-tile { padding: 6px 10px; border-radius: 10px; }
        .peer-model-row { padding: 4px 8px; border-radius: 8px; }
        .peer-shake { animation: peer-shake 380ms ease-in-out; }
        @keyframes peer-shake {
            0%, 100% { margin-left: 0; margin-right: 0; }
            25% { margin-left: 6px; margin-right: 0; }
            50% { margin-left: 0; margin-right: 6px; }
            75% { margin-left: 4px; margin-right: 0; }
        }
        .peer-chip-menu > contents { padding: 8px; }
        .peer-pick-on { background-color: \(accent); color: \(canvas); }
        .peer-step { min-width: 28px; }
        .peer-remove { color: \(danger); }
        """
    }
}
