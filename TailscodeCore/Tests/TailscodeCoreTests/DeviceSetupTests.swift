import Foundation
import Testing

@testable import TailscodeCore

/// Getting the model onto the device: what stands in the way, what the page says at every stage, and the folder that
/// comes out of it.
@Suite("The device's setup")
struct DeviceSetupTests {
    private static let gigabyte: UInt64 = 1_000_000_000

    @Test("What can be done something about is said last, so nobody updates a device that would still be refused")
    func lacks() {
        #expect(DeviceLack.first(memory: 12_380_000_000, isChipKnown: true, system: nil) == nil)
        #expect(DeviceLack.first(memory: 12_380_000_000, isChipKnown: true, system: "iOS 27") == .system("iOS 27"))
        #expect(DeviceLack.first(memory: 16 * Self.gigabyte, isChipKnown: false, system: "iOS 27") == .chip)
        #expect(DeviceLack.first(memory: 7_900_000_000, isChipKnown: false, system: "iOS 27") == .memory)
        #expect(DeviceLack.memory.sentence.contains("12"))
    }

    @Test("It goes from a press to the first picture, and never back")
    func stages() {
        let start = Date(timeIntervalSince1970: 1_000)
        var setup = DeviceSetup(isReady: false, size: 1_000)
        #expect(setup.standing == .absent && setup.fraction == 0)
        setup.begin(now: start)
        setup.heard(0.5, now: start.addingTimeInterval(5))
        let half = setup.fraction
        #expect(half > 0.4 && half < 0.5 && setup.standing == .arriving(half))
        setup.heard(0.3, now: start.addingTimeInterval(6))
        #expect(setup.fraction == half)
        setup.arrived()
        setup.heard(0.1)
        #expect(setup.stage == .preparing && setup.fraction > 0.9 && setup.fraction < 1)
        setup.prepared(0.5)
        setup.prepared(0.2)
        #expect(setup.fraction > 0.96)
        setup.finish()
        #expect(setup.standing == .ready && setup.fraction == 1)
        setup.begin()
        #expect(setup.stage == .ready)
    }

    @Test("How much there is to bring is said by whoever brings it")
    func size() throws {
        let start = Date(timeIntervalSince1970: 1_000)
        var setup = DeviceSetup(isReady: false, size: 1)
        setup.begin(now: start)
        for second in 1...10 {
            setup.heard(Double(second) / 20, of: 2_000_000_000, now: start.addingTimeInterval(Double(second)))
        }
        #expect(setup.size == 2_000_000_000)
        let measure = try #require(setup.measure(locale: Locale(identifier: "en")))
        #expect(measure.contains("1 GB") && measure.contains("2 GB") && measure.contains("left"))
    }

    @Test("Every stage has a page with a way on, and only the download can be stopped")
    func faces() {
        var setup = DeviceSetup(isReady: false)
        var face = setup.face()
        #expect(face.phase == .offer && face.button?.act == .setUp && face.facts.count == 3 && face.isDevice)
        setup.begin()
        face = setup.face()
        #expect(face.phase == .working && face.canStop && face.fraction == 0 && face.measure?.isEmpty == false)
        setup.heard(0.5)
        var broken = setup
        setup.arrived()
        #expect(setup.face().phase == .working && !setup.face().canStop)
        setup.finish()
        face = setup.face(hasAsked: true)
        #expect(face.phase == .ready && face.button?.act == .device && face.aside?.act == .removeDevice)
        #expect(face.button?.title != setup.face().button?.title)
        let troubles: [DeviceSetup.Trouble] = [.unreachable, .halted, .room(free: 1_000_000_000, needed: 5_000_000_000), .broken]
        for trouble in troubles {
            broken.stop(trouble)
            let face = broken.face()
            #expect(face.phase == .trouble && face.button?.act == .setUp && broken.standing == .stopped)
            #expect((face.fraction != nil) == trouble.goesOn)
            broken.begin()
            broken.heard(0.5)
        }
    }

