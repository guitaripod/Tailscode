import Foundation
import Testing

@testable import TailscodeCore

/// A picture leaving the desk it is on: into the next picture, into a clip, and across machines.
@Suite struct ImageGenHandOffTests {
    private static let arch = ImageGenEndpoint(host: "arch")
    private static let elsewhere = ImageGenEndpoint(host: "studio")

    private static func picture(
        path: String = "/tmp/fox.png", on machine: ImageGenEndpoint = arch
    ) -> ImageGenPicture {
        ImageGenPicture(
            path: path, prompt: "a fox", engine: .fast, mode: .generate, aspect: .square,
            seconds: 9, seed: 4, remoteName: "tailscode/fox_00001_.png", width: 1024, height: 1024,
            ask: ImageGenAsk(prompt: "a fox"), machine: machine.address)
    }

    @Test func aPictureFromAnotherMachineTravelsAsItsBytes() {
        var desk = ImageGenDesk(slot: ImageGenSlot(endpoint: Self.arch))
        #expect(desk.start(from: .made(Self.picture(on: Self.elsewhere))) == .replaced)
        #expect(desk.slot.references.map(\.path) == ["/tmp/fox.png"])
        #expect(desk.slot.references.allSatisfy { $0.kept == nil }, "its name means nothing here")

        var bare = ImageGenDesk(slot: ImageGenSlot(endpoint: Self.arch))
        let gone = ImageGenExhibit.made(Self.picture(path: "", on: Self.elsewhere))
        #expect(bare.start(from: gone) == .elsewhere)
        #expect(bare.slot.references.isEmpty && ImageGenDesk.Start.elsewhere.notice != nil)
        #expect(
            bare.start(from: .made(Self.picture(path: ""))) == .replaced,
            "a picture on this machine needs no copy here")
    }

    @Test func theOtherSurfacesLearnWhatOneOfThemHid() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("desk-hidden-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let ledger = ImageGenLedger(folder: folder)
        let one = ImageGenExhibit.kept(ImageGenLibraryItem(filename: "one.png"))
        let two = ImageGenExhibit.kept(ImageGenLibraryItem(filename: "two.png"))
        var window = ImageGenDesk(slot: ImageGenSlot(endpoint: Self.arch))
        var pane = ImageGenDesk(slot: ImageGenSlot(endpoint: Self.arch))
        window.hide(one)
        window.keepHidden(in: ledger)
        pane.readHidden(from: ledger)
        pane.hide(two)
        pane.keepHidden(in: ledger)
        window.readHidden(from: ledger)
        #expect(window.hiddenCount == 2 && window.isHidden(one) && window.isHidden(two))
        window.showHidden(true)
        window.unhide(one)
        window.unhide(two)
        window.keepHidden(in: ledger)
        pane.readHidden(from: ledger)
        #expect(pane.hiddenCount == 0 && !pane.showsHidden)
    }

    @Test func aClipOpensOnTheMachinesOwnFileWhenBothAreThere() {
        let made = ImageGenExhibit.made(Self.picture())
        let forge = ForgeEndpoint(host: "arch")
        let opening = made.opening(on: forge, from: Self.arch, localPath: "/tmp/fox.png")
        #expect(opening?.frame == .kept("tailscode/fox_00001_.png [output]"))
        #expect(opening?.width == 1024 && opening?.words == "a fox")

        let away = made.opening(
            on: ForgeEndpoint(host: "studio"), from: Self.arch, localPath: "/tmp/fox.png")
        #expect(away?.frame == .file("/tmp/fox.png"), "another machine is sent the bytes")
        #expect(made.opening(on: nil, from: Self.arch, localPath: nil) == nil)
        #expect(
            made.opening(on: ForgeEndpoint(host: "studio"), from: Self.arch, localPath: nil) == nil,
            "and without them the picture is brought first")
    }

    @Test func aKeptPictureBringsWhatItsFileSaysIntoTheClip() {
        let kept = ImageGenExhibit.kept(ImageGenLibraryItem(filename: "a.png"))
        var facts = ImageGenLibraryFacts(width: 832, height: 1216)
        facts.recipe = ComfyRecipe(prompt: "a lighthouse", seed: 5, engine: .fast, mode: .generate)
        let opening = kept.opening(
            on: ForgeEndpoint(host: "arch"), from: Self.arch, localPath: nil, facts: facts)
        #expect(opening?.height == 1216 && opening?.words == "a lighthouse")

        var board = ForgeBoard(endpoint: ForgeEndpoint(host: "arch"))
        if let opening { board.open(on: opening) }
        #expect(board.recipe.prompt == "a lighthouse" && board.recipe.frame == opening?.frame)
        board.describe("waves break against it")
        if let opening { board.open(on: opening) }
        #expect(board.recipe.prompt == "waves break against it", "written words are never replaced")
    }

    @Test func theWordsKeepOnlyTheKeysThatAreTheirs() {
        for command in [
            ImageGenCommand.submit, .submitSeveral, .enhance, .again, .several, .reference, .stop,
        ] {
            #expect(command.worksWhileTyping)
        }
        #expect(!ImageGenCommand.aspect.worksWhileTyping && !ImageGenCommand.copy.worksWhileTyping)
    }

    @Test(arguments: [
        ("e", false, ImageGenCommand.enhance), ("e", true, .editThis), ("m", false, .engine),
        ("r", false, .reference), ("r", true, .again), ("g", false, .again), ("g", true, .several),
        ("j", false, .seed), ("s", false, .save), ("c", false, .copy), ("o", false, .open),
        (".", false, .stop), ("]", false, .next), ("[", false, .previous),
    ])
    func aChordMeansOneThingInBothLanes(letter: String, shift: Bool, meant: ImageGenCommand) throws {
        let keyval = try #require(letter.unicodeScalars.first).value
        let state = KeyChord.controlMask | (shift ? KeyChord.shiftMask : 0)
        let chord = try #require(KeyChord.canonical(keyval: keyval, state: state))
        #expect(ImageGenCommand.command(for: chord) == meant)

        let bare = try #require(KeyChord.canonical(keyval: keyval, state: 0))
        #expect(ImageGenCommand.command(for: bare) == nil, "a letter alone is typed")
        let withAlt = try #require(KeyChord.canonical(keyval: keyval, state: state | KeyChord.altMask))
        #expect(ImageGenCommand.command(for: withAlt) == nil, "a letter some layouts need Alt for is typed")
    }

    @Test func returnAsksForOneAndWithBothKeysForSeveral() throws {
        func meant(_ state: UInt32) throws -> ImageGenCommand? {
            ImageGenCommand.command(
                for: try #require(KeyChord.canonical(keyval: Keymap.enter, state: state)))
        }
        #expect(try meant(0) == .submit && meant(KeyChord.controlMask) == .submit)
        #expect(try meant(KeyChord.controlMask | KeyChord.shiftMask) == .submitSeveral)
        #expect(try meant(KeyChord.altMask) == nil)
        for key in [Keymap.escape, Keymap.tab, Keymap.up, Keymap.down] {
            let chord = try #require(KeyChord.canonical(keyval: key, state: 0))
            #expect(ImageGenCommand.command(for: chord) == nil, "the surface's own to answer")
        }
    }
}

