import CoreGraphics
import Foundation
import QuartzCore

/// How bright a music video is behind the lyrics, measured from the picture
/// that is playing, so the lyric colours judge the footage that is really
/// there (`LyricBackdrop`'s `measured`) instead of capping an unmeasured
/// video at a dark guess (`unmeasuredVideoCeiling`), which kept light text
/// on every bright video.
///
/// Twice a second (once in Low Power Mode) it takes the small copy of the
/// picture the ambient glow already takes -- a library video's decoded
/// frame, or a snapshot of the YouTube player as drawn -- and measures the
/// part that lands behind the lyric stage, as an imported picture is
/// measured (`LyricLegibility.stageLuminance`). The footage is read before
/// the wallpaper's dimming and scrim, which `LyricBackdrop` lays over it.
/// Readings are smoothed over seconds (`MusicVideoStageSmoother`), so a cut
/// or a flash does not flip the text. Nothing is measured while the
/// wallpaper is paused or covered, under Reduce Motion's still, or in the
/// Settings preview (`measures`); the last reading is kept meanwhile.
@MainActor
final class MusicVideoStageMeter {
    /// Seconds between readings.
    static let interval: TimeInterval = 0.5
    /// Low Power Mode: half as often.
    static let lowPowerInterval: TimeInterval = 1

    /// Takes the current picture (nil when there is none to take): set by
    /// the player on screen.
    var capture: ((@escaping @MainActor (CGImage?) -> Void) -> Void)?
    /// The size the video layer is drawn at (the screen), and how the
    /// picture sits in it.
    var screen: CGSize = .zero
    var framing: MusicVideoFraming = .fill
    /// Told each new smoothed reading (0...1), on the main actor.
    var onReading: ((Double) -> Void)?

    private var timer: Timer?
    private var busy = false
    private var smoother = MusicVideoStageSmoother()
    /// Bumped by `reset`, so a reading under way for the last video is dropped.
    private var generation = 0

    /// Whether the picture is measured: only while the video moves on a
    /// wallpaper that is drawn. A paused or covered wallpaper holds its
    /// frame, and Reduce Motion's still and the Settings preview (where a
    /// YouTube video is only its still) are left unmeasured.
    nonisolated static func measures(paused: Bool, still: Bool, preview: Bool, testing: Bool) -> Bool {
        !paused && !still && !preview && !testing
    }

    /// The picture's reading: the part of `image` behind the lyric stage on
    /// a `screen`-sized wallpaper. A filled video is cropped to the screen
    /// (a YouTube snapshot already is the screen); a video shown whole
    /// leaves the backdrop around it, counted as dark, as a fitted picture's
    /// bars are.
    nonisolated static func reading(of image: CGImage, screen: CGSize, framing: MusicVideoFraming) -> Double? {
        let placement: Settings.MotionPlacement = framing.isWhole ? .fit : .fill
        return LyricLegibility.stageLuminance(of: image, screen: screen, placement: placement)
    }

    func setActive(_ active: Bool) {
        if active {
            guard timer == nil else { return }
            let interval = ProcessInfo.processInfo.isLowPowerModeEnabled ? Self.lowPowerInterval : Self.interval
            let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.sample() }
            }
            timer.tolerance = interval * 0.25
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } else {
            timer?.invalidate()
            timer = nil
        }
    }

    var isActive: Bool { timer != nil }

    /// A new video: the last one's readings go.
    func reset() {
        smoother = MusicVideoStageSmoother()
        generation += 1
    }

    func stop() {
        setActive(false)
        capture = nil
        onReading = nil
    }

    private func sample() {
        guard !busy, let capture, screen.width > 0, screen.height > 0 else { return }
        busy = true
        let screen = self.screen, framing = self.framing, turn = generation
        capture { [weak self] picture in
            guard let self else { return }
            guard let picture else { self.busy = false; return }
            Task { [weak self] in
                let value = await Task.detached(priority: .utility) {
                    MusicVideoStageMeter.reading(of: picture, screen: screen, framing: framing)
                }.value
                guard let self else { return }
                self.busy = false
                guard self.timer != nil, turn == self.generation else { return }
                self.take(value, at: CACurrentMediaTime())
            }
        }
    }

    /// Feeds one reading (nil: none could be taken) through the smoother.
    func take(_ value: Double?, at time: Double) {
        guard let published = smoother.add(value, at: time) else { return }
        onReading?(published)
    }
}

/// Smooths a music video's readings over seconds, so the lyric colours
/// follow the scene and not each cut or flash:
/// - the median of the last `window` readings drops anything shorter than
///   about half of it (a flash, a white frame, a one-shot cut);
/// - that median is followed with a `settle`-second time constant, so a
///   strobe settles at its average instead of swinging;
/// - a value is published only once `minimumReadings` have come in, never
///   from one frame, and then only when it has moved `band` from the last
///   one published (a dead band), so the wallpaper is not redrawn for
///   noise.
/// Missing readings (no picture: the player hidden or buffering) change
/// nothing; the last value holds. `LyricInkDirector` adds its own band
/// (`darkAbove`/`lightBelow`) on top.
struct MusicVideoStageSmoother {
    static let window = 5
    static let minimumReadings = 3
    /// Seconds for the followed value to cover about 63% of a change.
    static let settle: Double = 3
    /// Readings are published rounded to this step...
    static let step = 0.02
    /// ...and only once the followed value is this far from the last one
    /// published.
    static let band = 0.04
    /// The longest gap one reading is followed across (a paused or hidden
    /// spell is not taken as seconds of settling).
    static let longestGap: Double = 1

    private(set) var recent: [Double] = []
    private(set) var followed: Double?
    private(set) var published: Double?
    private var lastTime: Double?

    /// Takes a reading at `time` (seconds); returns the value to publish,
    /// when there is a new one.
    mutating func add(_ reading: Double?, at time: Double) -> Double? {
        guard let reading, reading.isFinite else { return nil }
        let value: Double = min(1, max(0, reading))
        recent.append(value)
        if recent.count > Self.window { recent.removeFirst(recent.count - Self.window) }
        let median = Self.median(recent)
        if let current = followed, let last = lastTime, recent.count > Self.minimumReadings {
            let gap: Double = min(Self.longestGap, max(0, time - last))
            let share: Double = 1 - exp(-gap / Self.settle)
            followed = current + (median - current) * share
        } else {
            // Until enough readings are in, the median of those there are.
            followed = median
        }
        lastTime = time
        guard recent.count >= Self.minimumReadings, let followed else { return nil }
        if let published, abs(followed - published) < Self.band { return nil }
        let next = Self.rounded(followed)
        guard next != published else { return nil }
        published = next
        return next
    }

    static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 { return sorted[middle] }
        let pair: Double = sorted[middle - 1] + sorted[middle]
        return pair / 2
    }

    static func rounded(_ value: Double) -> Double {
        let clamped: Double = min(1, max(0, value))
        return (clamped / step).rounded() * step
    }
}
