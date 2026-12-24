import Foundation

/// How far a raid has come on this device: who stands there and with how much left, how often the round has
/// been gone through, and how many are down. It is nobody's news: nothing asks anybody to come back for it.
struct RaidRecord: Codable, Sendable, Equatable {
    var boss = RaidBoss.regression
    var life = 1.0
    var round = 0
    var kills = 0

    init() {}

    init(from decoder: any Decoder) throws {
        let held = try decoder.container(keyedBy: CodingKeys.self)
        boss = (try? held.decode(RaidBoss.self, forKey: .boss)) ?? .regression
        life = ColosseumMath.clamp((try? held.decode(Double.self, forKey: .life)) ?? 1, 0.02, 1)
        round = max(0, (try? held.decode(Int.self, forKey: .round)) ?? 0)
        kills = max(0, (try? held.decode(Int.self, forKey: .kills)) ?? 0)
    }
}

/// Keeps the record in one small file, written off the thread that draws and no oftener than it is worth.
public final class RaidLedger: @unchecked Sendable {
    private let lock = NSLock()
    private var kept: RaidRecord
    private var written: RaidRecord
    private var writtenAt = -Double.infinity
    private let file: URL?
    private let queue = DispatchQueue(label: "raid.ledger", qos: .utility)
    /// How often a life that only goes down is worth writing.
    private static let rest = 20.0

    /// The one this device keeps.
    public static let device = RaidLedger(file: TailscodeFolder.support.appendingPathComponent("raid.json"))

    /// `file` is where it is kept; nil for one that is forgotten with the program.
    public init(file: URL? = nil) {
        self.file = file
        let read = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(RaidRecord.self, from: $0) } ?? RaidRecord()
        kept = read
        written = read
    }

    var record: RaidRecord { lock.withLock { kept } }

    /// Who stands there and with how much of it left, `0...1`.
    public var foe: (boss: RaidBoss, life: Double) { lock.withLock { (kept.boss, kept.life) } }

    /// Has it stand as if it had come to `boss` with so much of it left, for a picture or a demo.
    public func set(_ boss: RaidBoss, life: Double = 1) {
        lock.withLock {
            kept.boss = boss
            kept.life = ColosseumMath.clamp(life, 0.02, 1)
        }
    }

    /// Takes down how the battle stands, and writes it when somebody fell or it has been a while.
    func keep(_ battle: RaidBattle, at time: Double) {
        guard battle.stage != .camp || battle.kills > record.kills else { return }
        var now = RaidRecord()
        let isDown = battle.stage == .spoils || (battle.stage == .falling && (battle.boss != .regression || battle.hasRisen))
        now.boss = isDown ? battle.next : battle.boss
        now.life = isDown ? 1 : ColosseumMath.clamp(battle.life, 0.02, 1)
        now.round = battle.round
        now.kills = battle.kills + (isDown && battle.stage == .falling ? 1 : 0)
        let due = lock.withLock { () -> RaidRecord? in
            kept = now
            guard now != written, now.boss != written.boss || time - writtenAt > Self.rest || time < writtenAt else { return nil }
            written = now
            writtenAt = time
            return now
        }
        guard let due, let file else { return }
        queue.async {
            guard let data = try? JSONEncoder().encode(due) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: file, options: .atomic)
        }
    }
}
