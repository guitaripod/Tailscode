import CAdw
import CGtkShim
import CodingAgentKit
import Foundation
import TailscodeCore

extension SelfTest {
    /// The sidebar's card for the phone app: the code a camera reads is the listing, every phone
    /// paints, the card stands only beside a machine of the person's own in a sidebar tall enough,
    /// a hidden card stays gone until the menu's door brings it back to the code, the caption
    /// follows the phone in front, and a card at rest asks for no frames.
    static func checkPhoneCard() throws -> Int {
        var checks = 0
        func expect(_ condition: Bool, _ label: String) throws {
            guard condition else { throw SelfTestFailure("phone card: \(label)") }
            checks += 1
        }
        let code = try QRCode.encode(PhoneOffer.listing, level: .medium)
        try expect(code.size >= 21 && code.size <= 33, "the listing is a small code a camera reads from a sidebar")
        let inks = PhoneInks(themeID: Preferences.themeID)
        try expect(inks.ground != inks.label, "the card's ground and its words are apart")
        for stop in PhoneOffer.Stop.allCases {
            guard let phone = PhonePaint.phone(stop, inks: inks, height: 107, scale: 2) else {
                throw SelfTestFailure("phone card: \(stop.rawValue) did not paint")
            }
            defer { cairo_surface_destroy(phone) }
            let tall = cairo_image_surface_get_height(phone)
            try expect(tall >= 213 && tall <= 215, "\(stop.rawValue) is painted for the display's own pixels")
        }

        guard gtk_init_check() != 0 else { return checks }
        let defaults = UserDefaults.standard
        let wasHidden = defaults.object(forKey: PhoneOffer.hiddenKey)
        defer { SettingsFile.set(wasHidden, forKey: PhoneOffer.hiddenKey) }
        SettingsFile.set(nil, forKey: PhoneOffer.hiddenKey)

        var owns = false
        var tall: Int32 = 900
        let card = PhoneOfferCard()
        card.ownsMachine = { owns }
        card.sidebarHeight = { tall }
        card.refresh()
        try expect(!card.isShown, "a desk with no machine of its own has no phone card")
        owns = true
        card.refresh()
        try expect(card.isShown, "a desk with a machine of its own shows it")
        tall = Int32(PhoneOffer.shortestSidebar) - 20
        card.refresh()
        try expect(!card.isShown, "and waits for a sidebar tall enough to keep the chat list in view")
        try expect(!card.isMoving, "a card that went away asks for no frames")
        tall = 900
        card.refresh()
        card.showCode()
        try expect(card.visibleFace == "code", "its button turns it round to the code")
        try expect(!card.isMoving, "and the stage stands still behind the code")
        card.showStage()
        try expect(card.visibleFace == "stage", "Done turns it back")
        PhoneOffer.hide()
        card.refresh()
        try expect(!card.isShown, "a card hidden once stays gone")
        owns = false
        card.present()
        try expect(card.isShown && card.visibleFace == "code", "the menu's door brings it back, at the code")
        let narrowest = MainWindow.sidebarFloor - 20
        var least: Int32 = 0
        var natural: Int32 = 0
        gtk_widget_measure(card.widget, GTK_ORIENTATION_HORIZONTAL, -1, &least, &natural, nil, nil)
        try expect(least <= narrowest, "the card fits the narrowest sidebar, \(least) of \(narrowest) pixels")
        gtk_widget_measure(card.widget, GTK_ORIENTATION_VERTICAL, narrowest, &least, &natural, nil, nil)
        try expect(least < 380, "and stands \(least) pixels tall there, the chat list still in view")
        for (along, stop) in PhoneOffer.Stop.allCases.enumerated() {
            card.pose(at: Double(along) * PhoneFan.cycle + 0.5)
            try expect(card.visibleCaption == stop.caption, "\(stop.rawValue)'s caption is on the line while it is in front")
        }
        return checks
    }
}
