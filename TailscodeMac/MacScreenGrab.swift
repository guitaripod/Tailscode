import AppKit
import TailscodeCore

/// A region of the screen, dragged over and handed back as a picture. The copy a person installs
/// themselves runs the system's own interactive capture, so the crosshair, the window snapping and
/// Escape are macOS's. The App Store's copy is sandboxed, where that capture cannot be drawn, and
/// draws the drag itself (`ScreenGrabStage`). Either way the picture is read from a file in this app's
/// temporary folder, which is then removed.
@MainActor
enum MacScreenGrab {
    enum Outcome {
        case picture(PendingAttachment)
        case cancelled
        case failed(String)
    }

    private static let tool = "/usr/sbin/screencapture"

    /// - Parameter window: the window that is stepping out of the way of the drag.
    static func grab(hiding window: NSWindow, then done: @escaping @MainActor (Outcome) -> Void) {
        #if TAILSCODE_MAS
            dragOurselves(hiding: window, then: done)
        #else
            runTheTool(then: done)
        #endif
    }

    private static func freshFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("tailscode-grab-\(UUID().uuidString).png")
    }

    private static func runTheTool(then done: @escaping @MainActor (Outcome) -> Void) {
        let url = freshFile()
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["-i", "-x", "-o", url.path]
        process.terminationHandler = { _ in
            Task { @MainActor in
                guard FileManager.default.fileExists(atPath: url.path) else { return done(.cancelled) }
                done(take(url))
            }
        }
        do {
            try process.run()
        } catch {
            done(.failed(Localized.text("The screen could not be captured.")))
        }
    }

    private static func dragOurselves(hiding window: NSWindow, then done: @escaping @MainActor (Outcome) -> Void) {
        ScreenGrabStage.begin(hiding: window) { outcome in
            switch outcome {
            case .cancelled: done(.cancelled)
            case .failed: done(.failed(Localized.text("The screen could not be captured.")))
            case .refused:
                done(
                    .failed(
                        Localized.text(
                            "Allow Tailscode under Screen Recording in System Settings, then open Tailscode again.")))
            case .picture(let image):
                Task {
                    let url = freshFile()
                    let isWritten = await Task.detached(priority: .userInitiated) { write(image, to: url) }.value
                    done(isWritten ? take(url) : .failed(Localized.text("The screen could not be captured.")))
                }
            }
        }
    }

    private nonisolated static func write(_ image: CGImage, to url: URL) -> Bool {
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }

    /// Reads the picture and removes its file.
    private static func take(_ url: URL) -> Outcome {
        defer { try? FileManager.default.removeItem(at: url) }
        switch AttachmentIntake.read(path: url.path) {
        case .success(let read):
            return .picture(PendingAttachment(name: "screen.png", mime: read.mime, data: read.data))
        case .failure(let refusal):
            return .failed(refusal.message)
        }
    }
}
