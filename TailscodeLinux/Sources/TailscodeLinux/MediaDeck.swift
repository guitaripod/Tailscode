import CGtkShim
import CodingAgentKit
import CodingAgentKitApple
import Foundation
import TailscodeCore

/// The videos and songs this desk's transcripts name (`MediaMentions`): where each can be played
/// from, how long it is, its first frame, and the one song playing.
///
/// A file is read once per row: one on this machine is played from the disk, a bridge elsewhere hands
/// a ticket URL libmpv can stream and seek in, and a server without tickets has the whole file
/// streamed into the cache first. A press plays as soon as that is known; the picture may come later.
/// A video's first frame and every file's length come from a headless libmpv probe off the main
/// thread, the frame decoded into the device's picture store like any transcript picture. Rows are rebuilt all the time, so
/// nothing here lives in a widget: a row reads its state and the panes listening redraw it when
/// what it is changes. A playing song's line is the exception: its time, its bar and its button are
/// moved where they stand twice a second (`attach`), so a drag on the bar is never rebuilt away.
///
/// Main thread only, except the work it hands to detached tasks.
final class MediaDeck: @unchecked Sendable {
    static let shared = MediaDeck()

    enum State: Sendable, Equatable {
        case reading
        case ready(Ready)
        case failed(NamedMediaFailure)
    }

    struct Ready: Sendable, Equatable {
        /// What a player opens: a file on this machine, a ticket URL, or a file in this desk's cache.
        let source: String
        let duration: Double?
        /// The first frame on disk, for a video whose probe wrote one.
        let poster: String?
    }

    /// The widgets of a song's line that move while it plays, as bits: a line is GTK's, and GTK
    /// destroys it with its row.
    struct LiveLine {
        let button: UInt
        let detail: UInt
        let bar: UInt
    }

    /// The widgets of a clip's transport and face that move while it plays, as bits: a tile is
    /// GTK's, and GTK destroys it with its row. The deck owns the player; the row owns the widgets
    /// it hands over here, so a rebuilt row can take the same player back.
    struct LiveTransport {
        let transport: UnsafeMutablePointer<GtkWidget>
        let opener: UnsafeMutablePointer<GtkWidget>
        let mark: UnsafeMutablePointer<GtkWidget>
        let chip: UnsafeMutablePointer<GtkWidget>?
        let button: UnsafeMutablePointer<GtkWidget>
        let position: UnsafeMutablePointer<GtkWidget>
        let bar: UnsafeMutablePointer<GtkWidget>
        let mute: UnsafeMutablePointer<GtkWidget>
    }

    /// The one named video playing where its row stands: its player, the tile it was adopted into
    /// and the transport that row built. It lives here rather than in the row because a row is
    /// rebuilt on every state of the chat, and an mpv render context dies with the widget that was
    /// its area.
    final class Inline {
        let key: String
        let name: String
        let source: String
        let playhead: String
        let owner: ObjectIdentifier
        let looping: Bool
        var player: OpaquePointer?
        var box: UnsafeMutableRawPointer?
        var area: UnsafeMutablePointer<GtkWidget>?
        var stage: UnsafeMutablePointer<GtkWidget>?
        var controls: LiveTransport?
        var paused = false
        var muted = false
        var startAt: Double?
        var started = false
        /// When the press that started it was made, until the clip runs.
        var pressed: gint64 = 0
        var duration: Double?

        init(
            key: String, name: String, source: String, playhead: String,
            owner: ObjectIdentifier, looping: Bool
        ) {
            self.key = key
            self.name = name
            self.source = source
            self.playhead = playhead
            self.owner = owner
            self.looping = looping
        }
    }

    private struct InlineRow {
        let stage: UnsafeMutablePointer<GtkWidget>
        let controls: LiveTransport
    }

    /// The key a video's first frame is kept under in the picture store.
    static func posterKey(_ key: String) -> String { "poster|" + key }

    /// What each row's file turned out to be, held with the URL it was read for: a row keeps its
    /// key when the words naming its file change, and a different file is a fresh read.
    private var states: [String: (url: String, state: State)] = [:]
    private var listeners: [Int: @Sendable (String) -> Void] = [:]
    private var nextListener = 0
    private var restoring: Set<String> = []
    private var pruned = false
    private var lines: [String: LiveLine] = [:]

