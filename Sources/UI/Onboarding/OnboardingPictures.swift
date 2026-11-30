import AppKit
import SwiftUI

// MARK: - Onboarding's pictures
//
// Every picture is Lunalyr itself: recordings of the app (`OnboardingClip`),
// stills of each lyric layout and of the menu-bar panel, the live wallpaper
// preview, the Discord status recording, and type set in the real faces.
// Recorded from the app, silent, at most 960 px wide; all onboarding media
// together stay under 6 MB. Nothing is darkened and no UI text sits on a
// picture. Hidden from VoiceOver: each page's words say what it shows.

/// Stills of the app, bundled beside the recordings
/// (`Sources/Resources/Onboarding`).
@MainActor
enum OnboardingStill {
    /// A layout's still (480 x 300), named `OnboardingLayout-<rawValue>.jpg`.
    static func layout(_ composition: LyricComposition) -> NSImage? {
        image("OnboardingLayout-\(composition.rawValue)")
    }

    /// Today's menu-bar panel, a song playing (480 x 800).
    static var menuPanel: NSImage? { image(menuPanelName) }
    nonisolated static let menuPanelName = "OnboardingMenuPanel"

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

/// The live wallpaper preview, the shape of the desktop, framed on the
/// dark ground: what the wallpaper looks like with the choices under it.
/// Where the wallpaper can't run (a snapshot), the chosen layout's recorded
/// still stands in for it (the welcome's for Custom Mix).
struct LookPreview: View {
    @ObservedObject var previewDisplay: SettingsPreviewDisplay
    var layout: LyricComposition?
    @Environment(\.lunalyrRendersLiveContent) private var live

    var body: some View {
        PreviewStage(desktop: previewDisplay.size, cornerRadius: 10) {
            if live {
                SettingsLivePreview(desktopSize: previewDisplay.size, desktopPicture: previewDisplay.desktopPicture)
            } else {
                OnboardingStillView(image: layout.flatMap(OnboardingStill.layout) ?? OnboardingClip.welcome.poster)
            }
        }
    }
}
