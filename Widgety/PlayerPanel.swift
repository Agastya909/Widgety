import SwiftUI

struct PlayerPanel: View {
    let nowPlaying: NowPlaying
    let volume: Volume
    let beats: Beats
    let art: CGFloat
    @AppStorage("theme") private var theme = Theme.dark
    @AppStorage("glass") private var glass = Glass.defaultIntensity
    @AppStorage("beats") private var showsBeats = false
    @AppStorage("movement") private var movement = 1.0
    @AppStorage("rigidity") private var rigidity = Wave.defaultRigidity
    @AppStorage("albumColor") private var albumColor = AlbumGlow.defaultStrength
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isOverVolume = false
    @GestureState private var isDraggingVolume = false

    var body: some View {
        let track = nowPlaying.track
        VStack(alignment: .leading, spacing: 0) {
            cover
            VStack(alignment: .leading, spacing: art * 0.008) {
                Text(track?.title ?? "").font(.system(size: art * 0.062, weight: .bold))
                if let artist = track?.artist, !artist.isEmpty {
                    Text(artist).font(.system(size: art * 0.05, weight: .medium)).opacity(0.85)
                }
            }
            .lineLimit(1)
            .frame(height: art * 0.145)
            .padding(.top, art * 0.05)
            progress.padding(.top, art * 0.045)
            controls.padding(.top, art * 0.045)
            volumeBar.padding(.top, art * 0.05)
        }
        .frame(width: art)
        .padding(art * 0.1)
        .foregroundStyle(theme.ink)
        .background {
            if theme == .album, !nowPlaying.artwork.colors.isEmpty {
                AlbumGlow(colors: nowPlaying.artwork.colors)
                    .opacity(albumColor)
                    .clipShape(RoundedRectangle(cornerRadius: 36))
                    .animation(.easeInOut(duration: 0.6), value: nowPlaying.artwork.colors)
            }
        }
        .glassEffect(Glass.style(theme, intensity: glass), in: RoundedRectangle(cornerRadius: 36))
        .environment(\.colorScheme, theme.colorScheme)
    }

    private var cover: some View {
        let playing = nowPlaying.track?.playing == true
        return Button { nowPlaying.send(.toggle) } label: {
            Group {
                if let image = nowPlaying.artwork.image {
                    Image(nsImage: image).resizable().scaledToFill()
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: art * 0.3))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(theme.ink.opacity(0.12))
                }
            }
            .frame(width: art, height: art)
        }
        .buttonStyle(CoverStyle(symbol: playing ? "pause.fill" : "play.fill", size: art * 0.16))
        .accessibilityLabel(playing ? "Pause" : "Play")
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
        .overlay(alignment: .bottomTrailing) {
            if nowPlaying.artwork.needsAnswer { coverQuestion }
        }
    }

    private var coverQuestion: some View {
        HStack(spacing: art * 0.03) {
            Button { nowPlaying.artwork.answer(isCorrect: true) } label: { Image(systemName: "checkmark").padding(art * 0.025) }
                .accessibilityLabel("Right cover")
            Button { nowPlaying.artwork.answer(isCorrect: false) } label: { Image(systemName: "xmark").padding(art * 0.025) }
                .accessibilityLabel("Wrong cover")
        }
        .font(.system(size: art * 0.045, weight: .bold))
        .buttonStyle(ControlStyle(halo: 0))
        .foregroundStyle(.white)
        .padding(.horizontal, art * 0.02)
        .background(.black.opacity(0.6), in: Capsule())
        .padding(art * 0.035)
    }

    private var progress: some View {
        let waves = showsBeats && !reduceMotion
        let moving = waves && nowPlaying.track?.playing == true
        return TimelineView(.animation(minimumInterval: moving ? 1 / 60 : 0.5)) { context in
            let duration = nowPlaying.track?.duration ?? 0
            let position = nowPlaying.track?.position(at: context.date) ?? 0
            let value = duration > 0 ? position / duration : 0
            VStack(spacing: art * (waves ? 0.055 : 0.02)) {
                if waves {
                    WaveBar(value: value, levels: beats.levels(at: context.date) * movement, rigidity: rigidity, time: context.date.timeIntervalSinceReferenceDate, art: art)
                } else {
                    Bar(value: value)
                }
                HStack {
                    Text(Self.time(position))
                    Spacer()
                    Text(Self.time(duration))
                }
                .font(.system(size: art * 0.036, weight: .medium))
                .monospacedDigit()
                .opacity(0.85)
            }
            .opacity(duration > 0 ? 1 : 0)
        }
    }

    private var controls: some View {
        let playing = nowPlaying.track?.playing == true
        return HStack(spacing: art * 0.14) {
            Button { nowPlaying.send(.previous) } label: { Image(systemName: "backward.fill") }
                .accessibilityLabel("Previous")
            Button { nowPlaying.send(.toggle) } label: {
                Image(systemName: playing ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace))
                    .font(.system(size: art * 0.095))
                    .frame(width: art * 0.1, height: art * 0.1)
            }
            .accessibilityLabel(playing ? "Pause" : "Play")
            Button { nowPlaying.send(.next) } label: { Image(systemName: "forward.fill") }
                .accessibilityLabel("Next")
        }
        .font(.system(size: art * 0.07))
        .buttonStyle(ControlStyle(halo: art * 0.04))
        .frame(maxWidth: .infinity)
        .frame(height: art * 0.1)
    }

    private var volumeBar: some View {
        let isActive = isOverVolume || isDraggingVolume
        return HStack(spacing: art * 0.03) {
            Image(systemName: "speaker.wave.1.fill").font(.system(size: art * 0.042))
            GeometryReader { proxy in
                Bar(value: Double(volume.level ?? 0), height: isActive ? 12 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .updating($isDraggingVolume) { _, dragging, _ in dragging = true }
                        .onChanged { volume.set(Float($0.location.x / proxy.size.width)) })
            }
            .frame(height: 24)
            .onHover { isOverVolume = $0 }
            .animation(.easeOut(duration: 0.15), value: isActive)
        }
        .opacity(volume.level == nil ? 0.35 : 1)
        .disabled(volume.level == nil)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { volume.level ?? 0 }, set: { volume.set($0) })) { Text("Volume") }
        }
    }

    static func time(_ seconds: Double) -> String {
        Duration.seconds(Int(seconds)).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
    }
}

