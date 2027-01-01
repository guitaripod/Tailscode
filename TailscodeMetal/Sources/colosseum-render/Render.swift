import Foundation
import TailscodeCore

#if canImport(TailscodeMetal)
import TailscodeMetal
private typealias Scribe = CoreTextScribe
#else
import ColosseumGL
private typealias Scribe = PangoScribe
#endif

/// Draws the Colosseum with nobody looking: a demo's war run to the moments asked for, each saved as
/// a picture, or a stretch of it timed.
struct Order {
    var size = (width: 1800.0, height: 1100.0)
    var scale = 1.0
    var moments = [6.0]
    var out = "/tmp/colosseum.png"
    var agents = 6
    /// Whether every agent is of the first one's model, as in a house that only ever runs one.
    var areTwins = false
    var theme = AppTheme.farReach
    var insets = ColosseumScreen.Insets()
    var fold: ColosseumScreen.Fold?
    var rail: ColosseumScreen.Rail?
    var hour = 23.0
    var touch = false
    /// Whether it is the small window somebody only glances into.
    var glimpses = false
    /// How much of a small window's foot melts away.
    var melts = 0.0
    var beat = 0
    var scene: String?
    var fps = 30.0
    var parts: String?
    var bench = 0.0
    var weighs = false
    /// Whether the frames are only laid out and never drawn, for what they cost the processor.
    var isDry = false
    var enters: ColosseumRect?
    var leaves: Double?
    /// How round the small window is it enters from, where it is one.
    var window: Double?
    var fight = ColosseumStyle.Fight.lively
    var text = 1.0
    var tools: [ColosseumControl.Kind] = [.more, .close]
    var answer: ColosseumAnswer?
    var room = ColosseumRoom.board
    /// Who is fought, how much is left of it and how many helpers everybody has besides their own.
    var boss = RaidBoss.regression
    var life = 1.0
    /// Which way somebody walks round the raid the whole time.
    var walk = [0.0, 0.0]
    /// The most pixels the fight is drawn in.
    var budget: Double?
    var helpers = 0
    /// When the first of them comes and when all of them are gone again, and when the next room is gone to.
    var comes = -1.0
    var goes = Double.infinity
    var swaps = Double.infinity
    var sound = RaidSoundSetting.standard

    private static let answers: [String: ColosseumAnswer] = [
        "hint": .hint, "approving": .sending(allow: true), "denying": .sending(allow: false), "approved": .sent(allow: true), "denied": .sent(allow: false),
        "failed": .failed("The server did not answer. Nothing was approved."),
    ]

    /// Has a house wear another character, and one in its corner, for this picture alone:
    /// `claude=hermes+byteDance`.
    private static func dress(_ words: String) {
        let sides = words.split(separator: "=").map(String.init)
        let worn = (sides.last ?? "").split(separator: "+").map(String.init)
        guard sides.count == 2, let house = BrandMark(rawValue: sides[0]), let mark = worn.first.flatMap(BrandMark.init(rawValue:)) else {
            fail("no icon in \(words)")
        }
        let badge = worn.dropFirst().first.flatMap(BrandMark.init(rawValue:))
        MarkLookStore.update { $0.set(MarkChoice(mark: mark, badge: badge.map(MarkChoice.Badge.mark) ?? .automatic), for: .house(house)) }
    }

    /// Has every model wear its piece of a pack, or a few out of every pack, for this picture alone: `chess`, `mix`.
    private static func wear(_ word: String) {
        guard let looks = MarkLooks.staged(word) else { fail("no pack named \(word)") }
        MarkLookStore.pose(looks)
    }

