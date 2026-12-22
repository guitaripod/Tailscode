import CAdw
import Foundation
import TailscodeCore

extension MatrixStylesheet {
    func composerRules() -> String {
        return """
        \(dialTintCSS(for: palette))

        \(partyRules())

        \(Self.quakeRules)

        \(Self.joltRules)

        \(Self.shiftRules)

        \(formNameRules())

        .chip {
            \(t(.chip))
            min-height: 0;
            padding: 2px 10px;
            background-color: \(canvasRaised);
            border: 1px solid \(info);
            border-radius: 0;
            color: \(info);
        }
        .chip:hover { border-color: \(danger); color: \(danger); }
        .empty-chat { padding: 24px 0; }
        .wrap-row flowboxchild { padding: 0; min-height: 0; min-width: 0; }
        .empty-headline { \(t(.headline)) color: \(text); }
        .answer-option-mark { font-size: \(chipIconEm)em; color: \(accent); }
        .hover-bar {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 8px;
            padding: 1px 2px 1px 8px;
            opacity: 0;
            transition: opacity 120ms ease-out;
        }
        .hover-bar-on { opacity: 1; }
        .hover-stamp { \(t(.rowStamp)) color: \(textDim); margin-right: 4px; }
        .hover-verb {
            \(t(.codeAction))
            min-height: 0;
            min-width: 0;
            padding: 1px 7px;
            color: \(text);
            border-radius: 6px;
        }
        .hover-verb:hover { color: \(accent); background-color: alpha(\(accent), 0.12); }
        .row-verbs {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 7px;
            padding: 0 1px;
            opacity: 0;
            transition: opacity 100ms ease-out;
        }
        .row-verbs-on { opacity: 1; }
        .row-verb {
            min-width: 20px;
            min-height: 20px;
            padding: 0;
            color: \(textDim);
            border-radius: 5px;
        }
        .row-verb:hover { color: \(text); background-color: alpha(\(accent), 0.14); }
        .row-verb-on { color: \(accent); }
        .find-bar {
            background-color: \(canvasRaised);
            border-bottom: 1px solid \(rule);
            padding: 2px \(inset)px;
        }
        .chat-pane { border: 1px solid transparent; }
        .video-pane { background-color: #000000; }
        .web-pane { background-color: \(canvas); }
        .video-heading { color: \(accent); \(t(.paneHeadline)) }
        .draw-pane { background-color: \(canvas); }
        .draw-ask { background-color: alpha(\(canvas), 0.0); }
        .draw-entry {
            background-color: \(canvasRaised);
            color: \(text);
            border: 1px solid \(rule);
            border-radius: 12px;
            padding: 10px 14px;
            \(t(.composer))
        }
        .draw-entry:focus {
            border-color: alpha(\(accent), 0.55);
            box-shadow: 0 0 0 1px alpha(\(accent), 0.35) inset;
        }
        .draw-avoid {
            background-color: alpha(\(danger), 0.06);
            color: \(text);
            border: 1px solid alpha(\(danger), 0.28);
            border-radius: 10px;
            padding: 7px 12px;
            \(t(.hint))
        }
        .draw-avoid:focus {
            border-color: alpha(\(danger), 0.55);
            box-shadow: 0 0 0 1px alpha(\(danger), 0.28) inset;
        }
        .draw-chip, .draw-chip > button {
            background-image: linear-gradient(to bottom, alpha(\(text), 0.07), alpha(\(text), 0.02));
            background-color: \(canvasRaised);
            color: \(textDim);
            border: 1px solid \(rule);
            border-radius: 999px;
            padding: 4px 13px;
            box-shadow: 0 1px 0 alpha(\(text), 0.06) inset, 0 1px 2px alpha(#000000, 0.22);
            transition: 120ms ease-out;
            \(t(.hint))
        }
        menubutton.draw-chip { padding: 0; background-image: none; box-shadow: none; border: none; }
        .draw-chip > button {
            box-shadow: 0 1px 0 alpha(\(text), 0.06) inset, 0 1px 2px alpha(#000000, 0.22);
            border: 1px solid \(rule);
            padding: 4px 13px;
            border-radius: 999px;
        }
        .draw-chip:hover, .draw-chip > button:hover {
            color: \(text);
            border-color: alpha(\(accent), 0.50);
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.16), alpha(\(accent), 0.06));
        }
        .draw-chip:active, .draw-chip > button:active {
            box-shadow: 0 1px 3px alpha(#000000, 0.30) inset;
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.22), alpha(\(accent), 0.10));
        }
        .draw-chip:focus-visible, .draw-chip > button:focus-visible {
            outline: 2px solid alpha(\(accent), 0.55);
            outline-offset: 1px;
        }
        .draw-chip:disabled { opacity: 0.5; filter: none; }
        .draw-chip > button:disabled, .draw-chip:disabled label { opacity: 1; filter: none; }
        .draw-chip:disabled, .draw-chip > button:disabled { box-shadow: none; }
        .draw-chip-on, .draw-chip-on > button {
            color: \(text);
            border-color: alpha(\(accent), 0.60);
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.30), alpha(\(accent), 0.14));
            box-shadow: 0 1px 0 alpha(\(text), 0.10) inset, 0 1px 3px alpha(#000000, 0.26);
        }
        .draw-chip-lead { color: alpha(\(text), 0.55); }
        .draw-chips { margin-top: 2px; }
        .draw-chips-more { margin-top: 4px; }
        .draw-section { color: \(textDim); \(t(.badge)) opacity: 0.75; margin-top: 6px; }
        .draw-picture { min-height: 170px; min-width: 240px; }
        .draw-status { color: \(text); \(t(.panelDetail)) }
        .draw-progress { color: \(accent); \(t(.statusLine)) }
        .draw-working {
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.10), alpha(\(text), 0.04));
            border: 1px solid alpha(\(accent), 0.28);
            border-radius: 12px;
        }
        .draw-tile { padding: 0; border-radius: 10px; background: none; border: none; }
        .draw-tile:hover { background-color: alpha(\(text), 0.04); }
        .draw-tile-empty {
            background-color: alpha(\(text), 0.05);
            border-radius: 10px;
        }
        .draw-caption { color: \(textDim); \(t(.hint)) opacity: 0.85; }
        .preview-pane { background-color: \(canvas); }
        .preview-entry {
            background-color: \(canvasRaised);
            color: \(text);
            border: 1px solid \(rule);
            border-radius: 12px;
            padding: 10px 14px;
            \(t(.composer))
        }
        .preview-entry:focus {
            border-color: alpha(\(accent), 0.55);
            box-shadow: 0 0 0 1px alpha(\(accent), 0.35) inset;
        }
        .preview-say {
            background-color: \(canvasRaised);
            color: \(text);
            border: 1px solid \(rule);
            border-radius: 10px;
            padding: 4px 10px;
            min-height: 0;
            \(t(.rowDetail))
        }
        .preview-say:focus {
            border-color: alpha(\(accent), 0.55);
            box-shadow: 0 0 0 1px alpha(\(accent), 0.35) inset;
        }
        .preview-chip {
            background-color: \(canvasRaised);
            background-image: none;
            color: \(textDim);
            border: 1px solid \(rule);
            border-radius: 999px;
            padding: 3px 12px;
            min-height: 0;
            box-shadow: none;
            \(t(.chip))
        }
        .preview-glyph {
            min-width: 36px;
            min-height: 36px;
            padding: 0;
            border-radius: 18px;
        }
        .preview-glyph:active { background-color: alpha(\(accent), 0.28); border-color: \(accent); }
        .preview-primary:active { background-color: \(accentDim); }
        .preview-secondary:active { border-color: \(accent); color: \(accent); }
        .preview-welcome-title { \(t(.paneHeadline)) color: \(text); }
        .preview-welcome-sub { \(t(.rowTitle)) color: \(text); }
        .preview-welcome-note { \(t(.rowDetail)) color: \(textDim); }
        .preview-welcome-device {
            background-color: #08080b;
            border-radius: 24px;
            padding: 7px;
            box-shadow: 0 18px 40px rgba(0, 0, 0, 0.45);
        }
        .preview-welcome-screen {
            background-image: linear-gradient(135deg, #4a2a7a, #2b3f8a 55%, #19a7a0);
            border-radius: 16px;
        }
        .preview-welcome-time { \(t(.chip)) color: rgba(255, 255, 255, 0.9); }
        .preview-welcome-device-name { \(t(.cardTitle)) color: #ffffff; }
        .preview-welcome-crease { background-color: rgba(255, 255, 255, 0.14); }
        .preview-welcome-dot {
            background-color: rgba(255, 255, 255, 0.55);
            border-radius: 6px;
        }
        .preview-welcome-card {
            background-color: alpha(\(text), 0.045);
            border: 1px solid alpha(\(text), 0.08);
            border-radius: 16px;
            padding: 14px;
        }
        .preview-field-label { \(t(.rowDetail)) color: \(textDim); }
        .preview-primary {
            background-color: \(accent);
            background-image: none;
            color: \(palette.onAccent);
            border: none;
            border-radius: 10px;
            padding: 8px 14px;
            \(t(.rowTitle))
        }
        .preview-primary:hover { background-color: \(accentDim); }
        .preview-primary .preview-action-label { color: \(palette.onAccent); }
        .preview-primary .preview-action-icon { color: \(palette.onAccent); }
        .preview-secondary {
            background-color: transparent;
            background-image: none;
            color: \(text);
            border: 1px solid \(rule);
            border-radius: 10px;
            padding: 8px 14px;
            \(t(.rowTitle))
        }
        .preview-secondary:hover { border-color: \(accent); color: \(accent); }
        .preview-action-label { \(t(.rowTitle)) }
        .preview-feature-icon { color: \(accent); }
        .preview-feature-word { \(t(.chip)) color: \(textDim); }
        .preview-chip:hover { color: \(text); border-color: alpha(\(accent), 0.45); }
        .preview-chip-on { color: \(text); border-color: alpha(\(accent), 0.65); }
        .preview-picture {
            border: 1px solid rgba(255, 255, 255, 0.12);
            border-radius: 16px;
        }
        .preview-crease { background-color: rgba(255, 255, 255, 0.10); }
        .preview-portal {
            background-image: radial-gradient(circle at 50% 36%, #383840 0%, #202026 52%, #0d0d10 100%);
            border-radius: 20px;
        }
        .preview-portal .preview-chip {
            color: #ececef;
            background-color: rgba(255, 255, 255, 0.075);
            border-color: rgba(255, 255, 255, 0.16);
        }
        .preview-portal .preview-chip:hover { color: #ffffff; border-color: rgba(255, 255, 255, 0.4); }
        .preview-portal .preview-chip-on {
            color: #ffffff;
            border-color: rgba(255, 255, 255, 0.55);
            background-color: rgba(255, 255, 255, 0.18);
        }
        .preview-portal .preview-chip:active {
            color: #ffffff;
            border-color: \(accent);
            background-color: alpha(\(accent), 0.3);
        }
        .preview-portal .dim { color: #a5a5ad; }
        .preview-portal .preview-lens { color: #b6b6bd; }
        .preview-portal .preview-lens:hover { color: #ffffff; }
        .preview-portal .preview-lens-on { color: #ffffff; background-color: rgba(255, 255, 255, 0.1); border-color: rgba(255, 255, 255, 0.2); }
        .preview-device {
            background-color: #0b0b0e;
            border: 14px solid #0b0b0e;
            border-radius: 30px;
            box-shadow:
                0 0 0 1px rgba(255, 255, 255, 0.65),
                0 0 0 6px #2a2a31,
                0 0 0 7px rgba(255, 255, 255, 0.18),
                0 34px 70px rgba(0, 0, 0, 0.8);
        }
        .preview-lens {
            background-color: transparent;
            background-image: none;
            color: \(textDim);
            border: 1px solid transparent;
            border-radius: 999px;
            padding: 2px 11px;
            min-height: 0;
            box-shadow: none;
            \(t(.chip))
        }
        .preview-lens:hover { color: \(text); }
        .preview-lens-on { color: \(text); background-color: alpha(\(text), 0.08); border-color: \(rule); }
        .preview-caption {
            background-color: alpha(\(canvas), 0.78);
            color: \(text);
            border-radius: 999px;
            padding: 2px 10px;
            \(t(.chip))
        }
        .preview-shot {
            background-color: transparent;
            background-image: none;
            border: 1px solid transparent;
            border-radius: 10px;
            padding: 6px 10px;
            min-height: 0;
            box-shadow: none;
        }
        .preview-shot:hover { background-color: alpha(\(text), 0.05); }
        .preview-shot-on { border-color: alpha(\(special), 0.7); background-color: alpha(\(special), 0.10); }
        .preview-cell {
            background-color: transparent;
            background-image: none;
            border: 1px solid transparent;
            border-radius: 12px;
            padding: 6px;
            box-shadow: none;
        }
        .preview-cell:hover:not(:disabled) { background-color: alpha(\(text), 0.05); border-color: \(rule); }
        .preview-status { color: \(text); \(t(.statusLine)) }
        .preview-row {
            background-color: \(canvasRaised);
            border: 1px solid \(rule);
            border-radius: 12px;
            padding: 10px 14px;
        }
        .preview-row-title { color: \(text); \(t(.rowTitle)) }
        .preview-row-detail { color: \(textDim); \(t(.rowDetail)) }
        .preview-ok { color: \(accent); \(t(.rowTitle)) }
        .preview-attention { color: \(warn); \(t(.rowTitle)) }
        .preview-bad { color: \(danger); \(t(.rowTitle)) }
        .preview-progress trough { min-height: 4px; background-color: alpha(\(text), 0.10); }
        .preview-progress progress { min-height: 4px; background-color: \(accent); }
        .setup-section { color: \(textDim); \(t(.rowDetail)) }
        .setup-chip { color: \(accent); \(t(.rowDetail)) }
        .setup-capability { padding: 6px 4px; min-height: 0; }
        .setup-name { color: \(textDim); \(t(.rowDetail)) }
        .setup-row {
            padding: 12px 14px;
            border: 1px solid \(rule);
            border-radius: 8px;
            background-color: alpha(\(canvasRaised), 0.55);
        }
        .setup-row-done { padding: 6px 14px; border-color: transparent; background-color: transparent; }
        .setup-failure { color: \(danger); \(t(.rowDetail)) }
        .setup-command {
            background-color: \(palette.codeBg);
            border-left: 2px solid \(rule);
            padding: 8px 6px 8px 10px;
        }
        .setup-command-text { color: \(text); \(t(.code)) }
        .setup-progress trough { min-height: 6px; background-color: alpha(\(text), 0.10); }
        .setup-progress progress { min-height: 6px; background-color: \(accent); }
        .preview-banner {
            background-color: alpha(\(canvasRaised), 0.94);
            border: 1px solid alpha(\(danger), 0.55);
            border-radius: 12px;
            padding: 10px 12px;
        }
        .preview-banner-title { color: \(danger); \(t(.banner)) }
        .preview-problem { color: \(text); \(t(.code)) }
        .draw-stage-room { min-height: 180px; }
        .draw-facts { color: \(textDim); \(t(.badge)) }
        .draw-actions { margin-top: 4px; transition: opacity 450ms ease-out; }
        .draw-actions-reserved { opacity: 0; transition: none; }
        .draw-action {
            color: \(textDim);
            background-color: alpha(\(text), 0.04);
            border: 1px solid alpha(\(text), 0.10);
            border-radius: 9px;
            padding: 4px 11px;
            transition: 120ms ease-out;
            \(t(.hint))
        }
        .draw-action:hover {
            color: \(text);
            background-color: alpha(\(text), 0.10);
            border-color: alpha(\(accent), 0.42);
        }
        .draw-action:active { background-color: alpha(\(text), 0.16); }
        .draw-action:focus-visible { outline: 2px solid alpha(\(accent), 0.50); outline-offset: 1px; }
        .draw-action.danger { color: \(danger); border-color: alpha(\(danger), 0.24); }
        .draw-action.danger:hover {
            background-color: alpha(\(danger), 0.16);
            border-color: alpha(\(danger), 0.55);
        }
        .draw-go {
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.95), alpha(\(accent), 0.72));
            color: \(canvas);
            border: 1px solid alpha(\(accent), 0.85);
            border-radius: 999px;
            padding: 8px 20px;
            box-shadow: 0 1px 0 alpha(#ffffff, 0.22) inset, 0 2px 6px alpha(#000000, 0.30);
            transition: 120ms ease-out;
            \(t(.panelDetail))
        }
        .draw-go:hover {
            background-image: linear-gradient(to bottom, \(accent), alpha(\(accent), 0.82));
            box-shadow: 0 1px 0 alpha(#ffffff, 0.28) inset, 0 3px 10px alpha(\(accent), 0.35);
        }
        .draw-go:active { box-shadow: 0 2px 5px alpha(#000000, 0.35) inset; }
        .draw-go:disabled { opacity: 0.45; box-shadow: none; }
        .draw-go.stopping {
            background-image: linear-gradient(to bottom, alpha(\(danger), 0.92), alpha(\(danger), 0.70));
            border-color: alpha(\(danger), 0.85);
        }
        .draw-hint {
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.14), alpha(\(accent), 0.06));
            border: 1px solid alpha(\(accent), 0.34);
            border-radius: 12px;
            padding: 9px 12px;
            margin-top: 4px;
        }
        .draw-rewrite {
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.10), alpha(\(text), 0.03));
            border: 1px solid alpha(\(accent), 0.30);
            border-radius: 12px;
            padding: 9px 12px;
            margin-top: 4px;
        }
        .draw-rewrite-head { color: \(text); \(t(.panelDetail)) }
        .draw-rewrite-head.danger { color: \(danger); }
        .draw-rewrite-scroller { border-radius: 9px; }
        .draw-rewrite-body, .draw-rewrite-body text {
            background-color: alpha(\(canvas), 0.55);
            color: \(text);
            \(t(.panelDetail))
        }
        menubutton.draw-link, menubutton.draw-link > button {
            color: \(accent);
            background: none;
            background-image: none;
            border: none;
            box-shadow: none;
            padding: 0 2px;
            min-height: 0;
            \(t(.hint))
        }
        menubutton.draw-link > button:hover { text-decoration-line: underline; }
        menubutton.draw-helper-link, menubutton.draw-helper-link > button { color: \(textDim); }
        menubutton.draw-helper-link > button:hover { color: \(accent); }
        .draw-action-lead {
            color: \(text);
            border-color: alpha(\(accent), 0.55);
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.26), alpha(\(accent), 0.12));
        }
        .draw-sketch { border-radius: 10px; }
        .menu-heading { color: \(textDim); \(t(.badge)) opacity: 0.75; }
        .menu-row-on { background-color: alpha(\(accent), 0.10); }
        .draw-hint-title { color: \(text); \(t(.panelDetail)) }
        .draw-hint-body { color: \(textDim); \(t(.hint)) }
        .draw-example {
            background-image: linear-gradient(to bottom, alpha(\(text), 0.06), alpha(\(text), 0.02));
            border: 1px solid \(rule);
            border-radius: 12px;
            padding: 10px 12px;
            transition: 120ms ease-out;
        }
        .draw-example:hover {
            border-color: alpha(\(accent), 0.50);
            background-image: linear-gradient(to bottom, alpha(\(accent), 0.14), alpha(\(accent), 0.05));
        }
        .draw-example-title { color: \(text); \(t(.panelDetail)) }
        .draw-example-detail { color: \(textDim); \(t(.hint)) }
        .draw-rule-title { color: \(text); \(t(.panelDetail)) }
        .draw-rule-detail { color: \(textDim); \(t(.hint)) }
        .draw-ref {
            padding: 0;
            border-radius: 10px;
            border: 1px solid alpha(\(accent), 0.45);
            background-color: alpha(\(text), 0.05);
        }
        .draw-ref:hover { border-color: \(accent); }
        """
    }
}

