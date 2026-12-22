import Foundation

/// The room the Studio is given and what it does with it, said as arithmetic so a desk that draws
/// the stage with GTK widgets and a desk that draws it with anything else cannot disagree about
/// when the shelf is a rail, when the chips fold, or how much of a pane the picture owns.
///
/// Every number is a design decision from the Studio write-up and none is a toolkit's: the shelf
/// is a rail from 900 points of width and a strip above the dock below it, and the chips fold into
/// one Settings control under 520 points of height — or when the room beside a rail is under 560
/// points wide, where they would wrap onto three lines — because a dock of three rows in a short
/// or narrow pane is a dock that has eaten the picture. Those are the design's sizes at the
/// design's text size; a desk that knows what its dock really takes says so, and the picture keeps
/// its least height whatever that comes to: first the chips fold, then the shelf stands aside. It
/// also keeps the chips laid out in any room where folding them would give the picture nothing.
public struct StudioMetrics: Sendable, Equatable {
    public let railMinimumWidth: Double
    public let settingsFoldHeight: Double
    public let settingsFoldWidth: Double
    public let toolbarHeight: Double
    public let railWidth: Double
    public let tileSide: Double
    public let gutter: Double
    public let stageMargin: Double
    public let verbsBand: Double
    public let dockMinimumHeight: Double
    /// The least a picture is worth being shown at.
    public let pictureMinimumHeight: Double
    /// Under this height a room that is also wide has no floor to give the brief, and it stands beside
    /// the picture instead. Zero is a desk that never does.
    public let besideHeight: Double
    public let besideMinimumWidth: Double
    /// The least height a column of tiles is worth its width in, once the brief stands beside.
    public let besideShelfHeight: Double

    public init(
        railMinimumWidth: Double, settingsFoldHeight: Double, settingsFoldWidth: Double = 560,
        toolbarHeight: Double = 0, railWidth: Double, tileSide: Double,
        gutter: Double, stageMargin: Double, verbsBand: Double, dockMinimumHeight: Double,
        pictureMinimumHeight: Double = 160, besideHeight: Double = 0, besideMinimumWidth: Double = 560,
        besideShelfHeight: Double = 240
    ) {
        self.railMinimumWidth = railMinimumWidth
        self.settingsFoldHeight = settingsFoldHeight
        self.settingsFoldWidth = settingsFoldWidth
        self.toolbarHeight = toolbarHeight
        self.railWidth = railWidth
        self.tileSide = tileSide
        self.gutter = gutter
        self.stageMargin = stageMargin
        self.verbsBand = verbsBand
        self.dockMinimumHeight = dockMinimumHeight
        self.pictureMinimumHeight = pictureMinimumHeight
        self.besideHeight = besideHeight
        self.besideMinimumWidth = besideMinimumWidth
        self.besideShelfHeight = besideShelfHeight
    }

    /// A pane among panes: the same Studio, measured by the room it has, with a bar of its own
    /// above the stage for the machine pill.
    public static let pane = StudioMetrics(
        railMinimumWidth: 900, settingsFoldHeight: 520, settingsFoldWidth: 560, toolbarHeight: 40,
        railWidth: 112, tileSide: 88, gutter: 8, stageMargin: 24, verbsBand: 52,
        dockMinimumHeight: 96)

    /// The Studio in a window of its own, whose header carries the pill.
    public static let window = StudioMetrics(
        railMinimumWidth: 900, settingsFoldHeight: 520, settingsFoldWidth: 560, toolbarHeight: 0,
        railWidth: 112, tileSide: 88, gutter: 8, stageMargin: 24, verbsBand: 52,
        dockMinimumHeight: 96)

    /// The Studio inside the sheet, whose folds are measured against the sheet rather than the
    /// window: the shelf is a strip under 960 points of sheet width and the chips move into
    /// Settings under 760 points of sheet height, because the sheet's own toolbar has already spent
    /// 44 points of the room before the stage is given any.
    public static let sheet = StudioMetrics(
        railMinimumWidth: 960, settingsFoldHeight: 760, settingsFoldWidth: 560, toolbarHeight: 0,
        railWidth: 112, tileSide: 88, gutter: 8, stageMargin: 24, verbsBand: 52,
        dockMinimumHeight: 96)

    /// A strip is one row of tiles and the gutters above and below it.
    public var stripHeight: Double { tileSide + gutter * 2 }

    /// The stage with the least picture on it: its margins, its verbs and that picture.
    public var stageMinimumHeight: Double { pictureMinimumHeight + stageMargin * 2 + verbsBand }

