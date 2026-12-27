import AgentTestSupport
import CodingAgentKit
import Foundation
import Testing

@testable import TailscodeCore

/// A video goes to the server while its message is being written, the message waits for it and for
/// nothing else, and every word a client says about it is said here.
@Suite("A video in a message")
struct VideoMessageTests {
    private static func file(_ name: String, bytes: Int) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("video-message-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(bytes))
        try handle.close()
        return url
    }

    @Test("A video and a file past the cap are carried where the server takes them, and nothing else is")
    func intake() throws {
        let clip = try Self.file("bug.mov", bytes: 40_000)
        let log = try Self.file("big.log", bytes: AttachmentIntake.byteCap + 1)
        let note = try Self.file("note.txt", bytes: 12)
        let video = try AttachmentIntake.read(path: clip.path, carrying: true).get()
        #expect(video.carried?.size == 40_000 && video.isVideo && video.mime == "video/quicktime" && video.data.isEmpty)
        #expect(video.prompt.carriedID == video.carried?.id && video.prompt.filename == "bug.mov")
        #expect(PendingAttachment(video.prompt).carried == video.carried)
        #expect(try AttachmentIntake.read(path: log.path, carrying: true).get().size == AttachmentIntake.byteCap + 1)
        #expect(try AttachmentIntake.read(path: note.path, carrying: true).get().carried == nil)
        for file in [video.carried] { if let file { UploadLauncher.drop(PendingAttachment(carried: file), on: nil) } }
        guard case .failure(let refusal) = AttachmentIntake.read(path: log.path) else {
            Issue.record("a server without uploads takes no file past the cap")
            return
        }
        #expect(refusal.message.contains("8 MB"))
    }

    @Test("A video past the cap on an old server is refused with what to do about it")
    func oldServer() throws {
        let clip = try Self.file("bug.mp4", bytes: AttachmentIntake.byteCap + 1)
        guard case .failure(let refusal) = AttachmentIntake.read(path: clip.path) else {
            Issue.record("refused")
            return
        }
        #expect(refusal.message.contains("Update"))
        let huge = try Self.file("day.mov", bytes: AttachmentIntake.carryCap + 1)
        guard case .failure(let tooLarge) = AttachmentIntake.read(path: huge.path, carrying: true) else {
            Issue.record("refused")
            return
        }
        #expect(tooLarge.message.contains("4 GB"))
        try? FileManager.default.removeItem(at: huge.deletingLastPathComponent())
    }

    @Test("A model that sees nothing is offered no video")
    func abilities() {
        let blind = ModelAbilities(attachments: true, vision: false, uploads: true)
        #expect(!blind.videos && !blind.accepts(mime: "video/mp4"))
        #expect(ModelAbilities(attachments: true, vision: true, uploads: true).videos)
        #expect(!ModelAbilities(attachments: true, vision: true).videos)
        let clip = "/tmp/a.mov", log = "/tmp/a.log"
        #expect(QuickAskLocal.namedByPath([clip, log], abilities: ModelAbilities(attachments: true, vision: true, uploads: true)) == [log])
        #expect(QuickAskLocal.namedByPath([clip, log], abilities: ModelAbilities(attachments: true, vision: true)) == [clip, log])
    }

    @Test("A message goes only once its video has landed, however long that takes")
    func waits() async throws {
        let order = Order()
        let courier = SendCourier(
            bound: 0.2,
            prepare: {
                try await Task.sleep(for: .milliseconds(500))
                await order.note("landed")
            }, post: { await order.note("posted") }, reread: { SendAccount(messages: []) })
        #expect(await courier.run(text: "look", attachments: 1, baselineUserCount: 0) == .accepted)
        #expect(await order.said == ["landed", "posted"])
    }

    @Test("A video the network dropped is held, and one the server refused says why")
    func failures() async {
        func outcome(_ failure: UploadFailure) async -> SendOutcome {
            await SendCourier(bound: 5, prepare: { throw failure }, post: {}, reread: { SendAccount(messages: []) })
                .run(text: "look", attachments: 1, baselineUserCount: 0)
        }
        #expect(await outcome(.interrupted) == .waiting(reason: UploadReading.sentence(.interrupted)))
        #expect(await outcome(.refused("The disk is full.")) == .failed(reason: "The disk is full."))
        #expect(await outcome(.gone) == .failed(reason: UploadReading.sentence(.gone)))
    }

    @Test("A send through a conversation takes its video to the server first")
    func through() async throws {
        let uploads = MockUploads()
        let backend = MockBackend(uploads: uploads)
        let clip = try Self.file("bug.mp4", bytes: 3_000_000)
        let video = try AttachmentIntake.read(path: clip.path, carrying: true).get()
        UploadLauncher.begin([video], on: backend)
        let conversation = AgentConversation(backend: backend, sessionID: "video-send")
        let courier = SendCourier.through(
            conversation, text: "what broke?", model: nil, effort: nil, attachments: [video.prompt])
        #expect(await courier.run(text: "what broke?", attachments: 1, baselineUserCount: 0) == .accepted)
        #expect(uploads.opened == 1)
        #expect(uploads.file("up1")?.count == 3_000_000)
        #expect(UploadReading.ring(of: video) == nil)
        UploadLauncher.drop(video, on: nil)
    }

    @Test("A chip and a pending row say how far a video has come")
    func words() {
        #expect(UploadReading.detail(size: 34 << 20, seconds: 12, progress: nil) == "0:12 · 34.0 MB")
        #expect(UploadReading.detail(size: 34 << 20, seconds: 12, progress: UploadProgress(phase: .moving, fraction: 0.456)) == "45%")
        #expect(UploadReading.detail(size: 3 << 30, progress: UploadProgress(phase: .landed, fraction: 1)) == "3.0 GB")
        #expect(UploadReading.length(3727) == "1:02:07" && UploadReading.length(59.6) == "1:00")
        let video = PromptAttachment.carried(CarriedFile(name: "bug.mov", mime: "video/quicktime", size: 9))
        let send = PendingSend(text: "look", attachments: [video], startedAt: Date(), baselineUserCount: 0)
        #expect(send.videos.map(\.filename) == ["bug.mov"] && send.pictures.isEmpty)
        #expect(MediaKind.of(send.videos[0]) == .video)
        #expect(SendBound.seconds(for: [video]) >= 100)
    }

    @Test("Speech is cut at its silences, each stretch at its own time")
    func stretches() {
        let rate = SpeechStretches.rate
        func tone(_ seconds: Double, loud: Double) -> [Int16] {
            (0..<Int(seconds * Double(rate))).map { Int16(loud * sin(Double($0) * 0.12)) }
        }
        let sound = tone(1, loud: 20) + tone(2, loud: 9000) + tone(1, loud: 20) + tone(1.5, loud: 7000) + tone(1, loud: 20)
        let found = SpeechStretches.find(in: sound).map { (Double($0.lowerBound) / Double(rate), Double($0.count) / Double(rate)) }
        #expect(found.count == 2)
        #expect(found.first.map { abs($0.0 - 0.9) < 0.1 && abs($0.1 - 2.2) < 0.2 } == true)
        #expect(found.last.map { abs($0.0 - 3.9) < 0.1 } == true)
        #expect(SpeechStretches.find(in: tone(2, loud: 30)).isEmpty)
        #expect(SpeechStretches.find(in: tone(40, loud: 9000)).allSatisfy { Double($0.count) / Double(rate) < 15 })
        #expect(SpeechStretches.find(in: []).isEmpty)
    }

    private actor Order {
        var said: [String] = []
        func note(_ word: String) { said.append(word) }
    }
}
