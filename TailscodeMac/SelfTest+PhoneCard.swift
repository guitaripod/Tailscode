import AppKit
import Metal
import MidgarStage
import TailscodeCore

extension SelfTest {
    /// The sidebar's card for the phone app, laid out at the narrowest and a wide sidebar: when
    /// it stands and when it stays away, that it never changes height as the captions go round,
    /// that nothing in it reaches past its edges, and that its button turns it round to the code
    /// and back. `TAILSCODE_SELFTEST_SHOTS` gets a picture of every screen and of the code, the
    /// stage painted as a still because a Metal layer never reaches a view's own picture.
    static func checkPhoneCard() throws -> Int {
        var checks = 0
        func claim(_ holds: Bool, _ words: @autoclosure () -> String) throws {
            guard holds else { throw SelfTestFailure("phone card failed: \(words())") }
            checks += 1
        }
        let defaults = UserDefaults.standard
        let restKeys = [PhoneOffer.hidesKey, PhoneOffer.hiddenReleaseKey, PhoneOffer.hiddenAtKey]
        let kept = restKeys.map { defaults.object(forKey: $0) }
        restKeys.forEach(defaults.removeObject(forKey:))
        defer {
            for (key, value) in zip(restKeys, kept) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }

        var owns = false
        var other = false
        var tall: CGFloat = 900
        var phone = false
        var looked = false
        let card = PhoneOfferCard()
        card.machines = { [] }
        card.ownsMachine = { owns }
        card.otherCardShown = { other }
        card.sidebarHeight = { tall }
        card.carriesPhone = { phone }
        card.looked = { looked }
        owns = true
        card.refresh()
        try claim(card.isHidden, "nothing stands before the machines were asked whether a phone carries the app")
        looked = true
        owns = false
        card.refresh()
        try claim(card.isHidden, "a Mac with no machine of its own has no phone card")
        owns = true
        card.refresh()
        try claim(!card.isHidden, "a Mac with a machine of its own shows it")
        phone = true
        card.refresh()
        try claim(card.isHidden, "and never to someone whose machines heard from a phone running the app")
        phone = false
        other = true
        card.refresh()
        try claim(card.isHidden, "it yields to another card in the footer")
        other = false
        tall = CGFloat(PhoneOffer.shortestSidebar) - 20
        card.refresh()
        try claim(card.isHidden, "and waits for a sidebar tall enough to keep the chat list in view")
        tall = 900
        card.refresh()
        card.pressHide()
        card.refresh()
        try claim(card.isHidden, "its close button rests it")
        try claim(
            PhoneOffer.rest() == PhoneOffer.Rest(hides: 1, release: PhoneOfferCard.release, at: PhoneOffer.rest().at),
            "through this release, which a later update ends")
        restKeys.forEach(defaults.removeObject(forKey:))
        card.refresh()
        try claim(!card.isHidden, "and a card whose rest is over stands again")

        for sidebar in [CGFloat(240), 300] {
            let width = sidebar - 2 * MacTheme.Spacing.m
            let host = NSView(frame: NSRect(x: 0, y: 0, width: width, height: 600))
            host.appearance = NSAppearance(named: .aqua)
            host.addSubview(card)
            let pins = [
                card.leadingAnchor.constraint(equalTo: host.leadingAnchor),
                card.trailingAnchor.constraint(equalTo: host.trailingAnchor),
                card.topAnchor.constraint(equalTo: host.topAnchor),
            ]
            NSLayoutConstraint.activate(pins)
            host.layoutSubtreeIfNeeded()
            let height = card.frame.height
            try claim(
                height > PhoneOfferCard.stageHeight + 60 && height < 330,
                "at \(Int(sidebar)) points the card is \(Int(height)) tall, room for the stage, the caption and the button")
            try claim(
                !card.hasAmbiguousLayout && card.subviews.allSatisfy { !$0.hasAmbiguousLayout },
                "at \(Int(sidebar)) points nothing in the card is laid out by chance")
            for control in card.sellingControls {
                try claim(
                    card.bounds.contains(control.convert(control.bounds, to: card).insetBy(dx: 0.5, dy: 0.5)),
                    "at \(Int(sidebar)) points \(control.accessibilityLabel() ?? "a control") stays inside the card")
            }
            for stop in PhoneOffer.Stop.allCases {
                card.pose(stop)
                host.layoutSubtreeIfNeeded()
                try claim(
                    abs(card.frame.height - height) < 0.5,
                    "at \(Int(sidebar)) points the card keeps its height for \(stop.rawValue)")
                try claim(
                    card.captionFits,
                    "at \(Int(sidebar)) points \(stop.rawValue)'s caption is set whole")
                picture(stagedPNG(of: card, front: stop), named: "phonecard-\(Int(sidebar))-\(stop.rawValue)")
            }
            card.showCode()
            card.finishTurning()
            host.layoutSubtreeIfNeeded()
            try claim(card.showsCode && card.codeIsShown, "its button turns it round to the code")
            try claim(abs(card.frame.height - height) < 0.5, "and the code keeps the card's height")
            try claim(card.hasCode, "the code is drawn")
            for control in card.codeControls {
                try claim(
                    card.bounds.insetBy(dx: 8, dy: 8).contains(control.convert(control.bounds, to: card)),
                    "at \(Int(sidebar)) points the code face's \(type(of: control)) stands clear of the card's edge")
            }
            try claim(card.codeWordsFit, "at \(Int(sidebar)) points the code face's words are set whole")
            try claim(
                card.codeSide >= 84,
                "at \(Int(sidebar)) points the code is \(Int(card.codeSide)) points, large enough for a camera across a desk")
            picture(stagedPNG(of: card, front: .approve), named: "phonecard-\(Int(sidebar))-code")
            card.showStage()
            card.finishTurning()
            try claim(!card.showsCode && !card.codeIsShown, "Done turns it back")
            NSLayoutConstraint.deactivate(pins)
            card.removeFromSuperview()
        }
        return checks
    }