    private var audio: OpaquePointer?
    private var audioBox: UnsafeMutableRawPointer?
    /// The GL area libmpv makes with every player. A song never draws, so the area is never put in
    /// a window; the deck holds the one reference that keeps it from leaking and lets it go after
    /// the player.
    private var audioArea: UnsafeMutablePointer<GtkWidget>?
    private var audioOwner: ObjectIdentifier?
    private var audioStart: Double?
    private(set) var playingKey: String?
    private(set) var audioPaused = false
    private var ticking = false
    private var settingBar = false

    private var inline: Inline?
    private var inlineRows: [String: InlineRow] = [:]
    private var inlineTicking = false
    private var settingInlineBar = false

    /// The clip playing where it stands, when one is, and whether it is running.
    var inlineKey: String? { inline?.key }
    var inlineIsPlaying: Bool { inline.map { !$0.paused } ?? false }
    var inlinePlayer: OpaquePointer? { inline?.player }
    var isSettingInlineBar: Bool { settingInlineBar }

    func state(_ key: String, url: String?) -> State? {
        guard let entry = states[key], entry.url == (url ?? "") else { return nil }
        return entry.state
    }

    func listen(_ heard: @escaping @Sendable (String) -> Void) -> Int {
        nextListener += 1
        listeners[nextListener] = heard
        return nextListener
    }

    func stopListening(_ id: Int) {
        listeners[id] = nil
    }

    private func announce(_ key: String) {
        for heard in listeners.values { heard(key) }
    }

    /// Finds out what a named file is, once: asking again for a row already read, or being read,
    /// costs nothing, so every rebuild of every row may ask. `force` reads a failed one again.
    func read(
        _ reference: FileReference, key: String, backend: (any CodingAgentBackend)?,
        server: ConnectionProfile? = nil, force: Bool = false
    ) {
        let url = reference.url ?? ""
        if let known = states[key], known.url == url {
            guard force, case .failed = known.state else { return }
        }
        guard let backend, let kind = MediaKind.of(reference), kind.isPlayed else { return }
        if playingKey == key { stopAudio() }
        if inline?.key == key { stopInline() }
        states[key] = (url, .reading)
        if force { announce(key) }
        pruneOnce()
        tailscode_mpv_numeric_locale()
        let cache = Self.cacheDirectory
        Task.detached(priority: .userInitiated) { [weak self] in
            switch await Self.locate(reference, server: server, backend: backend, cache: cache) {
            case .failure(let failure):
                if failure == .missing { MediaMisses.note(reference) }
                Gtk.onMain { [weak self] in self?.settle(key, url: url, .failure(failure)) }
            case .success(let source):
                MediaMisses.hold(reference)
                await self?.look(into: source, reference, kind: kind, key: key, url: url, cache: cache)
            }
        }
    }

    private func settle(_ key: String, url: String, _ outcome: Result<Ready, NamedMediaFailure>) {
        guard states[key]?.url == url else { return }
        switch outcome {
        case .success(let ready):
            states[key] = (url, .ready(ready))
            if let poster = ready.poster { restorePoster(key, from: poster) }
        case .failure(let failure):
            guard inline?.key != key, playingKey != key else { return }
            states[key] = (url, .failed(failure))
        }
        announce(key)
    }

    /// How long a tile waits for its picture before it can be pressed without one. An idle machine
    /// has the picture in a quarter of a second, and the row is then built once.
    private static let patience: Duration = .milliseconds(400)
    /// How long after a look that ran out of time the file is looked at again, in seconds.
    private static let lookAgain: [UInt64] = [20, 60]

    /// Reads a file's length and first frame, which a press need not wait for: the row is ready to
    /// play once `patience` is over. A look that ran out of time says the machine is busy and nothing
    /// about the file, so the row stays ready and is looked at again; it used to be called unplayable,
    /// for good, on a machine under load.
    private func look(
        into source: String, _ reference: FileReference, kind: MediaKind, key: String, url: String, cache: URL
    ) async {
        let plain = Ready(source: source, duration: nil, poster: nil)
        let offer = Task { [weak self] in
            try await Task.sleep(for: Self.patience)
            Gtk.onMain { [weak self] in
                guard let self, let held = self.states[key], held.url == url, held.state == .reading
                else { return }
                self.settle(key, url: url, .success(plain))
            }
        }
        defer { offer.cancel() }
        for wait in [0] + Self.lookAgain {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard let outcome = await Self.inspect(source, reference, kind: kind, cache: cache) else {
                AppLog.write(.ui, "no picture of \(MediaTileReading.name(of: reference)) yet: the look ran out of time")
                continue
            }
            Gtk.onMain { [weak self] in self?.settle(key, url: url, outcome) }
            return
        }
    }