/// Lights up under the pointer and shrinks while pressed.
private struct ControlStyle: ButtonStyle {
    let halo: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Circle()
                    .opacity(configuration.isPressed ? 0.3 : isHovered ? 0.16 : 0)
                    .aspectRatio(1, contentMode: .fill)
                    .padding(-halo)
            }
            .contentShape(Circle().inset(by: -halo))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.86 : 1)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: isHovered)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}

/// The cover shows what a click will do, and dips while pressed.
private struct CoverStyle: ButtonStyle {
    let symbol: String
    let size: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay {
                ZStack {
                    Color.black.opacity(configuration.isPressed ? 0.5 : 0.35)
                    Image(systemName: symbol)
                        .contentTransition(.symbolEffect(.replace))
                        .font(.system(size: size))
                        .foregroundStyle(.white)
                }
                .opacity(isHovered || configuration.isPressed ? 1 : 0)
            }
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.2), value: isHovered)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

private struct Bar: View {
    let value: Double
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            Capsule().opacity(0.3).overlay(alignment: .leading) {
                Capsule().frame(width: proxy.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: height)
    }
}

/// A progress bar whose played part ripples with the music.
struct WaveBar: View {
    let value: Double
    let levels: SIMD3<Double>
    let rigidity: Double
    let time: Double
    let art: Double

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width, end = max(width * min(max(value, 0), 1), 6)
            Capsule().opacity(0.3).frame(width: max(width - end, 0)).offset(x: end)
            Wave(levels: levels, rigidity: rigidity, time: time, art: art, end: end)
                .stroke(style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
            Circle().frame(width: 13, height: 13).position(x: end, y: 3)
        }
        .frame(height: 6)
    }
}

/// Bass makes big slow swells, the middle adds waves, and treble puts small fast ripples on top.
struct Wave: Shape {
    static let defaultRigidity = 0.3

    let levels: SIMD3<Double>
    let rigidity: Double // 0 is long and round, 1 is short and busy
    let time: Double
    let art: Double
    let end: Double

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: 3, y: rect.midY))
            for x in stride(from: 3, through: end, by: 1.5) {
                let taper = min(1, (x - 3) / 18, (end - x) / 18) // flat at both ends
                path.addLine(to: CGPoint(x: x, y: rect.midY + height(at: x) * taper))
            }
        }
    }

    func height(at x: Double) -> Double {
        let pace = 0.5 + 0.5 * rigidity
        let x = x / art * pace, time = time * pace
        let sum = sin(x * 28 - time * 5) * 0.033 * levels.x
            + sin(x * 77 - time * 9) * 0.021 * levels.y * (0.7 + 0.3 * rigidity)
            + sin(x * 207 - time * 17) * 0.0135 * levels.z * (0.25 + 0.75 * rigidity)
        return tanh(sum / 0.055) * 0.055 * art // eases off before it reaches the text
    }
}