    /// What a pane this wide leaves the stage and the dock beside a rail, or all of it without one.
    public func beside(_ width: Double) -> Double {
        width - (width >= railMinimumWidth ? railWidth : 0)
    }
}

/// What the dock takes of a pane's height, with its chips laid out in lines and with them folded
/// into one control. Only the desk can say: the words are set at the size somebody reads at, and the
/// chips break into as many lines as the width makes of them.
public struct StudioDockRoom: Sendable, Equatable {
    public let laidOut: Double
    public let folded: Double

    public init(laidOut: Double, folded: Double) {
        self.laidOut = laidOut
        self.folded = folded
    }
}

public struct StudioSize: Sendable, Equatable {
    public let width: Double
    public let height: Double

    public init(width: Double, height: Double) {
        self.width = width
        self.height = height
    }
}

public enum StudioShelfPlacement: Sendable, Equatable {
    case rail
    case strip
    /// Nowhere: the pane is so short that a strip would leave no picture to stand beside.
    case away
}

public enum StudioChipPlacement: Sendable, Equatable {
    case row
    case settings
}

public enum StudioBriefPlacement: Sendable, Equatable {
    /// Across the foot, under the picture.
    case floor
    /// A column of its own next to the picture, in a room with width to spare and no height: a phone on
    /// its side, or a small tablet on its side with a keyboard on the screen.
    case beside
}

/// Where the shelf and the brief stand and whether the chips are laid out, given the room.
public struct StudioArrangement: Sendable, Equatable {
    public let shelf: StudioShelfPlacement
    public let chips: StudioChipPlacement
    public let brief: StudioBriefPlacement

    public init(
        shelf: StudioShelfPlacement, chips: StudioChipPlacement, brief: StudioBriefPlacement = .floor
    ) {
        self.shelf = shelf
        self.chips = chips
        self.brief = brief
    }

    /// - Parameters:
    ///   - dock: what the dock would take in either form, from a desk that has measured it.
    ///   - isBare: whether the shelf has nothing on it and nothing to say but that. The stage says so
    ///     too and offers what to do about it, so a strip leaves it the room.
    public static func resolve(
        width: Double, height: Double, dock: StudioDockRoom? = nil, isBare: Bool = false,
        metrics: StudioMetrics = .pane
    ) -> StudioArrangement {
        if height < metrics.besideHeight, width >= metrics.besideMinimumWidth {
            let standsAside = isBare || height < metrics.besideShelfHeight
            return StudioArrangement(shelf: standsAside ? .away : .rail, chips: .row, brief: .beside)
        }
        let rail = width >= metrics.railMinimumWidth
        let strip = rail || isBare ? 0 : metrics.stripHeight
        let folds = height < metrics.settingsFoldHeight
            || metrics.beside(width) < metrics.settingsFoldWidth
        guard let dock else {
            return StudioArrangement(
                shelf: rail ? .rail : isBare ? .away : .strip, chips: folds ? .settings : .row)
        }
        let room = height - metrics.toolbarHeight - metrics.stageMinimumHeight
        let gives = dock.laidOut > dock.folded
        let chips: StudioChipPlacement =
            gives && (folds || room - strip < dock.laidOut) ? .settings : .row
        let spent = chips == .row ? dock.laidOut : dock.folded
        return StudioArrangement(
            shelf: rail ? .rail : isBare || room - strip < spent ? .away : .strip, chips: chips)
    }
}

/// How the pane's height and width divide between the stage and everything that is not the stage,
/// and the rectangle a picture of a given shape lands in. The finished picture arrives into the
/// rectangle the sketch used because both are this one answer for the same aspect — decided before
/// the render starts and never recomputed from what arrived.
public struct StudioStageGeometry: Sendable, Equatable {
    public let stage: StudioSize
    public let picture: StudioSize?

    /// How much of the pane's height the stage owns, for the claim that it is the point.
    public func share(of pane: StudioSize) -> Double {
        guard pane.height > 0 else { return 0 }
        return stage.height / pane.height
    }

