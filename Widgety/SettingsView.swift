import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @AppStorage("theme") private var theme = Theme.dark
    @AppStorage("glass") private var glass = Glass.defaultIntensity
    @AppStorage("clock") private var clock = ClockStyle.digital
    @AppStorage("hideAfter") private var hideAfter = 0
    @AppStorage("beats") private var beats = false
    @AppStorage("movement") private var movement = 1.0
    @AppStorage("rigidity") private var rigidity = Wave.defaultRigidity
    @AppStorage("albumColor") private var albumColor = AlbumGlow.defaultStrength
    @AppStorage("display") private var display = ""
    @AppStorage("appVolume") private var appVolume = false
    @State private var appVolumeHelp = "The volume bar moves YouTube Music's own slider. For other apps it moves the Mac's volume."
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var cacheSize = 0
    private let cache = ArtworkCache()

    var body: some View {
        Form {
            Section("Look") {
                Picker("Theme", selection: $theme) {
                    ForEach(Theme.allCases) { Text($0.name).tag($0) }
                }
                if theme == .album {
                    Slider(value: $albumColor, in: 0.1...1) { Text("Colour") } minimumValueLabel: { Text("Subtle") } maximumValueLabel: { Text("Rich") }
                }
                Slider(value: $glass, in: 0...1) { Text("Glass") } minimumValueLabel: { Text("Clear") } maximumValueLabel: { Text("Solid") }
                Picker("Clock", selection: $clock) {
                    ForEach(ClockStyle.allCases) { Text($0.name).tag($0) }
                }
            }
            Section("Player") {
                Picker("Hide when paused", selection: $hideAfter) {
                    Text("Never").tag(0)
                    Text("After 1 minute").tag(1)
                    Text("After 5 minutes").tag(5)
                    Text("After 10 minutes").tag(10)
                }
                Toggle(isOn: $beats) {
                    Text("Beats")
                    Text("The progress bar moves with the music. If it stays still, allow Widgety under Privacy & Security → Screen & System Audio Recording.")
                }
                .onChange(of: beats) { if beats { askForAudioPermission() } }
                Slider(value: $movement, in: 0.4...1.8) { Text("Movement") } minimumValueLabel: { Text("Calm") } maximumValueLabel: { Text("Strong") }
                    .disabled(!beats)
                Slider(value: $rigidity, in: 0...1) { Text("Waves") } minimumValueLabel: { Text("Smooth") } maximumValueLabel: { Text("Rigid") }
                    .disabled(!beats)
            }
            Section("Volume") {
                Toggle(isOn: $appVolume) {
                    Text("Control YouTube Music's volume")
                    Text(appVolumeHelp)
                }
                .onChange(of: appVolume) { if appVolume { connectAppVolume() } }
            }
            Section("Album art") {
                LabeledContent("Saved covers", value: cacheSize.formatted(.byteCount(style: .file)))
                Button("Clear Cache") {
                    cache.clear()
                    cacheSize = cache.size
                }
            }
            if NSScreen.screens.count > 1 {
                Section("Display") {
                    Picker("Show on", selection: $display) {
                        Text("Main display").tag("")
                        ForEach(NSScreen.screens, id: \.self) { Text($0.localizedName).tag(Displays.id(of: $0)) }
                    }
                }
            }
            Section("Mac") {
                Toggle("Open at login", isOn: $opensAtLogin)
                    .onChange(of: opensAtLogin) {
                        try? opensAtLogin ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister()
                    }
                LabeledContent {
                    Button("Open Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension")!)
                    }
                } label: {
                    Text("Apple's clock")
                    Text("Set “Show large clock” to Never so only Widgety's clock shows.")
                }
                Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460, height: 620)
        .onAppear { cacheSize = cache.size }
    }

    /// Asks once while unlocked, because macOS's permission prompt can't be answered on the lock screen.
    private func connectAppVolume() {
        Task { @MainActor in
            switch await AppVolume.youTubeMusic.send("", nil) {
            case .level: appVolumeHelp = "Connected."
            case let .failed(help):
                appVolumeHelp = help
                appVolume = false
            }
        }
    }

    /// macOS asks the first time audio is read, and that prompt can't be answered on the lock screen.
    private func askForAudioPermission() {
        let probe = Beats()
        probe.start()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { probe.stop() }
    }
}
