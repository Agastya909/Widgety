import ServiceManagement
import SwiftUI

struct SettingsRoot: View {
    let model: SettingsModel
    let isSetup: Bool
    let close: () -> Void

    static func size(isSetup: Bool) -> CGSize { isSetup ? CGSize(width: 620, height: 660) : CGSize(width: 880, height: 700) }

    var body: some View {
        let size = Self.size(isSetup: isSetup)
        VStack(spacing: 0) {
            LockScreenPreview(model: model, width: size.width, height: isSetup ? 310 : 420)
            if isSetup { SetupView(model: model, close: close) } else { SettingsView(model: model) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(white: 0.115))
        .foregroundStyle(.white)
    }
}

/// The real panels, laid out as on the lock screen and scaled down.
private struct LockScreenPreview: View {
    let model: SettingsModel
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let screen = CGSize(width: width * 720 / height, height: 720), art = 281.0
        ZStack {
            LinearGradient(colors: [Color(white: 0.42), Color(white: 0.16)], startPoint: .topLeading, endPoint: .bottomTrailing)
            ClockPanel(weather: model.weather.report ?? (model.weather.access == .allowed ? nil : .sample), art: art, centered: false)
                .position(x: screen.width * 0.28, y: screen.height * 0.5)
            PlayerPanel(nowPlaying: model.nowPlaying, volume: model.volume, beats: model.beats, art: art)
                .position(x: screen.width * 0.73, y: screen.height * 0.5)
        }
        .frame(width: screen.width, height: screen.height)
        .scaleEffect(height / screen.height)
        .frame(width: width, height: height)
        .clipped()
        .overlay(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color(white: 0.115)], startPoint: .top, endPoint: .bottom).frame(height: 44)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of your lock screen")
    }
}

struct SettingsView: View {
    enum Page: String, CaseIterable { case look = "Look", player = "Player", mac = "Mac", permissions = "Permissions" }

    let model: SettingsModel
    @State var page = Page.look
    @AppStorage("theme") private var theme = Theme.dark
    @AppStorage("albumColor") private var albumColor = AlbumGlow.defaultStrength
    @AppStorage("glass") private var glass = Glass.defaultIntensity
    @AppStorage("clock") private var clock = ClockStyle.digital
    @AppStorage("hideAfter") private var hideAfter = 0
    @AppStorage("beats") private var beats = false
    @AppStorage("movement") private var movement = 1.0
    @AppStorage("rigidity") private var rigidity = Wave.defaultRigidity
    @AppStorage("display") private var display = ""
    @AppStorage("appVolume") private var appVolume = false
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var cacheSize = 0
    private let cache = ArtworkCache()

    var body: some View {
        VStack(spacing: 18) {
            Pills(label: "Section", selection: $page, options: Page.allCases.map { ($0.rawValue, $0) }, background: 0)
            Group {
                switch page {
                case .look: look
                case .player: player
                case .mac: mac
                case .permissions: PermissionList(model: model, permissions: Permission.allCases)
                }
            }
            .padding(.horizontal, 44)
        }
        .toggleStyle(SwitchStyle())
        .onAppear { cacheSize = cache.size }
    }