/// What the Studio keeps on a disk that it could fill again.
@Suite struct ImageGenUpkeepTests {
    private static func file(_ name: String, in folder: URL, age days: Double, bytes: Int = 10) throws
        -> URL
    {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(repeating: 1, count: bytes).write(to: url)
        try FileManager.default.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-days * 86_400)], ofItemAtPath: url.path)
        return url
    }

    private static func shelves() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("shelves-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func whatNobodyLookedAtGoesAndWhatWasReadStays() throws {
        let shelves = Self.shelves()
        defer { try? FileManager.default.removeItem(at: shelves) }
        let cache = ImageGenLibraryCache(endpoint: ImageGenEndpoint(host: "arch"), in: shelves)
        let read = ImageGenLibraryItem(filename: "read.png")
        let left = ImageGenLibraryItem(filename: "left.png")
        let originals = cache.originalURL(read).deletingLastPathComponent()
        _ = try Self.file("read.png", in: originals, age: 70)
        _ = try Self.file("left.png", in: originals, age: 70)
        cache.store(listing: [read, left])
        #expect(cache.read(cache.originalURL(read))?.count == 10, "looking at it is using it")
        ImageGenLibraryCache.prune(in: shelves)
        #expect(cache.path(cache.originalURL(read)) != nil)
        #expect(cache.path(cache.originalURL(left)) == nil)
    }

    @Test func aMachineNobodyOpensAnyMoreLeavesNothing() throws {
        let shelves = Self.shelves()
        defer { try? FileManager.default.removeItem(at: shelves) }
        let cache = ImageGenLibraryCache(endpoint: ImageGenEndpoint(host: "arch"), in: shelves)
        _ = try Self.file("listing.json", in: cache.root, age: 61)
        ImageGenLibraryCache.prune(in: shelves)
        #expect(!FileManager.default.fileExists(atPath: cache.root.path))
    }

    @Test func theLeastRecentlyUsedGoFirstAndWhatIsInUseNever() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("diet-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (index, name) in ["a", "b", "c", "d"].enumerated() {
            _ = try Self.file(name, in: folder, age: Double(10 - index), bytes: 100)
        }
        CacheDiet.prune(folder, keep: 30 * 86_400, cap: 250, holding: ["a"])
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        #expect(left == ["a", "d"])
        let old = try Self.file("old", in: folder, age: 40)
        CacheDiet.prune(folder, keep: 30 * 86_400, cap: 1_000, holding: ["old"])
        #expect(FileManager.default.fileExists(atPath: old.path), "held, whatever its age")
        CacheDiet.prune(folder, keep: 30 * 86_400, cap: 1_000)
        #expect(!FileManager.default.fileExists(atPath: old.path))
    }

    @Test("a save never lands on a file that is already there")
    func aTakenNameIsNumbered() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-save-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        var names: [String] = []
        for _ in 0..<3 {
            let free = ImageBytes.freeURL(for: "a red kite.png", in: folder)
            names.append(free.lastPathComponent)
            try Data([1]).write(to: free)
        }
        #expect(names.first == "a red kite.png")
        #expect(Set(names).count == 3)
        #expect(names.allSatisfy { $0.hasSuffix(".png") && $0.hasPrefix("a red kite") })
    }
}