    init(_ arguments: [String]) {
        MarkLookStore.pose(.automatic)
        var rest = arguments[...]
        func numbers(_ text: String, _ mark: Character) -> [Double] { text.split(separator: mark).compactMap { Double($0) } }
        while let word = rest.popFirst() {
            let value = rest.first ?? ""
            switch word {
            case "--size":
                let parts = numbers(value, "x")
                if parts.count == 2 { size = (parts[0], parts[1]) }
            case "--scale": scale = Double(value) ?? 1
            case "--at": moments = numbers(value, ",")
            case "--out": out = value
            case "--agents": agents = Int(value) ?? 6
            case "--theme": theme = AppTheme.all.first { $0.id == value } ?? .farReach
            case "--insets":
                let parts = numbers(value, ",")
                if parts.count == 4 { insets = .init(top: parts[0], left: parts[1], bottom: parts[2], right: parts[3]) }
            case "--fold":
                let parts = value.split(separator: ":")
                let bend = numbers(String(parts.last ?? ""), "-")
                if bend.count == 2 { fold = parts.first == "book" ? .book(bend[0]...bend[1]) : .laptop(bend[0]...bend[1]) }
            case "--rail":
                let parts = value.split(separator: ":")
                if let camera = Double(parts.last ?? "") { rail = .init(isLeft: parts.first == "left", camera: camera) }
            case "--hour": hour = Double(value) ?? 23
            case "--touch": touch = true; continue
            case "--glimpse": glimpses = true; continue
            case "--icon": Self.dress(value)
            case "--pack": Self.wear(value)
            case "--beat": beat = Int(value) ?? 0
            case "--scene": scene = value
            case "--fps": fps = Double(value) ?? 30
            case "--parts": parts = value
            case "--bench": bench = Double(value) ?? 5
            case "--weigh": weighs = true; continue
            case "--dry": isDry = true; continue
            case "--enter":
                let parts = numbers(value, ",")
                if parts.count == 4 { enters = ColosseumRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3]) }
            case "--window": window = Double(value)
            case "--leave": leaves = Double(value)
            case "--melt": melts = Double(value) ?? 0
            case "--fight": fight = ColosseumStyle.Fight(rawValue: value) ?? .lively
            case "--text": text = Double(value) ?? 1
            case "--answer": answer = Self.answers[value]
            case "--raid": room = .raid; boss = RaidBoss(rawValue: value) ?? .regression
            case "--hunt": room = .hunt; continue
            case "--twins": areTwins = true; continue
            case "--life": life = Double(value) ?? 1
            case "--budget": budget = Double(value)
            case "--walk": walk = numbers(value, ",")
            case "--helpers": helpers = Int(value) ?? 0
            case "--comes": comes = Double(value) ?? 0
            case "--goes": goes = Double(value) ?? 0
            case "--swap": swaps = Double(value) ?? 0
            case "--muted": sound.enabled = false; continue
            case "--tools": tools = Array([.more, .close].suffix(Int(value) ?? 2))
            default: fail("unknown word \(word)")
            }
            rest = rest.dropFirst()
        }
    }

    /// The shaders, each part taken from a file of its name in the folder where there is one; nil for
    /// the ones built in.
    var shaders: [(name: String, text: String)]? {
        guard let parts else { return nil }
        return ColosseumShaders.parts.map { part in
            (part.name, (try? String(contentsOfFile: parts + "/" + part.name + ".txt", encoding: .utf8)) ?? part.text)
        }
    }
}

/// Has the raid's art and the sculpted characters read from the checkout this was built in, unless other folders are
/// named: the files are compiled into the apps and not into this, and without them there is no boss, no army and
/// everybody is flat.
func findArt() {
    let shelves = [("TAILSCODE_RAID_ART", "CRaidArt", "boss"), ("TAILSCODE_CAST_ART", "CCastArt", "small")]
    for (name, target, part) in shelves where ProcessInfo.processInfo.environment[name] == nil {
        var folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent(), found = false
        while folder.path != "/", !found {
            let art = folder.appendingPathComponent("TailscodeCore/Sources/\(target)").path
            found = FileManager.default.fileExists(atPath: art + "/" + part)
            if found { setenv(name, art, 1) }
            folder.deleteLastPathComponent()
        }
        if !found { FileHandle.standardError.write(Data("no art in \(target): name its folder in \(name)\n".utf8)) }
    }
}

func fail(_ words: String) -> Never {
    FileHandle.standardError.write(Data((words + "\n").utf8))
    exit(2)
}

/// The world stepped through the order's time, frame by frame, as a client would draw it: what is
/// baked and uploaded is in the frames themselves, so none of them can be left out.
struct Show {
    let order: Order
    let darkroom: ColosseumDarkroom
    private var seen: ColosseumStill?
    let world: ColosseumWorld
    var screen: ColosseumScreen
    let day: Date
    var style = ColosseumStyle.standard
    var previous: AgentWall?
    var words = 0.0
    /// What each frame of a stretch that is timed took on this side, and when it was, in the order they came.
    var costs: [(seconds: Double, time: Double)] = []
    var readings = 0
    /// The frame drawn last, whole.
    var last: ColosseumFrame?

    private static let origin = 100.0
    /// How long a stretch that is timed goes on at the clock's own pace before it is: what is read and painted beside
    /// the frames is then there, as it is for somebody who looks.
    private static let settles = 4.0
    private static let paints = 0.3

