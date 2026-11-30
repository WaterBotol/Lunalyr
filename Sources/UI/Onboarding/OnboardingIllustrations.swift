import AppKit
import SwiftUI

// MARK: - Onboarding's illustrations
//
// Drawn in SwiftUI from a few gradients and the sample song the rest of the
// GUI uses, so they need no wallpaper running yet, look the same in light and
// dark mode (they are pictures of a desktop) and are hidden from VoiceOver:
// the step's words say what they show.

/// A desktop in an album's colours: warm glows over a deep night gradient,
/// dark enough for white lyrics.
struct SampleWallpaper: View {
    var body: some View {
        GeometryReader { proxy in
            let unit = max(proxy.size.width, proxy.size.height)
            ZStack {
                LinearGradient(colors: [Self.rgb(0.20, 0.10, 0.30), Self.rgb(0.07, 0.05, 0.15)],
                               startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [Self.rgb(0.99, 0.56, 0.32).opacity(0.80), .clear],
                               center: UnitPoint(x: 0.16, y: 1.0), startRadius: 0, endRadius: unit * 0.62)
                RadialGradient(colors: [Self.rgb(0.88, 0.27, 0.52).opacity(0.62), .clear],
                               center: UnitPoint(x: 0.88, y: 0.30), startRadius: 0, endRadius: unit * 0.52)
                RadialGradient(colors: [Self.rgb(0.40, 0.30, 0.82).opacity(0.50), .clear],
                               center: UnitPoint(x: 0.45, y: -0.05), startRadius: 0, endRadius: unit * 0.42)
            }
        }
        .accessibilityHidden(true)
    }

    static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }
}

/// The sample song's two lines, which the pictures and Settings' layout
/// thumbnails set.
enum SampleLyric {
    static let lines = [["Static", "on", "the", "radio,"], ["gold", "across", "the", "bay"]]
}
