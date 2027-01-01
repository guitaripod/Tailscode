import Foundation

/// What the computer is, as far as running the model goes.
public struct OwnModelHost: Sendable, Equatable {
    var machine: String
    var memory: Int64
    var freeDisk: Int64
    /// The C library's version, which the engine is built against; nil where there is none to read.
    var library: String?
    var processors: Int

    static let leastMemory: Int64 = 3_500_000_000
    /// What the disk must still hold when all of it is there.
    static let roomLeft: Int64 = 1_000_000_000
    static let leastLibrary = (2, 34)

    /// Why the model cannot run here, or nil when it can.
    public enum Unfit: Sendable, Equatable {
        case processor
        case memory
        case disk(needs: Int64)
        case system
    }

    /// - Parameter here: how much of the download is on the disk already.
    func unfit(for release: OwnModelRelease?, here: Int64 = 0) -> Unfit? {
        guard let release else { return .processor }
        if memory < Self.leastMemory { return .memory }
        guard let library, Self.isNewEnough(library) else { return .system }
        let needs = release.bytes + Self.roomLeft - here
        return freeDisk < needs ? .disk(needs: needs) : nil
    }

    static func isNewEnough(_ library: String) -> Bool {
        let parts = library.split(separator: ".").compactMap { Int($0) }
        guard parts.count >= 2 else { return false }
        return (parts[0], parts[1]) >= leastLibrary
    }
}

/// What the engine found to run the model on, read from its own list.
public struct OwnModelGraphics: Sendable, Equatable, Codable {
    /// The engine's word for it ("Vulkan0").
    let id: String
    public let name: String
    let megabytes: Int

    /// Graphics that hold the model and what it is reading.
    static let leastMegabytes = 1_800

    /// "  Vulkan0: NVIDIA GeForce RTX 4070 (12282 MiB, 11000 MiB free)"
    static func read(_ list: String) -> [OwnModelGraphics] {
        list.split(whereSeparator: \.isNewline).compactMap { line in
            let text = line.trimmingCharacters(in: .whitespaces)
            guard let colon = text.firstIndex(of: ":"), let open = text.lastIndex(of: "("), colon < open else { return nil }
            let id = String(text[..<colon])
            guard !id.contains(" "), id.contains(where: \.isNumber) else { return nil }
            let name = text[text.index(after: colon)..<open].trimmingCharacters(in: .whitespaces)
            let size = text[text.index(after: open)...].prefix { $0.isNumber }
            return OwnModelGraphics(id: id, name: name, megabytes: Int(size) ?? 0)
        }
    }

    /// The one to run on: the largest real one that holds it. One that only pretends to be graphics is the
    /// processor doing twice the work.
    static func best(of all: [OwnModelGraphics]) -> OwnModelGraphics? {
        all.filter { one in
            let name = one.name.lowercased()
            return one.megabytes >= leastMegabytes && !["llvmpipe", "swiftshader", "softpipe"].contains { name.contains($0) }
        }.max { $0.megabytes < $1.megabytes }
    }
}

/// How the engine is started, and the service that starts it. The engine is told to keep out of the way: it
/// answers one ask at a time, lets go of the graphics' memory when nobody has asked for a while, and hands the
/// graphics small pieces of work so the desktop's own frames fit between them. The service gives it the last of
/// the processor and the disk.
enum OwnModelLaunch {
    static let service = "tailscode-model.service"
    static let lending = "tailscode-model-lend"
    static let context = 8_192
    /// Seconds without an ask after which the model leaves memory. Waking it takes about as long as reading the
    /// file back, and nobody waits on a telling.
    static let sleepsAfter = 300

    static func arguments(model: String, graphics: OwnModelGraphics?, processors: Int) -> [String] {
        var all = [
            "--model", model, "--alias", OwnModel.alias, "--host", "127.0.0.1", "--port", "\(OwnModel.port)",
            "--ctx-size", "\(context)", "--parallel", "1", "--cache-ram", "0", "--sleep-idle-seconds", "\(sleepsAfter)",
            "--no-ui", "--no-slots", "--offline",
        ]
        if let graphics {
            all += ["--device", graphics.id, "--n-gpu-layers", "99", "--threads", "2", "--ubatch-size", "128"]
        } else {
            all += ["--device", "none", "--threads", "\(threads(of: processors))", "--ubatch-size", "128"]
        }
        return all
    }

    /// Half the processor's threads and never more than eight, past which a model this size waits on memory.
    static func threads(of processors: Int) -> Int { min(max(processors / 2, 2), 8) }

    static func unit(engine: String, arguments: [String]) -> String {
        """
        [Unit]
        Description=Tailscode's own model, for turns told in short and other small writing
        Documentation=https://github.com/guitaripod/Tailscode

        [Service]
        ExecStart=\(([engine] + arguments).map(quoted).joined(separator: " "))
        Nice=15
        CPUWeight=10
        IOSchedulingClass=idle
        MemoryHigh=4G
        NoNewPrivileges=yes
        Restart=on-failure
        RestartSec=5

        [Install]
        WantedBy=default.target

        """
    }

    /// The door on the person's tailnet: the system listens there and hands each caller to the model, which
    /// itself answers only on this computer. `FreeBind` lets it stand before Tailscale is up after a restart.
    static func lendingSocket(address: String) -> String {
        """
        [Unit]
        Description=Lets your other devices ask Tailscode's own model over Tailscale

        [Socket]
        ListenStream=\(address):\(OwnModel.port)
        FreeBind=true

        [Install]
        WantedBy=sockets.target

        """
    }

    static func lendingService(proxy: String) -> String {
        """
        [Unit]
        Description=Hands your other devices' asks to Tailscode's own model
        Requires=\(service)
        After=\(service)

        [Service]
        ExecStart=\(quoted(proxy)) --exit-idle-time=5min 127.0.0.1:\(OwnModel.port)
        NoNewPrivileges=yes

        """
    }

    /// One word of an `ExecStart`, where a percent sign and a dollar mean something else.
    static func quoted(_ word: String) -> String {
        let plain = word.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "%", with: "%%").replacingOccurrences(of: "$", with: "$$")
        return plain.contains(where: { $0 == " " || $0 == "\"" || $0 == "'" }) ? "\"\(plain)\"" : plain
    }
}
