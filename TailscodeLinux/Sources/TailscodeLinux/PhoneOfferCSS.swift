import Foundation
import TailscodeCore

/// The phone card's stylesheet: always the theme's dark palette, since the card is dark on every
/// desk, with its sizes taken from the type roles so it follows the person's type scale.
enum PhoneOfferCSS {
    static func rules() -> String {
        func t(_ role: TypeRole) -> String { TypeCSS.declarations(role) }
        let inks = PhoneInks.current
        let ground = inks.ground.hex
        let label = inks.label.hex
        let accent = inks.accent.hex
        let onAccent = inks.onAccent.hex
        let caption = inks.caption.hex
        return """
        .phone-offer {
            margin: 6px 10px 4px 10px;
            border-radius: 14px;
            background-color: \(ground);
            border: 1px solid alpha(#ffffff, 0.1);
        }
        .phone-offer-caption { \(t(.cardTitle)) color: \(caption); }
        .phone-offer-byline { \(t(.panelFootnote)) color: alpha(\(label), 0.62); }
        .phone-offer-scan { \(t(.cardTitle)) color: alpha(\(label), 0.94); }
        button.phone-offer-get {
            \(t(.cardTitle))
            min-height: 30px;
            padding: 0 14px;
            border-radius: 999px;
            border: none;
            box-shadow: none;
            background-image: none;
            background-color: \(accent);
            color: \(onAccent);
        }
        button.phone-offer-get:hover { background-color: mix(\(accent), #ffffff, 0.1); }
        button.phone-offer-get:active { background-color: mix(\(accent), #000000, 0.12); }
        button.phone-offer-get:focus-visible { outline: 2px solid \(caption); outline-offset: 2px; }
        button.phone-offer-quiet {
            \(t(.control))
            min-height: 28px;
            padding: 0 10px;
            border-radius: 999px;
            border: none;
            box-shadow: none;
            background-image: none;
            background-color: alpha(#ffffff, 0.14);
            color: #ffffff;
        }
        button.phone-offer-quiet:hover { background-color: alpha(#ffffff, 0.22); }
        button.phone-offer-quiet:focus-visible { outline: 2px solid \(caption); outline-offset: 2px; }
        button.phone-offer-close {
            min-width: 24px;
            min-height: 24px;
            padding: 0;
            color: alpha(#ffffff, 0.6);
            opacity: 0;
        }
        .phone-offer:hover button.phone-offer-close, button.phone-offer-close:focus-visible { opacity: 1; }
        button.phone-offer-close:hover { color: #ffffff; background-color: alpha(#ffffff, 0.12); }
        """
    }
}
