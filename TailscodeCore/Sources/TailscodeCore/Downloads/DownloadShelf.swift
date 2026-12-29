import Foundation

/// The files behind the downloads: the pieces of those under way, the ledger that remembers them,
/// and the folders the whole ones go to.
///
/// What is under way is written into one file in place, so putting it away is a rename however large
/// it is. What a stopped download holds is kept for `patience` and up to `cap` in all, the least
/// recently touched let go of first, and a copy made only to be shared is let go of the same way.
/// What the person asked to keep is theirs and is never touched.
public struct DownloadShelf: Sendable {
    public static let patience: TimeInterval = 7 * 86_400
    public static let cap = 8 << 30
    public static let sharedPatience: TimeInterval = 86_400
    public static let sharedCap = 4 << 30
    /// How many downloads that are over the ledger remembers, and for how long.
    static let remembered = 60
    static let memory: TimeInterval = 30 * 86_400

    public let root: URL
    /// Where whole files go, in the app's documents, which the Files app shows.
    public let downloads: URL
    public let shared: URL

    public init(root: URL, downloads: URL, shared: URL) {
        self.root = root
        self.downloads = downloads
        self.shared = shared
    }

    private var ledger: URL { root.appendingPathComponent("ledger.json") }
    private func place(_ folder: String) -> URL { root.appendingPathComponent(folder, isDirectory: true) }
    private func whole(_ folder: String) -> URL { place(folder).appendingPathComponent("whole.part") }
    private func piece(_ folder: String, _ index: Int) -> URL { place(folder).appendingPathComponent("\(index).piece") }


    public func load() -> [DownloadRecord] {
        guard let data = try? Data(contentsOf: ledger) else { return [] }
        return (try? JSONDecoder().decode([Kept].self, from: data))?.compactMap(\.record) ?? []
    }

    /// A record a later version wrote in words this one does not know is passed over, not fatal.
    private struct Kept: Decodable {
        let record: DownloadRecord?
        init(from decoder: any Decoder) throws { record = try? DownloadRecord(from: decoder) }
    }

