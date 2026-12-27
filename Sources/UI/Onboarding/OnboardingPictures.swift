import AppKit
import SwiftUI

// MARK: - Onboarding's pictures
//
// A still of each lyric layout, recorded from the app with invented words
// (the welcome's and Settings' tiles). The films are `AppClip`. Hidden from
// VoiceOver: the words beside a picture say what it shows.

/// Stills of the lyric layouts (`Sources/Resources/Onboarding`).
@MainActor
enum OnboardingStill {
    /// A layout's still (480 x 300), named `OnboardingLayout-<rawValue>.jpg`.
    static func layout(_ composition: LyricComposition) -> NSImage? {
        image("OnboardingLayout-\(composition.rawValue)")
    }

    nonisolated static func url(_ name: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: "jpg")
            ?? Bundle.main.url(forResource: name, withExtension: "jpg", subdirectory: "Onboarding")
    }

    private static var cache: [String: NSImage?] = [:]

    private static func image(_ name: String) -> NSImage? {
        if let cached = cache[name] { return cached }
        let image = url(name).flatMap(NSImage.init(contentsOf:))
        cache[name] = image
        return image
    }
}

/// A bundled still, filling its box (cropped, never stretched).
struct OnboardingStillView: View {
    let image: NSImage?

    var body: some View {
        GeometryReader { proxy in
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            } else {
                Color.white.opacity(0.06)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A layout's picture for its tile: the recorded still, or (for a layout
/// recorded later) the real layout drawn over the sample wallpaper.
struct LayoutPictureTile: View {
    let composition: LyricComposition

    var body: some View {
        if let still = OnboardingStill.layout(composition) {
            OnboardingStillView(image: still)
        } else {
            GeometryReader { proxy in
                LayoutThumbnail(composition: composition)
                    .scaleEffect(max(proxy.size.width / LunalyrDesign.Onboarding.layoutThumb.width,
                                     proxy.size.height / LunalyrDesign.Onboarding.layoutThumb.height))
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
            }
        }
    }
}
