import CAdw
import CGtkShim
import Foundation
import TailscodeCore

extension MatrixStylesheet {
    /// What a theme with scenery adds to the sheet, written last so these are the rules in force.
    /// A palette with none adds nothing, and the sheet is the one it always was.
    ///
    /// The sky is the background of the canvas the panes stand on (`tile-canvas.pane-canvas`, and
    /// only that one: other surfaces lay tiles out on canvases of the same kind), behind
    /// every pane at once, so a split is one sky seen through several windows rather than the
    /// same stars repeated in each. The panes and their transcripts go clear to let it through;
    /// everything a person reads off a raised surface (the chat list, the box, the band, a card,
    /// a code block) keeps its own ground.
    func sceneryRules() -> String {
        guard let scenery = palette.scenery else { return "" }
        return [
            skyRules(scenery),
            bladeRules(glow: scenery.bladeGlow),
            settingsSceneryRules(glow: scenery.bladeGlow),
            horizonRules(),
            projectionRules(scenery.projection),
            shadowRules(share: scenery.castShadow),
        ].joined(separator: "\n")
    }

    /// The canvas's layers top first, which is the reverse of the order the Apple painter lays
    /// them down: the nearest ridge, the farther ones, the stars, the washes. Banks of cloud are laid
    /// over it by the pane canvas itself (`PaneGround`), and written here for Settings alone. What
    /// stands on the horizon is the background of the bar over the conversation and of Settings' page header.
    private func skyRules(_ scenery: Scenery) -> String {
        let sky = (scenery.field.map(SceneryCSS.stars) ?? []) + scenery.washes.map(SceneryCSS.wash)
        let dunes = scenery.ground.reversed().filter { if case .dune = $0 { true } else { false } }
        let clouds =
            PaneGround.banks(of: scenery).isEmpty
            ? ""
            : """
            .settings-content {
                \(SceneryCSS.declarations(scenery.ground.reversed().compactMap(SceneryCSS.ridge) + sky))
            }
            """
        let bodies = scenery.horizon.flatMap(SceneryCSS.body)
        let horizon =
            bodies.isEmpty
            ? ""
            : """
            headerbar.content-header, headerbar.settings-content-header {
                \(SceneryCSS.declarations(bodies))
            }
            """
        return """
        tile-canvas.pane-canvas, .settings-content {
            background-color: \(canvas);
            \(SceneryCSS.declarations(dunes.compactMap(SceneryCSS.ridge) + sky))
        }
        \(clouds)
        .tile-shell, .chat-pane.canvas, .chat-pane .transcript { background-color: transparent; }
        \(horizon)
        """
    }

    /// A signal drawn as a bar, lit: a core lifted toward white inside its own colour's light.
    /// The light stays inside the gap between the bar and the words beside it, because a glow
    /// under type is a smear. With no glow the bars stay ink and only the box's edge is drawn,
    /// which it is in either face: the edge of the box being typed in strikes across from the
    /// leading side when the keyboard arrives and withdraws when it leaves.
    private func bladeRules(glow: Double) -> String {
        let lit = glow > 0
        let core = lit ? SceneryCSS.core(of: accent) : accent
        let failedCore = lit ? SceneryCSS.core(of: danger) : danger
        let near = SceneryCSS.points(glow * 0.6)
        let far = SceneryCSS.points(glow * 1.2)
        func spill(_ hex: String) -> String {
            lit ? "box-shadow: 0 0 \(near) alpha(\(hex), 0.95), 0 0 \(far) alpha(\(hex), 0.45);" : ""
        }
        let chosen =
            lit
            ? "box-shadow: inset 2px 0 0 \(core), inset 9px 0 12px -7px alpha(\(accent), 0.7);"
            : ""
        let halo = lit ? "box-shadow: 0 -5px 14px -6px alpha(\(accent), 0.6);" : ""
        let haloVisual = lit ? "box-shadow: 0 -5px 14px -6px alpha(\(info), 0.6);" : ""
        return """
        .prompt-rule { background-color: \(core); border-radius: 1px; \(spill(accent)) }
        .prompt-rule.queued-rule { box-shadow: none; }
        .prompt-rule.pending-rule-failed { background-color: \(failedCore); \(spill(danger)) }
        .row-focused, .row-focused:hover, .row-focused:active { \(chosen) }
        .composer {
            background-image: linear-gradient(to right, \(core), \(accent));
            background-repeat: no-repeat;
            background-position: left top;
            background-size: 0% 2px;
            transition: background-size 420ms cubic-bezier(0.2, 0.9, 0.2, 1),
                box-shadow 420ms ease-out;
        }
        .composer:focus-within { background-size: 100% 2px; \(halo) }
        .composer.composer-visual {
            background-image: linear-gradient(to right, \(lit ? SceneryCSS.core(of: info) : info), \(info));
        }
        .composer.composer-visual:focus-within { \(haloVisual) }
        """
    }