extension MatrixStylesheet {
    /// The third form's shudder as a CSS animation sampled from Core's `Quake`, so GTK plays it on
    /// its own frame clock with nothing asked of this client per frame, and a desk that turns
    /// animations off never sees it.
    static let quakeRules: String = {
        guard let quake = AuraTransformation.of(.towering)?.quake else { return "" }
        let steps = 40
        let frames = (0...steps).map { step -> String in
            let share = Double(step) / Double(steps)
            return String(
                format: "%.1f%% { transform: translateX(%.2fpx); }", share * 100,
                quake.offset(at: quake.duration * share))
        }
        return ".aura-quake { animation: aura-quake \(Int(quake.duration * 1000))ms linear; }\n"
            + "@keyframes aura-quake { \(frames.joined(separator: " ")) }"
    }()

    /// Each form's name as a transformation calls it out under the lifted face: in the form's ink
    /// with its glow round it, a shout rather than a label.
    func formNameRules() -> String {
        let dark = palette.isDark
        let forms = AuraForm.allCases.compactMap { form -> String? in
            guard form.title != nil else { return nil }
            let colors = form.callout(dark: dark)
            return ".form-name-\(form) { color: \(Self.css(colors.ink, alpha: 1)); "
                + "text-shadow: 0 0 \(dark ? 10 : 4)px \(Self.css(colors.glow, alpha: dark ? 0.9 : 0.35)); }"
        }
        return ".form-name { \(t(.formName)) }\n" + forms.joined(separator: "\n")
    }

