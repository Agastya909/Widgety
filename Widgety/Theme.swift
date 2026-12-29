import SwiftUI

/// Every colour and style value lives here.
enum Theme: String, CaseIterable, Identifiable {
    case dark, light, album

    var id: Self { self }
    var name: String { rawValue.capitalized }
    /// Text, icons and bars.
    var ink: Color { self == .light ? Color(white: 0.13) : .white }
    var tint: Color { self == .light ? .white : Color(white: 0.08) }
    var colorScheme: ColorScheme { self == .light ? .light : .dark }
    var clockShadow: Color { self == .light ? .white.opacity(0.6) : .black.opacity(0.45) }
}

enum ClockStyle: String, CaseIterable, Identifiable {
    case digital, analog

    var id: Self { self }
    var name: String { self == .digital ? "Digital" : "Analog" }
}

enum Glass {
    static let defaultIntensity = 0.25

    /// 0 is almost clear, 1 is nearly solid.
    static func style(_ theme: Theme, intensity: Double) -> SwiftUI.Glass {
        (intensity < 0.1 ? SwiftUI.Glass.clear : .regular).tint(theme.tint.opacity(intensity * 0.85))
    }
}

/// The cover's own colours, spread softly over the player card.
struct AlbumGlow: View {
    static let defaultStrength = 0.5

    let colors: [Color.Resolved]

    var body: some View {
        let steps: [Float] = [0, 1 / 3, 2 / 3, 1]
        MeshGradient(width: 4, height: 4, points: steps.flatMap { y in steps.map { SIMD2($0, y) } }, colors: colors.map { Color($0) })
    }

    /// A 4 × 4 grid of the cover's colours, made richer, and dark enough for white text.
    static func colors(of image: NSImage) -> [Color.Resolved] {
        var pixels = [UInt8](repeating: 0, count: 64)
        guard let cover = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let context = CGContext(data: &pixels, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 16,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.interpolationQuality = .high
        context.draw(cover, in: CGRect(x: 0, y: 0, width: 4, height: 4))
        return stride(from: 0, to: 64, by: 4).map { index in
            let color = Color.Resolved(red: Float(pixels[index]) / 255, green: Float(pixels[index + 1]) / 255, blue: Float(pixels[index + 2]) / 255)
            let light = brightness(color)
            let rich = [color.linearRed, color.linearGreen, color.linearBlue].map { max(light + ($0 - light) * 1.4, 0) }
            let glow = Color.Resolved(colorSpace: .sRGBLinear, red: rich[0], green: rich[1], blue: rich[2])
            let dim = min(1, 0.12 / max(brightness(glow), 0.001))
            return Color.Resolved(colorSpace: .sRGBLinear, red: rich[0] * dim, green: rich[1] * dim, blue: rich[2] * dim)
        }
    }

    static func brightness(_ color: Color.Resolved) -> Float {
        0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue
    }
}

// Pending: "Blend" style. No card: the cover fades into the wallpaper and the controls sit on a soft shade.
// To bring it back, use these in PlayerPanel instead of the glass card.
//
// struct SoftEdges: View { // mask for the cover, scaled by 1.32 from UnitPoint(x: 0.5, y: 0.72)
//     let art: CGFloat
//     var body: some View { RoundedRectangle(cornerRadius: art * 0.16).padding(art * 0.17).blur(radius: art * 0.075) }
// }
//
// struct SoftShade: View { // background for the song details and controls
//     let art: CGFloat
//     var body: some View {
//         RoundedRectangle(cornerRadius: 60).fill(.black.opacity(0.42))
//             .padding(.horizontal, -art * 0.06).padding(.bottom, -art * 0.05).padding(.top, art * 0.02)
//             .blur(radius: art * 0.075)
//     }
// }
