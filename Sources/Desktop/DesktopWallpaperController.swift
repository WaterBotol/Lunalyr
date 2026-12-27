import AppKit
import Combine
import SwiftUI

/// Hosts NowPlayingView directly as the desktop background -- a borderless,
/// non-interactive window per screen, sitting just above the real desktop
/// picture and below the desktop icons. Unlike a pre-rendered video, this is
/// the live SwiftUI view itself, so the gradient animation and lyric sync
/// are the real thing, not a loop.
@MainActor
final class DesktopWallpaperController {
    static let shared = DesktopWallpaperController()
    static let windowTitle = "Lunalyr wallpaper"

    private var surfaces: [CGDirectDisplayID: (window: NSWindow, activity: WindowRenderActivity)] = [:]
    /// Displays whose wallpaper lies over macOS's own shade (`lift`).
    private var lifted: Set<CGDirectDisplayID> = []
    private var screenObserver: NSObjectProtocol?
    private var modeCancellable: AnyCancellable?
    private var pauseCancellable: AnyCancellable?
    private var karaokeCancellables: Set<AnyCancellable> = []
    /// The karaoke screen Lunalyr took the keyboard for (it covers every
    /// display), and the app that had it, given back when the screen goes.
    private var focusedRaise: CGDirectDisplayID?
    private var focusReturnsTo: NSRunningApplication?
    var windowIDs: Set<CGWindowID> {
        Set(wallpaperWindows.values)
    }
    /// Each display's wallpaper window, once the window server knows it.
    var wallpaperWindows: [CGDirectDisplayID: CGWindowID] {
        surfaces.compactMapValues { $0.window.windowServerID }
    }
    /// How nearly that cover is grey (`ColorExtractor.varied`).
    var currentPlain = 0.0 {
        didSet { if FloatingLyricsPalette.shared.plain != currentPlain { FloatingLyricsPalette.shared.plain = currentPlain } }
    }
    /// Last album palette, available to desktop companion views.
    var currentPalette: [SIMD3<Double>] = ColorExtractor.fallbackHSBPalette {
        didSet { if FloatingLyricsPalette.shared.grid != currentPalette { FloatingLyricsPalette.shared.grid = currentPalette } }
    }

