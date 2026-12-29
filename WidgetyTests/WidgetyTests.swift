import SwiftUI
import Testing
@testable import Widgety

private func track(_ title: String = "Song", artist: String = "Artist", duration: Double = 200, playing: Bool = true, art: String? = nil) -> Track {
    var payload: [String: Any] = ["title": title, "artist": artist, "duration": duration, "playing": playing]
    payload["artworkData"] = art
    return Track(payload: payload)!
}

struct TrackTests {
    @Test func noTitleMeansNothingPlaying() {
        #expect(Track(payload: [:]) == nil)
        #expect(Track(payload: ["title": ""]) == nil)
    }

    @Test func positionMovesOnlyWhilePlayingAndStaysInRange() {
        var song = track()
        song.elapsed = 10
        let later = song.timestamp.addingTimeInterval(5)
        #expect(song.position(at: later) == 15)
        #expect(song.position(at: later.addingTimeInterval(1000)) == 200)
        song.playing = false
        #expect(song.position(at: later) == 10)
        song.duration = 0 // live stream
        #expect(song.position(at: later) == 0)
    }

    @Test func timeText() {
        #expect(PlayerPanel.time(153) == "2:33")
        #expect(PlayerPanel.time(3725) == "1:02:05")
    }
}

struct NowPlayingTests {
    @Test func commandNumbersMatchMacOS() {
        let commands: [NowPlaying.Command] = [.play, .pause, .toggle, .next, .previous]
        #expect(commands.map(\.rawValue) == [0, 1, 2, 4, 5])
    }

    @Test @MainActor func pausedPlayerHidesOnlyAfterTheChosenTime() {
        let player = NowPlaying()
        player.update(track(playing: false, art: "AA=="))
        let paused = player.pausedAt!
        #expect(!player.isHidden(afterMinutes: 0, now: paused.addingTimeInterval(9999)))
        #expect(!player.isHidden(afterMinutes: 1, now: paused.addingTimeInterval(59)))
        #expect(player.isHidden(afterMinutes: 1, now: paused.addingTimeInterval(60)))
        player.update(track(playing: true, art: "AA=="))
        #expect(player.pausedAt == nil)
    }

    @Test @MainActor func aBriefGapBetweenTracksKeepsTheOldSong() async throws {
        let player = NowPlaying()
        player.update(track("One", art: "AA=="))
        player.update(nil)
        player.update(track("Two"))
        #expect(player.track?.title == "One")
        player.update(track("Two", art: "AA=="))
        #expect(player.track?.title == "Two")
        try await Task.sleep(for: .seconds(3.3))
        #expect(player.track?.title == "Two")
    }
}

struct ArtworkTests {
    private func results(title: String, artist: String, length: String) -> Data {
        func column(_ runs: [String]) -> [String: Any] {
            ["musicResponsiveListItemFlexColumnRenderer": ["text": ["runs": runs.map { ["text": $0] }]]]
        }
        let item: [String: Any] = [
            "flexColumns": [column([title]), column([artist, " • ", "Album", " • ", length])],
            "thumbnail": ["thumbnails": [["url": "https://yt3.googleusercontent.com/abc=w120-h120-l90-rj"]]],
        ]
        return try! JSONSerialization.data(withJSONObject: ["contents": [["musicResponsiveListItemRenderer": item]]])
    }

    @Test func matchesTitleArtistAndLength() {
        let song = track("The Batman (from \"The Batman\")", artist: "Michael Giacchino", duration: 407.5)
        let found = YouTubeMusic.coverURL(in: results(title: song.title, artist: song.artist, length: "6:48"), for: song)
        #expect(found?.absoluteString == "https://yt3.googleusercontent.com/abc=w800-h800-l90-rj")
        #expect(YouTubeMusic.coverURL(in: results(title: "Other", artist: song.artist, length: "6:48"), for: song) == nil)
        #expect(YouTubeMusic.coverURL(in: results(title: song.title, artist: "Someone", length: "6:48"), for: song) == nil)
        #expect(YouTubeMusic.coverURL(in: results(title: song.title, artist: song.artist, length: "5:10"), for: song) == nil)
        #expect(YouTubeMusic.coverURL(in: Data("oops".utf8), for: song) == nil)
    }

    @Test func cacheDropsOldestAndRemembersAnswers() throws {
        let name = "test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let folder = URL.temporaryDirectory.appending(path: name)
        defer { defaults.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: folder) }
        let cache = ArtworkCache(folder: folder, limit: 250, defaults: defaults)
        for (age, key) in ["a", "b"].enumerated() {
            cache.write(Data(count: 100), key)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double(age) * 10 - 100)], ofItemAtPath: folder.appending(path: key).path)
        }
        cache.write(Data(count: 100), "c")
        #expect(cache.read("a") == nil)
        #expect(cache.read("b") != nil && cache.read("c") != nil)
        cache.confirm("b")
        cache.reject("c")
        #expect(cache.isConfirmed("b") && cache.isRejected("c") && cache.read("c") == nil)
        cache.clear()
        #expect(cache.size == 0 && cache.isRejected("c"))
    }
}

