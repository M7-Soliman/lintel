import AppKit
import Combine

/// Now playing for Spotify and Apple Music. Event-driven: both apps broadcast a
/// distributed notification on every play/pause/track change. Controls and
/// artwork go through AppleScript, only ever to an app that is already running.
@MainActor
final class MediaController: ObservableObject {
    static let shared = MediaController()

    enum Player: String {
        case spotify = "Spotify", music = "Music"
        var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
        var icon: String { self == .spotify ? "dot.radiowaves.up.forward" : "music.note" }
    }

    @Published private(set) var player: Player?
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var playing = false
    @Published private(set) var duration: TimeInterval = 0
    @Published private(set) var artwork: NSImage?
    /// Changes on every new track so the notch can announce it.
    @Published private(set) var trackChange = 0

    private var position: TimeInterval = 0
    private var positionStamp = Date()
    private var artworkKey = ""
    private let queue = DispatchQueue(label: "lintel.media.applescript")

    var hasTrack: Bool { player != nil && !title.isEmpty }

    func elapsed(at now: Date = Date()) -> TimeInterval {
        let t = playing ? position + now.timeIntervalSince(positionStamp) : position
        return duration > 0 ? min(t, duration) : t
    }

    func start() {
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main) { [weak self] n in
            let info = n.userInfo ?? [:]
            Task { @MainActor in self?.update(.spotify, info) }
        }
        center.addObserver(forName: .init("com.apple.Music.playerInfo"), object: nil, queue: .main) { [weak self] n in
            let info = n.userInfo ?? [:]
            Task { @MainActor in self?.update(.music, info) }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let id = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier
            Task { @MainActor in
                guard let self, let p = self.player, p.bundleID == id else { return }
                self.clear()
            }
        }
        refresh()
    }

    /// Asks whichever player is running for its current state (used at launch).
    func refresh() {
        for p in [Player.spotify, .music] where isRunning(p) {
            let script = """
            tell application "\(p.rawValue)"
              if player state is stopped then return ""
              set t to current track
              return (name of t) & "\\n" & (artist of t) & "\\n" & (album of t) & "\\n" & (player state as string) & "\\n" & (duration of t) & "\\n" & (player position)
            end tell
            """
            run(script) { [weak self] out in
                guard let self, let out, !out.isEmpty else { return }
                let f = out.components(separatedBy: "\n")
                guard f.count >= 6 else { return }
                var dur = Double(f[4].replacingOccurrences(of: ",", with: ".")) ?? 0
                if p == .spotify { dur /= 1000 }
                let pos = Double(f[5].replacingOccurrences(of: ",", with: ".")) ?? 0
                self.apply(p, title: f[0], artist: f[1], album: f[2], playing: f[3] == "playing", duration: dur, position: pos)
            }
        }
    }

    private func update(_ p: Player, _ info: [AnyHashable: Any]) {
        let state = info["Player State"] as? String ?? ""
        if state == "Stopped" {
            if player == p { clear() }
            return
        }
        var dur = (info["Duration"] as? Double) ?? 0
        if p == .spotify { dur /= 1000 } else { dur = ((info["Total Time"] as? Double) ?? 0) / 1000 }
        let pos = info["Playback Position"] as? Double
        apply(p, title: info["Name"] as? String ?? "", artist: info["Artist"] as? String ?? "",
              album: info["Album"] as? String ?? "", playing: state == "Playing", duration: dur, position: pos)
        if pos == nil { syncPosition() }
    }

    private func apply(_ p: Player, title: String, artist: String, album: String,
                       playing: Bool, duration: TimeInterval, position: TimeInterval?) {
        let newTrack = title != self.title || artist != self.artist || p != player
        player = p
        self.title = title
        self.artist = artist
        self.album = album
        self.playing = playing
        self.duration = duration
        if let position { self.position = position; positionStamp = Date() }
        else if newTrack { self.position = 0; positionStamp = Date() }
        if newTrack {
            trackChange += 1
            loadArtwork()
        }
    }

    private func clear() {
        player = nil; title = ""; artist = ""; album = ""; playing = false; artwork = nil; artworkKey = ""
    }

    private func syncPosition() {
        guard let p = player, isRunning(p) else { return }
        run("tell application \"\(p.rawValue)\" to return player position") { [weak self] out in
            guard let self, let v = out.flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }) else { return }
            self.position = v
            self.positionStamp = Date()
        }
    }

    private func loadArtwork() {
        guard let p = player, isRunning(p) else { artwork = nil; return }
        let key = "\(p.rawValue)|\(title)|\(album)"
        guard key != artworkKey else { return }
        artworkKey = key
        switch p {
        case .spotify:
            run("tell application \"Spotify\" to return artwork url of current track") { [weak self] out in
                guard let s = out, let url = URL(string: s) else { return }
                URLSession.shared.dataTask(with: url) { data, _, _ in
                    guard let data, let img = NSImage(data: data) else { return }
                    Task { @MainActor in if self?.artworkKey == key { self?.artwork = img } }
                }.resume()
            }
        case .music:
            queue.async { [weak self] in
                var err: NSDictionary?
                let r = NSAppleScript(source: "tell application \"Music\" to return data of artwork 1 of current track")?
                    .executeAndReturnError(&err)
                let img = r.flatMap { NSImage(data: $0.data) }
                Task { @MainActor in if self?.artworkKey == key { self?.artwork = img } }
            }
        }
    }

    // MARK: Controls

    func playPause() { command("playpause"); playing.toggle(); positionStamp = Date() }
    func next() { command("next track") }
    func previous() { command("previous track") }

    func seek(to fraction: Double) {
        guard let p = player, duration > 0, isRunning(p) else { return }
        let t = max(0, min(duration, duration * fraction))
        position = t; positionStamp = Date()
        run("tell application \"\(p.rawValue)\" to set player position to \(Int(t))") { _ in }
    }

    func openPlayer() {
        guard let p = player, let app = NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleID).first else { return }
        app.activate()
    }

    private func command(_ verb: String) {
        guard let p = player, isRunning(p) else { return }
        run("tell application \"\(p.rawValue)\" to \(verb)") { _ in }
    }

    private func isRunning(_ p: Player) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: p.bundleID).isEmpty
    }

    private func run(_ source: String, _ done: @escaping @MainActor (String?) -> Void) {
        queue.async {
            var err: NSDictionary?
            let out = NSAppleScript(source: source)?.executeAndReturnError(&err).stringValue
            Task { @MainActor in done(out) }
        }
    }
}
