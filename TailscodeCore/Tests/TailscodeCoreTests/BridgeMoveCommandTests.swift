import Foundation
import Testing

@testable import TailscodeCore

/// A home folder as a machine has it at each point of the server's rename (docs/one-bridge.md):
/// installed under its own name, installed under the former one and not moved yet, and moved
/// with the former path left as a link.
private struct MachineHome {
    enum Layout: CaseIterable {
        case own
        case former
        case moved
    }

    let folder: URL
    let link = MoveWorld.link().url.absoluteString
    private let program: String?

    /// The only programs the machine has: a shell, and neither `curl` nor `bash`.
    private var tools: URL { folder.appendingPathComponent("tools") }

    init(_ layout: Layout?) throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-home-\(UUID().uuidString)")
        switch layout {
        case .own, .moved: program = BridgeMoveCommands.binary
        case .former: program = BridgeMoveCommands.formerBinary
        case nil: program = nil
        }
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: tools.appendingPathComponent("sh").path, withDestinationPath: "/bin/sh")
        if let program { try place(program) }
        switch layout {
        case .own, .former, nil:
            break
        case .moved:
            try FileManager.default.createSymbolicLink(
                atPath: folder.appendingPathComponent(".claude-bridge").path,
                withDestinationPath: folder.appendingPathComponent(".tailscode-server").path)
        }
    }

    /// A stand-in for the server's program: it answers `pair` with the link and nothing else.
    private func place(_ program: String) throws {
        let url = folder.appendingPathComponent(program)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n[ \"$1\" = pair ] && echo '\(link)'\n".write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
    }

    /// What a line prints when it is typed into a shell on this machine, where nothing can be
    /// fetched: an install that is tried finds no `curl`. The shell is waited for without
    /// holding a thread of the pool every other test runs on.
    func typing(_ line: String) async throws -> [String] {
        try await settled()
        return try await run(line).out.split(separator: "\n").map(String.init)
    }

    /// Waits until the stand-in runs. A child another test forked while it was being written can
    /// still hold it open for writing until that child starts its own program, and until then
    /// Linux refuses to run it; once it has run once, nothing can hold it that way again.
    private func settled() async throws {
        guard let program else { return }
        for _ in 0..<100 {
            guard try await run("~/\(program) probe").err.contains("busy") else { return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func run(_ line: String) async throws -> (out: String, err: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", line]
        process.environment = ["HOME": folder.path, "PATH": tools.path]
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try await withCheckedThrowingContinuation { (ended: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in ended.resume() }
            do { try process.run() } catch { ended.resume(throwing: error) }
        }
        return (
            String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
            String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        )
    }

    func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}

@Suite("The lines typed on a machine find its server under either name")
struct BridgeMoveCommandTests {
    @Test("The line a person runs prints the pairing link", arguments: MachineHome.Layout.allCases)
    fileprivate func pairByHand(_ layout: MachineHome.Layout) async throws {
        let home = try MachineHome(layout)
        defer { home.remove() }
        #expect(try await home.typing(BridgeMoveCommands.pair) == [home.link])
    }

    @Test("The line the app types reads the link without installing over a server that is there", arguments: MachineHome.Layout.allCases)
    fileprivate func pairThroughTheTerminal(_ layout: MachineHome.Layout) async throws {
        let home = try MachineHome(layout)
        defer { home.remove() }
        let ending = try await home.typing(BridgeMoveCommands.installAndPair).compactMap(BridgeMoveCommands.ending)
        #expect(ending == [.link(MoveWorld.link())])
    }

    @Test("A machine with no server and an install that fails ends the run as failed")
    func nothingToPair() async throws {
        let home = try MachineHome(nil)
        defer { home.remove() }
        let ending = try await home.typing(BridgeMoveCommands.installAndPair).compactMap(BridgeMoveCommands.ending)
        #expect(ending == [.failed])
    }
}
