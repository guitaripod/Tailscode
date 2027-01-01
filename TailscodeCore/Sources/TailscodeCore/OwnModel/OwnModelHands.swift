#if os(Linux)
    import Foundation
    import Glibc

    #if canImport(FoundationNetworking)
        import FoundationNetworking
    #endif

    /// What setting the model up does to the computer, behind a seam so a check does none of it.
    protocol OwnModelHands: Sendable {
        /// Whether a service of the person's own session can be made here.
        var hasServices: Bool { get }
        /// The system's own program that hands a connection on, nil where it has none.
        var proxy: String? { get }
        /// This computer's own addresses.
        var addresses: Set<String> { get }
        func run(_ command: [String], within seconds: Double) async -> (status: Int32, output: String)
        /// Runs the engine as a part of the app, which takes it down with it.
        func hold(_ command: [String]) throws
        func letGo()
        /// Whether the model answers as itself at its own address.
        func answers() async -> Bool
        /// Has the model read a turn's worth of words once. A graphics driver builds its programs on the first ask and
        /// keeps them, which takes up to half a minute, so it is done before a person waits for an answer.
        func warm() async
    }

    final class OwnModelSystem: OwnModelHands, @unchecked Sendable {
        private let lock = NSLock()
        private var held: Process?

        private static let isSandboxed = FileManager.default.fileExists(atPath: "/.flatpak-info")

        var hasServices: Bool {
            guard !Self.isSandboxed, let folder = ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] else { return false }
            return FileManager.default.fileExists(atPath: folder + "/systemd/private") && Self.find("systemctl") != nil
        }

        var proxy: String? {
            ["/usr/lib/systemd/systemd-socket-proxyd", "/lib/systemd/systemd-socket-proxyd"].first {
                FileManager.default.isExecutableFile(atPath: $0)
            }
        }

        var addresses: Set<String> { MediaHost.localAddresses() }

        private static func find(_ name: String) -> String? {
            if name.hasPrefix("/") { return name }
            let path = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
            return path.split(separator: ":").map { "\($0)/\(name)" }.first {
                FileManager.default.isExecutableFile(atPath: $0)
            }
        }

        func run(_ command: [String], within seconds: Double) async -> (status: Int32, output: String) {
            guard let program = command.first.flatMap(Self.find) else { return (127, command.first ?? "") }
            return await withCheckedContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    let process = Process()
                    let pipe = Pipe()
                    process.executableURL = URL(fileURLWithPath: program)
                    process.arguments = Array(command.dropFirst())
                    process.standardInput = FileHandle.nullDevice
                    process.standardOutput = pipe
                    process.standardError = pipe
                    do { try process.run() } catch {
                        return continuation.resume(returning: (126, error.localizedDescription))
                    }
                    let late = DispatchWorkItem { kill(process.processIdentifier, SIGKILL) }
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds, execute: late)
                    let output = pipe.fileHandleForReading.readDataToEndOfFile()
                    process.waitUntilExit()
                    late.cancel()
                    continuation.resume(
                        returning: (process.terminationStatus, String(decoding: output.suffix(4_000), as: UTF8.self)))
                }
            }
        }

        func hold(_ command: [String]) throws {
            letGo()
            let process = Process()
            process.executableURL = URL(fileURLWithPath: command[0])
            process.arguments = Array(command.dropFirst())
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            do { try process.run() } catch { throw OwnModelFailure.engine(error.localizedDescription) }
            setpriority(__priority_which_t(PRIO_PROCESS.rawValue), id_t(process.processIdentifier), 15)
            lock.withLock { held = process }
        }

        func letGo() {
            let process = lock.withLock { () -> Process? in
                defer { held = nil }
                return held
            }
            if let process, process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }

        func answers() async -> Bool {
            guard let health = URL(string: OwnModel.address + "/health") else { return false }
            var request = URLRequest(url: health)
            request.timeoutInterval = 3
            guard let (_, response) = try? await URLSession.shared.data(for: request),
                (response as? HTTPURLResponse)?.statusCode == 200
            else { return false }
            let server = await YourModelSurvey.server(
                host: "127.0.0.1", port: OwnModel.port, machine: YourModelWords.thisDevice, session: .shared)
            return server?.models.contains { $0.model == OwnModel.alias } == true
        }

        func warm() async {
            guard let url = URL(string: OwnModel.address + "/v1/chat/completions") else { return }
            var request = URLRequest(url: url, timeoutInterval: 60)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let words = String(repeating: "ran the tests, all of them passed. ", count: 300)
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "model": OwnModel.alias, "max_tokens": 8, "chat_template_kwargs": ["enable_thinking": false],
                "messages": [["role": "user", "content": words]],
            ])
            _ = try? await URLSession.shared.data(for: request)
        }
    }
#endif