    @Test("Called off or taken away, it is as if it had never been")
    func clears() {
        var setup = DeviceSetup(isReady: true)
        setup.clear()
        #expect(setup.standing == .absent && setup.fraction == 0 && setup.face().phase == .offer)
    }

    @Test("The first page offers the device's setup second, the cloud third, and leads with it where nothing else will")
    func firstPage() throws {
        let cloud = CloudTeaser(free: 2)
        for name in ["offer", "trouble"] {
            let plain = try #require(FirstPicture.staged(name)).read(by: .init())
            let page = try #require(FirstPicture.staged(name)).read(by: .init(cloud: cloud, device: .absent))
            #expect(page.button == plain.button && page.second?.act == .setUpDevice && page.third?.act == .cloud, "\(name)")
        }
        let alone = try #require(FirstPicture.staged("impossible")).read(by: .init(device: .absent))
        #expect(alone.button?.act == .setUpDevice && alone.aside?.act == .computer)
        let arriving = try #require(FirstPicture.staged("offer")).read(by: .init(device: .arriving(0.5)))
        #expect(arriving.second?.act == .setUpDevice && arriving.secondNote?.contains("50") == true)
        let never = try #require(FirstPicture.staged("offer")).read(by: .init(device: .unable(.chip)))
        #expect(never.second == nil)
    }

    private func pack(chips: [String] = ["h19p"], weights: [String] = ["Painter", "Eye"]) throws -> (pack: URL, root: URL) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let pack = root.appendingPathComponent("pack/klein-4b", isDirectory: true)
        func write(_ words: String, _ path: String) throws {
            let file = pack.appendingPathComponent(path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(words.utf8).write(to: file)
        }
        for chip in chips {
            for part in ["Painter", "Eye"] {
                try write(chip, "chips/\(chip)/\(part).aimodelc/program.bin")
                try write("", "chips/\(chip)/\(part).aimodelc/main/resources.bin")
            }
        }
        for part in weights { try write("weights of \(part)", "weights/\(part).bin") }
        try write("words", "words.bin")
        return (pack, root)
    }

    @Test("A pack becomes a model for one chip, with every part's weights in their place")
    func unpacks() throws {
        let (pack, root) = try pack(chips: ["h18p", "h19p"])
        defer { try? FileManager.default.removeItem(at: root) }
        let place = root.appendingPathComponent("DeviceImage/model", isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        try Data().write(to: place.appendingPathComponent("old"))
        try DeviceModelPack.unpack(pack, for: "h19p", to: place)
        let text = { (path: String) in try String(contentsOf: place.appendingPathComponent(path), encoding: .utf8) }
        #expect(try text("Painter.aimodelc/main/resources.bin") == "weights of Painter")
        #expect(try text("Eye.aimodelc/program.bin") == "h19p" && text("words.bin") == "words")
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.path).sorted() == [
            "Eye.aimodelc", "Painter.aimodelc", "words.bin",
        ])
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.deletingLastPathComponent().path) == ["model"])
    }

    @Test("A pack with something missing leaves nothing behind, and what stood there stays")
    func unpacksWhole() throws {
        let (pack, root) = try pack(weights: ["Painter"])
        defer { try? FileManager.default.removeItem(at: root) }
        let place = root.appendingPathComponent("DeviceImage/model", isDirectory: true)
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        #expect(throws: DeviceModelPack.Failure.self) { try DeviceModelPack.unpack(pack, for: "h19p", to: place) }
        #expect(throws: DeviceModelPack.Failure.chip("h13g")) { try DeviceModelPack.unpack(pack, for: "h13g", to: place) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: place.deletingLastPathComponent().path) == ["model"])
    }

    @Test("What was being put together when the app was ended is swept away")
    func sweeps() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let half = root.appendingPathComponent("arriving", isDirectory: true)
        try FileManager.default.createDirectory(at: half, withIntermediateDirectories: true)
        DeviceModelPack.sweep(beside: root.appendingPathComponent("model"))
        #expect(!FileManager.default.fileExists(atPath: half.path))
    }
}