    /// A hairline that crosses the canvas fades out toward both ends, so a turn ends on a horizon
    /// rather than on a ruled line, and the sky is not boxed in by it.
    private func horizonRules() -> String {
        return """
        .chat-pane .turn-rule {
            background-color: transparent;
            background-image: linear-gradient(
                to right, alpha(\(rule), 0), \(rule) 12%, \(rule) 88%, alpha(\(rule), 0));
        }
        """
    }

    /// What the agent delegated is work happening somewhere else, shown here: its card is laid
    /// with the face's pattern in the colour its own edge already wears, with a light in the
    /// corner the edge starts from.
    private func projectionRules(_ projection: Projection?) -> String {
        guard let projection, projection.share > 0 else { return "" }
        return """
        .subagent-card { \(SceneryCSS.projected(projection, info)) }
        .workflow-card { \(SceneryCSS.projected(projection, accent)) }
        """
    }

    /// Under a high sun the chrome casts a short shadow with no blur onto the canvas beside it.
    private func shadowRules(share: Double) -> String {
        guard share > 0 else { return "" }
        return """
        tile-canvas.pane-canvas {
            box-shadow: inset 3px 0 0 alpha(\(text), \(SceneryCSS.share(share))),
                inset 0 3px 0 alpha(\(text), \(SceneryCSS.share(share * 0.7)));
        }
        """
    }
}

/// Core's scenery as the stylesheet's own words: a star layer, a bank of cloud, a moon and a glint
/// are pictures painted once and named by `data:` addresses; a wash, a dune, a sun and a bow are
/// gradients. Nothing here is a file on disk.
enum SceneryCSS {
    struct Layer {
        let image: String
        let repeats: String
        var position = "0 0"
        var size = "auto"
    }

    /// One background's four lists, each in the layers' order.
    static func declarations(_ layers: [Layer]) -> String {
        """
        background-image: \(layers.map(\.image).joined(separator: ", "));
            background-repeat: \(layers.map(\.repeats).joined(separator: ", "));
            background-position: \(layers.map(\.position).joined(separator: ", "));
            background-size: \(layers.map(\.size).joined(separator: ", "));
        """
    }

    /// A star layer is laid at its own size in points whatever density its picture was painted
    /// at, so a heart painted at twice the density is a sharp heart and not a large one.
    static func stars(_ field: StarField) -> [Layer] {
        field.layers.compactMap { layer in
            guard let address = SceneryPictures.address(of: layer, in: field) else { return nil }
            let side = points(Double(layer.tile))
            return Layer(image: "url(\"\(address)\")", repeats: "repeat", size: "\(side) \(side)")
        }
    }

    static func wash(_ wash: SkyWash) -> Layer {
        Layer(
            image: """
                radial-gradient(ellipse farthest-corner at \(percent(wash.x)) \(percent(wash.y)), \
                alpha(\(wash.color), \(share(wash.alpha))), \
                alpha(\(wash.color), 0) \(percent(wash.reach)))
                """,
            repeats: "no-repeat")
    }

    static func ridge(_ ridge: Ridge) -> Layer? {
        switch ridge {
        case .dune(let dune): return self.dune(dune)
        case .clouds(let bank): return clouds(bank)
        }
    }