    /// - Parameters:
    ///   - pane: the room the whole Studio has.
    ///   - dockHeight: the brief dock as it stands, which the stage reserves rather than runs under.
    ///   - aspect: the picture's width over its height, or nil when there is no picture yet.
    public static func resolve(
        pane: StudioSize, dockHeight: Double, arrangement: StudioArrangement, aspect: Double?,
        metrics: StudioMetrics = .pane
    ) -> StudioStageGeometry {
        let across = pane.width - (arrangement.shelf == .rail ? metrics.railWidth : 0)
        let strip = arrangement.shelf == .strip ? metrics.stripHeight : 0
        let down = max(
            0, pane.height - metrics.toolbarHeight - max(dockHeight, metrics.dockMinimumHeight) - strip)
        let stage = StudioSize(width: max(0, across), height: down)
        guard let aspect, aspect > 0 else {
            return StudioStageGeometry(stage: stage, picture: nil)
        }
        let room = StudioSize(
            width: max(0, stage.width - metrics.stageMargin * 2),
            height: max(0, stage.height - metrics.stageMargin * 2 - metrics.verbsBand))
        return StudioStageGeometry(stage: stage, picture: fit(aspect: aspect, in: room))
    }

    /// The largest rectangle of this shape that fits inside the room.
    public static func fit(aspect: Double, in room: StudioSize) -> StudioSize {
        guard aspect > 0, room.width > 0, room.height > 0 else {
            return StudioSize(width: 0, height: 0)
        }
        let widthLimited = StudioSize(width: room.width, height: room.width / aspect)
        if widthLimited.height <= room.height { return widthLimited }
        return StudioSize(width: room.height * aspect, height: room.height)
    }
}

/// What one chip in the dock says: its label and its value, always both, so a chip is read the
/// same way by eye and by a screen reader and never clipped to half of itself.
public struct StudioChipReading: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, Equatable, CaseIterable {
        case engine
        case aspect
        case size
        case detail
        case cutout
        case avoid
        case seed
        case reference
        case craft
        case length
        case smoothness
        case sound
    }

    public let id: Kind
    public let label: String
    public let value: String
    public let isOn: Bool
    public let isEnabled: Bool
    /// What is wrong with the value, said — the engine whose files the machine lacks.
    public let warning: String?

    public init(
        id: Kind, label: String, value: String, isOn: Bool = false, isEnabled: Bool = true,
        warning: String? = nil
    ) {
        self.id = id
        self.label = label
        self.value = value
        self.isOn = isOn
        self.isEnabled = isEnabled
        self.warning = warning
    }

    public var accessibility: String {
        let spoken = value.isEmpty ? label : label.isEmpty ? value : "\(label), \(value)"
        guard let warning else { return spoken }
        return "\(spoken). \(warning)"
    }
}

public enum StudioChips {
    /// Core's decisions in the order a picture is made from them, then the ones that are not
    /// values that walk — cutout, avoid, seed, the references — then the craft menu. A chip that
    /// would change nothing is disabled rather than removed, so the row never moves under the
    /// pointer.
    public static func image(for slot: ImageGenSlot, sighting: ImageGenSighting?)
        -> [StudioChipReading]
    {
        var chips: [StudioChipReading] = []
        for field in ImageGenField.allCases {
            let value: String
            switch field {
            case .engine: value = slot.engine.label
            case .aspect:
                value = slot.applies(field) ? slot.aspect.ratioLabel : ImageGenWords.aspectOriginal
            default: value = slot.value(of: field)
            }
            var warning: String?
            if field == .engine, let sighting, sighting.reachable, !sighting.available(slot.engine) {
                warning = ImageGenWords.engineUnavailable(
                    slot.engine, missing: sighting.missing(for: slot.engine).count)
            }
            chips.append(
                StudioChipReading(
                    id: kind(of: field), label: field.label, value: value,
                    isEnabled: slot.applies(field), warning: warning))
        }
        chips.append(
            StudioChipReading(
                id: .cutout, label: "", value: ImageGenWords.cutoutTitle,
                isOn: slot.cutout && slot.cutoutApplies, isEnabled: slot.cutoutApplies))
        let avoid = slot.negative.trimmingCharacters(in: .whitespacesAndNewlines)
        chips.append(
            StudioChipReading(
                id: .avoid, label: ImageGenWords.avoidTitle,
                value: avoid.isEmpty ? "…" : avoid.ellipsized(to: 18), isOn: !avoid.isEmpty,
                isEnabled: slot.negativeApplies))
        chips.append(
            StudioChipReading(
                id: .seed, label: Localized.text("Seed"),
                value: slot.seed.held.map(ImageGenSeed.short) ?? Localized.text("rolls"),
                isOn: slot.seed.isHeld))
        let held = slot.references.count
        chips.append(
            StudioChipReading(
                id: .reference, label: "",
                value: held == 0
                    ? ImageGenWords.attachTitle
                    : held == 1 ? ImageGenWords.attachMoreTitle : ImageGenWords.attachedCount(held),
                isOn: held > 0, isEnabled: held < ImageGenSlot.referenceLimit))
        chips.append(StudioChipReading(id: .craft, label: "", value: ImageGenBrief.craftTitle))
        return chips
    }

