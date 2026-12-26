#if os(macOS)
    import AppKit
    import Foundation
    import TailscodeCore
    import TailscodeMetal

    let usage = """
        usage: portal-render sheet <out.png> --picture <file> [--light] [--seed n] [--size WxH] [--accent #rrggbb] [--ground #rrggbb]
               portal-render tempers <out.png> --picture <file> [--light] [--count n]
               portal-render film <out-dir> --picture <file> [--light] [--seed n] [--fps n]
               portal-render bench [--size WxH] [--scale n]
        """
    let arguments = Array(CommandLine.arguments.dropFirst())

    func option(_ name: String) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    let size = (option("--size") ?? "420x912").split(separator: "x").compactMap { Double($0) }
    let play = PortalPlay(
        width: size[0], height: size[1], scale: Double(option("--scale") ?? "1") ?? 1, seed: UInt64(option("--seed") ?? "3") ?? 3,
        isDark: !arguments.contains("--light"), accent: option("--accent"), ground: option("--ground"),
        picture: option("--picture").flatMap(PortalPlay.load))

    switch arguments.first {
    case "sheet" where arguments.count > 1:
        let moments = (option("--times") ?? "3,4.6,5.2,5.32,5.6,7.4,8.4,10.4,12.6,13.35,13.5,13.75,14.2,16")
            .split(separator: ",").compactMap { Double($0) }
        PortalPlay.write(PortalPlay.row(play.shots(at: moments)), to: arguments[1])
    case "tempers" where arguments.count > 1:
        let count = Int(option("--count") ?? "8") ?? 8
        let rows = (0..<count).map { index in
            PortalPlay.row(
                PortalPlay(
                    width: size[0], height: size[1], scale: play.scale, seed: UInt64(index * 7 + 1), isDark: play.isDark,
                    accent: option("--accent"), ground: option("--ground"), picture: play.picture
                ).shots(at: [3, 7.4, 9, 13.5, 13.75]))
        }
        PortalPlay.write(PortalPlay.row(rows), to: arguments[1])
    case "film" where arguments.count > 1:
        let rate = Double(option("--fps") ?? "60") ?? 60
        try FileManager.default.createDirectory(atPath: arguments[1], withIntermediateDirectories: true)
        for (index, shot) in play.shots(at: (0..<Int(17 * rate)).map { Double($0) / rate }).enumerated() {
            PortalPlay.write(shot, to: arguments[1] + String(format: "/%04d.png", index))
        }
    case "bench": play.bench()
    default:
        print(usage)
        exit(2)
    }
#else
    print("portal-render runs on macOS")
#endif
