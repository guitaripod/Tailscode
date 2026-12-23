import CAdw
import Foundation
import TailscodeCore

extension MatrixStylesheet {
    /// The sheet under `?`, the card that says what the next key can be, and how the list of chats
    /// shows that it has the keyboard.
    func keySheetRules() -> String {
        return """
        .key-card {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 12px;
            padding: 12px 18px 14px 18px;
            box-shadow: 0 10px 28px alpha(black, 0.42);
        }
        .key-card-title { color: \(text); \(t(.rowTitle)) }
        .key-card-note { color: \(textDim); \(t(.rowDetail)) }
        .key-sheet-scrim { background-color: alpha(\(canvas), 0.78); }
        .key-sheet {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 16px;
            box-shadow: 0 18px 48px alpha(black, 0.5);
            animation: key-sheet-rise 130ms ease-out;
        }
        @keyframes key-sheet-rise { from { opacity: 0; } to { opacity: 1; } }
        .key-sheet-search { margin: 14px 16px 6px 16px; min-height: 38px; }
        .key-sheet-body { padding: 2px 10px 12px 10px; }
        .key-sheet-head { color: \(accent); \(t(.sectionLabel)) margin: 14px 8px 4px 8px; }
        .key-sheet-row { padding: 2px 8px; border-radius: 7px; min-height: 22px; }
        .key-sheet-does:hover { background-color: alpha(\(accent), 0.1); }
        .key-sheet-row.key-sheet-on { background-color: alpha(\(accent), 0.2); }
        .key-sheet-foot { padding: 6px 10px 6px 18px; }
        button.key-sheet-change { color: \(accent); \(t(.rowTitle)) padding: 2px 10px; min-height: 26px; }
        .chat-list { border-radius: 8px; outline: 2px solid transparent; outline-offset: -2px; }
        .chat-list:focus { outline-color: alpha(\(accent), 0.55); }
        .session-row:focus-visible, .model-row:focus-visible, .model-section-button:focus-visible,
        .ask-row:focus-visible, .ask-tile:focus-visible, .qa-row:focus-visible,
        .dial-pop button.dial-row:focus-visible, .dial-pop button.dial-rung:focus-visible {
            outline: 2px solid alpha(\(accent), 0.75);
            outline-offset: -2px;
        }
        .key-hinting .code-plate, .key-hinting .glance-actions, .key-hinting button.party-more,
        .key-hinting button.phone-offer-close, .key-hinting .row-mark { opacity: 1; transition: none; }
        .glance-tile:focus-within .glance-actions, .party-cell:focus-within button.party-more { opacity: 1; }
        """
    }
}
