#if canImport(AVFoundation) && (os(iOS) || os(macOS))
    @preconcurrency import AVFoundation
    import CodingAgentKit
    import Foundation

    /// A smaller copy of a recording for a slow network: 1080p, which is more than the frames an
    /// agent is shown, at a tenth of what a 4K recording weighs.
    public struct AppleClipSlimmer: ClipSlimming {
        /// What such a copy weighs a second, in bytes.
        static let weight = 950_000.0
        /// How many pixels a second a phone's media engine takes through decoding and encoding, set
        /// where the slowest phone the app runs on is.
        static let speed = 500_000_000.0

        public init() {}

        public func estimate(_ file: URL) async -> SlimEstimate? {
            let asset = AVURLAsset(url: file)
            guard let track = try? await asset.loadTracks(withMediaType: .video).first,
                let (size, rate) = try? await track.load(.naturalSize, .nominalFrameRate),
                let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0
            else { return nil }
            let bytes = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.doubleValue ?? 0
            let slim = seconds * Self.weight
            guard slim * 1.5 < bytes else { return nil }
            let pixels = Double(size.width * size.height) * Double(max(rate, 24)) * seconds
            return SlimEstimate(bytes: Int(slim), seconds: pixels / Self.speed)
        }

        public func slim(_ file: URL, to copy: URL) async throws {
            let asset = AVURLAsset(url: file)
            let bright = try await asset.loadTracks(withMediaType: .video).first?.load(.mediaCharacteristics)
                .contains(.containsHDRVideo) ?? false
            let preset = bright ? AVAssetExportPreset1920x1080 : AVAssetExportPresetHEVC1920x1080
            guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
                throw UploadFailure.gone
            }
            try? FileManager.default.removeItem(at: copy)
            try await session.export(to: copy, as: .mp4)
        }
    }

    /// The first picture of a video and how long it is, for the chip that stands for it.
    public enum AppleClipPoster {
        public static func seconds(of file: URL) async -> Double? {
            guard let seconds = try? await AVURLAsset(url: file).load(.duration).seconds, seconds.isFinite else {
                return nil
            }
            return seconds
        }

        public static func picture(of file: URL, longest: CGFloat) async -> CGImage? {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: longest, height: longest)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
            return try? await generator.image(at: CMTime(seconds: 0.1, preferredTimescale: 600)).image
        }
    }

    extension ClipListener {
        /// Hears a video with the system's own dictation. Nil where there is none, before iOS and
        /// macOS 26.
        public static var apple: ClipListener? {
            guard #available(iOS 26, macOS 26, *) else { return nil }
            return ClipListener(recognizer: { AppleDictationRecognizer() }, sound: appleSound)
        }

        @Sendable private static func appleSound(of file: URL, upTo longest: TimeInterval) async -> [Int16] {
            let asset = AVURLAsset(url: file)
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
                let reader = try? AVAssetReader(asset: asset)
            else { return [] }
            let output = AVAssetReaderTrackOutput(
                track: track,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: SpeechStretches.rate,
                    AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
                ])
            reader.add(output)
            reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: longest, preferredTimescale: 600))
            guard reader.startReading() else { return [] }
            var samples: [Int16] = []
            while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
                if Task.isCancelled { return [] }
                let count = CMBlockBufferGetDataLength(block) / 2
                samples += [Int16](unsafeUninitializedCapacity: count) { target, used in
                    guard let base = target.baseAddress,
                        CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: count * 2, destination: base) == noErr
                    else { return }
                    used = count
                }
            }
            return samples
        }
    }
#endif
