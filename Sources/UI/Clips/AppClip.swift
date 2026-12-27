import AppKit
import AVFoundation
import SwiftUI

// MARK: - Clips of Lunalyr itself
//
// Short films of the app, for the welcome and the guide. Each has a fixed
// name in Sources/Resources/Clips:
//
//     Clip-look.jpg    what shows while it isn't playing
//     Clip-look.mp4    the film; without one, the picture stands on its own
//
// Put in the folder, either is found by its name, with nothing to change
// here; a page whose clip has neither is laid out without one. (The owner, 25
// Dec 2026: "there should be no more fake clips ANYWHERE": films are screen
// recordings of the app running, never drawn.)
//
// A film is recorded from the real app with invented songs, has no sound
// track, runs 3 to 8 seconds, ends where it began and starts on its picture.
// It plays muted, only while its page is on screen in an active window.
// Under Reduce Motion, in snapshots and in the test host the picture stays.

enum AppClip: String, CaseIterable, Identifiable {
    // The welcome's.
    case welcome, discord, menuBar
    // The guide's.
    case look, timing, windows, player, karaoke, translate

    var id: String { rawValue }
    var file: String { "Clip-" + rawValue }

    /// The size it is shown at, in points; its files have twice the pixels.
    var size: CGSize {
        switch self {
        case .welcome: return CGSize(width: 640, height: 360)
        case .discord, .menuBar: return CGSize(width: 640, height: 300)
        case .look, .timing, .windows, .player, .karaoke, .translate: return CGSize(width: 560, height: 350)
        }
    }

    var film: URL? { Self.url(file, "mp4") }
    var picture: URL? { Self.url(file, "jpg") }

    /// The bundle flattens the folder; look in both places.
    private static func url(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type)
            ?? Bundle.main.url(forResource: name, withExtension: type, subdirectory: "Clips")
    }

    /// There is something to show: a page without its clip is laid out
    /// without one, until the film (or a picture) is put in the folder.
    var exists: Bool { picture != nil || film != nil }

    /// What stands while it isn't playing: its picture, or the film's own
    /// first frame when there is none.
    @MainActor var image: NSImage? {
        if let known = Self.images[self] { return known }
        let image = picture.flatMap(NSImage.init(contentsOf:)) ?? film.flatMap(Self.firstFrame)
        Self.images[self] = image
        return image
    }
    @MainActor private static var images: [AppClip: NSImage?] = [:]

    static func firstFrame(of film: URL) -> NSImage? {
        let reader = AVAssetImageGenerator(asset: AVURLAsset(url: film))
        reader.appliesPreferredTrackTransform = true
        return (try? reader.copyCGImage(at: .zero, actualTime: nil)).map { NSImage(cgImage: $0, size: .zero) }
    }

    /// Whether a film plays now rather than holding its picture.
    static func plays(live: Bool, reduceMotion: Bool, windowActive: Bool,
                      isUnitTesting: Bool = AppRuntime.isUnitTesting) -> Bool {
        live && !reduceMotion && windowActive && !isUnitTesting
    }
}

/// A clip filling its box: the picture, and the film over it while it may
/// play. Hidden from VoiceOver: the words beside it say what it shows.
struct AppClipView: View {
    let clip: AppClip
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.lunalyrRendersLiveContent) private var live
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        ZStack {
            OnboardingStillView(image: clip.image)
            if let film = clip.film,
               AppClip.plays(live: live, reduceMotion: reduceMotion, windowActive: activeState != .inactive) {
                LoopingFilm(url: film)
            }
        }
        .background(Color.black)
        .clipped()
        .accessibilityHidden(true)
    }
}

/// The film, muted and looping. Made only while it may play, so leaving the
/// page (or the window going inactive) takes the player down with it.
private struct LoopingFilm: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> LoopingFilmView {
        let view = LoopingFilmView()
        view.play(url)
        return view
    }

    func updateNSView(_ view: LoopingFilmView, context: Context) {}

    static func dismantleNSView(_ view: LoopingFilmView, coordinator: ()) { view.stop() }
}

@MainActor
private final class LoopingFilmView: NSView {
    private let player = AVQueuePlayer()
    private let playerLayer = AVPlayerLayer()
    private var looper: AVPlayerLooper?

    init() {
        super.init(frame: .zero)
        player.isMuted = true
        player.volume = 0
        player.preventsDisplaySleepDuringVideoPlayback = false
        player.allowsExternalPlayback = false
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspectFill
        let host = CALayer()
        host.masksToBounds = true
        layer = host
        wantsLayer = true
        host.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        CATransaction.commit()
    }

    func play(_ url: URL) {
        looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(asset: AVURLAsset(url: url)))
        // Muted by construction (and the files have no sound track), checked again before playing.
        player.isMuted = true
        player.volume = 0
        player.play()
    }

    func stop() {
        player.pause()
        looper?.disableLooping()
        looper = nil
        player.removeAllItems()
    }
}