    public func save(_ records: [DownloadRecord]) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(records).write(to: ledger, options: .atomic)
    }


    /// Takes a piece the system just handed over, which it deletes the moment this returns.
    ///
    /// - Parameter folder: the ``DownloadRecord/folder`` it was asked for under.
    public func take(_ file: URL, as index: Int, in folder: String) throws {
        try FileManager.default.createDirectory(at: place(folder), withIntermediateDirectories: true)
        let target = piece(folder, index)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: file, to: target)
    }

    /// The pieces taken and not yet written into the file, from a process that ended in between.
    public func waiting(in folder: String) -> [Int] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: place(folder).path)) ?? []
        return names.compactMap { name in
            name.hasSuffix(".piece") ? Int(name.dropLast(".piece".count)) : nil
        }.sorted()
    }

    public func drop(_ index: Int, in folder: String) {
        try? FileManager.default.removeItem(at: piece(folder, index))
    }

    /// Writes a taken piece into its place in the file. Doing it twice does the same thing twice.
    public func write(_ index: Int, in folder: String, plan: DownloadPieces) throws {
        let source = piece(folder, index)
        guard let size = Self.size(of: source), size == plan.length(of: index) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let target = whole(folder)
        if !FileManager.default.fileExists(atPath: target.path) {
            guard FileManager.default.createFile(atPath: target.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            Self.leaveOutOfBackups(place(folder))
        }
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        let writer = try FileHandle(forWritingTo: target)
        defer { try? writer.close() }
        try writer.seek(toOffset: UInt64(plan.range(of: index).lowerBound))
        while try Self.copyStep(from: reader, to: writer) {}
        try writer.synchronize()
        try FileManager.default.removeItem(at: source)
    }

    private static func copyStep(from reader: FileHandle, to writer: FileHandle) throws -> Bool {
        #if canImport(ObjectiveC)
            try autoreleasepool { try step(from: reader, to: writer) }
        #else
            try step(from: reader, to: writer)
        #endif
    }

    private static func step(from reader: FileHandle, to writer: FileHandle) throws -> Bool {
        guard let chunk = try reader.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
        try writer.write(contentsOf: chunk)
        return true
    }

    /// Whether the file the pieces were written into is there, for a record that says it holds some.
    public func holdsPieces(of record: DownloadRecord) -> Bool {
        FileManager.default.fileExists(atPath: whole(record.folder).path)
    }

    /// The whole file, checked to be as long as the server said. A file of nothing has no pieces.
    public func finished(_ record: DownloadRecord) throws -> URL {
        let file = whole(record.folder)
        if record.total == 0 {
            try FileManager.default.createDirectory(at: place(record.folder), withIntermediateDirectories: true)
            try Data().write(to: file)
        }
        guard let total = record.total, Self.size(of: file) == total else { throw CocoaError(.fileReadCorruptFile) }
        return file
    }

    /// The whole file under its own name and still held here as well, for a library that takes the file
    /// it is given away and reads what it is from what it is called.
    public func lent(_ record: DownloadRecord) throws -> URL {
        let file = try finished(record)
        let target = place(record.folder).appendingPathComponent(record.name)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.linkItem(at: file, to: target)
        return target
    }

    /// Takes a copy of a file this device has already as the whole of a download, and answers with
    /// its size (``DownloadRecord/holdWhole(_:)``).
    public func adopt(_ file: URL, for record: DownloadRecord) throws -> Int {
        try FileManager.default.createDirectory(at: place(record.folder), withIntermediateDirectories: true)
        let target = whole(record.folder)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.copyItem(at: file, to: target)
        guard let size = Self.size(of: target) else { throw CocoaError(.fileReadUnknown) }
        return size
    }

    /// Throws away everything held of a download, of whichever cut but the one in `current`.
    public func discard(_ id: String, keeping current: String? = nil) {
        for name in folders where name.hasPrefix(id + ".") && name != current {
            try? FileManager.default.removeItem(at: place(name))
        }
    }

    private var folders: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? [])
            .filter { $0 != ledger.lastPathComponent }
    }


    /// Moves the whole file under its own name into the folder it goes to, beside whatever has that
    /// name already, and answers with the name it got.
    public func settle(_ record: DownloadRecord) throws -> URL {
        let file = try finished(record)
        let place = record.landing == .share ? shared : downloads
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        if record.landing == .share { Self.leaveOutOfBackups(place) }
        let target = Self.free(record.name, in: place)
        try FileManager.default.moveItem(at: file, to: target)
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: target.path)
        return target
    }

    /// Where a finished download is, or nil once it is not there any more: in Photos, or moved or
    /// deleted in Files, which is the person's right.
    public func place(of record: DownloadRecord) -> URL? {
        guard record.phase == .done, let name = record.landedAs, record.landing != .photos else { return nil }
        let file = (record.landing == .share ? shared : downloads).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    /// `film.mp4`, then `film 2.mp4`: a name in use is never written over.
    static func free(_ name: String, in folder: URL) -> URL {
        let first = folder.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: first.path) else { return first }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        for number in 2... {
            let next = folder.appendingPathComponent(ext.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(ext)")
            if !FileManager.default.fileExists(atPath: next.path) { return next }
        }
        return first
    }

    /// A name a server gave, as one a folder here can hold: no path, no leading dot, not too long.
    public static func safeName(_ name: String) -> String {
        let last = name.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        let plain = String(last.map { $0 == ":" || $0.isNewline || $0 == "\0" ? "_" : $0 })
            .trimmingCharacters(in: .whitespaces)
        let shown = plain.hasPrefix(".") ? "_" + plain.dropFirst() : plain
        guard !shown.isEmpty else { return "file" }
        guard shown.utf8.count > 200 else { return shown }
        let ext = String((shown as NSString).pathExtension.prefix(16))
        var stem = (shown as NSString).deletingPathExtension
        while stem.utf8.count > 180 { stem.removeLast() }
        return ext.isEmpty ? stem : stem + "." + ext
    }


    /// Lets go of what nobody is waiting for: the pieces of downloads that stopped long ago or that
    /// are too much together, folders no record knows, shared copies past their day, and the oldest
    /// lines of the ledger. Answers with the records as they are now.
    public func prune(_ records: [DownloadRecord], now: Date = Date()) -> [DownloadRecord] {
        CacheDiet.prune(shared, keep: Self.sharedPatience, cap: Self.sharedCap, now: now)
        var kept = Self.remember(records, now: now)
        let known = Set(kept.map(\.folder))
        for name in folders where !known.contains(name) { try? FileManager.default.removeItem(at: place(name)) }
        var idle = kept.indices.filter { !kept[$0].phase.isActive && kept[$0].phase != .done }
            .compactMap { index -> (index: Int, touched: Date, size: Int)? in
                let file = whole(kept[index].folder)
                guard let size = Self.size(of: file), let touched = CacheDiet.touched(file) else { return nil }
                return (index, touched, size)
            }.sorted { $0.touched < $1.touched }
        var held = idle.reduce(0) { $0 + $1.size }
        while let oldest = idle.first, held > Self.cap || now.timeIntervalSince(oldest.touched) > Self.patience {
            discard(kept[oldest.index].id)
            _ = DownloadMachine.apply(.piecesLost, to: &kept[oldest.index], now: now)
            held -= oldest.size
            idle.removeFirst()
        }
        return kept
    }

    /// The records under way, and the latest of those that are over.
    static func remember(_ records: [DownloadRecord], now: Date) -> [DownloadRecord] {
        let over = records.filter(\.phase.isOver).sorted { ($0.endedAt ?? $0.askedAt) > ($1.endedAt ?? $1.askedAt) }
            .prefix(remembered).filter { now.timeIntervalSince($0.endedAt ?? $0.askedAt) < memory }
        let staying = Set(over.map(\.id))
        return records.filter { !$0.phase.isOver || staying.contains($0.id) }
    }

    static func size(of file: URL) -> Int? {
        ((try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber)?.intValue
    }

    private static func leaveOutOfBackups(_ folder: URL) {
        #if canImport(Darwin)
            var folder = folder
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
        #endif
    }
}