struct SmallPartsTests {
    @Test func oneDisplayWithFallbackToMain() {
        #expect(Displays.index(of: "", in: ["main", "other"]) == 0)
        #expect(Displays.index(of: "other", in: ["main", "other"]) == 1)
        #expect(Displays.index(of: "unplugged", in: ["main"]) == 0)
        #expect(Displays.index(of: "", in: []) == nil)
    }

    @Test func clockHands() {
        let angles = AnalogClock.angles(hour: 21, minute: 40)
        #expect(angles.hour == 290 && angles.minute == 240)
    }

    @Test func weather() {
        #expect(Weather.url(for: .init(latitude: 12.97164, longitude: 77.59463))?.query()?.hasPrefix("latitude=13.0&longitude=77.6&") == true)
        let json = #"{"current":{"temperature_2m":24.4,"apparent_temperature":26.1,"weather_code":2},"daily":{"temperature_2m_max":[29.2],"temperature_2m_min":[17.8]}}"#
        let report = WeatherReport(json: Data(json.utf8), city: "Bengaluru")
        #expect(report?.condition.name == "Partly cloudy" && report?.high == 29.2 && report?.low == 17.8)
        #expect(report?.line.hasSuffix("Bengaluru") == true)
        #expect(WeatherReport(json: Data("oops".utf8), city: nil) == nil)
        #expect(WeatherReport.degrees(24.4, locale: Locale(identifier: "en_IN")) == "24°")
    }
}

struct ClockPanelTests {
    /// A text that shrinks to fit once made AppKit lay out this window forever and end the app.
    @Test @MainActor func weatherSettlesInAWindow() async throws {
        let json = #"{"current":{"temperature_2m":24.4,"apparent_temperature":26.1,"weather_code":95},"daily":{"temperature_2m_max":[29.2],"temperature_2m_min":[17.8]}}"#
        let report = WeatherReport(json: Data(json.utf8), city: "Bengaluru")
        for centered in [true, false] {
            let view = NSHostingView(rootView: ClockPanel(weather: report, art: 561.6, centered: centered))
            let window = NSPanel(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = view
            window.orderFrontRegardless()
            try await Task.sleep(for: .seconds(0.5))
            window.close()
        }
    }
}

struct AppVolumeTests {
    private func song(_ title: String, app: String) -> Track {
        Track(payload: ["title": title, "duration": 200.0, "playing": true, "bundleIdentifier": app])!
    }

    @Test @MainActor func theAppsVolumeIsUsedOnlyWhileItAnswers() async throws {
        var sent: [Float] = [], answers = true
        let app = AppVolume(bundleIDs: ["music"]) { _, level in
            if let level { sent.append(level) }
            return answers ? .level(level ?? 0.123) : .failed(help: "")
        }
        let volume = Volume(apps: [app])
        volume.refresh(for: song("One", app: "other"), usesApps: true)
        let mac = volume.level
        volume.refresh(for: song("One", app: "music"), usesApps: false)
        try await Task.sleep(for: .seconds(0.1))
        #expect(volume.level == mac)
        volume.refresh(for: song("Two", app: "music"), usesApps: true)
        try await Task.sleep(for: .seconds(0.1))
        #expect(volume.level == 0.123)
        for value: Float in [0.2, 0.3, 0.4] { volume.set(value) }
        #expect(volume.level == 0.4)
        try await Task.sleep(for: .seconds(0.1))
        #expect(sent == [0.2, 0.4] && volume.level == 0.4)
        answers = false
        volume.refresh(for: song("Three", app: "music"), usesApps: true)
        try await Task.sleep(for: .seconds(0.1))
        #expect(volume.level == mac)
    }

    @Test func answers() {
        #expect(AppVolume.answer(output: "45\n", error: "") == .level(0.45))
        guard case let .failed(help) = AppVolume.answer(output: "", error: "execution error: turned off (12)") else { Issue.record(); return }
        #expect(help.contains("Allow JavaScript"))
    }
}

struct SettingsTests {
    @Test func audioAccessCodes() {
        #expect(AudioPermission.access(0) == .allowed && AudioPermission.access(1) == .denied && AudioPermission.access(2) == .notAsked)
    }

    @Test func resetKeepsSwitches() {
        let name = "test-\(UUID().uuidString)", defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("light", forKey: "theme")
        defaults.set(0.9, forKey: "glass")
        defaults.set(true, forKey: "beats")
        SettingsModel.reset(defaults)
        #expect(defaults.object(forKey: "theme") == nil && defaults.object(forKey: "glass") == nil && defaults.bool(forKey: "beats"))
    }

