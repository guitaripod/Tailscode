import AgentTestSupport
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import Testing

@testable import TailscodeCore

@Suite("3D models a chat names") struct Model3DMentionTests {
    private let now = Date()

    private func turn(_ id: String, made: [String] = [], _ words: String) -> [ChatMessage] {
        var parts: [MessagePart] = []
        if !made.isEmpty {
            parts.append(
                MessagePart(
                    id: "c" + id,
                    kind: .tool(
                        ToolCall(
                            id: "c" + id, name: "Bash", status: .completed,
                            made: made.map { FileReference(path: $0, mime: nil) }))))
        }
        parts.append(MessagePart(id: "w" + id, kind: .text(words)))
        return [
            ChatMessage(
                id: "p" + id, role: .user, agentType: .claudeCode, parts: [MessagePart(id: "t", kind: .text("go"))],
                createdAt: now),
            ChatMessage(id: "a" + id, role: .assistant, agentType: .claudeCode, parts: parts, createdAt: now),
        ]
    }

    private func shown(_ messages: [ChatMessage]) -> [String] {
        Model3DVersions.files(in: MediaMentions.expanded(messages)).compactMap(\.path)
    }

    @Test(arguments: ["blend", "usdz", "usdc", "glb", "gltf", "fbx", "obj", "stl", "ply", "BLEND"])
    func aNamedModelIsAModel(ext: String) throws {
        let named = try #require(MediaKind.of(path: "/tmp/pot." + ext))
        #expect(named.kind == .model)
        #expect(MediaKind.of(FileReference(path: "/tmp/pot." + ext, mime: named.mime)) == .model)
        #expect(!named.kind.isPlayed)
        #expect(shown(turn("1", "Saved to /tmp/pot.\(ext).")) == ["/tmp/pot." + ext])
    }

    @Test func oneModelSavedThreeWaysIsShownOnceFromBlendersOwnFile() {
        let messages = turn("1", "The model:\n\n- /tmp/pot.glb\n- /tmp/pot.usdz\n- /tmp/pot.blend\n\nEnjoy.")
        #expect(shown(messages) == ["/tmp/pot.blend"])
    }

    @Test func aModelWhoseFormatsWereMadeByACallAndNamedInWordsIsStillOne() {
        let messages = turn("1", made: ["/tmp/pot.blend", "/tmp/pot.usdz"], "It is in /tmp/pot.usdz now.")
        #expect(shown(messages) == ["/tmp/pot.blend"])
    }

    @Test func modelsOfTwoNamesOrTwoFoldersAreTwo() {
        #expect(shown(turn("1", "/tmp/a/pot.glb and /tmp/b/pot.glb and /tmp/a/cup.glb")).count == 3)
    }

    @Test func theModelsMadeOnTheWayStayOutWhenTheAnswerNamesOne() {
        let messages = turn("1", made: ["/tmp/lid.obj", "/tmp/body.obj", "/tmp/pot.blend"], "Done: /tmp/pot.blend")
        #expect(shown(messages) == ["/tmp/pot.blend"])
    }

    @Test func aTurnThatNamesNoneShowsTheLastFewItMade() {
        let made = (1...6).map { "/tmp/part\($0).obj" }
        #expect(shown(turn("1", made: made, "All of them are saved.")) == Array(made.suffix(Model3DSiblings.mostUnnamed)))
    }

    @Test func aPictureBesideItsModelIsStillShown() {
        let shown = MediaMentions.expanded(turn("1", "Look: /tmp/pot.png and /tmp/pot.blend"))[1]
        let paths = shown.parts.compactMap { part -> String? in
            guard case .file(let file) = part.kind else { return nil }
            return file.path
        }
        #expect(paths == ["/tmp/pot.png", "/tmp/pot.blend"])
    }

    @Test func theNextVersionIsFoundUnderTheSameNameOrTheNextOne() throws {
        let messages = turn("1", "/tmp/pot.blend") + turn("2", "/tmp/cup.blend") + turn("3", "/tmp/pot-v2.blend")
        let files = Model3DVersions.files(in: MediaMentions.expanded(messages))
        try #require(files.count == 3)
        #expect(Model3DVersions.newer(than: files[0], in: files)?.path == "/tmp/pot-v2.blend")
        #expect(Model3DVersions.newer(than: files[1], in: files) == nil)
        #expect(Model3DVersions.newer(than: files[2], in: files) == nil)
        let again = Model3DVersions.files(in: MediaMentions.expanded(turn("1", "/tmp/pot.blend") + turn("2", "/tmp/pot.blend")))
        #expect(Model3DVersions.newer(than: again[0], in: again) == again[1])
    }