    func start() {
        guard screenObserver == nil else { return }
        DesktopCoverageMonitor.shared.start()
        rebuild()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.rebuild() }
        }
        // Only "Your wallpaper" draws over the existing desktop. Every other
        // mode paints an opaque black base, so its window can be opaque too:
        // the window server then skips blending the desktop picture beneath.
        // Each display has its own wallpaper type (`LyricStyles`).
        modeCancellable = LyricStyles.shared.changes
            .map { [weak self] in self?.transparencyNeeds() ?? [:] }
            .removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.applyOpacity() }
            }
        // Karaoke's backgrounds cover the desktop, and its screen is raised
        // above the menu bar and Dock (`KaraokeScreen`).
        LunalyrExtras.shared.$karaoke.removeDuplicates().dropFirst().map { _ in () }
            .merge(with: KaraokeOptions.shared.$background.removeDuplicates().dropFirst().map { _ in () })
            .sink { [weak self] in Task { @MainActor [weak self] in self?.applyOpacity() } }
            .store(in: &karaokeCancellables)
        // So is a full-screen chat screen's (`ChatFullScreen`): one set for both.
        KaraokeScreen.shared.$raised.removeDuplicates().map { _ in () }
            .merge(with: ChatFullScreen.shared.$raised.removeDuplicates().map { _ in () })
            .sink { [weak self] in Task { @MainActor [weak self] in self?.applyRaisedScreens() } }
            .store(in: &karaokeCancellables)
        // A paused wallpaper cannot run its fade; resuming lets it finish.
        pauseCancellable = LunalyrExtras.shared.$wallpaperPaused.removeDuplicates().dropFirst().sink { [weak self] paused in
            guard !paused else { return }
            Task { @MainActor [weak self] in self?.wallpaperResumed() }
        }
    }

    /// Music video falling back to Your wallpaper needs the desktop to show
    /// through whenever a song has no video, so its windows stay clear too.
    static func needsTransparency(_ mode: Settings.BackgroundMode,
                                  musicVideoFallback: Settings.BackgroundMode = .auto) -> Bool {
        mode == .desktop || (mode == .musicVideo && musicVideoFallback == .desktop)
    }

    private var pendingOpacity: DispatchWorkItem?
    /// When windows last had to wait to turn opaque, until their incoming
    /// wallpaper has faded in.
    private var opacityChange: (at: TimeInterval, resumedAt: TimeInterval?)?

    /// The wallpaper settings `displayID` draws with: its monitor's look.
    private static func wallpaper(for displayID: CGDirectDisplayID) -> Settings {
        LyricStyles.shared.wallpaperStyle(for: FloatingFrame.cachedKey(displayID)).settings
    }

    /// Whether each display's wallpaper needs the desktop to show through.
    private func transparencyNeeds() -> [CGDirectDisplayID: Bool] {
        Dictionary(uniqueKeysWithValues: surfaces.keys.map { id in
            let settings = Self.wallpaper(for: id)
            return (id, Self.transparent(settings, display: id))
        })
    }

    private func applyOpacity() {
        pendingOpacity?.cancel()
        pendingOpacity = nil
        opacityChange = nil
        var waits = false
        for (id, surface) in surfaces {
            let settings = Self.wallpaper(for: id)
            if Self.transparent(settings, display: id) {
                // Transparent at once, so the outgoing wallpaper can fade
                // away over the desktop instead of cutting to black.
                Self.configureOpacity(surface.window, settings: settings, display: id)
            } else if !surface.window.isOpaque {
                waits = true
            }
        }
        guard waits else { return }
        // Stay transparent until the incoming wallpaper has faded in over
        // the desktop; an opaque window would show black beneath the fade.
        opacityChange = (ProcessInfo.processInfo.systemUptime, nil)
        scheduleOpacityCheck(after: WallpaperOpacityPolicy.settleTime)
    }

    private func wallpaperResumed() {
        guard let change = opacityChange else { return }
        opacityChange = (change.at, ProcessInfo.processInfo.systemUptime)
        checkOpacity()
    }

    private func scheduleOpacityCheck(after delay: TimeInterval) {
        pendingOpacity?.cancel()
        let work = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in self?.checkOpacity() }
        }
        pendingOpacity = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, delay), execute: work)
    }

    private func checkOpacity() {
        pendingOpacity = nil
        guard let change = opacityChange else { return }
        let effects = ShaderPipelineCache.shared
        switch WallpaperOpacityPolicy.step(now: ProcessInfo.processInfo.systemUptime, changedAt: change.at,
                                           compiling: effects.isCompiling, settledAt: effects.lastSettledAt,
                                           paused: LunalyrExtras.shared.wallpaperPaused, resumedAt: change.resumedAt) {
        case .opaque:
            opacityChange = nil
            for (id, surface) in surfaces { Self.configureOpacity(surface.window, settings: Self.wallpaper(for: id), display: id) }
        case .wait(let seconds):
            scheduleOpacityCheck(after: seconds)
        case .hold:
            break
        }
    }

    /// Whether a display's wallpaper lets the desktop show through: Your
    /// wallpaper, unless Karaoke draws its own background over it or has
    /// raised this display as its screen.
    private static func transparent(_ settings: Settings, display: CGDirectDisplayID) -> Bool {
        guard needsTransparency(settings.backgroundMode, musicVideoFallback: settings.musicVideoFallback) else { return false }
        if RaisedScreens.displays.contains(display) { return false }
        // Karaoke's own background keeps it opaque; where that falls back to
        // Your wallpaper, the picture is drawn (`KaraokeBackdrop`).
        return !KaraokeBackdrop.drawsDesktopPicture(karaoke: LunalyrExtras.shared.karaoke,
                                                    background: KaraokeOptions.shared.background, raised: false)
    }

    /// Raises the karaoke screen's and the full-screen chat screens'
    /// wallpapers (`RaisedScreens`) over the menu bar and the Dock, taking
    /// clicks (so Esc can leave, and the karaoke screen's way-out capsule
    /// works); every other one stays under the desktop icons.
    private func applyRaisedScreens() {
        let raised = RaisedScreens.displays
        for (id, surface) in surfaces {
            let window = surface.window
            if raised.contains(id) {
                window.level = .screenSaver
                window.ignoresMouseEvents = false
                window.acceptsMouseMovedEvents = true
                window.isOpaque = true
                window.backgroundColor = .black
                if let screen = NSScreen.screens.first(where: { $0.versoDisplayID == id }), window.frame != screen.frame {
                    window.setFrame(screen.frame, display: true)
                }
                window.orderFrontRegardless()
            } else {
                window.level = level(for: id)
                window.ignoresMouseEvents = true
                window.acceptsMouseMovedEvents = false
                Self.configureOpacity(window, settings: Self.wallpaper(for: id), display: id)
            }
        }
        followKaraokeFocus()
        DesktopCoverageMonitor.shared.setNeedsUpdate()
    }

    /// With the karaoke screen covering every display, nothing else can be
    /// clicked to give it the keyboard: Lunalyr takes it as the screen goes
    /// up, so Esc works at once, and gives it back to the app that had it
    /// when the screen goes. With a display left uncovered, focus stays put
    /// (`KaraokeFullScreenExit.takesFocus`).
    private func followKaraokeFocus() {
        let karaoke = KaraokeScreen.shared.raised
        let connected = NSScreen.screens.compactMap(\.versoDisplayID)
        if KaraokeFullScreenExit.takesFocus(raised: karaoke, connected: connected), let karaoke {
            guard focusedRaise != karaoke, let window = surfaces[karaoke]?.window else { return }
            focusedRaise = karaoke
            if focusReturnsTo == nil, let front = NSWorkspace.shared.frontmostApplication,
               front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
                focusReturnsTo = front
            }
            NSApp.activate(ignoringOtherApps: true)
            window.makeKey()
            return
        }
        guard karaoke == nil, focusedRaise != nil else { return }
        focusedRaise = nil
        let previous = focusReturnsTo
        focusReturnsTo = nil
        // Not over a window Lunalyr opened meanwhile (Karaoke Controls…).
        guard NSApp.isActive, NSApp.keyWindow == nil || NSApp.keyWindow is WallpaperWindow else { return }
        NSApp.keyWindow?.resignKey()
        if let previous { previous.activate(options: []) } else { NSApp.deactivate() }
    }

    /// Just below the desktop icons.
    static let wallpaperLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
    /// Over macOS's shade behind its menu bar, which lies one above the icons.
    static let liftedLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
    /// Lunalyr's own controls on the desktop: over the wallpaper, lifted or not.
    static let controlsLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)

    private func level(for display: CGDirectDisplayID) -> NSWindow.Level { lifted.contains(display) ? Self.liftedLevel : Self.wallpaperLevel }

    /// Displays whose wallpaper lies over macOS's shade, their menu bar
    /// being away (`MenuBarCoverController`).
    func lift(_ displays: Set<CGDirectDisplayID>) {
        guard displays != lifted else { return }
        lifted = displays
        let raised = RaisedScreens.displays
        for (id, surface) in surfaces where !raised.contains(id) && surface.window.level != level(for: id) {
            surface.window.level = level(for: id)
        }
    }

    private static func configureOpacity(_ window: NSWindow, settings: Settings, display: CGDirectDisplayID) {
        let opaque = !transparent(settings, display: display)
        guard window.isOpaque != opaque else { return }
        window.isOpaque = opaque
        window.backgroundColor = opaque ? .black : .clear
    }

    private func rebuild() {
        HoverState.shared.reset()
        // A display seen for the first time starts with the main display's
        // look; one unplugged lets its look go.
        LyricStyles.shared.displaysChanged()
        let screens = NSScreen.screens
        let connected = Set(screens.compactMap(\.versoDisplayID))
        for id in Set(surfaces.keys).subtracting(connected) {
            guard let surface = surfaces.removeValue(forKey: id) else { continue }
            surface.activity.stop()
            surface.window.orderOut(nil)
            surface.window.contentView = nil
            surface.window.close()
            SongStartLog.note("display \(id): wallpaper window closed")
        }

        for screen in screens {
            guard let displayID = screen.versoDisplayID else { continue }
            if let surface = surfaces[displayID] {
                if surface.window.frame != screen.frame {
                    surface.window.setFrame(screen.frame, display: true)
                }
                if !surface.window.isVisible { surface.window.orderFrontRegardless() }
                continue
            }
            let window = WallpaperWindow(
                contentRect: NSRect(origin: .zero, size: screen.frame.size), styleMask: .borderless,
                backing: .buffered, defer: false, screen: screen
            )
            // The initializer's origin is relative to its screen; setFrame
            // takes global coordinates. Never add a screen's origin twice.
            window.setFrame(screen.frame, display: false)
            // Keep the wallpaper above other desktop-picture surfaces and just
            // below Finder icons, without repeatedly competing for front order.
            window.level = level(for: displayID)
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            window.ignoresMouseEvents = true
            window.isOpaque = true
            window.backgroundColor = .black
            Self.configureOpacity(window, settings: Self.wallpaper(for: displayID), display: displayID)
            window.hasShadow = false
            window.canHide = false
            window.isReleasedWhenClosed = false
            // Named for assistive technology and window lists; borderless,
            // so nothing is drawn. Never listed in the Window menu.
            window.title = Self.windowTitle
            window.isExcludedFromWindowsMenu = true

            let activity = WindowRenderActivity()
            let shade = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
            // Drawn in this display's look (`LyricStyles`).
            // On the raised karaoke screen there is no menu bar to shade.
            // The karaoke screen's way out sits beside the wallpaper's view,
            // never in it, so no render of the lyrics shows it; the view takes
            // the first click (`WallpaperHostingView`).
            let hosting = WallpaperHostingView(rootView: KaraokeAwareTop(displayID: displayID, menuBarHeight: shade) { top in
                ZStack(alignment: .top) {
                    NowPlayingView(displayID: displayID, renderActivity: activity)
                        .environmentObject(NowPlayingMonitor.shared)
                        .environment(\.karaokeTopInset, top)
                    MenuBarShade(menuBarHeight: top, displayID: displayID)
                    KaraokeExitCapsule(displayID: displayID)
                }
            }
            .environment(\.lyricDisplay, FloatingFrame.cachedKey(displayID)))
            hosting.frame = NSRect(origin: .zero, size: screen.frame.size)
            hosting.autoresizingMask = [.width, .height]
            window.contentView = hosting

            window.orderFrontRegardless()
            activity.start(window: window, displayID: displayID)
            surfaces[displayID] = (window, activity)
            SongStartLog.note("display \(displayID): wallpaper window created")
        }
        applyRaisedScreens()
    }
}

