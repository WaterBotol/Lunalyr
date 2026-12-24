import Foundation

/// A scene in Settings' one list of visualisers: those drawn from the sound
/// itself (`AudioVisualizerStyle`) and those drawn in the album's colours that
/// answer it (`ShaderStyle`, "GPU effects" until 24 Dec 2026, when the owner
/// asked for the two in one category). Each kind keeps its own stored choice
/// and its own wallpaper type (`.visualizer`, `.shader`), so nothing saved
/// before had to change.
enum WallpaperScene: Hashable, Identifiable {
    /// One of the album scenes for each song, chosen by its feel.
    case perSong
    case album(ShaderStyle)
    case sound(AudioVisualizerStyle)

    static let all: [WallpaperScene] = [.perSong] + ShaderStyle.allCases.map(Self.album) + AudioVisualizerStyle.allCases.map(Self.sound)

    var id: String {
        switch self {
        case .perSong: return "perSong"
        case .album(let style): return "album." + style.rawValue
        case .sound(let style): return "sound." + style.rawValue
        }
    }
    var title: String {
        switch self {
        case .perSong: return "A new one each song"
        case .album(let style): return style.title
        case .sound(let style): return style.title
        }
    }
    var detail: String {
        switch self {
        case .perSong: return "Each song gets the album scene that suits it."
        case .album(let style): return style.detail
        case .sound(let style): return style.detail
        }
    }
    var next: WallpaperScene {
        let all = Self.all, index = all.firstIndex(of: self) ?? -1
        return all[(index + 1) % all.count]
    }
}

extension Settings.BackgroundMode {
    /// The type as Settings lists it: both kinds of scene are Visualisers.
    var listed: Settings.BackgroundMode { self == .shader ? .visualizer : self }
}

extension Settings {
    /// The scene showing, or that Visualisers would show.
    var scene: WallpaperScene {
        get { backgroundMode == .shader ? shaderStyle.map(WallpaperScene.album) ?? .perSong : .sound(audioVisualizerStyle) }
        set {
            switch newValue {
            case .perSong: shaderStyle = nil; backgroundMode = .shader
            case .album(let style): shaderStyle = style; backgroundMode = .shader
            case .sound(let style): audioVisualizerStyle = style; backgroundMode = .visualizer
            }
        }
    }
}