    init(_ order: Order) {
        self.order = order
        findArt()
        seen = Self.glimpse(order)
        let started = Date()
        do { darkroom = try ColosseumDarkroom(parts: order.shaders ?? ColosseumShaders.parts) } catch { fail("\(error)") }
        print("programs built in \(Int(Date().timeIntervalSince(started) * 1000)) ms on \(darkroom.name)")
        screen = ColosseumScreen(
            width: order.size.width, height: order.size.height, scale: order.scale, insets: order.insets, fold: order.fold, rail: order.rail, tools: order.tools,
            textScale: order.text, touch: order.touch, isGlimpse: order.glimpses)
        style.fight = order.fight
        let ledger = RaidLedger()
        ledger.set(order.boss, life: order.life)
        world = ColosseumWorld(scribe: Scribe(), ledger: ledger, isPatient: order.bench == 0)
        world.budget = order.budget
        if order.glimpses, let round = order.window { world.trim(to: round) }
        if order.glimpses { world.melt(order.melts) }
        style.room = order.room
        day = Calendar.current.startOfDay(for: Date()).addingTimeInterval(order.hour * 3600)
    }

    private mutating func reading(at time: Double) -> ColosseumReading {
        let now = day.addingTimeInterval(time)
        var wall: AgentWall
        if let scene = order.scene {
            wall = AgentDemo.wallScenes(now: now).first { $0.name == scene }?.wall ?? AgentDemo.wall(now: now)
        } else {
            let isHere = time >= order.comes && time < order.goes
            wall = AgentDemo.colosseumWall(
                now: now, beat: order.beat + Int(time / AgentDemo.colosseumBeat), agents: isHere ? order.agents : 0, helpers: order.helpers, previous: previous)
            previous = wall
        }
        if order.areTwins { wall = AgentDemo.twins(wall) }
        style.room = time >= order.swaps ? order.room.next : order.room
        screen.tools = ColosseumControl.Kind.corner(of: style.room, sound: order.sound, own: order.tools)
        let answers = order.answer.map { answer in Dictionary(uniqueKeysWithValues: wall.tiles.map { ($0.id, answer) }) } ?? [:]
        return ColosseumReading(wall: wall, hour: AgentDemo.hour(now: now), theme: order.theme, screen: screen, style: style, now: now, answers: answers)
    }

    /// What is to be seen in the small window it comes out of. It is drawn before anything else, because a second
    /// darkroom takes the graphics library away from the first on Linux.
    private static func glimpse(_ order: Order) -> ColosseumStill? {
        guard order.window != nil, let from = order.enters else { return nil }
        var small = order
        (small.size, small.glimpses, small.enters, small.leaves, small.window) = ((from.width, from.height), true, nil, nil, nil)
        (small.insets, small.moments, small.out, small.weighs) = (.init(left: 10, right: 10), [3], order.out + ".window.png", false)
        var show = Show(small)
        show.run()
        return show.darkroom.still()
    }

    /// What it comes out of.
    private func opening() -> ColosseumPort? {
        guard let corner = order.window, order.enters != nil else { return nil }
        world.glance(seen)
        return ColosseumPort(corner: corner, line: 1 / order.scale, tint: SIMD4(1, 1, 1, 0.28))
    }

    /// Has the world painted before it sets out of `window`, as a finger that comes down on it has.
    private mutating func paint(on origin: ColosseumRect, of window: ColosseumPort) {
        world.passage { $0.wait(on: origin, of: window) }
        let frames = Int(Self.paints * order.fps)
        for n in 0..<frames {
            let time = Double(n - frames) / order.fps
            if n == 0 { world.read(reading(at: time), at: Self.origin + time) }
            world.draw(at: Self.origin + time) { darkroom.expose($0) }
        }
        world.passage { $0.enter(from: origin, of: window, at: Self.origin) }
    }

