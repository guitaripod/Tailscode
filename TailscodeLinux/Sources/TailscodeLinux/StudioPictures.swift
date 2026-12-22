import CGtkShim
import Foundation
import TailscodeCore

/// The pictures a studio is holding decoded, by the name the shelf knows each one by.
///
/// A picture is several megabytes once it can be drawn and a desk left open for a week makes
/// hundreds, so only the ones looked at most recently stay. Any of them can be had again: asking for
/// one that is not here brings it, off the main loop, and says so once it has arrived. One that
/// could not be read is remembered as such, because a surface asks again on every redraw.
///
/// Used from the GTK thread alone, except for the decoding, which holds nothing.
final class StudioPictures: @unchecked Sendable {
    /// The longest side a picture is decoded to: about as large as a stage on a large monitor shows
    /// one. The viewer opens the file itself.
    static let longestSide: Int32 = 1600
    /// What the held pixels may take together.
    private static let room = 96 << 20

    private var held: [String: UInt] = [:]
    /// The least recently asked for first.
    private var order: [String] = []
    private var waiting: [String: [@Sendable (UInt) -> Void]] = [:]
    private var unreadable: Set<String> = []
    /// Something asked for has arrived, or has turned out not to be readable.
    var onChange: (@Sendable () -> Void)?

    /// The picture, or zero while it is not here. Asking counts as looking at it.
    func bits(_ id: String) -> UInt {
        guard let bits = held[id] else { return 0 }
        if order.last != id {
            order.removeAll { $0 == id }
            order.append(id)
        }
        return bits
    }

    func isUnreadable(_ id: String) -> Bool { unreadable.contains(id) }

    /// Lets one that could not be read be tried again, or all of them: the machine is awake now, or
    /// somebody pressed its tile.
    func forgive(_ id: String? = nil) {
        if let id { unreadable.remove(id) } else { unreadable = [] }
    }

    /// Takes a decoded picture over, and lets go of the ones nobody has asked for longest.
    func put(_ id: String, bits: UInt) {
        guard bits != 0 else { return }
        Self.drop(held.updateValue(bits, forKey: id) ?? 0)
        unreadable.remove(id)
        order.removeAll { $0 == id }
        order.append(id)
        var total = held.values.reduce(0) { $0 + Self.weight($1) }
        while total > Self.room, order.count > 2 {
            let oldest = order.removeFirst()
            let gone = held.removeValue(forKey: oldest) ?? 0
            total -= Self.weight(gone)
            Self.drop(gone)
        }
    }

    /// Brings a picture that is not here, once however many ask for it at the same time.
    func bring(
        _ id: String, from read: @escaping @Sendable () async -> Data?,
        then: (@Sendable (UInt) -> Void)? = nil
    ) {
        if waiting[id] != nil {
            if let then { waiting[id]?.append(then) }
            return
        }
        guard then != nil || !unreadable.contains(id) else { return }
        waiting[id] = then.map { [$0] } ?? []
        Task.detached { [weak self] in
            let bits = await read().map(Self.decode) ?? 0
            Gtk.onMain { [weak self] in
                guard let self else { return Self.drop(bits) }
                let asked = self.waiting.removeValue(forKey: id) ?? []
                if bits == 0 { self.unreadable.insert(id) } else { self.put(id, bits: bits) }
                for hear in asked { hear(bits) }
                self.onChange?()
            }
        }
    }

    func clear() {
        for bits in held.values { Self.drop(bits) }
        held = [:]
        order = []
        unreadable = []
    }

    deinit {
        for bits in held.values { Self.drop(bits) }
    }

    /// Any picture this desktop can open as a JPEG or a PNG, for a machine whose image library cannot:
    /// a photo straight off an iPhone, a RAW. Safe on any thread.
    static func redrawn(_ data: Data) -> Data? {
        data.withUnsafeBytes { buffer in
            var length: gsize = 0
            guard let base = buffer.baseAddress,
                let bytes = tailscode_picture_redrawn(
                    base, gsize(buffer.count), Int32(ImageBytes.redrawnSide), &length)
            else { return nil }
            defer { g_free(bytes) }
            return Data(bytes: bytes, count: Int(length))
        }
    }

    /// A file's bytes as a texture no larger than a stage can show, or zero when they are not a
    /// picture. Safe on any thread.
    static func decode(_ data: Data) -> UInt {
        data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return 0 }
            var width: Int32 = 0
            var height: Int32 = 0
            guard
                let texture = tailscode_texture_scaled(
                    base, gsize(data.count), longestSide, &width, &height)
            else { return 0 }
            return UInt(bitPattern: UnsafeMutableRawPointer(texture))
        }
    }

    /// The machine's own sketch, which it has already kept small. Safe on any thread.
    static func sketch(_ frame: ImageGenPreviewFrame) -> UInt {
        frame.bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress,
                let texture = tailscode_texture_from_bytes(base, gsize(frame.bytes.count))
            else { return 0 }
            return UInt(bitPattern: UnsafeMutableRawPointer(texture))
        }
    }

    static func drop(_ bits: UInt) {
        if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
    }

    private static func weight(_ bits: UInt) -> Int {
        Gtk.textureSize(bits: bits).map { $0.width * $0.height * 4 } ?? 0
    }

    /// For a harness proving that a long session holds a bounded number of them.
    var summary: String {
        let bytes = held.values.reduce(0) { $0 + Self.weight($1) }
        return "\(held.count)/\(bytes >> 20)MB"
    }
}
