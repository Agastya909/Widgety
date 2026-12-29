import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// Puts the panels on the lock screen and takes them away on unlock.
final class LockScreen {
    private struct Layout: Equatable {
        var hasPlayer: Bool
        var weather: WeatherReport?
        var screen: NSRect
    }

    let nowPlaying = NowPlaying()
    let weather = Weather()
    private let volume = Volume()
    private let beats = Beats()
    private var windows: [NSWindow] = []
    private var layout: Layout?
    private var timer: Timer?
    private var awake: IOPMAssertionID?

    func start() {
        nowPlaying.start()
        let center = DistributedNotificationCenter.default()
        center.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.lock() }
        center.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in self?.unlock() }
    }

    private func lock() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    private func unlock() {
        timer?.invalidate()
        timer = nil
        closeWindows()
        keepAwake(false)
        beats.stop()
    }

    /// Runs every second while locked. Windows are rebuilt only when the layout changes.
    private func refresh() {
        let defaults = UserDefaults.standard
        weather.refresh()
        if !nowPlaying.isLoading { volume.refresh(for: nowPlaying.track, usesApps: defaults.bool(forKey: "appVolume")) }
        let playing = nowPlaying.track?.playing == true
        keepAwake(playing)
        playing && defaults.bool(forKey: "beats") ? beats.start() : beats.stop()

        guard let screen = Displays.chosen else { return }
        let new = Layout(
            hasPlayer: nowPlaying.track != nil && !nowPlaying.isHidden(afterMinutes: defaults.integer(forKey: "hideAfter")),
            weather: weather.report,
            screen: screen.frame)
        guard new != layout else { return }
        closeWindows()
        layout = new
        show(new)
    }

    private func show(_ layout: Layout) {
        let screen = layout.screen
        let art = min(screen.height * 0.39, screen.width * 0.27)
        let y = screen.minY + screen.height * 0.56
        let clock = ClockPanel(weather: layout.weather, art: art, centered: !layout.hasPlayer)
        place(clock, x: screen.minX + screen.width * (layout.hasPlayer ? 0.27 : 0.5), y: y, clickable: false)
        if layout.hasPlayer {
            let player = PlayerPanel(nowPlaying: nowPlaying, volume: volume, beats: beats, art: art)
            place(player, x: screen.minX + screen.width * 0.73, y: y, clickable: true)
        }
    }

    private func place(_ view: some View, x: CGFloat, y: CGFloat, clickable: Bool) {
        let content = FirstClickView(rootView: view)
        let size = content.fittingSize
        let window = NSPanel(
            contentRect: NSRect(x: x - size.width / 2, y: y - size.height / 2, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentView = content
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = true // typing keeps going to the password field
        window.canBecomeVisibleWithoutLogin = true
        window.ignoresMouseEvents = !clickable
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.alphaValue = 0
        window.orderFrontRegardless()
        LockScreenSpace.add(window)
        window.alphaValue = 1
        windows.append(window)
    }

    private func closeWindows() {
        windows.forEach { $0.close() }
        windows = []
        layout = nil
    }

    private func keepAwake(_ on: Bool) {
        if on, awake == nil {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertPreventUserIdleDisplaySleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Music is playing on the lock screen" as CFString, &id)
            if result == kIOReturnSuccess { awake = id }
        } else if !on, let id = awake {
            IOPMAssertionRelease(id)
            awake = nil
        }
    }
}

/// Lets the first click press a button instead of only focusing the window.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for _: NSEvent?) -> Bool { true }
}

/// A window space above the lock screen, made with private SkyLight calls.
/// Approach from https://github.com/Lakr233/SkyLightWindow (MIT).
private enum LockScreenSpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias ThreeInts = @convention(c) (Int32, Int32, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias AddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

    private static let library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_NOW)

    private static func function<T>(_ name: String, as _: T.Type) -> T? {
        dlsym(library, name).map { unsafeBitCast($0, to: T.self) }
    }

    /// The lock screen sits at level 300; 400 is where its notifications go.
    private static let space: (connection: Int32, id: Int32)? = {
        guard let connection = function("SLSMainConnectionID", as: Connection.self)?(),
              let create = function("SLSSpaceCreate", as: ThreeInts.self),
              let setLevel = function("SLSSpaceSetAbsoluteLevel", as: ThreeInts.self),
              let show = function("SLSShowSpaces", as: ShowSpaces.self) else { return nil }
        let id = create(connection, 1, 0)
        _ = setLevel(connection, id, 400)
        _ = show(connection, [id] as CFArray)
        return (connection, id)
    }()

    static func add(_ window: NSWindow) {
        guard let space, let addWindows = function("SLSSpaceAddWindowsAndRemoveFromSpaces", as: AddWindows.self) else { return }
        _ = addWindows(space.connection, space.id, [window.windowNumber] as CFArray, 7)
    }
}