    mutating func run() {
        let window = opening()
        if order.enters != nil || order.leaves != nil {
            world.passage {
                $0 = order.enters == nil ? .open : ColosseumPassage()
                if let from = order.enters { $0.enter(from: from, of: window, at: Self.origin) }
            }
            if let from = order.enters, let window { paint(on: from, of: window) }
        }
        var nextReading = 0.0, time = 0.0
        var hasLeft = false
        let isTimed = order.bench > 0, last = isTimed ? Self.settles + order.bench : (order.moments.max() ?? 0)
        var hasSettled = !isTimed
        var moments = order.moments.sorted()
        _ = darkroom.gpuTime()
        while time <= last + 0.0001 {
            if !hasSettled, time >= Self.settles {
                hasSettled = true
                darkroom.finish()
                _ = darkroom.gpuTime()
                (costs, words, readings) = ([], 0, 0)
            }
            if time >= nextReading {
                let next = reading(at: time), start = Date()
                world.read(next, at: Self.origin + time)
                words += Date().timeIntervalSince(start)
                readings += 1
                nextReading += AgentDemo.colosseumBeat
            }
            if let leaves = order.leaves, time >= leaves, !hasLeft {
                hasLeft = true
                world.glance(seen)
                world.passage { $0.leave(to: order.enters ?? ColosseumRect(x: 40, y: 40, width: 36, height: 36), of: window, at: Self.origin + time) }
            }
            draw(at: time)
            while let moment = moments.first, order.bench == 0, time >= moment - 0.0001 {
                moments.removeFirst()
                let name = String(format: "-%05.2f.png", moment)
                let path = order.moments.count == 1 ? order.out : order.out.replacingOccurrences(of: ".png", with: name)
                print(darkroom.save(to: path) ? path : "could not write \(path)")
            }
            if !hasSettled { Thread.sleep(forTimeInterval: 1 / order.fps) }
            time += 1 / order.fps
        }
        darkroom.finish()
        let sorted = costs.map(\.seconds).sorted(), worst = costs.max { $0.seconds < $1.seconds }
        func share(_ part: Double) -> Double { sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * part))] * 1000 }
        print(
            String(
                format: "%d frames, %.3f ms each on this side (half under %.3f, 95 of 100 under %.3f, 99 under %.3f, worst %.1f at %.2f s), %.3f ms on the GPU; a reading %.2f ms",
                sorted.count, sorted.reduce(0, +) / Double(max(1, sorted.count)) * 1000, share(0.5), share(0.95), share(0.99), (worst?.seconds ?? 0) * 1000, worst?.time ?? 0,
                darkroom.gpuTime() ?? 0, words / Double(max(1, readings)) * 1000))
    }

    /// What the last frame costs the GPU and which program takes how much of it: the frame drawn over
    /// and over, whole and then with one program after another left out.
    func weigh() {
        guard let frame = last else { return }
        func cost(without program: ColosseumProgram? = nil) -> Double {
            let shown = program.map { frame.leaving(out: $0) } ?? frame
            for _ in 0..<20 { darkroom.expose(shown) }
            darkroom.finish()
            let start = Date()
            for _ in 0..<Self.exposures { darkroom.expose(shown) }
            darkroom.finish()
            return Date().timeIntervalSince(start) / Double(Self.exposures) * 1000
        }
        let whole = cost()
        print(
            String(
                format: "one frame: %.3f ms, %d quads, %d batches, %d fills over %d corners", whole, frame.quads.count, frame.batches.count, frame.fills.count,
                frame.points.count))
        print("  " + frame.targets.map { "\($0.texture) \($0.width)×\($0.height)" }.joined(separator: ", "))
        let area = coverage(of: frame)
        let shares = ColosseumProgram.allCases.map { ($0, whole - cost(without: $0)) }.sorted { $0.1 > $1.1 }
        for (program, share) in shares {
            guard let (count, pixels) = area[program.rawValue] else { continue }
            let name = program.name.padding(toLength: 9, withPad: " ", startingAt: 0)
            print("  " + name + String(format: "%.3f ms, %d in %.3f of the screen", share, count, pixels / Double(frame.width * frame.height)))
        }
    }

    /// How many quads each program draws in `frame` and how many pixels they lie over, one over another
    /// counted each time: what a frame asks of a GPU, whichever it is.
    private func coverage(of frame: ColosseumFrame) -> [Int32: (count: Int, pixels: Double)] {
        var out: [Int32: (count: Int, pixels: Double)] = [:]
        for pass in frame.passes where pass.kind == 0 {
            let target = frame.targets.first { $0.texture.rawValue == pass.target }
            let share = target.map { Double($0.width * $0.height) / Double(frame.width * frame.height) } ?? 1
            for batch in frame.batches[Int(pass.first)..<Int(pass.first + pass.count)] {
                var pixels = 0.0
                if batch.buffer == 0 {
                    for quad in frame.quads[Int(batch.first)..<Int(batch.first + batch.count)] {
                        pixels += Double(min(quad.rect.z, Float(frame.width)) * min(quad.rect.w, Float(frame.height))) * share
                    }
                }
                out[batch.program, default: (0, 0)].count += Int(batch.count)
                out[batch.program, default: (0, 0)].pixels += pixels
            }
        }
        return out
    }

    private static let exposures = 150

    private mutating func draw(at time: Double) {
        let start = Date()
        var drawn: ColosseumFrame?
        if order.walk.count == 2 { world.push(order.walk[0], order.walk[1]) }
        world.draw(at: Self.origin + time) {
            if !order.isDry { darkroom.expose($0) }
            if order.weighs { drawn = $0 }
        }
        costs.append((Date().timeIntervalSince(start), time))
        if let drawn { last = drawn }
    }
}

@main
struct Render {
    static func main() {
        let order = Order(Array(CommandLine.arguments.dropFirst()))
        if let folder = order.parts, !FileManager.default.fileExists(atPath: folder) {
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            for part in ColosseumShaders.parts { try? part.text.write(toFile: folder + "/" + part.name + ".txt", atomically: true, encoding: .utf8) }
        }
        var show = Show(order)
        show.run()
        if order.weighs { show.weigh() }
    }
}
