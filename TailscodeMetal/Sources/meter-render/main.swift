#if os(macOS)
    import AppKit
    import Foundation
    import Metal
    import TailscodeCore
    import TailscodeMetal

    guard let renderer = MeterRenderer.shared else {
        FileHandle.standardError.write(Data("no Metal device, or the meter shaders did not compile\n".utf8))
        exit(1)
    }

    let usage = """
        usage: meter-render sheet <out.png> [--light] [--calm] [--theme <id>] [--times a,b,c]
               meter-render film <out-dir> [--light] [--seconds n] [--fps n]
               meter-render bench [meters] [ticks]
        """
    let arguments = Array(CommandLine.arguments.dropFirst())

    @MainActor func option(_ name: String) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    let light = arguments.contains("--light")
    let calm = arguments.contains("--calm")
    let theme = UsageMeterTheme.named(option("--theme") ?? "hetero")
    let scale = 3.0

    switch arguments.first {
    case "sheet":
        guard arguments.count >= 2 else {
            print(usage)
            exit(2)
        }
        let times = (option("--times") ?? "0.15,0.6,1.3,2.4").split(separator: ",").compactMap {
            Double($0)
        }
        let sheet = Sheet(renderer: renderer, light: light, calm: calm, theme: theme, scale: scale)
        guard let image = sheet.render(times: times) else { exit(1) }
        try Sheet.write(image, to: URL(fileURLWithPath: arguments[1]))
        print("wrote \(arguments[1]) \(image.width)x\(image.height)")
    case "film":
        guard arguments.count >= 2 else {
            print(usage)
            exit(2)
        }
        let seconds = Double(option("--seconds") ?? "3") ?? 3
        let fps = Double(option("--fps") ?? "30") ?? 30
        let directory = URL(fileURLWithPath: arguments[1])
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sheet = Sheet(renderer: renderer, light: light, calm: calm, theme: theme, scale: 2)
        var index = 0
        var time = 0.0
        while time < seconds {
            if let image = sheet.render(times: [time], compact: true) {
                try Sheet.write(
                    image, to: directory.appendingPathComponent(String(format: "frame-%04d.png", index)))
            }
            index += 1
            time += 1 / fps
        }
        print("wrote \(index) frames to \(directory.path)")
    case "bench":
        let meters = Int(arguments.count > 1 ? arguments[1] : "12") ?? 12
        let ticks = Int(arguments.count > 2 ? arguments[2] : "600") ?? 600
        MeterBench.run(renderer: renderer, meters: meters, ticks: ticks)
    default:
        print(usage)
        exit(2)
    }
#else
    print("meter-render runs on macOS")
#endif