    @Test func aBlenderFileAPersonAttachesGoesAsWhatItIs() {
        #expect(AttachmentIntake.mime(forExtension: "blend") == "model/x-blend")
        #expect(AttachmentIntake.mime(forExtension: "swift") == "text/plain")
    }

    @Test func aTouchedPartGoesIntoTheMessageAndOutAgain() {
        let draft = Model3DMention.adding("Handle_L", to: "make")
        #expect(draft == "make `Handle_L` ")
        #expect(Model3DMention.isIn(draft, "Handle_L"))
        #expect(Model3DMention.removing("Handle_L", from: draft) == "make")
        #expect(Model3DMention.adding("Lid", to: "") == "`Lid` ")
        #expect(Model3DMention.removing("Lid", from: "`Lid` ") == "")
        #expect(Model3DMention.removing("Lid", from: "paint `Lid` red") == "paint red")
        #expect(Model3DMention.mark("a`b\nc") == "`a'b c`")
    }
}

@Suite("A 3D model that is open") struct Model3DFollowingTests {
    private func file(_ name: String, _ revision: String) -> FileReference {
        ServerFile.reference(path: "/tmp/\(name)", mime: "model/x-blend", revision: revision)
    }

    @Test func aVersionWrittenWhileItIsOpenTakesItsPlace() {
        let first = file("pot.blend", "a1")
        var following = Model3DFollowing(first, among: [first])
        #expect(following.newer(in: [first]) == nil)
        let again = file("pot.blend", "a2")
        #expect(following.newer(in: [first, again]) == again)
        following.move(to: again)
        #expect(following.newer(in: [first, again]) == nil)
        let next = file("pot-v2.blend", "a3")
        #expect(following.newer(in: [first, again, file("lamp.blend", "a3"), next]) == next)
    }

    @Test func anOlderOneOpenedOnPurposeStays() {
        let (first, last) = (file("pot.blend", "a1"), file("pot.blend", "a2"))
        let following = Model3DFollowing(first, among: [first, last])
        #expect(following.newer(in: [first, last]) == nil)
        let next = file("pot.blend", "a3")
        #expect(following.newer(in: [first, last, next]) == next)
    }
}

@Suite("The light on a 3D model") struct Model3DStudioTests {
    private func facts(size: Double) -> Model3DShelf.Facts {
        var facts = Model3DShelf.Facts()
        facts.camera = ModelView.Camera(
            from: SIMD3(0, size / 2, size * 2.5), at: SIMD3(0, size / 2, 0), up: SIMD3(0, 1, 0), angle: 30)
        facts.size = SIMD3(size, size, size)
        facts.middle = SIMD3(0, size / 2, 0)
        return facts
    }

    @Test func withNoWordOfTheLightTheLampsStandRoundTheModelAsThePersonSeesIt() {
        let near = Model3DStudio(facts(size: 2))
        #expect(near.lamps.count == 3)
        #expect(near.lamps[0].place.x < 0 && near.lamps[0].place.y > 1 && near.lamps[0].place.z > 0)
        #expect(near.lamps[0].isShadowing && !near.lamps[1].isShadowing)
        #expect(near.lamps[2].place.z < 0)
        let large = Model3DStudio(facts(size: 20))
        #expect(abs(large.lamps[0].light.x / near.lamps[0].light.x - 100) < 1)
        #expect(abs(large.lamps[0].width / near.lamps[0].width - 10) < 0.1)
    }

    @Test func theLampsOfTheSceneTakeTheirPlace() {
        var lit = facts(size: 2)
        let lamp = ModelView.Light.Lamp(place: SIMD3(1, 2, 3), light: SIMD3(10, 5, 1), width: 0.2)
        lit.light = ModelView.Light(
            lamps: Array(repeating: lamp, count: 9), room: SIMD3(0.1, 0.2, 0.3), film: .standard, exposure: 1)
        let studio = Model3DStudio(lit)
        #expect(studio.lamps.count == Model3DStudio.most)
        #expect(studio.room == SIMD3(0.1, 0.2, 0.3) && studio.gain == 2 && studio.film.isPlain)
    }

