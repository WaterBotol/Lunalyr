import Foundation

/// Wallpaper actions the global shortcuts (and nothing else yet) run. Each
/// says what it did, like the other shortcuts.
extension LunalyrExtras {
    func toggleMusicVideo() { toggleMusicVideo(settings: .shared) }

    /// Music video on, or back to what it falls back to.
    func toggleMusicVideo(settings: Settings) {
        if settings.backgroundMode == .musicVideo {
            settings.backgroundMode = settings.musicVideoFallback
            post("Music video off · \(settings.backgroundMode.title)", symbol: "film")
        } else {
            settings.backgroundMode = .musicVideo
            post("Music video on", symbol: "film")
        }
    }

    func nextVisualizer() { nextVisualizer(settings: .shared) }

    /// The next visualiser. With another background showing, the first
    /// press switches to the visualisers, showing the one chosen last.
    func nextVisualizer(settings: Settings) {
        if settings.backgroundMode.listed != .visualizer {
            settings.backgroundMode = .visualizer
        } else {
            settings.scene = settings.scene.next
        }
        post("Visualiser: \(settings.scene.title)", symbol: "waveform")
    }
}
