import AppKit
import QuartzCore
import SwiftUI

/// A clock for what is drawn frame by frame, in `TimelineView`'s place.
///
/// `TimelineView(.animation(minimumInterval:))` gives its content only the
/// frames asked for, but goes through the whole of its window's views at every
/// refresh of the fastest display there is, and has them drawn again: asked
/// for 30 frames a second it did so 280 times with a 280 Hz monitor on the
/// desk, 120 with a MacBook Pro's own screen. That was some nine tenths of
/// what the lyrics cost (measured 26 Dec 2026: half a core whether they were
/// drawn 30 times a second or 60).
///
/// This one is a display link of the view's own, which asks for nothing
/// between two frames. A frame comes every so many refreshes of the display
/// the view is on, always the same number of them, so it moves evenly there: 60
/// a second do not go into 280, and came four refreshes apart, then five.
struct FrameTimeline<Content: View>: View {
    /// Seconds between two frames, as near as the display's refreshes allow.
    let interval: Double
    var paused = false
    /// The last frame there is need of (reference seconds); none for no end.
    var until: Double? = nil
    /// What a slow frame (`FrameBeat.slow`) would be drawn from, where that may stay the same for hours: a frame of the
    /// same again is left out. Not for thrift alone. A layer drawn anew only now and then leaves a timer of RenderBox's
    /// behind each time, for good (two a second under a paused song, 27 Dec 2026; none from about twelve frames a second
    /// up, where one check of its pool serves them all); and ten seconds without a frame let go of all there are.
    var sees: (() -> Double)? = nil
    @ViewBuilder let content: (FrameTimelineContext) -> Content
    @StateObject private var beat = FrameBeat()

    var body: some View {
        content(FrameTimelineContext(date: beat.date))
            .background { FrameBeatSource(beat: beat, interval: interval, paused: paused, until: until, sees: sees).frame(width: 1, height: 1).accessibilityHidden(true) }
    }
}

/// As a `TimelineView`'s: the frame's date.
struct FrameTimelineContext { let date: Date }

@MainActor
final class FrameBeat: NSObject, ObservableObject {
    /// The last frame's.
    @Published private(set) var date = Date()

    /// Slower than this a timer does: a display link still wakes at a screen's
    /// own pace.
    nonisolated static let slow = 0.1

    /// How many refreshes there are to a frame.
    nonisolated static func refreshes(_ interval: Double, refresh: Double) -> Int { max(1, Int((interval * refresh).rounded())) }

    private var link: CADisplayLink?
    private var timer: Timer?
    private var asked: (interval: Double, refresh: Double, linked: Bool)?
    private var until: Double?
    private var sees: (() -> Double)?
    private var seen: (value: Double, frames: Int)?

    /// Ticks for `view` every `interval` seconds until told otherwise.
    func run(for view: NSView, interval: Double, paused: Bool, until: Double? = nil, sees: (() -> Double)? = nil) {
        self.until = until; self.sees = sees
        if sees == nil { seen = nil }
        guard !paused, interval.isFinite, interval > 0, view.window != nil, !isOver(Date().timeIntervalSinceReferenceDate) else { return stop() }
        let screen = view.window?.screen, refresh = Double(max(1, screen?.maximumFramesPerSecond ?? 60))
        // (A link rests while its window is not seen, as tests' never are.)
        let linked = interval < Self.slow && !(AppRuntime.isUnitTesting && (screen == nil || view.window?.isVisible != true))
        if let asked, asked == (interval, refresh, linked) { return }
        stop()
        asked = (interval, refresh, linked)
        guard linked else {
            let next = Timer(timeInterval: interval, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
            next.tolerance = interval >= Self.slow ? interval / 10 : 0
            RunLoop.main.add(next, forMode: .common)
            timer = next
            return
        }
        let rate = Float(refresh / Double(Self.refreshes(interval, refresh: refresh)))
        let link = view.displayLink(target: Relay(self), selector: #selector(Relay.step))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate(); link = nil
        timer?.invalidate(); timer = nil
        asked = nil
    }

    fileprivate func step(_ link: CADisplayLink) {
        // The refresh's own time: frames step evenly, whatever kept this one.
        show(Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate + link.timestamp - CACurrentMediaTime()))
    }

    /// A slow frame: only if there is something new to see. (Two more after the last change, for what eases into place.)
    func look() {
        if let value = sees?() {
            if let last = seen, abs(value - last.value) < 0.04 {
                guard last.frames < 2 else { return }
                seen = (last.value, last.frames + 1)
            } else { seen = (value, 0) }
        }
        show(Date())
    }

    private func isOver(_ time: Double) -> Bool { until.map { time > $0 } ?? false }

    private func show(_ next: Date) {
        // (Not for what is only read out, once a second.)
        if let asked, asked.interval < 1 { SurfaceKeeper.shared.drew() }
        date = next
        if isOver(next.timeIntervalSinceReferenceDate) { stop() }
    }

    /// (A display link holds on to what it calls.)
    private final class Relay: NSObject {
        weak var beat: FrameBeat?
        init(_ beat: FrameBeat) { self.beat = beat }
        @objc func step(_ link: CADisplayLink) {
            MainActor.assumeIsolated { if let beat { beat.step(link) } else { link.invalidate() } }
        }
    }
}

/// The view whose display's refreshes are counted.
private struct FrameBeatSource: NSViewRepresentable {
    let beat: FrameBeat
    let interval: Double
    let paused: Bool
    let until: Double?
    let sees: (() -> Double)?

    final class Source: NSView {
        var run: ((NSView) -> Void)?
        private var watched: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watched.forEach(NotificationCenter.default.removeObserver); watched = []
            if let window {
                // Another display, or another rate on this one.
                for (name, object) in [(NSWindow.didChangeScreenNotification, window as AnyObject?), (NSApplication.didChangeScreenParametersNotification, nil)] {
                    watched.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { if let self { self.run?(self) } }
                    })
                }
            }
            run?(self)
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        deinit { watched.forEach(NotificationCenter.default.removeObserver) }
    }

    func makeCoordinator() -> FrameBeat { beat }
    func makeNSView(context: Context) -> Source { Source() }
    func updateNSView(_ view: Source, context: Context) {
        let beat = beat, interval = interval, paused = paused, until = until, sees = sees
        view.run = { beat.run(for: $0, interval: interval, paused: paused, until: until, sees: sees) }
        beat.run(for: view, interval: interval, paused: paused, until: until, sees: sees)
    }
    static func dismantleNSView(_ view: Source, coordinator: FrameBeat) {
        view.run = nil
        coordinator.stop()
    }
}
