import AVFoundation
import MidgarCore
import TailscodeCore

/// What this app's clips and songs do to the sound of the phone: nothing, until somebody asks to
/// hear one.
///
/// The category an app starts with stops every other app's sound the moment a player of its own
/// runs, muted or not, so a silent loop starts only once the session is one that mixes. A clip that
/// is heard claims the sound: the ring switch no longer silences it, and whatever else was playing
/// makes room. When the last claim is let go the sound goes back to the app it was taken from.
///
/// The session is asked on a queue of its own and in order, because a call into it can hold a
/// thread for longer than a frame.
enum ClipAudio {
    /// One player on the phone's session, for as long as somebody holds this: a heard one has the
    /// sound for itself, and one with nothing to hear stands beside whatever is playing, with the
    /// category Picture in Picture asks for.
    final class Claim: Sendable {
        private let id = UUID()

        fileprivate init(isHeard: Bool) {
            ClipAudio.line.async { [id] in ClipAudio.take(id, isHeard: isHeard) }
        }

        /// The player stands still and keeps the sound for when it goes on: what was playing before
        /// it must not start because somebody pressed pause.
        func pause() {
            ClipAudio.line.async { [id] in
                if ClipAudio.standing[id] == .heard { ClipAudio.standing[id] = .paused }
            }
        }

        deinit {
            ClipAudio.line.async { [id] in ClipAudio.letGo(id) }
        }
    }

    private enum Standing {
        case heard
        case paused
        case silent
    }

    private static let line = DispatchQueue(label: "clip-audio", qos: .userInitiated)
    nonisolated(unsafe) private static var standing: [UUID: Standing] = [:]

    private static var hasSound: Bool { standing.values.contains { $0 != .silent } }
    private static var isPlaying: Bool { standing.values.contains { $0 != .paused } }

    /// Asked for each time something starts to play, since a call, a dictation or a spoken line may
    /// have had the session in between.
    static func claim(isHeard: Bool = true) -> Claim { Claim(isHeard: isHeard) }

    /// Runs `act` on the main thread once everything asked of the session so far is done, and a
    /// silent player started then no longer stops what another app plays.
    static func settled(_ act: @escaping @MainActor @Sendable () -> Void) {
        line.async {
            keepQuiet()
            DispatchQueue.main.async { MainActor.assumeIsolated(act) }
        }
    }

    /// Readies the session for a short sound of this app's own, beside whatever other apps play. The
    /// ring switch silences it, so there is none while a clip or a song is on whose session the
    /// switch does not reach; one somebody has just `asked` for is heard whatever the switch says.
    /// False when it must not play, as while the microphone is open and would hear it. It waits for
    /// what was asked before, so it is not for the main thread.
    static func makeWay(asked: Bool) -> Bool {
        line.sync {
            let session = AVAudioSession.sharedInstance()
            guard !isRecording(session), asked || !isPlaying else { return false }
            if asked, session.category != .playback {
                attempt("a sound asked for") { try AppleVoiceAudioSession.join(.playback) }
            } else if !asked, session.category != .ambient {
                attempt("a quiet sound") { try session.setCategory(.ambient) }
            }
            return true
        }
    }

    private static func keepQuiet() {
        let session = AVAudioSession.sharedInstance()
        guard standing.isEmpty, session.category == .soloAmbient else { return }
        attempt("a silent clip") { try session.setCategory(.ambient) }
    }

    /// A call or a dictation keeps the session it records with: a clip opened meanwhile is heard
    /// through it rather than taking the microphone away.
    private static func take(_ id: UUID, isHeard: Bool) {
        standing[id] = isHeard ? .heard : .silent
        let session = AVAudioSession.sharedInstance()
        guard !isRecording(session) else { return }
        if isHeard {
            attempt("a clip that is heard") {
                try session.setCategory(.playback, mode: .moviePlayback)
                try session.setActive(true)
            }
        } else if !hasSound {
            attempt("a video without sound") { try stepAside() }
        }
    }

    /// Only a session as a claim left it, or one a quiet sound has had since, is given back:
    /// anything else is somebody's who came after.
    private static func letGo(_ id: UUID) {
        guard let was = standing.removeValue(forKey: id), !hasSound else { return }
        let session = AVAudioSession.sharedInstance()
        let isOurs = session.category == .playback && session.mode == .moviePlayback
        guard isOurs || session.category == .ambient else { return }
        if was != .silent {
            attempt("giving the sound back") {
                try session.setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
        attempt("a silent clip") {
            if standing.isEmpty { try session.setCategory(.ambient) } else { try stepAside() }
        }
    }

    private static func stepAside() throws {
        try AppleVoiceAudioSession.join(.playback, mode: .moviePlayback)
    }

    private static func isRecording(_ session: AVAudioSession) -> Bool {
        session.category == .playAndRecord || session.category == .record
    }

    private static func attempt(_ what: String, _ ask: () throws -> Void) {
        do {
            try ask()
        } catch {
            MidgarLog.error("audio session refused for \(what): \(error)", category: .ui)
        }
    }
}
