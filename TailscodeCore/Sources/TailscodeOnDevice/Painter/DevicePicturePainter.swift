#if canImport(CoreAI)
    import CoreAI
    import CoreGraphics
    import Foundation
    import ImageIO
    import TailscodeCore
    import UniformTypeIdentifiers

    /// The painter inside the device, as the Studio's queue knows it: one job at a time, nothing held
    /// for long that the phone could use elsewhere, and never a brush lifted behind another app.
    @available(iOS 27.0, macOS 27.0, *)
    public final class DevicePicturePainter: DeviceImageEngine, @unchecked Sendable {
        /// How long the model stays open with nothing to paint. Another picture of the same words starts
        /// at once while it is, and it holds more than a gigabyte.
        private static let patience: Duration = .seconds(90)
        private static let parts = [
            "Encoder1.aimodelc", "Encoder2.aimodelc", "Painter.aimodelc", "Decoder.aimodelc", "Eye.aimodelc", "words.bin",
        ]

        private let folder: URL
        private let onOutcome: @Sendable (String) -> Void
        private let painter: KleinPainter
        private let lock = NSLock()
        private var isAway: Bool
        private var painting: Task<Data, any Error>?
        private var leaving: Task<Void, Never>?

        /// - Parameter isAway: whether the app was started behind others.
        public init(folder: URL, isAway: Bool, onOutcome: @escaping @Sendable (String) -> Void) {
            self.folder = folder
            self.isAway = isAway
            self.onOutcome = onOutcome
            painter = KleinPainter(folder: folder)
            Self.keepOutOfBackups(folder.deletingLastPathComponent())
        }

        public var isReady: Bool {
            Self.parts.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: $0).path) }
        }

        /// What the chip of this device is called, which says what has to be compiled for it.
        public static var chip: String { AIModel.deviceArchitectureName }

        /// About how many bytes of address space the app has left to open the model in.
        public var room: Int { PaintRoom.left }

        /// Has the system forget what it prepared, so that the next picture is the first one ever.
        public static func forgetPreparations() throws {
            try AIModelCache.default.deleteAll()
        }

        public func expect() {
            guard !lock.withLock({ isAway }), isReady else { return }
            leaveLater()
            Task { await painter.expect() }
        }

        public func prepare(progress: @escaping @Sendable (Double) -> Void) async throws {
            guard isReady else { throw DeviceImageError.missingWeights }
            let start = ContinuousClock.now
            let diary = Diary()
            try await painter.prepare(progress: progress) { event in
                if case .took(let name, let time) = event { diary.note(name, time) }
            }
            onOutcome("device painter prepared in \(Diary.words(start.duration(to: .now))): \(diary.line)")
        }

        public func forget() async {
            await painter.release()
            do { try Self.forgetPreparations() } catch { onOutcome("device painter not forgotten: \(error)") }
        }

        /// The app went behind others: what is being painted is stopped, and the memory given back.
        public func putDown() {
            let painting = lock.withLock {
                isAway = true
                return self.painting
            }
            painting?.cancel()
            relieve()
        }

        /// The app is in front again.
        public func pickUp() {
            lock.withLock { isAway = false }
        }

        /// The memory is wanted elsewhere.
        public func relieve() {
            lock.withLock {
                leaving?.cancel()
                leaving = nil
            }
            Task { await painter.release() }
        }

        public func paint(
            _ job: ImageGenJob, progress: @escaping @Sendable (ImageGenProgress) -> Void
        ) async throws -> Data {
            guard isReady else { throw DeviceImageError.missingWeights }
            let task = lock.withLock { () -> Task<Data, any Error>? in
                guard !isAway else { return nil }
                leaving?.cancel()
                let task = Task(priority: .userInitiated) { [before = painting] in
                    _ = await before?.result
                    try Task.checkCancellation()
                    return try await self.picture(job, progress)
                }
                painting = task
                return task
            }
            guard let task else { throw CancellationError() }
            defer {
                lock.withLock { if painting == task { painting = nil } }
                leaveLater()
            }
            do {
                return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
            } catch {
                if task.isCancelled || lock.withLock({ isAway }) { throw CancellationError() }
                onOutcome("device picture failed: \(error)")
                if case PaintFailure.noRoom = error { throw DeviceImageError.noRoom }
                throw error as? DeviceImageError ?? .failed
            }
        }

        private func picture(
            _ job: ImageGenJob, _ progress: @escaping @Sendable (ImageGenProgress) -> Void
        ) async throws -> Data {
            var ask = PaintAsk(
                prompt: job.ask.prompt, seed: UInt32(truncatingIfNeeded: job.seed), steps: DeviceImageGen.steps)
            if let reference = job.ask.references.first {
                guard let image = Self.picture(at: reference.path) else { throw DeviceImageError.referenceUnreadable }
                ask.reference = image
            }
            let start = ContinuousClock.now
            let diary = Diary()
            let image = try await painter.paint(ask) { event in
                switch event {
                case .reading: progress(ImageGenProgress(stage: .encoding))
                case .painting(let step, let steps):
                    progress(
                        ImageGenProgress(
                            stage: .painting, step: step, steps: steps, fraction: Double(step - 1) / Double(steps)))
                case .developing: progress(ImageGenProgress(stage: .decoding, fraction: 1))
                case .took(let name, let time): diary.note(name, time)
                }
            }
            let data = try Self.file(image)
            onOutcome("device picture in \(Diary.words(start.duration(to: .now))): \(diary.line)")
            return data
        }

        private func leaveLater() {
            lock.withLock {
                leaving?.cancel()
                leaving = Task { [painter] in
                    guard (try? await Task.sleep(for: Self.patience)) != nil else { return }
                    await painter.release()
                }
            }
        }

        /// A picture to start from, turned the way it is looked at and no larger than is read of it.
        private static func picture(at path: String) -> CGImage? {
            guard let source = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1024,
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }

        private static func file(_ image: CGImage) throws -> Data {
            let data = NSMutableData()
            guard
                let target = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
            else { throw DeviceImageError.failed }
            CGImageDestinationAddImage(target, image, nil)
            guard CGImageDestinationFinalize(target) else { throw DeviceImageError.failed }
            return data as Data
        }

        /// Four gigabytes that can be fetched again are nobody's to carry in a backup, nor is what they are made of.
        private static func keepOutOfBackups(_ folder: URL) {
            var folder = folder
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
        }

        /// What each part of a picture took, in the order it was done.
        private final class Diary: @unchecked Sendable {
            private let lock = NSLock()
            private var notes: [String] = []

            func note(_ name: String, _ time: Duration) {
                lock.withLock { notes.append("\(name) \(Self.words(time))") }
            }

            var line: String { lock.withLock { notes.joined(separator: ", ") } }

            static func words(_ time: Duration) -> String {
                (time / .seconds(1)).formatted(.number.precision(.fractionLength(2)).locale(Locale(identifier: "en_US_POSIX"))) + " s"
            }
        }
    }
#endif
