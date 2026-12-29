import AppKit
import Observation

/// The numbers are the ones macOS uses.
enum Repeat: Int {
    case off = 1, one, all

    var next: Repeat { self == .off ? .all : self == .all ? .one : .off }
}

struct Track: Equatable {
    var title: String
    var artist = ""
    var duration = 0.0
    var elapsed = 0.0
    var timestamp = Date()
    var playing = false
    var art: Data?
    var app = "" // bundle identifier
    var shuffles: Bool? // nil when the player doesn't share it, as with repeats
    var repeats: Repeat?

    /// Nil when the payload has no title, which is how the helper reports "nothing playing".
    init?(payload: [String: Any]) {
        guard let title = payload["title"] as? String, !title.isEmpty else { return nil }
        self.title = title
        artist = payload["artist"] as? String ?? ""
        duration = payload["duration"] as? Double ?? 0
        elapsed = payload["elapsedTime"] as? Double ?? 0
        timestamp = (payload["timestamp"] as? String).flatMap { try? Date($0, strategy: .iso8601) } ?? Date()
        playing = payload["playing"] as? Bool ?? false
        app = payload["bundleIdentifier"] as? String ?? ""
        shuffles = (payload["shuffleMode"] as? Int).map { $0 > 1 }
        repeats = (payload["repeatMode"] as? Int).flatMap(Repeat.init)
        art = (payload["artworkData"] as? String).flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
    }

    func isSameSong(as other: Track?) -> Bool { title == other?.title && artist == other?.artist }

    func position(at now: Date) -> Double {
        min(max(elapsed + (playing ? now.timeIntervalSince(timestamp) : 0), 0), duration)
    }
}

/// Reads and controls whatever macOS treats as now playing, through the bundled mediaremote-adapter.
@Observable
final class NowPlaying {
    enum Command: Int { case play = 0, pause, toggle, next = 4, previous }

    private(set) var track: Track?
    private(set) var pausedAt: Date?
    /// Between two songs. `track` is still the old one, and shouldn't be shown.
    private(set) var isLoading = false
    let artwork = Artwork()

    /// Runs a helper command. Tests replace it, so they never touch the music that is really playing.
    @ObservationIgnored var run: (_ function: String, _ value: Int, _ then: @escaping (_ worked: Bool) -> Void) -> Void = NowPlaying.runHelper

    @ObservationIgnored private var helper: Process?
    @ObservationIgnored private var buffer = Data()
    @ObservationIgnored private var pending: DispatchWorkItem?
    @ObservationIgnored private var isAwaitingSkip = false
    /// How long to wait for the next song. YouTube Music can take 4 seconds.
    @ObservationIgnored var patience = 6.0

    private static let helperArguments = [
        Bundle.main.path(forResource: "mediaremote-adapter", ofType: "pl") ?? "",
        (Bundle.main.privateFrameworksPath ?? "") + "/MediaRemoteAdapter.framework",
    ]

    /// Stands in for a song in previews.
    @MainActor static func sample() -> NowPlaying {
        let player = NowPlaying()
        player.track = Track(payload: ["title": "Song title", "artist": "Artist", "duration": 1200.0, "elapsedTime": 700.0, "playing": true, "shuffleMode": 1, "repeatMode": 3])
        player.artwork.show(sample: SampleCover.image)
        return player
    }

    func start() {
        let process = Process(), output = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The shell kills the helper once our end of stdin closes, so it can't outlive the app.
        process.arguments = ["-c", #""$@" & p=$!; exec 1>&-; read _; kill $p"#, "sh", "/usr/bin/perl"]
            + Self.helperArguments + ["stream", "--no-diff", "--debounce=100"]
        process.standardInput = Pipe()
        process.standardOutput = output
        output.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async { data.isEmpty ? self?.restart() : self?.receive(data) }
        }
        try? process.run()
        helper = process
    }

    /// Safari and other WebKit players accept play and pause but not toggle, so toggle is only the backup.
    func playPause() { send(track?.playing == true ? .pause : .play, orElse: .toggle) }

    func skip(_ command: Command) {
        guard track != nil else { return }
        isAwaitingSkip = true
        wait { $0.isLoading = false } // the player ignored it
        send(command)
    }

    /// The helper fails without sending anything if the player doesn't accept the command.
    func send(_ command: Command, orElse backup: Command? = nil) {
        run("send", command.rawValue) { [weak self] worked in
            if !worked, let backup { self?.send(backup) }
        }
    }

    // These show the new state at once. The player's next update corrects it if it didn't agree.

    func seek(to seconds: Double) {
        guard let duration = track?.duration, duration > 0 else { return }
        let seconds = min(max(seconds, 0), duration)
        track?.elapsed = seconds
        track?.timestamp = Date()
        run("seek", Int(seconds * 1_000_000)) { _ in }
    }

    func setShuffle(_ on: Bool) {
        track?.shuffles = on
        run("shuffle", on ? 3 : 1) { _ in }
    }

    func setRepeat(_ mode: Repeat) {
        track?.repeats = mode
        run("repeat", mode.rawValue) { _ in }
    }

    private static func runHelper(_ function: String, _ value: Int, then: @escaping (_ worked: Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = helperArguments + [function, "\(value)"]
        process.terminationHandler = { process in
            DispatchQueue.main.async { then(process.terminationStatus == 0) }
        }
        try? process.run()
    }

    func isHidden(afterMinutes minutes: Int, now: Date = Date()) -> Bool {
        guard minutes > 0, let pausedAt else { return false }
        return now.timeIntervalSince(pausedAt) >= Double(minutes) * 60
    }

    private func restart() {
        helper?.terminate()
        buffer = Data()
        apply(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.start() }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex..<newline]
            buffer = Data(buffer[(newline + 1)...])
            guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  let payload = message["payload"] as? [String: Any] else { continue }
            update(Track(payload: payload))
        }
    }

    /// Between songs a player reports nothing for a while, then a title, then the length and the cover.
    func update(_ new: Track?) {
        // Late news about the old song. "Previous" can also restart it, which is the answer we're waiting for.
        if isAwaitingSkip, let new, new.isSameSong(as: track), new.position(at: Date()) > 3 { return track = new }
        guard new == nil, track != nil else { return apply(new) }
        isAwaitingSkip = false
        wait { $0.apply(nil) }
    }

    private func wait(orElse giveUp: @escaping (NowPlaying) -> Void) {
        isLoading = true
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self.map(giveUp) }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + patience, execute: work)
    }

    private func apply(_ new: Track?) {
        pending?.cancel()
        isAwaitingSkip = false
        isLoading = false
        if let new, !new.playing {
            if pausedAt == nil || !new.isSameSong(as: track) { pausedAt = Date() }
        } else {
            pausedAt = nil
        }
        track = new
        artwork.show(new)
    }
}