    /// The forge's decisions as the same kind of chip: size, length, smoothness, what is heard,
    /// what to avoid and the seed. They stay live while a render is out: it went with the recipe as
    /// it stood, and what is chosen meanwhile is the next one's.
    public static func forge(for board: ForgeBoard) -> [StudioChipReading] {
        let avoid = board.recipe.negative.trimmingCharacters(in: .whitespacesAndNewlines)
        let sound = board.recipe.sound.trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            StudioChipReading(
                id: .size, label: ForgeField.size.label, value: board.value(of: .size)),
            StudioChipReading(
                id: .length, label: ForgeField.seconds.label, value: board.value(of: .seconds)),
            StudioChipReading(
                id: .smoothness, label: ForgeField.fps.label, value: board.value(of: .fps)),
            StudioChipReading(
                id: .sound, label: ForgeField.sound.label,
                value: sound.isEmpty ? StudioWords.soundAuto : sound.ellipsized(to: 18),
                isOn: !sound.isEmpty),
            StudioChipReading(
                id: .avoid, label: ForgeField.negative.label,
                value: avoid.isEmpty ? "…" : avoid.ellipsized(to: 18), isOn: !avoid.isEmpty),
            StudioChipReading(
                id: .seed, label: ForgeField.seed.label, value: board.value(of: .seed)),
        ]
    }

    private static func kind(of field: ImageGenField) -> StudioChipReading.Kind {
        switch field {
        case .engine: return .engine
        case .aspect: return .aspect
        case .size: return .size
        case .detail: return .detail
        }
    }
}

/// The machine pill: the one place the Studio says where the work happens and whether it can.
public struct StudioMachinePill: Sendable, Equatable {
    public enum Tone: Sendable, Equatable {
        case unknown
        case ready
        case working
        case quiet
        case danger
    }

    public let machine: String
    public let state: String?
    public let version: String?
    public let tone: Tone

    public init(machine: String, state: String?, version: String?, tone: Tone) {
        self.machine = machine
        self.state = state
        self.version = version
        self.tone = tone
    }

    /// Whether the dot breathes: only while a job runs. Everything settled holds perfectly still.
    public var breathes: Bool { tone == .working }

    public var line: String {
        [machine, state, version].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// What the machine says it can do right now, read from the last look at it and never guessed:
    /// a machine nobody has looked at has no state to wear, and one that did not answer is asleep
    /// rather than gone, because ComfyUI is socket-activated and stops itself when idle.
    public static func image(
        machine: String, sighting: ImageGenSighting?, engine: ImageGenEngine, painting: Bool
    ) -> StudioMachinePill {
        let version = sighting?.version.map { "\(ImageGenMachineWords.versionLabel) \($0)" }
        guard let sighting else {
            return StudioMachinePill(
                machine: machine, state: nil, version: nil, tone: painting ? .working : .unknown)
        }
        guard sighting.reachable else {
            return StudioMachinePill(
                machine: machine, state: Localized.text("asleep"), version: nil,
                tone: painting ? .working : .quiet)
        }
        if sighting.available(engine) {
            return StudioMachinePill(
                machine: machine, state: Localized.text("%@ ready", engine.label), version: version,
                tone: painting ? .working : .ready)
        }
        let ready = sighting.readyEngines
        let state: String
        if ready.isEmpty {
            state = Localized.text("No engine has all its files")
        } else {
            state = Localized.text(
                "%@ only — %@ files missing", ready.map(\.label).joined(separator: ", "),
                engine.label)
        }
        return StudioMachinePill(
            machine: machine, state: state, version: version, tone: painting ? .working : .danger)
    }
}

/// A clip's progress, drawn as one segment per pass of the graph rather than as one bar that
/// crosses two samplers: the sampler counts to eight, resets and counts to four, so a single bar
/// over it would either jump or lie.
public enum StudioProgress {
    /// First pass, second pass — each as a fraction of itself. Nil when the machine is not saying
    /// which node is working, in which case the caller draws the one bar it has.
    public static func passes(running: String?, step: Int, steps: Int) -> [Double]? {
        guard let running else { return nil }
        let within = steps > 0 ? min(1, max(0, Double(step) / Double(steps))) : 0
        switch running {
        case "unet", "clip", "vae_v", "vae_a", "upscaler", "pos", "neg", "cond", "still", "reel",
            "frames", "last", "prep", "start1", "start2":
            return [0, 0]
        case "pass1": return [within, 0]
        case "up": return [1, 0]
        case "pass2": return [1, within]
        case "pixels", "audio", "video", "save": return [1, 1]
        default: return nil
        }
    }
}

/// The words the Studio adds to Core's: the few sentences that belong to the arrangement rather
/// than to a decision or a state, held here so every desk says them the same way.
public enum StudioWords {
    public static func heldFromShelf(machine: String) -> String {
        Localized.text("Held from %@'s shelf, dimmed", machine)
    }

