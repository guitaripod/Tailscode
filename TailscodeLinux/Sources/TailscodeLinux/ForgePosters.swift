import CGtkShim
import Foundation
import TailscodeCore

/// A clip's poster: the machine's own last sketch of it, kept when the render landed. A clip is a
/// file on another machine and nothing on this device can draw a still of it, but the sketch the
/// machine streamed while it rendered is exactly that — the picture the clip was becoming — so it
/// is written down once, when the clip is delivered, and the shelf shows it in the clip's tile. A
/// clip made before this existed, or on another desk, has no poster and wears a glyph instead:
/// nothing is invented.
enum ForgePosters {
    private static var directory: URL {
        let base =
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let url = base.appendingPathComponent("Tailscode", isDirectory: true)
            .appendingPathComponent("posters", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// The key a clip's poster is filed under: its place on the machine, flattened.
    static func key(for asset: ForgeAsset) -> String {
        let id = asset.subfolder.isEmpty ? asset.filename : asset.subfolder + "/" + asset.filename
        return id.replacingOccurrences(of: "/", with: "__")
    }

    static func url(for key: String) -> URL { directory.appendingPathComponent(key + ".img") }

    static func write(_ frame: ImageGenPreviewFrame, for asset: ForgeAsset) {
        try? frame.bytes.write(to: url(for: key(for: asset)), options: .atomic)
    }

    static func read(key: String) -> Data? {
        let file = url(for: key)
        guard let data = FileManager.default.contents(atPath: file.path) else { return nil }
        CacheDiet.used(file)
        return data
    }

    /// A still cannot be had again once the render that streamed it is over, so one is kept for as
    /// long as somebody still looks at its clip now and then.
    static func prune() {
        CacheDiet.prune(directory, keep: 365 * 86_400, cap: 64 << 20)
    }
}

/// The posters the shelf is showing, decoded off the main loop and only for the tiles near the
/// eye: the same discipline as the picture library's thumbnails, for clips.
final class ForgePosterLibrary: @unchecked Sendable {
    private(set) var textures: [String: UInt] = [:]
    private var wanted: Set<String> = []
    private var decoding: Set<String> = []
    var onChange: (@Sendable () -> Void)?

    func want(_ keys: [String]) {
        wanted = Set(keys)
        for (key, bits) in textures where !wanted.contains(key) {
            textures.removeValue(forKey: key)
            if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
        }
        for key in keys where textures[key] == nil && decoding.insert(key).inserted {
            Task.detached { [weak self] in
                let bits: UInt = {
                    guard let data = ForgePosters.read(key: key) else { return 0 }
                    return data.withUnsafeBytes { buffer in
                        guard let base = buffer.baseAddress else { return 0 }
                        var width: Int32 = 0
                        var height: Int32 = 0
                        guard
                            let texture = tailscode_texture_scaled(
                                base, gsize(data.count), 176, &width, &height)
                        else { return 0 }
                        return UInt(bitPattern: UnsafeMutableRawPointer(texture))
                    }
                }()
                Gtk.onMain { [weak self] in
                    guard let self else {
                        if bits != 0, let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
                        return
                    }
                    self.decoding.remove(key)
                    guard bits != 0, self.wanted.contains(key), self.textures[key] == nil else {
                        if bits != 0, let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
                        return
                    }
                    self.textures[key] = bits
                    self.onChange?()
                }
            }
        }
    }

    func release() {
        for bits in textures.values {
            if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
        }
        textures = [:]
        wanted = []
    }

    deinit {
        for bits in textures.values {
            if let raw = UnsafeMutableRawPointer(bitPattern: bits) { g_object_unref(raw) }
        }
    }
}