    /// Content placed straight in a titled window once kept growing it until AppKit ended the app.
    @Test(arguments: [true, false]) @MainActor func windowKeepsItsSize(setup: Bool) async throws {
        let settings = SettingsWindow(model: SettingsModel(nowPlaying: NowPlaying(), weather: Weather()))
        settings.show(setup: setup)
        try await Task.sleep(for: .seconds(0.8))
        #expect(settings.window?.frame.size == SettingsRoot.size(isSetup: setup))
        settings.window?.close()
        #expect(settings.window == nil)
    }

    @Test @MainActor func previewUsesTheSongThatIsPlaying() {
        let player = NowPlaying(), model = SettingsModel(nowPlaying: player, weather: Weather())
        #expect(model.nowPlaying.track?.title == "Song title" && model.nowPlaying.artwork.image != nil)
        player.update(track("Real", art: "AA=="))
        #expect(model.nowPlaying.track?.title == "Real")
    }
}

struct AlbumGlowTests {
    private func cover(top: NSColor, bottom: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 80, height: 80), flipped: true) { rect in
            top.setFill()
            rect.fill()
            bottom.setFill()
            NSRect(x: 0, y: 40, width: 80, height: 40).fill()
            return true
        }
    }

    @Test func coloursKeepTheirPlace() {
        let colors = AlbumGlow.colors(of: cover(top: .red, bottom: .blue))
        #expect(colors.count == 16)
        #expect(colors[0].linearRed > colors[0].linearBlue && colors[15].linearBlue > colors[15].linearRed)
    }

    /// The faintest text on the card is white at 85%.
    @Test func textStaysReadableOnBrightCovers() {
        for color in [NSColor.white, .yellow, .cyan, .systemPink] {
            for glow in AlbumGlow.colors(of: cover(top: color, bottom: color)) {
                let text = Color.Resolved(red: 0.85 + 0.15 * glow.red, green: 0.85 + 0.15 * glow.green, blue: 0.85 + 0.15 * glow.blue)
                #expect((AlbumGlow.brightness(text) + 0.05) / (AlbumGlow.brightness(glow) + 0.05) >= 4.5)
            }
        }
    }
}

struct WaveTests {
    @Test func staysClearOfTheTextAndIsStillInSilence() {
        for step in 0..<400 {
            let x = Double(step), time = Double(step) * 0.37
            #expect(abs(Wave(levels: SIMD3(repeating: 1.8), rigidity: 1, time: time, art: 400, end: 400).height(at: x)) <= 22)
            #expect(Wave(levels: .zero, rigidity: 1, time: time, art: 400, end: 400).height(at: x) == 0)
        }
    }

    @Test func smoothHasFewerTurnsThanRigid() {
        func turns(_ rigidity: Double) -> Int {
            let wave = Wave(levels: SIMD3(repeating: 0.7), rigidity: rigidity, time: 3, art: 400, end: 400)
            let steps = (0..<400).map { wave.height(at: Double($0) + 1) - wave.height(at: Double($0)) }
            return zip(steps, steps.dropFirst()).count { $0 * $1 < 0 }
        }
        #expect(turns(0) * 2 < turns(1))
    }
}

struct BeatMeterTests {
    /// Feeds a tone in small buffers, as the system does, and returns every measurement.
    private func levels(_ meter: inout BeatMeter, amplitude: Float, seconds: Double, pitch: Double = 100) -> [SIMD3<Double>] {
        (0..<Int(seconds * 48000 / 512)).compactMap { block in
            let buffer = (0..<512).map { amplitude * Float(sin(Double(block * 512 + $0) * 2 * .pi * pitch / 48000)) }
            return buffer.withUnsafeBufferPointer { meter.add($0, channels: 1) }
        }
    }

    @Test func eachPitchMovesItsOwnPart() {
        for (band, pitch) in [50.0, 700, 9000].enumerated() {
            var meter = BeatMeter()
            let first = levels(&meter, amplitude: 0.02, seconds: 0.1, pitch: pitch).last!
            #expect(first[band] == first.max() && first[band] > 0.2)
        }
    }

    @Test func softSongsMoveLessThanLoudOnes() {
        var soft = BeatMeter(), loud = BeatMeter()
        let softLevel = levels(&soft, amplitude: 0.02, seconds: 4).last!.x, loudLevel = levels(&loud, amplitude: 0.5, seconds: 4).last!.x
        #expect(softLevel > 0.02 && softLevel < loudLevel * 0.6)
    }

    @Test func suddenSoundJumpsWithinATenthOfASecondThenSettles() {
        var meter = BeatMeter()
        let before = levels(&meter, amplitude: 0.02, seconds: 4).last!.x
        let after = levels(&meter, amplitude: 0.5, seconds: 4).map(\.x)
        #expect(after.prefix(5).max()! > before + 0.5)
        #expect(after.last! < after.max()! * 0.6)
    }

    @Test func silenceIsStill() {
        var meter = BeatMeter()
        _ = levels(&meter, amplitude: 0.5, seconds: 1)
        #expect(levels(&meter, amplitude: 0, seconds: 2).last!.max() < 0.01)
    }
}