    private static func css(_ color: FaceRGB, alpha: Double) -> String {
        let channel = { (value: Double) in Int((min(1, max(0, value)) * 255).rounded()) }
        return "rgba(\(channel(color.red)), \(channel(color.green)), \(channel(color.blue)), \(alpha))"
    }

    /// The class that makes the prompt box answer `shift`, a level picked.
    static func shiftClass(_ shift: AuraShift) -> String { "aura-shift-\(shift.way)-\(shift.form)" }

    /// The box's answer to every pick there is, as CSS animations sampled from Core's one timeline
    /// of each (`AuraShift.stance`): its breath and, on the way up to the third form, its shudder.
    /// Shifts that move the box alike share one set of keyframes.
    static let shiftRules: String = {
        var named: [String: String] = [:]
        var frames: [String: String] = [:]
        for old in AuraForm.allCases {
            for new in AuraForm.allCases {
                guard let shift = AuraShift.between(old, new, moved: true), named[shiftClass(shift)] == nil else { continue }
                let steps = 24
                let body = (0...steps).map { step -> String in
                    let share = Double(step) / Double(steps)
                    let stance = shift.stance(at: shift.duration * share)
                    return String(
                        format: "%.1f%% { transform: translateX(%.2fpx) scale(%.4f); }", share * 100, stance.offset,
                        stance.scale)
                }.joined(separator: " ")
                let name = shiftClass(shift)
                let keyframes = frames[body] ?? name
                if frames[body] == nil { frames[body] = name }
                named[name] = ".\(name) { animation: \(keyframes) \(Int(shift.duration * 1000))ms linear; }"
            }
        }
        let keyframes = frames.sorted { $0.value < $1.value }.map { "@keyframes \($0.value) { \($0.key) }" }
        return (named.sorted { $0.key < $1.key }.map(\.value) + keyframes).joined(separator: "\n")
    }()

