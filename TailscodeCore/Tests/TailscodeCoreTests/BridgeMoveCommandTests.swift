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

    /// The only programs the machine has: a shell, and neither `curl` nor `bash`.
    private var tools: URL { folder.appendingPathComponent("tools") }

    init(_ layout: Layout?) throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("tailscode-home-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            atPath: tools.appendingPathComponent("sh").path, withDestinationPath: "/bin/sh")
        switch layout {
        case .own:
            try place(BridgeMoveCommands.binary)
        case .former:
            try place(BridgeMoveCommands.formerBinary)
        case .moved:
            try place(BridgeMoveCommands.binary)
            try FileManager.default.createSymbolicLink(
                atPath: folder.appendingPathComponent(".claude-bridge").path,
                withDestinationPath: folder.appendingPathComponent(".tailscode-server").path)
        case nil:
            break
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
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", line]
        process.environment = ["HOME": folder.path, "PATH": tools.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        try await withCheckedThrowingContinuation { (ended: CheckedContinuation<Void, Error>) in
            process.terminationHandler = { _ in ended.resume() }
            do { try process.run() } catch { ended.resume(throwing: error) }
        }
        return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .split(separator: "\n").map(String.init)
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
