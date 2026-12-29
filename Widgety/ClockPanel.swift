import SwiftUI

struct ClockPanel: View {
    let weather: WeatherReport?
    let art: CGFloat
    let centered: Bool
    @AppStorage("theme") private var theme = Theme.dark
    @AppStorage("clock") private var clock = ClockStyle.digital

    var body: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: centered ? .center : .leading, spacing: art * 0.03) {
                Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                    .font(.system(size: art * 0.075, weight: .semibold))
                switch clock {
                case .digital:
                    Self.time(context.date, art: art)
                case .analog:
                    AnalogClock(date: context.date)
                        .frame(width: art * 0.85, height: art * 0.85)
                        .padding(.vertical, art * 0.03)
                }
                if let weather {
                    Rectangle().fill(theme.ink.opacity(0.5)).frame(height: 1)
                    Label(weather.line, systemImage: weather.condition.symbol)
                        .font(.system(size: art * 0.065, weight: .regular))
                        .padding(.top, art * 0.01)
                    Text(weather.details)
                        .font(.system(size: art * 0.046, weight: .regular))
                        .lineLimit(1)
                        .opacity(0.9)
                }
            }
        }
        .foregroundStyle(theme.ink)
        .shadow(color: theme.clockShadow, radius: 10, y: 1)
        .frame(width: Self.width(art: art))
        .padding(28)
    }

    static func width(art: CGFloat) -> CGFloat { art * 1.35 }

    /// Four digits must fit in `width`, or the time is cut to "10:…".
    static func time(_ date: Date, art: CGFloat) -> some View {
        Text(date, format: .dateTime.hour(.defaultDigits(amPM: .omitted)).minute())
            .font(.system(size: art * 0.47, weight: .bold))
            .monospacedDigit()
            .lineLimit(1)
    }
}

struct AnalogClock: View {
    let date: Date

    var body: some View {
        let time = Calendar.current.dateComponents([.hour, .minute], from: date)
        let angles = Self.angles(hour: time.hour ?? 0, minute: time.minute ?? 0)
        GeometryReader { proxy in
            let size = proxy.size.width
            ZStack {
                ForEach(0..<60) { tick in
                    Capsule()
                        .frame(width: size * (tick % 5 == 0 ? 0.014 : 0.006), height: size * (tick % 5 == 0 ? 0.06 : 0.025))
                        .opacity(tick % 5 == 0 ? 1 : 0.55)
                        .offset(y: size * (tick % 5 == 0 ? -0.465 : -0.482))
                        .rotationEffect(.degrees(Double(tick) * 6))
                }
                hand(width: size * 0.032, length: size * 0.26, angle: angles.hour)
                hand(width: size * 0.02, length: size * 0.38, angle: angles.minute)
                Circle().frame(width: size * 0.05)
            }
            .frame(width: size, height: size)
        }
        .accessibilityElement()
        .accessibilityLabel(Text(date, format: .dateTime.hour().minute()))
    }

    private func hand(width: CGFloat, length: CGFloat, angle: Double) -> some View {
        Capsule().frame(width: width, height: length).offset(y: -length / 2).rotationEffect(.degrees(angle))
    }

    static func angles(hour: Int, minute: Int) -> (hour: Double, minute: Double) {
        (Double(hour % 12) * 30 + Double(minute) / 2, Double(minute) * 6)
    }
}