    /// The class that knocks the window's content when `form` lands: with the agent's own
    /// transformation, or sooner, with the pick of the level.
    static func joltClass(_ form: AuraForm, picked: Bool = false) -> String {
        "aura-jolt-\(picked ? "picked-" : "")\(form)"
    }

    /// Each form's knock on the window as a CSS animation sampled from Core's `Jolt`, waiting for
    /// its blow before it plays, so a class put on at the start of the moment lands on it.
    static let joltRules: String = AuraForm.allCases.compactMap { form -> String? in
        guard let move = AuraTransformation.of(form), let jolt = move.jolt else { return nil }
        let name = joltClass(form)
        let steps = 24
        let frames = (0...steps).map { step -> String in
            let share = Double(step) / Double(steps)
            return String(
                format: "%.1f%% { transform: translateY(%.2fpx); }", share * 100,
                jolt.offset(since: jolt.duration * share))
        }
        let picked = AuraShift.between(.plain, form, moved: true)?.swellAt ?? 0
        let rules = [(name, move.impact), (joltClass(form, picked: true), picked)].map { rule, blow in
            ".\(rule) { animation: \(name) \(Int(jolt.duration * 1000))ms linear \(Int(blow * 1000))ms; }\n"
        }
        return rules.joined()
            + "@keyframes \(name) { \(frames.joined(separator: " ")) }"
    }.joined(separator: "\n")
}
