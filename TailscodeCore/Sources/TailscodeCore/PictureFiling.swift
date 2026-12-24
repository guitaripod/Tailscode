import CodingAgentKit
import Foundation

/// The name a picture's bytes are kept under on a device's disk.
///
/// A picture is filed by the address it was asked for, which names the call that made it or the
/// message that named it, and only by its path where it has no address. An agent working on one
/// screen writes the same file thirty times: filed by the path, the thirtieth version is drawn with
/// the pixels of the first.
public enum PictureFiling {
    public static func name(of file: FileReference) -> String? {
        (file.url ?? file.path ?? file.filename).map(hashed)
    }

    /// The name this picture was filed under before addresses were, for a copy to fall back on when
    /// the server no longer has the file.
    public static func olderName(of file: FileReference) -> String? {
        guard file.url != nil else { return nil }
        return file.path.map(hashed)
    }

    static func hashed(_ name: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in name.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(hash, radix: 16)
    }
}
