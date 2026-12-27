#if os(macOS)
    import AppKit
    import CodingAgentKit
    import Foundation
    import TailscodeCore
    import TailscodeMetal

    let usage = """
        usage: journal-render sheet <out.png> [--states a,b,c] [--light | --both] [--size WxH] [--scale n] [--after s]
                                              [--ledger work.json --day yyyy-mm-dd] [--sun x] [--ground #rrggbb]
               journal-render film <out-dir> [--states writing] [--light] [--seconds n]
               journal-render bench [--size WxH] [--scale n]
        """
    let arguments = Array(CommandLine.arguments.dropFirst())

    func option(_ name: String) -> String? {
        guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    let size = (option("--size") ?? "402x470").split(separator: "x").compactMap { Double($0) }
    let scale = Double(option("--scale") ?? "2") ?? 2

    func dress(dark: Bool) -> LakeDress {
        let ground = option("--ground").flatMap(PresenceRGB.init(hex:))
        return LakeDress(
            ground: ground ?? (dark ? PresenceRGB(red: 0, green: 0, blue: 0) : PresenceRGB(red: 0.949, green: 0.949, blue: 0.969)),
            isDark: dark)
    }

    /// A day out of what a server answers at `/work`, to look at a real one.
    func ledgerPage() throws -> JournalPage? {
        guard let path = option("--ledger"), let day = option("--day") else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let ledger = try decoder.decode(WorkLedger.self, from: Data(contentsOf: URL(fileURLWithPath: path)))
        let parts = day.split(separator: "-").compactMap { Int($0) }
        let first = ChatDay(year: parts[0], month: parts[1], day: parts[2])
        let evidence = JournalEvidence(commits: ledger.commits.map { .init(profileID: "a", profileName: "a", commit: $0) })
        return JournalGather.page(arguments.contains("--week") ? .week(of: first) : .day(first), from: evidence)
    }

    func picture(_ reading: JournalReading, page: JournalPage?, dark: Bool, after: Double) -> CGImage? {
        guard let room = LakeDarkroom(width: size[0], height: size[1], scale: scale, dress: dress(dark: dark)) else { return nil }
        let page = page ?? reading.page
        let weather = JournalWeather(reading.phase, hasPage: page != nil)
        let sun = option("--sun").flatMap(Double.init)
        return room.picture(after: after) { director, renderer, now in
            if now == 0 {
                director.weather(weather, at: 0)
                let lake = page.map(JournalLake.init) ?? JournalLake(waiting: reading.span)
                renderer.show(lake)
                director.show(lake, isSame: false, at: 0)
                if let sun { director.hold(sun, at: 0) }
            }
            if weather == .aurora, Int(now * 30) % 9 == 0 { director.stroke(at: now) }
        }
    }

    func write(_ images: [CGImage], columns: Int, to path: String) {
        guard let first = images.first else { return }
        let gap = 12, rows = (images.count + columns - 1) / columns
        let width = columns * (first.width + gap) + gap, height = rows * (first.height + gap) + gap
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return }
        context.setFillColor(gray: 0.5, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        for (index, image) in images.enumerated() {
            let x = gap + (index % columns) * (first.width + gap), y = height - (index / columns + 1) * (first.height + gap)
            context.draw(image, in: CGRect(x: x, y: y, width: image.width, height: image.height))
        }
        guard let sheet = context.makeImage(),
            let data = NSBitmapImageRep(cgImage: sheet).representation(using: .png, properties: [:])
        else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        print(path)
    }

    let states = (option("--states") ?? "gathering,writing,written,quiet,unreachable,week").split(separator: ",")
        .compactMap { JournalDemo.State(rawValue: String($0)) }
    let looks = arguments.contains("--both") ? [true, false] : [!arguments.contains("--light")]
    let after = Double(option("--after") ?? "5") ?? 5

    switch arguments.first {
    case "sheet" where arguments.count > 1:
        let own = try ledgerPage()
        let images = looks.flatMap { dark in
            states.compactMap { picture(JournalDemo.reading($0), page: own, dark: dark, after: after) }
        }
        write(images, columns: max(states.count, 1), to: arguments[1])
    case "film" where arguments.count > 1:
        try FileManager.default.createDirectory(atPath: arguments[1], withIntermediateDirectories: true)
        let seconds = Double(option("--seconds") ?? "6") ?? 6
        for index in 0..<Int(seconds * 30) {
            guard let image = picture(JournalDemo.reading(states.first ?? .writing), page: nil, dark: looks[0], after: Double(index) / 30)
            else { continue }
            write([image], columns: 1, to: arguments[1] + String(format: "/%04d.png", index))
        }
    case "bench":
        guard let room = LakeDarkroom(width: size[0], height: size[1], scale: scale, dress: dress(dark: true)) else { exit(1) }
        let lake = JournalLake(JournalDemo.page(.today()))
        var times: [Double] = []
        for _ in 0..<40 {
            _ = room.picture(after: 0) { director, renderer, now in
                renderer.show(lake)
                director.weather(.aurora, at: now)
                director.show(lake, isSame: false, at: now)
            }
            times.append(room.worked * 1000)
        }
        times.sort()
        print(String(format: "gpu ms: median %.2f, slowest %.2f", times[20], times[39]))
    default:
        print(usage)
        exit(2)
    }
#else
    print("journal-render runs on macOS")
#endif
