import SwiftUI

/// Controls shaped like the player's: white lines, round knobs, and pills.
struct PillStyle: ButtonStyle {
    var isSelected = false
    var fill = 0.1
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .fixedSize()
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .foregroundStyle(isSelected ? Color(white: 0.1) : .white)
            .background(.white.opacity(isSelected ? 1 : configuration.isPressed ? 0.28 : isHovered ? 0.18 : fill), in: Capsule())
            .contentShape(Capsule())
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

struct Pills<Value: Hashable>: View {
    let label: String
    @Binding var selection: Value
    let options: [(name: String, value: Value)]
    var background = 0.1

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                Button(option.name) { selection = option.value }
                    .buttonStyle(PillStyle(isSelected: option.value == selection, fill: 0))
                    .accessibilityAddTraits(option.value == selection ? .isSelected : [])
            }
        }
        .padding(3)
        .background(.white.opacity(background), in: Capsule())
        .animation(.easeOut(duration: 0.15), value: selection)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

struct SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 20) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Capsule()
                    .fill(.white.opacity(configuration.isOn ? 1 : 0.2))
                    .frame(width: 44, height: 26)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Color(white: 0.1) : .white).padding(4)
                    }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeOut(duration: 0.15), value: configuration.isOn)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct SettingLabel: View {
    let title: String
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 14, weight: .medium))
            if let note { Text(note).font(.system(size: 12)).opacity(0.72).fixedSize(horizontal: false, vertical: true) }
        }
    }
}

/// A slider that looks like the player's progress bar, and ripples like it for the wave settings.
struct LineSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let low: String
    let high: String
    var ripples = false
    @AppStorage("movement") private var movement = 1.0
    @AppStorage("rigidity") private var rigidity = Wave.defaultRigidity
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(.system(size: 14, weight: .medium))
            line
                .padding(.horizontal, 7)
                .frame(height: 34)
                .contentShape(Rectangle())
                .overlay {
                    GeometryReader { proxy in
                        Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 0).onChanged {
                            set(($0.location.x - 7) / (proxy.size.width - 14))
                        })
                    }
                }
                .focusable(interactions: .activate)
                .onMoveCommand { direction in
                    if direction == .left { set(fraction - 0.05) }
                    if direction == .right { set(fraction + 0.05) }
                }
                .accessibilityRepresentation { Slider(value: $value, in: range) { Text(title) } }
            HStack {
                Text(low)
                Spacer()
                Text(high)
            }
            .font(.system(size: 12))
            .opacity(0.72)
        }
        .opacity(isEnabled ? 1 : 0.4)
    }

    private var fraction: Double { (value - range.lowerBound) / (range.upperBound - range.lowerBound) }

    private func set(_ fraction: Double) {
        value = range.lowerBound + min(max(fraction, 0), 1) * (range.upperBound - range.lowerBound)
    }

    private var line: some View {
        let moves = ripples && isEnabled && !reduceMotion
        return TimelineView(.animation(paused: !moves)) { context in
            WaveBar(value: fraction, levels: moves ? Beats.sampleLevels(at: context.date) * movement : .zero, rigidity: rigidity,
                    time: context.date.timeIntervalSinceReferenceDate, art: 260)
        }
    }
}

struct ThemeSwatches: View {
    @Binding var theme: Theme

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Theme.allCases) { option in
                Button { theme = option } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        SampleCover().frame(height: 46).clipShape(RoundedRectangle(cornerRadius: 9))
                        Text(option.name).font(.system(size: 13, weight: .semibold))
                    }
                    .padding(10)
                    .foregroundStyle(option.ink)
                    .background { background(option) }
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                    .overlay { RoundedRectangle(cornerRadius: 18).stroke(.white, lineWidth: option == theme ? 2 : 0) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option == theme ? .isSelected : [])
            }
        }
    }

    @ViewBuilder private func background(_ option: Theme) -> some View {
        switch option {
        case .dark: Color(white: 0.23)
        case .light: Color(white: 0.77)
        case .album: AlbumGlow(colors: SampleCover.colors)
        }
    }
}

/// Stands in for album art when nothing is playing.
struct SampleCover: View {
    @MainActor static let image: NSImage? = {
        let renderer = ImageRenderer(content: SampleCover().frame(width: 600, height: 600))
        return renderer.nsImage
    }()
    @MainActor static let colors: [Color.Resolved] = image.map(AlbumGlow.colors) ?? []

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, height = proxy.size.height
            ZStack(alignment: .top) {
                LinearGradient(colors: [Color(red: 0.95, green: 0.6, blue: 0.36), Color(red: 0.85, green: 0.32, blue: 0.35)], startPoint: .top, endPoint: .bottom)
                Circle().fill(Color(red: 0.98, green: 0.84, blue: 0.55)).frame(width: height * 0.42).offset(y: height * 0.26)
                Color(red: 0.11, green: 0.17, blue: 0.33).offset(y: height * 0.58)
                ForEach(0..<4) { line in
                    Capsule().fill(Color(red: 0.97, green: 0.76, blue: 0.49))
                        .frame(width: height * (0.4 - Double(line) * 0.08), height: height * 0.016)
                        .offset(y: height * (0.64 + Double(line) * 0.065))
                }
            }
            .frame(width: width, height: height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}
