import AppKit
import MetalKit
import QuartzCore
import SwiftUI

// MARK: - A scene keeps its own time
//
// A scene used to be moved along by the wallpaper's SwiftUI clock: sixty times
// a second, on every display, the whole of `NowPlayingView` was worked out
// again only to hand the scene the time. That was half of what the main thread
// did (measured 25 Dec 2026, when the owner found the city "a bit laggy"). The
// scene's own view does it now, from its display's link, and SwiftUI's clock
// rests until something really changes: a crossfade, new colours, a notice.

/// How fast a scene goes, for a view that keeps its own time; nil, it is
/// drawn whenever its view is updated.
struct SceneDrive: Equatable {
    /// Seconds between frames.
    var interval: Double
    /// Effect speed, slowed under Reduce Motion for the ambient scenes.
    var ambient: Double
    /// Effect speed as the visualisers take it (they slow themselves).
    var speed: Double

    /// Often enough for the colour field: a few soft colours under a wide
    /// blur, going by at some thirty points a second.
    static let field = 1.0 / 20

    /// The clocks every surface shares, at `now` (seconds since the reference date).
    @MainActor func phases(at now: Double) -> (colour: Double, flow: Double, visualizer: Double) {
        (VisualClock.gradient.advance(to: now, rate: ambient), VisualClock.ambientFlow.advance(to: now, rate: ambient * 0.70),
         VisualClock.flow.advance(to: now, rate: speed * VisualClock.visualizerRate))
    }
}

/// What drifts on the wallpaper and is drawn by SwiftUI, on a clock of its
/// own as the scenes are: the colour field and the line patterns. Moved by the
/// wallpaper's, they had the whole of `NowPlayingView` worked out again for
/// every frame, and Colour only, which is there to save power, took three
/// times what a scene does (measured 26 Dec 2026).
struct DriftingLayer<Content: View>: View {
    let drive: SceneDrive
    /// Seconds between frames, at the least: how slowly it moves decides.
    var slowest = 0.0
    var paused = false
    /// `flow` is the phase the layers drift by (`VisualClock.ambientFlow`).
    @ViewBuilder let content: (_ flow: Double) -> Content

    var body: some View {
        FrameTimeline(interval: max(drive.interval, slowest), paused: paused) { frame in
            content(drive.phases(at: frame.date.timeIntervalSinceReferenceDate).flow)
        }
    }
}

/// Whether a listening scene has nothing to move to: the music is paused, or
/// nothing plays. It hardly moves then, and is drawn half as often: drawing
/// is most of what a wallpaper costs, and it went on sixty times a second
/// through a pause (the owner, 26 Dec 2026: "please workout energy usage
/// fully so we can further decrease"). A scene that does not listen keeps the
/// rate that was chosen.
struct SceneRest {
    /// Silent this long, as its lights have gone down.
    static let after = 3.0
    static let interval = 1.0 / 30
    private var quietSince: Double?
    private(set) var isOn = false

    /// One look. True when it has just changed.
    mutating func look(hears: Bool, level: Float, at now: Double) -> Bool {
        let was = isOn
        if hears, level <= 0.02 {
            let since = quietSince ?? now
            quietSince = since
            isOn = now - since >= Self.after
        } else {
            quietSince = nil
            isOn = false
        }
        return isOn != was
    }

    func paced(_ drive: SceneDrive?) -> SceneDrive? {
        guard isOn, var drive else { return drive }
        drive.interval = max(drive.interval, Self.interval)
        return drive
    }
}

/// Calls `tick` from the link of the display `view` is on, at the drive's rate.
@MainActor
final class SceneTicker: NSObject {
    private weak var view: NSView?
    private var link: CADisplayLink?
    private var rate = 0.0
    private let tick: @MainActor (_ now: Double) -> Void

    init(tick: @escaping @MainActor (_ now: Double) -> Void) { self.tick = tick }

    var isRunning: Bool { link.map { !$0.isPaused } ?? false }

    /// Runs for `view` at `drive`'s rate; nil, stops.
    func run(_ drive: SceneDrive?, for view: NSView) {
        guard let drive, view.window != nil else { link?.isPaused = true; self.view = view; return }
        // (A link belongs to its view: a new view, a new link. It follows the view from display to display.)
        if link == nil || self.view !== view {
            link?.invalidate()
            let made = view.displayLink(target: self, selector: #selector(step))
            made.add(to: .main, forMode: .common)
            link = made
            rate = 0
        }
        self.view = view
        let wanted = 1 / max(1.0 / 120, drive.interval)
        if rate != wanted {
            rate = wanted
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: Float(wanted), maximum: Float(wanted), preferred: Float(wanted))
        }
        link?.isPaused = false
    }

    func stop() { link?.invalidate(); link = nil }

    @objc private func step(_ link: CADisplayLink) {
        // The moment the frame will be seen, on the wallpaper's clock.
        tick(Date().timeIntervalSinceReferenceDate + max(0, link.targetTimestamp - CACurrentMediaTime()))
    }
}

/// A Metal view that says when it gains or loses its window.
final class SceneMetalView: MTKView {
    var onWindow: (@MainActor () -> Void)?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onWindow?()
    }
}
