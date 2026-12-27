#if DEBUG
    import AVFoundation
    import CoreImage
    import QuartzCore
    @preconcurrency import ScreenCaptureKit
    import os

    /// Films the app's own windows on the virtual display of `LiveShot`, from inside the app: what a process put on the screen
    /// itself it may film without anybody's leave, so this works on a Mac that nobody sits at.
    ///
    /// It takes one frame of a scene after the other: `FilmClock` goes to the next, the app draws it, and once the display shows it, it
    /// is written with the time it has in the film and not with that at which it came. A take therefore has every frame, however
    /// busy the Mac is.
    final class LiveFilm: NSObject, SCStreamOutput, @unchecked Sendable {
        /// How far the frame has come that is being taken. The app draws it at the refresh after the one at which the clock went on, and
        /// what it drew is on its way to the display at the one after that.
        private enum Stage {
            case written, begun, drawn
            /// What the display shows from this time of the wall on is the frame.
            case shown(from: CFTimeInterval)
        }

        /// The clock's time of the first frame, with which the film begins.
        let began: CFTimeInterval
        /// How long the film has taken so far.
        var took: CFTimeInterval { QuartzCore.CACurrentMediaTime() - opening }
        private let opening = QuartzCore.CACurrentMediaTime()
        private let stage = OSAllocatedUnfairLock(initialState: Stage.shown(from: 0))
        private let stream: SCStream
        private let writer: AVAssetWriter
        private let input: AVAssetWriterInput
        private let frames: AVAssetWriterInputPixelBufferAdaptor
        private let queue = DispatchQueue(label: "live-film", qos: .userInteractive)
        private var opened: CheckedContinuation<Void, Never>?
        private var last: CVPixelBuffer?
        /// How often the display has said that it still shows what it did, since the last frame.
        private var unchanged = 0

        /// Starts to film, and is there once the first frame is.
        ///
        /// - Parameters:
        ///   - part: what is filmed of the display, in points from its top left.
        init(of part: CGRect, on display: CGDirectDisplayID, to file: URL) async throws {
            _ = Self.unmarked
            began = CACurrentMediaTime()
            let content = try await SCShareableContent.currentProcess
            guard let screen = content.displays.first(where: { $0.displayID == display }),
                let app = content.applications.first(where: { $0.processID == getpid() })
            else { throw SelfTestFailure("nothing of this app is on display \(display)") }
            let filter = SCContentFilter(display: screen, including: [app], exceptingWindows: [])
            let scale = CGFloat(filter.pointPixelScale)
            let size = CGSize(width: part.width * scale, height: part.height * scale)
            let set = SCStreamConfiguration()
            set.sourceRect = part
            set.width = Int(size.width)
            set.height = Int(size.height)
            set.minimumFrameInterval = CMTime(value: 1, timescale: 60)
            set.queueDepth = 8
            set.showsCursor = false
            set.colorSpaceName = CGColorSpace.sRGB
            stream = SCStream(filter: filter, configuration: set, delegate: nil)
            try? FileManager.default.removeItem(at: file)
            writer = try AVAssetWriter(outputURL: file, fileType: .mov)
            input = AVAssetWriterInput(mediaType: .video, outputSettings: Self.encoded(at: size))
            input.expectsMediaDataInRealTime = true
            frames = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: nil)
            super.init()
            writer.add(input)
            guard writer.startWriting() else { throw writer.error ?? SelfTestFailure("nothing can be written to \(file.path)") }
            writer.startSession(atSourceTime: .zero)
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
            await withCheckedContinuation { over in
                queue.async { [self] in
                    if last == nil { opened = over } else { over.resume() }
                }
            }
        }

        /// Has the windows keep their three buttons, in whose place macOS would put the sign that they are being shared: each of
        /// them is told that nobody looks on, whenever it asks, and the sign that a title bar still draws when it is laid out
        /// anew is clear.
        private static let unmarked: Void = {
            let nothing: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
            let no: @convention(block) (AnyObject) -> Bool = { _ in false }
            for (type, name, answer) in [
                ("NSWindow", "_setInSharingSession:", nothing), ("NSWindow", "_updateButtonsForWindowSharingSession", nothing),
                ("NSWindow", "hasActiveWindowSharingSession", no), ("NSWindowAuxiliary", "setInSharingSession:", nothing),
                ("NSWindowAuxiliary", "inSharingSession", no), ("NSThemeFrame", "_updateButtonsForWindowSharingSession", nothing),
                ("NSThemeFrame", "_updateObscuredStateOfButtonsForWindowSharingSession", nothing),
            ] as [(String, String, Any)] {
                guard let mark = class_getInstanceMethod(NSClassFromString(type), NSSelectorFromString(name)) else { continue }
                method_setImplementation(mark, imp_implementationWithBlock(answer))
            }
            clear(NSClassFromString("NSWindowSharingSessionRecipientIndicator"))
        }()

        /// Has every view of this class be there and never be seen, whatever it is told.
        private static func clear(_ sign: AnyClass?) {
            let name = #selector(setter: NSView.alphaValue)
            guard let sign, let fade = class_getInstanceMethod(NSView.self, name) else { return }
            let faded = unsafeBitCast(method_getImplementation(fade), to: (@convention(c) (AnyObject, Selector, CGFloat) -> Void).self)
            let placed: @convention(block) (NSView) -> Void = { faded($0, name, 0) }
            let told: @convention(block) (NSView, CGFloat) -> Void = { view, _ in faded(view, name, 0) }
            class_addMethod(sign, #selector(NSView.viewDidMoveToSuperview), imp_implementationWithBlock(placed), "v@:")
            class_addMethod(sign, name, imp_implementationWithBlock(told), "v@:d")
        }

        /// As good as the encoder makes it, and named in the colours that the store's films are in.
        private static func encoded(at size: CGSize) -> [String: Any] {
            [
                AVVideoCodecKey: AVVideoCodecType.hevc, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
                AVVideoCompressionPropertiesKey: [AVVideoQualityKey: 0.9],
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_IEC_sRGB,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
            ]
        }

        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard let told = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                let status = (told.first?[.status] as? Int).flatMap(SCFrameStatus.init),
                case .shown(let from) = stage.withLock({ $0 }), CMSampleBufferGetPresentationTimeStamp(buffer).seconds >= from,
                let frame = shown(by: buffer, of: status), write(frame)
            else { return }
            unchanged = 0
            stage.withLock { $0 = .written }
            opened?.resume()
            opened = nil
        }

        /// What the display shows. It hands over no picture when nothing moved, and the frame is the one before then, once it has
        /// said so often enough that nothing can still be on its way to it.
        private func shown(by buffer: CMSampleBuffer, of status: SCFrameStatus) -> CVPixelBuffer? {
            switch status {
            case .complete: return CMSampleBufferGetImageBuffer(buffer)
            case .idle:
                unchanged += 1
                return unchanged > 3 ? last : nil
            default: return nil
            }
        }

        /// Takes the scene a step further, at every refresh of the display.
        @MainActor func refresh() {
            switch stage.withLock({ $0 }) {
            case .written:
                FilmClock.step()
                stage.withLock { $0 = .begun }
            case .begun: stage.withLock { $0 = .drawn }
            case .drawn: stage.withLock { $0 = .shown(from: QuartzCore.CACurrentMediaTime()) }
            case .shown: break
            }
        }

        private func write(_ frame: CVPixelBuffer) -> Bool {
            let time = CMTime(value: CMTimeValue(FilmClock.frame), timescale: CMTimeScale(FilmClock.rate))
            guard input.isReadyForMoreMediaData, frames.append(frame, withPresentationTime: time) else { return false }
            last = frame
            return true
        }

        /// Ends the film on its last frame, waits until it is on disk, and leaves that picture in `still`. Throws where the file broke
        /// off on the way.
        func end(still: URL?) async throws {
            try? await stream.stopCapture()
            await withCheckedContinuation { over in
                queue.async { [self] in
                    input.markAsFinished()
                    writer.finishWriting { over.resume() }
                }
            }
            guard writer.status == .completed else { throw writer.error ?? SelfTestFailure("the film ended as \(writer.status.rawValue)") }
            guard let still, let last, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return }
            try CIContext().writePNGRepresentation(of: CIImage(cvPixelBuffer: last), to: still, format: .RGBA8, colorSpace: space)
        }
    }
#endif