    /// The card's picture with the stage painted in as the hero would show it with `front` in
    /// front, since the hero draws into a Metal layer the view's own picture never reaches.
    private static func stagedPNG(of card: PhoneOfferCard, front: PhoneOffer.Stop) -> Data? {
        guard ProcessInfo.processInfo.environment["TAILSCODE_SELFTEST_SHOTS"] != nil else { return nil }
        let still = NSImageView(frame: card.bounds)
        still.imageScaling = .scaleAxesIndependently
        if let image = stageStill(width: card.bounds.width, height: card.bounds.height, front: front) {
            still.image = NSImage(cgImage: image, size: card.bounds.size)
        }
        still.alphaValue = card.showsCode ? 0.35 : 1
        card.addSubview(still, positioned: .below, relativeTo: nil)
        defer { still.removeFromSuperview() }
        return MacShot.png(of: card)
    }

    private static func stageStill(width: CGFloat, height: CGFloat, front: PhoneOffer.Stop) -> CGImage? {
        guard let device = MTLCreateSystemDefaultDevice(), let renderer = try? MidgarHeroRenderer(device: device),
            let dark = NSAppearance(named: .darkAqua)
        else { return nil }
        let inks = PhoneStage.Inks(dark)
        let look = PhoneStage.look(inks)
        let pictures = PhoneOffer.Stop.allCases.compactMap { stop in
            PhoneStage.paint(stop, inks: inks).flatMap {
                MidgarHeroRenderer.picture(from: $0, corner: PhoneArt.corner, isCutout: false, device: device)
            }
        }
        let stage = Double(PhoneOfferCard.stageHeight)
        let placement = MidgarHeroPlacement.framed(
            width: Double(width), height: stage, bleedTop: 0, bleedLeft: 0, bleedBottom: Double(height) - stage,
            bleedRight: 0)
        let along = Double(PhoneOffer.Stop.allCases.firstIndex(of: front) ?? 0)
        let moment = MidgarHeroMoment(
            time: (along + 4) * PhoneFan.cycle + 1.5, cardShapes: pictures.map(\.shape), cardsShownAt: 0)
        let frame = MidgarHeroDirector.frame(look: look, moment: moment, aspect: placement.aspect)
        let scale = 2.0
        return renderer.snapshot(
            frame, look: look, pictures: pictures, placement: placement, onDark: true, pixelsPerPoint: scale,
            width: Int(Double(width) * scale), height: Int(Double(height) * scale))
    }
}
