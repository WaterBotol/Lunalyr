import AppKit
import QuartzCore
import SwiftUI

/// Stops macOS from piling up timers behind everything SwiftUI animates.
///
/// RenderBox, which draws canvases, shaders and `drawingGroup`s, keeps the surfaces it draws in in one pool, and looks
/// it over on a timer: a tenth of a second on while the screen has yet to take a picture, ten seconds on when none is
/// under way. If it is to look sooner than it had planned, it sets another timer and does not cancel the first; and each
/// that fires sets the next, for as long as the pool holds anything. So whenever no picture is under way for a moment and
/// then one is, there is one timer more for good, and each one more is one more chance of that. With two displays:
/// 19,000 after 75 minutes, and 52,000 and two processor cores after a day and a half (December 2026). It is what made
/// the Mac slower the longer Lunalyr ran.
///
/// This is a picture that is always under way: a small window under the desktop, which the screen never takes anything
/// from, drawn anew fifteen times a second for as long as something is drawn now and then. In a program of its own, started
/// as badly as may be: 580 timers after 80 seconds without it, one with it. Once nothing has been drawn for half a minute
/// it rests, the pool empties within ten seconds, and whatever timers there are end with it. (Not sooner: under a paused
/// song the wallpaper's slow swell changed the brightness behind the words, and with it the words, every few seconds;
/// with the keeper at rest between two of those each left a timer behind.)
@MainActor
final class SurfaceKeeper {
    static let shared = SurfaceKeeper()
    /// Often enough that the last picture has not been given up (after a tenth of a second) when the next one comes.
    nonisolated static let interval = 1.0 / 15
    /// What is smaller than 256 pixels is drawn on a sheet with others, and has no surface of its own.
    nonisolated static let pixels: CGFloat = 320

    private final class Beat: ObservableObject { @Published var count = 0 }
    private struct Picture: View {
        @ObservedObject var beat: Beat
        var body: some View {
            let count = beat.count
            Canvas(rendersAsynchronously: false) { context, size in
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black.opacity(count % 2 == 0 ? 0.4 : 0.5)))
            }
            .accessibilityHidden(true)
        }
    }

    /// Seconds after the last thing drawn that it goes on.
    nonisolated static let after = 30.0

    private var drawn = -Double.infinity
    private let beat = Beat()
    private var window: NSWindow?
    private var timer: Timer?
    var isRunning: Bool { timer != nil }

    /// Something that SwiftUI draws in a surface has been, or is about to be.
    func drew(at now: Double = CACurrentMediaTime()) {
        drawn = now
        if timer == nil { start() }
    }

    private func start() {
        guard timer == nil, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let side = Self.pixels / max(1, screen.backingScaleFactor), window = window ?? make()
        self.window = window
        window.setFrame(CGRect(x: screen.frame.midX, y: screen.frame.midY, width: side, height: side), display: false)
        window.orderBack(nil)
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.step() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func step(at now: Double = CACurrentMediaTime()) {
        if now - drawn > Self.after { stop() } else { beat.count += 1 }
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        window?.orderOut(nil)
    }

    private func make() -> NSWindow {
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        // (Under the desktop picture itself, on every Space.)
        window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 5)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.ignoresMouseEvents = true; window.isOpaque = false; window.backgroundColor = .clear; window.hasShadow = false
        window.sharingType = .none; window.isExcludedFromWindowsMenu = true; window.canHide = false; window.animationBehavior = .none
        window.setAccessibilityElement(false)
        window.contentView = NSHostingView(rootView: Picture(beat: beat))
        return window
    }
}
