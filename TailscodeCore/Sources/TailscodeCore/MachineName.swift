import Foundation

/// What this machine calls itself, as its kernel has it.
///
/// `ProcessInfo.hostName` asks DNS on Apple's systems and waits for the answer on whichever thread asked:
/// on a network whose resolver stays silent that held the Mac's launch for 38 seconds.
public enum MachineName {
    public static let current: String = {
        var bytes = [CChar](repeating: 0, count: 256)
        guard gethostname(&bytes, bytes.count - 1) == 0 else { return "localhost" }
        let name = String(decoding: bytes.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
        return name.isEmpty ? "localhost" : name
    }()
}
