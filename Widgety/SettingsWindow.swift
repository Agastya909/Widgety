import AppKit
import Observation
import SwiftUI

/// What the settings and setup windows show, refreshed every second while one is open.
@MainActor @Observable
final class SettingsModel {
    private(set) var access: [Permission: Access] = [:]
    private(set) var volumeHelp: String?
    let weather: Weather
    let volume = Volume()

    @ObservationIgnored private let live: NowPlaying
    @ObservationIgnored private let liveBeats = Beats()
    @ObservationIgnored private let sample = NowPlaying.sample()
    @ObservationIgnored private let sampleBeats = Beats(isSample: true)
    @ObservationIgnored private var timer: Timer?

    init(nowPlaying: NowPlaying, weather: Weather) {
        live = nowPlaying
        self.weather = weather
    }

    /// The song that is playing, or a stand-in.
    var nowPlaying: NowPlaying { live.track == nil ? sample : live }
    var beats: Beats { live.track == nil ? sampleBeats : liveBeats }

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        liveBeats.stop()
    }

    private func refresh() {
        weather.refresh()
        let defaults = UserDefaults.standard
        if !live.isLoading { volume.refresh(for: live.track, usesApps: defaults.bool(forKey: "appVolume")) }
        let new: [Permission: Access] = [
            .location: weather.access,
            .audio: AudioPermission.access,
            .brave: BravePermission.access ?? (defaults.bool(forKey: "appVolume") ? .allowed : .notAsked),
        ]
        if new != access { access = new }
        if new[.audio] == .denied, defaults.bool(forKey: "beats") { defaults.set(false, forKey: "beats") }
        let listens = live.track?.playing == true && defaults.bool(forKey: "beats") && new[.audio] == .allowed
        listens ? liveBeats.start() : liveBeats.stop()
    }

    /// Asks once; after an answer only System Settings can change it.
    func change(_ permission: Permission) {
        guard access[permission] == .notAsked else { return permission.openSystemSettings() }
        switch permission {
        case .location: weather.requestAccess()
        case .audio: setBeats(true)
        case .brave: setAppVolume(true)
        }
    }

    func setBeats(_ on: Bool) {
        guard on else { return UserDefaults.standard.set(false, forKey: "beats") }
        AudioPermission.request { [weak self] granted in
            UserDefaults.standard.set(granted, forKey: "beats")
            self?.refresh()
        }
    }

    func setAppVolume(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: "appVolume")
        volumeHelp = nil
        guard on else { return }
        Task { @MainActor in
            if case let .failed(help) = await AppVolume.youTubeMusic.send("", nil) {
                volumeHelp = help
                UserDefaults.standard.set(false, forKey: "appVolume")
            }
            refresh()
        }
    }

    /// Look and feel only. Permissions, saved covers, Beats, volume and login stay as they are.
    nonisolated static func reset(_ defaults: UserDefaults = .standard) {
        for key in ["theme", "albumColor", "glass", "clock", "hideAfter", "movement", "rigidity", "display"] { defaults.removeObject(forKey: key) }
    }
}

/// One window for settings, or for setup on the first launch.
@MainActor
final class SettingsWindow: NSObject, NSWindowDelegate {
    private let model: SettingsModel
    private(set) var window: NSWindow?

    init(model: SettingsModel) { self.model = model }

    func show(setup: Bool = false) {
        if window == nil {
            model.start()
            let view = SettingsRoot(model: model, isSetup: setup) { [weak self] in self?.window?.close() }
            let size = SettingsRoot.size(isSetup: setup)
            let new = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            // Inside a plain view, because a hosting view that fills a window by itself also resizes it.
            let content = NSHostingView(rootView: view), container = NSView(frame: NSRect(origin: .zero, size: size))
            content.sizingOptions = []
            content.safeAreaRegions = [] // the preview runs under the title bar
            content.frame = container.bounds
            content.autoresizingMask = [.width, .height]
            container.addSubview(content)
            new.contentView = container
            new.title = setup ? "Set Up Widgety" : "Widgety Settings"
            new.titleVisibility = .hidden
            new.titlebarAppearsTransparent = true
            new.standardWindowButton(.miniaturizeButton)?.isHidden = true
            new.standardWindowButton(.zoomButton)?.isHidden = true
            new.appearance = NSAppearance(named: .darkAqua)
            new.isReleasedWhenClosed = false
            new.collectionBehavior = .moveToActiveSpace
            new.delegate = self
            new.center()
            window = new
        }
        // Widgety has no Dock icon, so macOS won't bring its window forward by itself.
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_: Notification) {
        model.stop()
        window?.contentView = nil
        window = nil
    }
}