    /// What Blender 5.3's own colour engine made of these.
    @Test func theFilmsComeOutAsBlenderDevelopsThem() {
        let light = [SIMD3(0.09287, 0.09287, 0.09287), SIMD3(0.76793, 0.76793, 0.76793), SIMD3(0.0256, 0.20842, 0.08861)]
        let agx = [SIMD3(0.3263, 0.3263, 0.3263), SIMD3(0.7339, 0.7339, 0.7339), SIMD3(0.1519, 0.4782, 0.3204)]
        let filmic = [SIMD3(0.375, 0.375, 0.375), SIMD3(0.7674, 0.7674, 0.7674), SIMD3(0.1855, 0.5287, 0.3666)]
        let standard = [SIMD3(0.3369, 0.3369, 0.3369), SIMD3(0.8901, 0.8901, 0.8901), SIMD3(0.1741, 0.4939, 0.3293)]
        for (film, colours) in [(ModelView.Light.Film.agx, agx), (.filmic, filmic), (.standard, standard)] {
            for (light, colour) in zip(light, colours) {
                let off = Model3DFilm(film).developed(light) - colour
                #expect(max(abs(off.x), abs(off.y), abs(off.z)) < 0.05, "\(film) \(light)")
            }
        }
        #expect(Model3DFilm(.agx).developed(.zero) == .zero)
    }
}

@Suite("3D models kept on the device") struct Model3DShelfTests {
    private func scratch() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("shelf-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func settled(_ shelf: Model3DShelf, _ file: FileReference) async throws -> Model3DShelf.State {
        for _ in 0..<400 {
            switch shelf.state(for: file) {
            case .reading?, nil: try await Task.sleep(for: .milliseconds(10))
            case let state?: return state
            }
        }
        throw Model3DFailure.tooSlow
    }

    private func served(_ folder: URL) throws -> ModelView {
        let model = folder.appendingPathComponent("served.glb")
        let still = folder.appendingPathComponent("served.jpg")
        try Data("model".utf8).write(to: model)
        try Data("still".utf8).write(to: still)
        return ModelView(
            model: .init(url: model, mime: nil, size: nil), still: .init(url: still, mime: nil, size: nil),
            isClear: false,
            camera: ModelView.Camera(from: SIMD3(0, 1, 4), at: .zero, up: SIMD3(0, 1, 0), angle: 40),
            size: SIMD3(1, 1, 1), middle: .zero, parts: 3, names: ["root/Lid": "Lid"])
    }

    @Test func aModelIsReadOnceAndFoundAgainWithoutItsServer() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = ServerFile.reference(path: "/tmp/pot.blend", mime: "model/x-blend", revision: "a1")
        let backend = MockBackend(modelViews: ["/tmp/pot.blend": try served(folder)])
        let cache = folder.appendingPathComponent("cache")
        let shelf = Model3DShelf(folder: cache)
        shelf.read(file, backend: backend)
        guard case .ready(let held) = try await settled(shelf, file) else { return #expect(Bool(false)) }
        #expect(held.facts.parts == 3)
        #expect(try held.still.map { try Data(contentsOf: $0) } == Data("still".utf8))
        async let one = shelf.model(for: file, backend: backend)
        async let two = shelf.model(for: file, backend: backend)
        let copies = try await [one, two]
        #expect(copies[0] == copies[1])
        #expect(try Data(contentsOf: copies[0]) == Data("model".utf8))

        let later = Model3DShelf(folder: cache)
        later.read(file, backend: nil)
        guard case .ready(let again) = try await settled(later, file) else { return #expect(Bool(false)) }
        #expect(again == held)
        #expect(try await later.model(for: file, backend: nil) == copies[0])
    }

    @Test func aServerThatKnowsNothingOfModelsIsSaidSo() async throws {
        let folder = try scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = ServerFile.reference(path: "/tmp/pot.blend", mime: "model/x-blend", revision: "a2")
        let shelf = Model3DShelf(folder: folder)
        shelf.read(file, backend: MockBackend())
        guard case .failed(let failure) = try await settled(shelf, file) else { return #expect(Bool(false)) }
        #expect(failure == .oldServer)
        #expect(!failure.isRetryable)
    }

    @Test func everyFailureHasWordsAndEachSaysWhichFile() {
        let all: [Model3DFailure] = [.missing, .noBlender, .empty, .tooSlow, .unreadable, .oldServer, .unreachable]
        let words = all.map { Model3DReading.words($0, name: "pot.blend") }
        #expect(Set(words).count == all.count)
        #expect(words.allSatisfy { $0.contains("pot.blend") })
        #expect(Model3DFailure(ModelViewFailure.noBlender) == .noBlender)
        #expect(Model3DFailure(AgentError.http(status: 404, body: "")) == .missing)
        #expect(Model3DFailure(Model3DFailure.oldServer) == .oldServer)
    }
}