    /// A dune is the upper arc of a wide ellipse resting on the canvas's lower edge: one flat
    /// tint up to a crest that takes a line of light, then nothing.
    static func dune(_ dune: Dune) -> Layer {
        Layer(
            image: """
                radial-gradient(ellipse \(percent(dune.reach)) \(points(dune.height)) at \
                \(percent(dune.x)) 100%, \
                alpha(\(dune.color), \(share(dune.alpha))) 0%, \
                alpha(\(dune.color), \(share(dune.alpha))) 98.7%, \
                alpha(\(dune.crest), \(share(Ridge.crestAlpha))) 99.2%, \
                alpha(\(dune.crest), \(share(Ridge.crestAlpha))) 99.6%, \
                alpha(\(dune.crest), 0) 100%)
                """,
            repeats: "no-repeat")
    }

    /// A bank of cloud is one strip of it, repeated along the canvas's lower edge.
    static func clouds(_ bank: CloudBank) -> Layer? {
        guard let picture = SceneryPictures.picture(of: bank) else { return nil }
        return Layer(
            image: "url(\"\(picture.address)\")", repeats: "repeat-x", position: "0 100%",
            size: "\(points(picture.width)) \(points(picture.height))")
    }

    /// What stands on the horizon, placed from the bar's lower edge.
    static func body(_ body: HorizonBody) -> [Layer] {
        switch body.form {
        case .sun(let core, let corona): return [sun(body, core: core, corona: corona)]
        case .bow(let bands, let band): return bow(body, bands: bands, band: band)
        case .crescent, .glint:
            guard let picture = SceneryPictures.picture(of: body) else { return [] }
            return [
                Layer(
                    image: "url(\"\(picture.address)\")", repeats: "no-repeat",
                    position: "\(points(body.x - body.reach)) 100%",
                    size: "\(points(picture.width)) \(points(picture.height))")
            ]
        }
    }

    /// A sun is a disc with a soft rim inside a corona that is gone by a little over three radii.
    static func sun(_ sun: HorizonBody, core: String, corona: String) -> Layer {
        let stops = sun.sunStops(core: core, corona: corona).map { stop in
            "alpha(\(stop.color), \(share(stop.alpha))) \(percent(stop.at))"
        }
        return Layer(
            image: """
                radial-gradient(circle \(points(sun.reach)) at \(points(sun.x)) \
                \(fromBottom(sun.rise)), \(stops.joined(separator: ", ")))
                """,
            repeats: "no-repeat")
    }

    /// A bow is its bands as hard stops of gradients round its centre, innermost first, with nothing
    /// inside the innermost and nothing past the outermost. Two bands to a gradient, because past
    /// seven stops GTK has no shader for one and draws it as a picture of its own in every frame the
    /// bar is drawn in; each pair starts a little under the one inside it, so no line shows between.
    static func bow(_ bow: HorizonBody, bands: [String], band: Double) -> [Layer] {
        guard bow.radius > 0 else { return [] }
        let alpha = share(bow.alpha)
        let rings = bands.reversed().enumerated().map { place, hex in
            (hex: hex, outer: 1 - Double(bands.count - 1 - place) * band / bow.radius)
        }
        return stride(from: 0, to: rings.count, by: 2).map { first in
            let pair = rings[first..<min(first + 2, rings.count)]
            var inner = rings[first].outer - (band + (first == 0 ? 0 : 0.6)) / bow.radius
            var stops = ["alpha(\(rings[first].hex), 0) \(percent(inner))"]
            for ring in pair {
                let outer = ring.outer == 1 ? 1 - 0.012 : ring.outer
                stops.append("alpha(\(ring.hex), \(alpha)) \(percent(inner))")
                stops.append("alpha(\(ring.hex), \(alpha)) \(percent(outer))")
                inner = ring.outer
            }
            stops.append("alpha(\(pair.last?.hex ?? rings[first].hex), 0) \(percent(inner))")
            return Layer(
                image: """
                    radial-gradient(circle \(points(bow.radius)) at \(points(bow.x)) \
                    \(fromBottom(bow.rise)), \(stops.joined(separator: ", ")))
                    """,
                repeats: "no-repeat")
        }
    }