/// When the wallpaper windows may turn opaque after leaving Your wallpaper.
///
/// An opaque window paints black beneath its content, so it waits until the
/// incoming wallpaper has faded in over the desktop. That fade waits in turn
/// for an effect that is still compiling (NowPlayingView holds it at its
/// start meanwhile), and does not run at all while Pause wallpaper is on:
/// switching to opaque on a fixed timer cut the desktop picture to black
/// whenever a first compile took longer than the timer.
enum WallpaperOpacityPolicy {
    enum Step: Equatable {
        case opaque
        /// Look again after this many seconds.
        case wait(TimeInterval)
        /// Look again when the wallpaper resumes.
        case hold
    }

    /// The incoming wallpaper's fade (NowPlayingView's background fade) and
    /// a margin for its last frames.
    static let settleTime: TimeInterval = WallpaperMotion.surfaceFade + 0.4
    /// How often a compile in flight is looked at.
    static let pollInterval: TimeInterval = 0.25
    /// A compile still running after this long is not waited for.
    static let compileWait: TimeInterval = 10

    /// `settledAt` is when the last effect compile finished, and `resumedAt`
    /// when Pause wallpaper last ended, on the same clock as `now`.
    static func step(now: TimeInterval, changedAt: TimeInterval, compiling: Bool, settledAt: TimeInterval?,
                     paused: Bool, resumedAt: TimeInterval?) -> Step {
        if paused { return .hold }
        if compiling && now - changedAt < compileWait { return .wait(pollInterval) }
        // The fade starts with the change, or once the effect has compiled
        // or the wallpaper resumed, whichever came last.
        let fadeStart = [changedAt, settledAt ?? changedAt, resumedAt ?? changedAt].max() ?? changedAt
        let due = fadeStart + settleTime
        return now >= due ? .opaque : .wait(due - now)
    }
}

/// A faint dark fade along the top edge, beneath the menu bar (see
/// `DesktopOptions.shadesMenuBar`). Never takes a click.
@MainActor
struct MenuBarShade: View {
    let menuBarHeight: CGFloat
    let displayID: CGDirectDisplayID
    /// This display's choice (`lyricDisplay`).
    @SurfaceStyle(.wallpaper) private var look
    /// No menu bar to shade while a strip of wallpaper covers it.
    @ObservedObject private var cover = MenuBarCoverState.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var covered: Bool { cover.dropsShade(on: displayID) }

    var body: some View {
        if look.desktop.shadesMenuBar {
            LinearGradient(colors: [Color.black.opacity(0.42), Color.black.opacity(0.18), .clear],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: max(menuBarHeight, 24) + 36)
                .frame(maxWidth: .infinity)
                .opacity(covered ? 0 : 1)
                .animation(.easeInOut(duration: MenuBarCoverMotion.duration(covering: covered, reduceMotion: reduceMotion)),
                           value: covered)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}
