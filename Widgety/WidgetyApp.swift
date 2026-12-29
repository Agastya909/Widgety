import ServiceManagement
import SwiftUI

@main
struct WidgetyApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Widgety", systemImage: "music.note") {
            Button("Settings…") { delegate.settings.show() }
            Button("Quit Widgety") { NSApp.terminate(nil) }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let lockScreen = LockScreen()
    private(set) lazy var settings = SettingsWindow(model: SettingsModel(nowPlaying: lockScreen.nowPlaying, weather: lockScreen.weather))

    func applicationDidFinishLaunching(_: Notification) {
        guard NSClassFromString("XCTestCase") == nil else { return }
        lockScreen.start()
        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "didSetUpLogin") {
            try? SMAppService.mainApp.register()
            defaults.set(true, forKey: "didSetUpLogin")
        }
        if defaults.bool(forKey: "didSetUp") {
            askAgainAfterUpdate()
        } else {
            settings.show(setup: true)
            defaults.set(true, forKey: "didSetUp")
        }
    }

    /// macOS can forget permissions when the app is updated. Asking now beats asking on the lock screen, where nobody can answer.
    private func askAgainAfterUpdate() {
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: "usesWeather") { lockScreen.weather.requestAccess() }
        if defaults.bool(forKey: "beats"), AudioPermission.access == .notAsked { AudioPermission.request { _ in } }
        if defaults.bool(forKey: "appVolume") { Task { _ = await AppVolume.youTubeMusic.send("", nil) } }
    }
}