    private func columns(@ViewBuilder _ left: () -> some View, @ViewBuilder _ right: () -> some View) -> some View {
        HStack(alignment: .top, spacing: 48) {
            VStack(alignment: .leading, spacing: 18, content: left).frame(maxWidth: .infinity, alignment: .topLeading)
            VStack(alignment: .leading, spacing: 18, content: right).frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func row(_ title: String, _ note: String? = nil, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 16) {
            SettingLabel(title: title, note: note).frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
    }

    private var look: some View {
        columns {
            ThemeSwatches(theme: $theme)
            row("Clock") { Pills(label: "Clock", selection: $clock, options: ClockStyle.allCases.map { ($0.name, $0) }) }
            ResetButton()
        } _: {
            LineSlider(title: "Album colour", value: $albumColor, range: 0.1...1, low: "Subtle", high: "Rich").disabled(theme != .album)
            LineSlider(title: "Glass", value: $glass, range: 0...1, low: "Clear", high: "Solid")
        }
    }

    private var player: some View {
        columns {
            Toggle(isOn: Binding(get: { beats }, set: model.setBeats)) {
                SettingLabel(title: "Beats", note: model.access[.audio] == .denied ? "System audio is off. Allow it under Permissions." : "The progress bar moves with the music")
            }
            .disabled(model.access[.audio] == .denied)
            row("Hide when paused") {
                Pills(label: "Hide when paused", selection: $hideAfter, options: [("Never", 0), ("1 min", 1), ("5", 5), ("10", 10)])
            }
            Toggle(isOn: Binding(get: { appVolume }, set: model.setAppVolume)) {
                SettingLabel(title: "Control YouTube Music", note: model.volumeHelp ?? "Its volume, shuffle, repeat and sharp covers, in Brave")
            }
        } _: {
            LineSlider(title: "Movement", value: $movement, range: 0.4...1.8, low: "Calm", high: "Strong", ripples: true).disabled(!beats)
            LineSlider(title: "Waves", value: $rigidity, range: 0...1, low: "Smooth", high: "Rigid", ripples: true).disabled(!beats)
        }
    }

    private var mac: some View {
        columns {
            if NSScreen.screens.count > 1 {
                row("Show on") {
                    Menu(NSScreen.screens.first { Displays.id(of: $0) == display }?.localizedName ?? "Main display") {
                        Button("Main display") { display = "" }
                        ForEach(NSScreen.screens, id: \.self) { screen in Button(screen.localizedName) { display = Displays.id(of: screen) } }
                    }
                    .menuStyle(.button)
                    .buttonStyle(PillStyle())
                    .fixedSize()
                    .accessibilityLabel("Show on")
                }
            }
            Toggle(isOn: $opensAtLogin) { SettingLabel(title: "Open at login") }
                .onChange(of: opensAtLogin) { try? opensAtLogin ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
            row("Saved covers", cacheSize.formatted(.byteCount(style: .file))) {
                Button("Clear") {
                    cache.clear()
                    cacheSize = cache.size
                }
                .buttonStyle(PillStyle())
            }
        } _: {
            AppleClockRow()
            Link("Weather data by Open-Meteo.com", destination: URL(string: "https://open-meteo.com/")!)
                .font(.system(size: 12))
                .foregroundStyle(.white.opacity(0.72))
                .underline()
        }
    }
}

/// Needs a second click, so a stray one doesn't lose anyone's settings.
private struct ResetButton: View {
    @State private var isSure = false

    var body: some View {
        Button(isSure ? "Click again to reset" : "Reset to defaults") {
            if isSure { SettingsModel.reset() }
            isSure.toggle()
        }
        .buttonStyle(PillStyle())
        .help("Resets the theme, clock, sliders, hide timer and display. Permissions and switches stay as they are.")
        .task(id: isSure) {
            guard isSure, (try? await Task.sleep(for: .seconds(3))) != nil else { return }
            isSure = false
        }
    }
}

struct PermissionList: View {
    let model: SettingsModel
    let permissions: [Permission]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(permissions) { permission in
                let access = model.access[permission] ?? .notAsked
                if permission != permissions.first { Rectangle().fill(.white.opacity(0.14)).frame(height: 1) }
                HStack(spacing: 16) {
                    SettingLabel(title: permission.name, note: permission.reason).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 7) {
                        Circle().fill(.white.opacity(access == .allowed ? 1 : 0)).stroke(.white, lineWidth: 1.5).frame(width: 8, height: 8)
                        Text(access.name).font(.system(size: 12, weight: .semibold))
                    }
                    Button(access == .notAsked ? "Allow" : "Change") { model.change(permission) }
                        .buttonStyle(PillStyle())
                        .accessibilityLabel("\(access == .notAsked ? "Allow" : "Change") \(permission.name)")
                }
            }
        }
    }
}

private struct AppleClockRow: View {
    var body: some View {
        HStack(spacing: 16) {
            SettingLabel(title: "Apple's lock screen clock", note: "Set “Show large clock” to Never, or you'll see two clocks.")
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Open Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension")!)
            }
            .buttonStyle(PillStyle())
        }
    }
}

/// Shown once, so macOS's prompts appear while they can still be answered.
private struct SetupView: View {
    let model: SettingsModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Set up your lock screen").font(.system(size: 25, weight: .bold))
            Text("Both permissions are optional. Skip one and that part simply stays off. You can change your mind in Settings, from the ♫ icon in the menu bar.")
                .font(.system(size: 14)).opacity(0.8).fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 8)
            PermissionList(model: model, permissions: [.location, .audio])
            Rectangle().fill(.white.opacity(0.14)).frame(height: 1)
            AppleClockRow()
            Spacer()
            Button("Done", action: close)
                .buttonStyle(PillStyle(isSelected: true))
                .keyboardShortcut(.defaultAction)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, 44)
        .padding(.top, 14)
        .padding(.bottom, 28)
    }
}