    /// The first frame back in the picture store, for a row whose frame was shed while nothing
    /// drew it. Main thread.
    func restorePoster(_ key: String, from path: String) {
        guard !restoring.contains(key) else { return }
        restoring.insert(key)
        Task.detached(priority: .utility) { [weak self] in
            let preview = (try? Data(contentsOf: URL(fileURLWithPath: path)))
                .flatMap { PictureDecode.preview(of: $0) }
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.restoring.remove(key)
                guard let preview else { return }
                PictureStore.shared.store(preview, forKey: Self.posterKey(key))
                self.announce(key)
            }
        }
    }

    /// A row whose source stopped answering (a ticket the bridge forgot when it restarted) is read
    /// again from the start.
    func forget(_ key: String) {
        if inline?.key == key { stopInline() }
        states[key] = nil
        announce(key)
    }

    /// Where a file is played from.
    private static func locate(
        _ reference: FileReference, server: ConnectionProfile?, backend: any CodingAgentBackend, cache: URL
    ) async -> Result<String, NamedMediaFailure> {
        do {
            if let local = CarriedMedia.file(of: reference) { return .success(local.path) }
            if let local = MediaSourcing.localPath(of: reference, on: server) { return .success(local) }
            if let streaming = backend as? any MediaStreamingBackend,
                let stream = try await streaming.mediaStream(for: reference, playback: .any)
            {
                return .success(stream.url.absoluteString)
            }
            let file = cache.appendingPathComponent(cacheName(reference))
            if !FileManager.default.fileExists(atPath: file.path) {
                try await backend.fetchFile(reference, to: file)
            }
            return .success(file.path)
        } catch {
            return .failure(MediaTileReading.failure(error))
        }
    }

    /// A file's length and for a video its first frame, or nil when mpv had no time to say.
    private static func inspect(
        _ source: String, _ reference: FileReference, kind: MediaKind, cache: URL
    ) async -> Result<Ready, NamedMediaFailure>? {
        guard tailscode_mpv_available() != 0 else {
            return .success(Ready(source: source, duration: nil, poster: nil))
        }
        let posterDirectory = kind == .video
            ? cache.appendingPathComponent("posters/" + stem(reference), isDirectory: true) : nil
        if let posterDirectory {
            try? FileManager.default.removeItem(at: posterDirectory)
            try? FileManager.default.createDirectory(
                at: posterDirectory, withIntermediateDirectories: true)
        }
        let (opened, duration) = await probe(source, posters: posterDirectory?.path)
        let poster = posterDirectory?.appendingPathComponent("00000001.jpg").path
        let wrote = poster.map { FileManager.default.fileExists(atPath: $0) } ?? false
        if opened != 0, !wrote {
            if opened == TAILSCODE_MPV_PROBE_LATE { return nil }
            return .failure(opened == TAILSCODE_MPV_PROBE_UNREAD ? .unreachable : .unplayable)
        }
        return .success(
            Ready(source: source, duration: duration > 0 ? duration : nil, poster: wrote ? poster : nil))
    }

    private static let probes = DispatchQueue(label: "tailscode.media.probe", qos: .utility)

    /// One probe at a time, on a thread of its own. A probe blocks until mpv has the frame, and a
    /// transcript that names six clips used to start six players at once on the pool every other
    /// task waits for: 683 MB of decoders and read-ahead at the peak, for six small pictures.
    private static func probe(_ source: String, posters: String?) async -> (Int32, Double) {
        await withCheckedContinuation { continuation in
            probes.async {
                var duration = -1.0
                let opened = tailscode_mpv_probe(source, posters, 25, &duration)
                HeapReturn.soon()
                continuation.resume(returning: (opened, duration))
            }
        }
    }

    static var cacheDirectory: URL {
        let base = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"].map {
            URL(fileURLWithPath: $0)
        } ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache")
        return base.appendingPathComponent("tailscode/media", isDirectory: true)
    }

    private static func cacheName(_ reference: FileReference) -> String {
        let ext = (reference.filename ?? reference.path ?? "").split(separator: ".").last.map(String.init) ?? "bin"
        return stem(reference) + "." + ext.lowercased()
    }

    /// A name for a reference that is the same every run: FNV-1a over its URL, which carries the
    /// path and the message that named it.
    private static func stem(_ reference: FileReference) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in (reference.url ?? reference.path ?? "").utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(hash, radix: 16)
    }

    /// Files fetched for servers without tickets are kept three days: long enough that reopening
    /// a chat plays at once, short enough that a week of renders does not fill the disk.
    private func pruneOnce() {
        guard !pruned else { return }
        pruned = true
        let directory = Self.cacheDirectory
        Task.detached(priority: .background) {
            let cutoff = Date().addingTimeInterval(-3 * 86400)
            let manager = FileManager.default
            guard
                let walker = manager.enumerator(
                    at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
            else { return }
            for case let file as URL in walker {
                let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
                    .contentModificationDate
                if let modified, modified < cutoff { try? manager.removeItem(at: file) }
            }
        }
    }

    /// The mpv plugin that puts a player on the desktop's media controls and media keys (MPRIS),
    /// when the machine has it: libmpv loads no scripts of its own accord.
    static let mprisScript: String? = [
        "/etc/mpv/scripts/mpris.so", "/usr/lib/mpv-mpris/mpris.so", "/usr/lib/mpv/mpris.so",
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/mpv/scripts/mpris.so").path,
    ].first { FileManager.default.fileExists(atPath: $0) }

    /// Readies a player for what a chat named: its title is the file's name (what the desktop's
    /// media controls show) and it is put on those controls when the machine can.
    static func dress(_ player: OpaquePointer, title: String) {
        command(player, ["set", "force-media-title", title])
        if let script = mprisScript { command(player, ["load-script", script]) }
    }

    /// Plays a row's song, pauses it when it is the one playing, and stops whatever else was.
    /// `owner` is the pane that pressed: the song stops when that pane closes or shows another chat.
    /// `at` starts it at a fraction of its length, for a press on its bar.
    func toggleAudio(_ key: String, name: String, owner: ObjectIdentifier, at fraction: Double? = nil) {
        guard let entry = states[key], case .ready(let ready) = entry.state else { return }
        if playingKey == key, let audio {
            if let fraction {
                seekAudio(to: fraction)
                return
            }
            if audioPaused, let duration = ready.duration, let position = audioPosition,
                position >= duration - 0.3
            {
                Self.command(audio, ["seek", "0", "absolute"])
            }
            Self.command(audio, ["cycle", "pause"])
            audioPaused.toggle()
            refreshLine(key)
            return
        }
        stopAudio()
        stopInline()
        guard tailscode_mpv_available() != 0 else {
            states[key] = (entry.url, .failed(.unplayable))
            announce(key)
            return
        }
        let box = Unmanaged.passRetained(AudioBox(deck: self)).toOpaque()
        guard
            let player = tailscode_mpv_new(
                { user, kind, text in
                    guard let user, let kind else { return }
                    let event = String(cString: kind)
                    let payload = text.map { String(cString: $0) } ?? ""
                    let box = Unmanaged<AudioBox>.fromOpaque(user).takeUnretainedValue()
                    box.deck?.heard(event, payload)
                }, box)
        else {
            Unmanaged<AudioBox>.fromOpaque(box).release()
            states[key] = (entry.url, .failed(.unplayable))
            announce(key)
            return
        }
        audio = player
        audioBox = box
        audioArea = tailscode_mpv_area(player)
        if let audioArea { g_object_ref_sink(UnsafeMutableRawPointer(audioArea)) }
        audioOwner = owner
        Self.command(player, ["set", "vid", "no"])
        Self.command(player, ["set", "audio-display", "no"])
        Self.dress(player, title: name)
        audioStart = fraction.flatMap { part in ready.duration.map { part * $0 } }
            ?? MediaPlayhead.start(for: entry.url)
        tailscode_mpv_play(player, ready.source)
        playingKey = key
        audioPaused = false
        announce(key)
        tick()
    }

    /// Moves the playing song to a fraction of its length.
    func seekAudio(to fraction: Double) {
        guard let audio, let key = playingKey, let entry = states[key],
            case .ready(let ready) = entry.state, let duration = ready.duration
        else { return }
        let target = max(0, min(duration, fraction * duration))
        Self.command(audio, ["seek", String(format: "%.2f", target), "absolute"])
        refreshLine(key)
    }

    /// Where the playing song is, in seconds.
    var audioPosition: Double? {
        guard let audio else { return nil }
        let position = tailscode_mpv_number(audio, "time-pos")
        return position >= 0 ? position : nil
    }

    /// Stops the song or the clip a pane started, when that pane closes or turns to another chat.
    func release(owner: ObjectIdentifier) {
        if inline?.owner == owner { stopInline() }
        guard audioOwner == owner else { return }
        stopAudio()
    }

    func stopAudio() {
        let was = playingKey
        if let was, let entry = states[was], case .ready(let ready) = entry.state,
            let position = audioPosition
        {
            MediaPlayhead.keep(position, of: ready.duration, for: entry.url)
        }
        playingKey = nil
        audioPaused = false
        audioOwner = nil
        audioStart = nil
        let player = audio.map { UInt(bitPattern: $0) }
        let box = audioBox.map { UInt(bitPattern: $0) }
        let area = audioArea.map { UInt(bitPattern: $0) }
        audio = nil
        audioBox = nil
        audioArea = nil
        if player != nil || box != nil {
            Gtk.onMain {
                if let player, let pointer = OpaquePointer(bitPattern: player) {
                    tailscode_mpv_free(pointer)
                    HeapReturn.soon()
                }
                if let box, let raw = UnsafeMutableRawPointer(bitPattern: box) {
                    Unmanaged<AudioBox>.fromOpaque(raw).release()
                }
                if let area, let raw = UnsafeMutableRawPointer(bitPattern: area) { g_object_unref(raw) }
            }
        }
        if let was {
            refreshLine(was)
            announce(was)
        }
    }

    /// The area of the clip playing for `key`, when that is the one: a tile re-adopts it on every
    /// rebuild rather than opening a second player.
    func inlineArea(_ key: String) -> UnsafeMutablePointer<GtkWidget>? {
        guard inline?.key == key else { return nil }
        return inline?.area
    }

    /// A tile's face and transport as they were just built. The live clip is put into this stage
    /// and its transport is shown; every other tile keeps its poster and hides the transport.
    func attachInline(
        _ key: String, stage: UnsafeMutablePointer<GtkWidget>, transport: LiveTransport
    ) {
        inlineRows[key] = InlineRow(stage: stage, controls: transport)
        let stageBits = UInt(bitPattern: stage)
        Gtk.connect(UnsafeMutableRawPointer(stage), "destroy") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let held = self.inlineRows[key]?.stage,
                    UInt(bitPattern: held) == stageBits
                else { return }
                self.inlineRows[key] = nil
                if let current = self.inline?.stage, UInt(bitPattern: current) == stageBits {
                    self.inline?.stage = nil
                    self.inline?.controls = nil
                }
            }
        }
        let transportBits = UInt(bitPattern: transport.transport)
        Gtk.connect(UnsafeMutableRawPointer(transport.transport), "destroy") { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self, let held = self.inline?.controls?.transport,
                    UInt(bitPattern: held) == transportBits
                else { return }
                self.inline?.controls = nil
            }
        }
        guard let inline, inline.key == key else {
            gtk_widget_set_visible(transport.transport, 0)
            return
        }
        inline.stage = stage
        inline.controls = transport
        gtk_widget_set_visible(transport.transport, 1)
        if let area = inline.area { adopt(area, in: stage, controls: transport) }
        refreshInline()
    }

    /// Plays `source` where its tile stands, or pauses and resumes the clip already playing. One
    /// clip plays at a time: the song before it and a sheet opened over it both stand down.
    func startInline(
        key: String, name: String, source: String, duration: Double?, playhead: String,
        owner: ObjectIdentifier
    ) {
        if let inline, inline.key == key {
            toggleInline()
            return
        }
        stopInline()
        stopAudio()
        ClipSheet.closeNow()
        guard tailscode_mpv_available() != 0 else {
            if let entry = states[key] {
                states[key] = (entry.url, .failed(.unplayable))
                announce(key)
            }
            return
        }
        let looping = MediaLoop.loops(duration: duration)
        let box = Unmanaged.passRetained(InlineBox(deck: self)).toOpaque()
        guard
            let created = tailscode_mpv_new(
                { user, kind, text in
                    guard let user, let kind else { return }
                    let event = String(cString: kind)
                    let payload = text.map { String(cString: $0) } ?? ""
                    Unmanaged<InlineBox>.fromOpaque(user).takeUnretainedValue().deck?
                        .heardInline(event, payload)
                }, box)
        else {
            Unmanaged<InlineBox>.fromOpaque(box).release()
            if let entry = states[key] {
                states[key] = (entry.url, .failed(.unplayable))
                announce(key)
            }
            return
        }
        let inline = Inline(
            key: key, name: name, source: source, playhead: playhead, owner: owner, looping: looping)
        inline.player = created
        inline.box = box
        inline.area = tailscode_mpv_area(created)
        inline.duration = duration
        inline.startAt = looping ? nil : MediaPlayhead.start(for: playhead)
        self.inline = inline
        if let area = inline.area { g_object_ref_sink(UnsafeMutableRawPointer(area)) }
        Self.command(created, ["set", "keep-open", "yes"])
        Self.command(created, ["set", "loop-file", looping ? "inf" : "no"])
        Self.command(created, ["set", "vid", "auto"])
        Self.dress(created, title: name)
        if let row = inlineRows[key] {
            inline.stage = row.stage
            inline.controls = row.controls
            gtk_widget_set_visible(row.controls.transport, 1)
            if let area = inline.area { adopt(area, in: row.stage, controls: row.controls) }
        }
        if let area = inline.area, gtk_widget_get_realized(area) != 0 {
            playInline()
        } else if let area = inline.area {
            Gtk.connect(UnsafeMutableRawPointer(area), "realize") { [weak self] in
                Gtk.onMain { [weak self] in self?.playInline() }
            }
        }
    }

    /// The file is opened only once the tile's GL area exists: mpv makes its render context when
    /// the area is realized, and a video opened before that has nothing to draw into.
    private func playInline() {
        guard let inline, let player = inline.player, !inline.started else { return }
        inline.started = true
        inline.pressed = g_get_monotonic_time()
        tailscode_mpv_play(player, inline.source)
        refreshInline()
        tickInline()
    }

    func toggleInline() {
        guard let inline, let player = inline.player else { return }
        if inline.paused {
            let length = tailscode_mpv_number(player, "duration")
            let position = tailscode_mpv_number(player, "time-pos")
            if length > 0, position >= length - 0.25 {
                Self.command(player, ["seek", "0", "absolute"])
            }
            Self.command(player, ["set", "pause", "no"])
            inline.paused = false
        } else {
            Self.command(player, ["set", "pause", "yes"])
            inline.paused = true
        }
        refreshInline()
    }

    /// Moves the clip to a fraction of its length: a hand on its bar.
    func seekInline(to fraction: Double) {
        guard let inline, let player = inline.player else { return }
        let length = tailscode_mpv_number(player, "duration")
        guard length > 0 else { return }
        let target = max(0, min(length, fraction * length))
        Self.command(player, ["seek", String(format: "%.3f", target), "absolute+exact"])
        refreshInline()
    }

    func muteInline() {
        guard let inline, let player = inline.player else { return }
        Self.command(player, ["cycle", "mute"])
        inline.muted.toggle()
        refreshInline()
    }

    /// Stops the clip, keeping the place it reached for the next press, and lets go of its player
    /// after the signal that asked has returned: freeing joins mpv's frame thread.
    func stopInline() {
        guard let inline else { return }
        let player = inline.player
        let box = inline.box
        let area = inline.area
        let controls = inline.controls
        if !inline.looping, let player {
            let position = tailscode_mpv_number(player, "time-pos")
            let length = tailscode_mpv_number(player, "duration")
            if position > 0 {
                MediaPlayhead.keep(
                    position, of: length > 0 ? length : inline.duration, for: inline.playhead)
            }
        }
        if let area { gtk_widget_set_visible(area, 0) }
        if let controls {
            gtk_widget_set_visible(controls.transport, 0)
            gtk_widget_set_visible(controls.mark, 1)
            tailscode_set_accessible_label(controls.opener, Localized.text("Play %@", inline.name))
        }
        self.inline = nil
        let playerBits = player.map { UInt(bitPattern: $0) }
        let boxBits = box.map { UInt(bitPattern: $0) }
        let areaBits = area.map { UInt(bitPattern: $0) }
        if playerBits != nil || boxBits != nil || areaBits != nil {
            Gtk.onMain {
                if let playerBits, let player = OpaquePointer(bitPattern: playerBits) {
                    tailscode_mpv_free(player)
                    HeapReturn.soon()
                }
                if let boxBits, let box = UnsafeMutableRawPointer(bitPattern: boxBits) {
                    Unmanaged<InlineBox>.fromOpaque(box).release()
                }
                if let areaBits, let area = UnsafeMutableRawPointer(bitPattern: areaBits) {
                    g_object_unref(area)
                }
            }
        }
    }

    /// Hands the clip to the sheet at the second it reached, and stops the tile: the sheet's own
    /// playhead memory carries on from here.
    func handSheet() -> Double? {
        guard let inline, let player = inline.player else { return nil }
        let position = tailscode_mpv_number(player, "time-pos")
        stopInline()
        return position > 0 ? position : nil
    }

    /// The one line a drive verb prints about the clip playing where it stands.
    var inlineSummary: String {
        guard let inline else { return "INLINE none" }
        let position = inline.player.map { tailscode_mpv_number($0, "time-pos") } ?? -1
        let length = inline.player.map { tailscode_mpv_number($0, "duration") } ?? -1
        return String(
            format: "INLINE key=%@ paused=%@ muted=%@ started=%@ pos=%.2f dur=%.2f player=%lu stage=%lu controls=%@",
            inline.key, String(inline.paused), String(inline.muted), String(inline.started), position,
            length, UInt(bitPattern: inline.player), inline.stage.map { UInt(bitPattern: $0) } ?? 0,
            String(inline.controls != nil))
    }

    private func adopt(
        _ area: UnsafeMutablePointer<GtkWidget>, in stage: UnsafeMutablePointer<GtkWidget>,
        controls: LiveTransport
    ) {
        let width = ImagePreview.deskWidth
        gtk_widget_set_size_request(area, Int32(width), Int32(width * 9 / 16))
        gtk_widget_set_hexpand(area, 1)
        gtk_widget_set_vexpand(area, 1)
        gtk_widget_set_can_target(area, 0)
        gtk_widget_set_visible(area, 1)
        if gtk_widget_get_parent(area) != stage {
            if gtk_widget_get_parent(area) != nil { gtk_widget_unparent(area) }
            gtk_overlay_add_overlay(op(stage), area)
        }
        for child in [controls.chip, controls.mark].compactMap({ $0 }) {
            let raw = UnsafeMutableRawPointer(child)
            g_object_ref(raw)
            gtk_overlay_remove_overlay(op(stage), child)
            gtk_overlay_add_overlay(op(stage), child)
            g_object_unref(raw)
        }
    }

    /// Moves the transport where it stands, five times a second, and pauses a clip scrolled out of
    /// the transcript rather than decoding frames nobody can see.
    private func tickInline() {
        guard !inlineTicking else { return }
        inlineTicking = true
        Gtk.after(200) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.inlineTicking = false
                guard let inline = self.inline else { return }
                self.refreshInline()
                self.noteInlineSight(inline)
                self.tickInline()
            }
        }
    }

    private func noteInlineSight(_ inline: Inline) {
        guard !inline.paused, let area = inline.area, gtk_widget_get_parent(area) != nil,
            let window = gtk_widget_get_ancestor(area, gtk_window_get_type())
        else { return }
        var out = [Double](repeating: 0, count: 5)
        guard tailscode_widget_sight_in(area, window, &out) != 0, out[4] <= 0.001 else { return }
        if let player = inline.player { Self.command(player, ["set", "pause", "yes"]) }
        inline.paused = true
        refreshInline()
    }

    private func refreshInline() {
        guard let inline, let controls = inline.controls else { return }
        gtk_widget_set_visible(controls.transport, 1)
        gtk_button_set_label(ptr(controls.button), inline.paused ? "▶" : "⏸")
        gtk_button_set_label(ptr(controls.mute), inline.muted ? "🔇" : "🔊")
        gtk_widget_set_visible(controls.mark, inline.paused ? 1 : 0)
        tailscode_set_accessible_label(
            controls.button,
            inline.paused
                ? Localized.text("Play %@", inline.name) : Localized.text("Pause %@", inline.name))
        tailscode_set_accessible_label(
            controls.opener,
            inline.paused
                ? Localized.text("Play %@", inline.name) : Localized.text("Pause %@", inline.name))
        tailscode_set_accessible_pressed(controls.opener, inline.paused ? 0 : 1)
        guard let player = inline.player else { return }
        let position = tailscode_mpv_number(player, "time-pos")
        let length = tailscode_mpv_number(player, "duration")
        if length > 0 { inline.duration = length }
        guard position >= 0 else {
            if inline.started { gtk_label_set_text(op(controls.position), Localized.text("Loading…")) }
            return
        }
        noteInlineStart(inline)
        gtk_label_set_text(
            op(controls.position),
            MediaTileReading.progress(
                at: position, of: length > 0 ? length : inline.duration) ?? "")
        settingInlineBar = true
        gtk_range_set_value(
            ptr(controls.bar),
            MediaTileReading.fraction(at: position, of: length > 0 ? length : inline.duration))
        settingInlineBar = false
    }

    /// Says once in the log how long a pressed clip took to run, and from where it was read.
    private func noteInlineStart(_ inline: Inline) {
        guard inline.pressed > 0 else { return }
        let waited = (g_get_monotonic_time() - inline.pressed) / 1000
        inline.pressed = 0
        let place = inline.source.hasPrefix("/") ? "disk" : "server"
        AppLog.write(.ui, "inline clip \(inline.name) ran after \(waited) ms, from the \(place)")
    }

    private func heardInline(_ event: String, _ payload: String) {
        guard let inline else { return }
        switch event {
        case "loaded":
            if let player = inline.player, let start = inline.startAt, start > 0 {
                Self.command(player, ["seek", String(format: "%.2f", start), "absolute"])
            }
            inline.startAt = nil
            inline.paused = false
            if let length = inline.player.map({ tailscode_mpv_number($0, "duration") }), length > 0 {
                inline.duration = length
            }
            refreshInline()
        case "pause":
            inline.paused = payload == "1"
            refreshInline()
        case "mute":
            inline.muted = payload == "1"
            refreshInline()
        case "end":
            inline.paused = true
            refreshInline()
        case "error":
            AppLog.write(.ui, "inline clip could not play \(inline.name): \(payload)")
            if let entry = states[inline.key] { states[inline.key] = (entry.url, .failed(.unreachable)) }
            let key = inline.key
            stopInline()
            announce(key)
        default:
            break
        }
    }

    private func heard(_ event: String, _ payload: String) {
        switch event {
        case "loaded":
            if let audio, let start = audioStart, start > 0 {
                Self.command(audio, ["seek", String(format: "%.2f", start), "absolute"])
            }
            audioStart = nil
        case "pause":
            audioPaused = payload == "1"
            if let key = playingKey { refreshLine(key) }
        case "end":
            if let key = playingKey, let url = states[key]?.url { MediaPlayhead.keep(0, of: nil, for: url) }
            stopAudio()
        case "error":
            if let key = playingKey, let url = states[key]?.url { states[key] = (url, .failed(.unreachable)) }
            stopAudio()
        default:
            break
        }
    }

    /// The widgets of a song's line that move while it plays. A line asks again each time it is
    /// built, and is forgotten when GTK destroys it.
    func attach(_ key: String, line: LiveLine) {
        lines[key] = line
        refreshLine(key)
        if let bar = UnsafeMutableRawPointer(bitPattern: line.bar) {
            Gtk.connect(bar, "destroy") { [weak self] in
                Gtk.onMain { [weak self] in
                    guard let self, self.lines[key]?.bar == line.bar else { return }
                    self.lines[key] = nil
                }
            }
        }
    }

    /// Whether a change of a line's bar is the deck's own setting of it rather than a hand.
    var isSettingBar: Bool { settingBar }

    /// The line of `key` as it is now: its button, where it is against its length, its bar.
    private func refreshLine(_ key: String) {
        guard let line = lines[key], let entry = states[key], case .ready(let ready) = entry.state
        else { return }
        let playing = playingKey == key
        let running = playing && !audioPaused
        let position = playing ? audioPosition : nil
        if let button = UnsafeMutablePointer<GtkWidget>(bitPattern: line.button) {
            gtk_button_set_label(ptr(button), running ? "⏸" : "▶")
        }
        if let detail = UnsafeMutablePointer<GtkWidget>(bitPattern: line.detail) {
            gtk_label_set_text(
                op(detail),
                MediaTileReading.progress(at: position, of: ready.duration)
                    ?? MediaTileReading.kindWord(.audio))
        }
        if let bar = UnsafeMutablePointer<GtkWidget>(bitPattern: line.bar) {
            settingBar = true
            gtk_range_set_value(ptr(bar), MediaTileReading.fraction(at: position, of: ready.duration))
            settingBar = false
        }
    }

    /// Twice a second while a song plays, its line is moved where it stands.
    private func tick() {
        guard !ticking else { return }
        ticking = true
        Gtk.after(500) { [weak self] in
            Gtk.onMain { [weak self] in
                guard let self else { return }
                self.ticking = false
                guard let key = self.playingKey else { return }
                if !self.audioPaused { self.refreshLine(key) }
                self.tick()
            }
        }
    }

    static func command(_ player: OpaquePointer, _ arguments: [String]) {
        var pointers: [UnsafePointer<CChar>?] = arguments.map { UnsafePointer(strdup($0)) }
        pointers.append(nil)
        pointers.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress { tailscode_mpv_command(player, base) }
        }
        for pointer in pointers where pointer != nil {
            free(UnsafeMutableRawPointer(mutating: pointer))
        }
    }

    private final class AudioBox {
        weak var deck: MediaDeck?
        init(deck: MediaDeck) { self.deck = deck }
    }

    private final class InlineBox {
        weak var deck: MediaDeck?
        init(deck: MediaDeck) { self.deck = deck }
    }
}