    /// A delegated card's pattern and its corner's light, as one background.
    static func projected(_ projection: Projection, _ hex: String) -> String {
        let ink = share(projection.share)
        let lamp = """
            radial-gradient(
                    ellipse farthest-corner at 0% 0%, alpha(\(hex), \(share(projection.lamp))), \
            alpha(\(hex), 0) 62%)
            """
        switch projection.pattern {
        case .scanLines:
            return declarations([
                Layer(
                    image: """
                        repeating-linear-gradient(
                                to bottom, alpha(\(hex), \(ink)) 0px, alpha(\(hex), \(ink)) 1px,
                                alpha(\(hex), 0) 1px, alpha(\(hex), 0) \(points(projection.pitch)))
                        """,
                    repeats: "repeat"),
                Layer(image: lamp, repeats: "no-repeat"),
            ])
        case .polkaDots:
            let pitch = projection.pitch
            let dot = """
                radial-gradient(circle \(points(Projection.dotRadius)) at \(points(pitch / 4)) \
                \(points(pitch / 4)), alpha(\(hex), \(ink)) 0%, alpha(\(hex), \(ink)) 70%, \
                alpha(\(hex), 0) 100%)
                """
            let tile = "\(points(pitch)) \(points(pitch))"
            return declarations([
                Layer(image: dot, repeats: "repeat", size: tile),
                Layer(
                    image: dot, repeats: "repeat", position: "\(points(pitch / 2)) \(points(pitch / 2))",
                    size: tile),
                Layer(image: lamp, repeats: "no-repeat"),
            ])
        }
    }

    /// A blade's core: its own colour most of the way to white, which is what a lit bar looks
    /// like at the centre of its own light.
    static func core(of hex: String) -> String {
        Contrast.blend(hex, "#ffffff", 0.55) ?? hex
    }

    /// A height above the box's lower edge, as a position from its top.
    static func fromBottom(_ rise: Double) -> String {
        rise >= 0 ? "calc(100% - \(points(rise)))" : "calc(100% + \(points(-rise)))"
    }

    static func percent(_ unit: Double) -> String { String(format: "%.2f%%", unit * 100) }

    static func points(_ value: Double) -> String { String(format: "%.1fpx", value) }

    static func share(_ value: Double) -> String { String(format: "%.3f", value) }
}

/// The pictures a sky is laid from, painted once per process: a layer's stars, a bank's billows
/// and a moon never change, so neither do their pictures, and a type-size change that rewrites
/// the sheet finds them made. A shape is painted at twice the density it is laid at, so it is
/// sharp on a dense display; a disc is a point and is painted at one.
enum SceneryPictures {
    struct Picture {
        let address: String
        /// Its size in points, which is what the sheet lays it at.
        let width: Double
        let height: Double
    }

    private static let scale = 2
    private nonisolated(unsafe) static var made: [String: Picture] = [:]
    private static let lock = NSLock()

    static func address(of layer: StarField.Layer, in field: StarField) -> String? {
        let key = "stars/\(layer)/\(field.tints(of: layer).joined(separator: ","))"
        return picture(key, scale: layer.pictureScale) {
            field.bitmap(layer, scale: layer.pictureScale)
        }?.address
    }

    static func picture(of bank: CloudBank) -> Picture? {
        picture("clouds/\(bank)", scale: scale) { bank.picture(scale: scale) }
    }

    /// A bank's strip as a picture GTK holds, the caller's to let go of, and its size in points.
    static func texture(of bank: CloudBank) -> (texture: OpaquePointer, width: Double, height: Double)? {
        guard let bitmap = bank.picture(scale: scale),
            let texture = tailscode_rgba_texture(bitmap.rgba, Int32(bitmap.width), Int32(bitmap.height))
        else { return nil }
        return (texture, Double(bitmap.width) / Double(scale), Double(bitmap.height) / Double(scale))
    }

    static func picture(of body: HorizonBody) -> Picture? {
        picture("body/\(body)", scale: scale) { body.picture(scale: scale) }
    }

    private static func picture(
        _ key: String, scale: Int, paint: () -> SceneryBitmap?
    ) -> Picture? {
        lock.lock()
        defer { lock.unlock() }
        if let picture = made[key] { return picture }
        guard let bitmap = paint(), bitmap.width > 0, bitmap.height > 0,
            let text = tailscode_rgba_data_url(bitmap.rgba, Int32(bitmap.width), Int32(bitmap.height))
        else { return nil }
        let picture = Picture(
            address: String(cString: text), width: Double(bitmap.width) / Double(scale),
            height: Double(bitmap.height) / Double(scale))
        g_free(text)
        made[key] = picture
        return picture
    }
}
