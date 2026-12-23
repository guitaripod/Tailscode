import CodingAgentKit
import Foundation

@testable import TailscodeCore

/// A raid run on a clock a test turns, with nobody drawing it.
struct RaidRun {
    static let screen = ColosseumScreen(width: 390, height: 844, scale: 3, insets: .init(top: 59, bottom: 34), tools: [.more, .close], touch: true)

    /// Nobody's art is on this one, so whoever is asked for is as ready as it will ever be.
    private let wardrobe: RaidWardrobe
    var painter: RaidPainter
    let composer = ColosseumComposer(scribe: CountingScribe())
    var style = ColosseumStyle.standard
    var screen = RaidRun.screen
    var tempo = RaidMetronome()
    /// What the wall is at a beat; nil for the demo's own.
    var wall: ((_ beat: Int, _ previous: AgentWall?) -> AgentWall)?
    private(set) var walls: [AgentWall] = []
    private(set) var time = 0.0
    private(set) var heard: [RaidSoundCall] = []
    private var beat = 0

    init(_ boss: RaidBoss = .regression, life: Double = 1, shelf: @escaping @Sendable (RaidBoss) -> RaidModel? = { _ in nil }) {
        wardrobe = RaidWardrobe(isPatient: true) { boss, _ in shelf(boss) }
        painter = RaidPainter(wardrobe: wardrobe)
        var record = RaidRecord()
        record.boss = boss
        record.life = life
        painter.scene.battle.resume(record)
    }

    var battle: RaidBattle { painter.scene.battle }

    /// Calls the army on, and says whether anybody came.
    mutating func calls() -> Bool { painter.scene.battle.rally(at: time, tempo: tempo) }

    mutating func go(_ seconds: Double, rate: Double = 60, paints: Bool = false) { go(seconds, rate: rate, paints: paints) { _ in } }

    /// Goes on for `seconds`, looking after every frame.
    mutating func go(_ seconds: Double, rate: Double = 60, paints: Bool = false, _ look: (_ run: RaidRun) throws -> Void) rethrows {
        let ends = time + seconds
        while time < ends - 0.0001 {
            while Double(beat) * AgentDemo.colosseumBeat <= time {
                let now = ColosseumGlass.day.addingTimeInterval(Double(beat) * AgentDemo.colosseumBeat)
                let next = wall?(beat, walls.last) ?? AgentDemo.colosseumWall(now: now, beat: beat, agents: 6, previous: walls.last)
                walls.append(next)
                if !paints { for boss in [battle.boss, battle.next] { _ = wardrobe.model(boss) } }
                let page = composer.raid(.of(next, on: screen, style: style, now: now), bosses: [battle.boss, battle.next], at: time)
                painter.take(page, palette: WallPalette.current(theme: .farReach), source: AppTheme.farReach.dark, style: style, tempo: tempo, at: time)
                beat += 1
            }
            if paints {
                _ = painter.paint(at: time, tempo: tempo)
                heard += painter.sounds
                painter.sounds.removeAll()
            } else {
                painter.scene.battle.advance(to: time, tempo: tempo)
                heard += painter.scene.battle.sounds
                painter.scene.battle.sounds.removeAll()
            }
            try look(self)
            time += 1 / rate
        }
    }
}