    public static var dropTitle: String {
        Localized.text("Describe a picture, or drop one here to edit")
    }

    public static var dropBody: String { Localized.text("Or start from one of these") }

    public static var nothingSent: String {
        Localized.text("Nothing was sent. Your words are still in the box.")
    }

    public static var settingsTitle: String { Localized.text("Settings") }

    /// What the sound chip says before anything is asked for: the model decides.
    public static var soundAuto: String { Localized.text("Auto") }

    /// A clip's length as a clock, which is how a poster wears it: 0:05, 1:12.
    public static func duration(_ seconds: Int) -> String {
        let whole = max(0, seconds)
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    public static var dragOutHint: String { Localized.text("Drag out to save") }

    public static var startFromTitle: String { Localized.text("Start from") }

    public static var startFromHint: String {
        Localized.text("A picture to edit: choose a file, paste, or take one from the machine's shelf")
    }

    public static func shelfTileLabel(words: String, facts: String) -> String {
        facts.isEmpty ? words : "\(words). \(facts)"
    }
}

/// The Studio's own rules, checked headlessly from both desktops' `--selftest`.
public enum StudioLayoutCheck {
    public static func run() -> [String] {
        var failures: [String] = []
        func expect(_ condition: Bool, _ label: String) {
            if !condition { failures.append(label) }
        }

        let wide = StudioArrangement.resolve(width: 1180, height: 820)
        expect(wide.shelf == .rail && wide.chips == .row, "a roomy pane gets a rail and a row of chips")
        expect(
            StudioArrangement.resolve(width: 900, height: 700).shelf == .rail,
            "the rail starts at exactly 900 points")
        expect(
            StudioArrangement.resolve(width: 899, height: 700).shelf == .strip,
            "and one point less is a strip above the dock")
        expect(
            StudioArrangement.resolve(width: 1000, height: 520).chips == .row,
            "520 points tall still holds the chips")
        expect(
            StudioArrangement.resolve(width: 1000, height: 519).chips == .settings,
            "and one point less folds them into Settings")
        expect(
            StudioArrangement.resolve(width: 559, height: 700).chips == .settings
                && StudioArrangement.resolve(width: 560, height: 700).chips == .row,
            "a pane under 560 points wide folds them too, where they would wrap onto three lines")
        expect(
            StudioArrangement.resolve(width: 900, height: 700).chips == .row,
            "but the room beside a rail is what counts: 788 points holds them")

        let dock = StudioDockRoom(laidOut: 210, folded: 130)
        expect(
            StudioArrangement.resolve(width: 700, height: 700, dock: dock).chips == .row,
            "a dock that leaves the picture its height keeps its chips")
        expect(
            StudioArrangement.resolve(width: 700, height: 600, dock: dock)
                == StudioArrangement(shelf: .strip, chips: .settings),
            "a taller dock than the design's folds them while the pane is still tall enough by number")
        expect(
            StudioArrangement.resolve(width: 700, height: 480, dock: dock).shelf == .away,
            "and the shelf stands aside before the picture is squeezed out")
        expect(
            StudioArrangement.resolve(width: 1000, height: 480, dock: dock).shelf == .rail,
            "a rail costs no height, so it stays")

        let pane = StudioSize(width: 1180, height: 820)
        let geometry = StudioStageGeometry.resolve(
            pane: pane, dockHeight: 132, arrangement: wide, aspect: 1.5)
        expect(geometry.share(of: pane) >= 0.6, "the stage owns at least 60% of a normal pane")
        if let picture = geometry.picture {
            expect(
                abs(picture.width / picture.height - 1.5) < 0.001,
                "the picture keeps its shape inside the stage")
            expect(
                picture.height <= geometry.stage.height - 48 - 52,
                "and leaves the verbs and the margins their room")
        } else {
            failures.append("a picture shape lands in a rectangle")
        }
        let narrow = StudioArrangement.resolve(width: 600, height: 700)
        let strip = StudioStageGeometry.resolve(
            pane: StudioSize(width: 600, height: 700), dockHeight: 132, arrangement: narrow,
            aspect: nil)
        expect(strip.picture == nil, "no shape, no rectangle")
        expect(
            strip.stage.height == 700 - StudioMetrics.pane.toolbarHeight - 132 - StudioMetrics.pane.stripHeight,
            "a strip takes its height from the stage, and a rail its width")

        expect(StudioWords.duration(5) == "0:05", "a five second clip wears 0:05")
        expect(StudioWords.duration(72) == "1:12", "and a minute and twelve wears 1:12")
        expect(StudioWords.duration(-3) == "0:00", "a length is never negative")

        let forged = StudioChips.forge(for: ForgeBoard(recipe: ForgeRecipe(prompt: "a cat", seconds: 5)))
        expect(
            forged.map(\.id) == [.size, .length, .smoothness, .sound, .avoid, .seed],
            "the forge's chips are its own decisions in the order a clip is made from them")
        expect(
            forged.first(where: { $0.id == .length })?.accessibility == "Length, 5s",
            "every forge chip is read as its label and its value too")
        expect(
            forged.first(where: { $0.id == .sound })?.value == StudioWords.soundAuto,
            "a clip nobody described the sound of lets the model decide, and says so")

        var slot = ImageGenSlot(endpoint: ImageGenEndpoint(host: "arch"))
        let chips = StudioChips.image(for: slot, sighting: nil)
        expect(
            chips.prefix(4).map(\.id) == [.engine, .aspect, .size, .detail],
            "the chips begin with Core's own field list, in its order")
        expect(
            chips.allSatisfy { !$0.accessibility.isEmpty }
                && chips.first?.accessibility == "Engine, Quality",
            "every chip is read as its label and its value")
        slot.setEngine(.fast)
        expect(
            StudioChips.image(for: slot, sighting: nil).first(where: { $0.id == .detail })?.isEnabled
                == false,
            "a decision that changes nothing is disabled rather than removed")
        slot.setEngine(.quality)
        let halfDressed = ImageGenSighting(
            host: "arch:8188", reachable: true, missingModels: ["diffusion_models/qwen_image_2.1_int8_convrot.safetensors"])
        expect(
            StudioChips.image(for: slot, sighting: halfDressed).first?.warning != nil,
            "the engine chip wears the warning when the machine lacks its files")

        let well = ImageGenSighting(host: "arch:8188", reachable: true, version: "0.36")
        expect(
            StudioMachinePill.image(machine: "arch", sighting: well, engine: .quality, painting: false)
                .line == "arch · Quality ready · ComfyUI 0.36",
            "a well machine reads its name, its engine and its version")
        expect(
            StudioMachinePill.image(machine: "arch", sighting: well, engine: .quality, painting: true)
                .breathes,
            "the dot breathes while a job runs")
        expect(
            !StudioMachinePill.image(machine: "arch", sighting: well, engine: .quality, painting: false)
                .breathes,
            "and holds perfectly still the moment it settles")
        expect(
            StudioMachinePill.image(
                machine: "arch", sighting: halfDressed, engine: .quality, painting: false
            ).tone == .danger,
            "a machine that cannot paint the chosen engine wears the failure tone")
        expect(
            StudioMachinePill.image(
                machine: "arch", sighting: ImageGenSighting(host: "arch:8188", reachable: false),
                engine: .quality, painting: false
            ).tone == .quiet,
            "one that did not answer is asleep, not gone")
        expect(
            StudioMachinePill.image(machine: "arch", sighting: nil, engine: .quality, painting: false)
                .line == "arch",
            "a machine nobody has looked at is named and not described")

        expect(
            StudioProgress.passes(running: "pass1", step: 4, steps: 8) == [0.5, 0],
            "the first pass fills the first segment")
        expect(
            StudioProgress.passes(running: "pass2", step: 3, steps: 4) == [1, 0.75],
            "the second fills the second, the first already whole")
        expect(
            StudioProgress.passes(running: "save", step: 0, steps: 0) == [1, 1],
            "writing the file is both passes done")
        expect(
            StudioProgress.passes(running: nil, step: 3, steps: 4) == nil,
            "and a machine that names no node leaves the one bar")
        return failures
    }
}
