import CRaidArt
import Foundation
import TailscodeCore

/// The raid's sound without the raid: a fight played to a WAV file, so a film can be laid over the
/// same sound the app would have made.
///
///     raid-sound fight.wav
///     raid-sound fight.wav --script fight.jsonl
///     raid-sound --write-script fight.jsonl
///     raid-sound --list
@main
enum RaidSoundCommand {
    static func main() {
        do {
            try run(Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("raid-sound: \(error)\n".utf8))
            exit(1)
        }
    }

    private static let help = """
        raid-sound <out.wav> [--script fight.jsonl] [--tail seconds] [--score 0…1] [--effects 0…1]
        raid-sound --write-script fight.jsonl    the fight it plays when it is given none
        raid-sound --list                        every track and effect there is

        """

    private struct Trouble: Error, CustomStringConvertible {
        let description: String
    }

    private static func run(_ arguments: [String]) throws {
        RaidArt.register { name in
            var length = 0
            return tailscode_raid_art(name, &length).map { UnsafeRawBufferPointer(start: $0, count: length) }
        }
        var setting = RaidSoundSetting.standard
        var out: String?
        var script: String?
        var tail = 4.0
        var left = arguments[...]
        func value(_ name: String) throws -> String {
            guard let next = left.popFirst() else { throw Trouble(description: "\(name) needs a value") }
            return next
        }
        while let argument = left.popFirst() {
            switch argument {
            case "--list": return list()
            case "--write-script":
                let path = try value(argument)
                return try RaidSoundScript.write(RaidSoundFight.calls()).write(toFile: path, atomically: true, encoding: .utf8)
            case "--script": script = try value(argument)
            case "--tail": tail = Double(try value(argument)) ?? tail
            case "--score": setting.score = Double(try value(argument)) ?? setting.score
            case "--effects": setting.effects = Double(try value(argument)) ?? setting.effects
            case "--help", "-h": return print(help, terminator: "")
            default:
                guard out == nil, !argument.hasPrefix("-") else { throw Trouble(description: "no idea what \(argument) is\n" + help) }
                out = argument
            }
        }
        guard let out else { throw Trouble(description: "where to?\n" + help) }
        let calls = try script.map { try RaidSoundScript.read(try String(contentsOfFile: $0, encoding: .utf8)) } ?? RaidSoundFight.calls()
        let down = RaidMixdown()
        down.mixer.set(setting)
        down.run(calls, tail: tail)
        try down.wav().write(to: URL(fileURLWithPath: out))
        let reading = down.mixer.reading
        print("\(out): \(String(format: "%.1f", down.now)) s, \(calls.count) calls, \(reading.givenUp) sounds gave way")
    }

    private static func list() {
        for track in RaidTrack.allCases {
            let piece = RaidScore.piece(track)
            print(
                "\(track.rawValue): \(String(format: "%.2f", piece.bpm)) BPM, \(piece.key), \(piece.introBars) bars and then "
                    + "\(piece.bars - piece.introBars) round and round (\(String(format: "%.1f", piece.loopSeconds)) s), largest at bars \(piece.peaks)")
        }
        for cue in RaidCue.all { print("\(cue.name): \(cue.takes)") }
    }
}
