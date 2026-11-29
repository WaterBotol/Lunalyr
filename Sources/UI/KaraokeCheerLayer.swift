import SwiftUI

// MARK: - Cheer pad emoji on the karaoke screen
//
// Drawn over the karaoke stage on the wallpaper and the karaoke screen
// (`LyricLayer.karaoke`), up a lane at the right edge (`KaraokeCheerLane`).
// On a wall clock of its own that runs only while an emoji is in the air,
// like the wallpaper's notes, so the lyrics' frame pace need not change and
// a song paused at its end (the end card) still sees them rise.

struct KaraokeCheerLayer: View {
    let lane: KaraokeCheerLane
    @ObservedObject var board: KaraokeCheerBoard = KaraokeCheer.shared.board
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The frame interval of the floats' own clock.
    static let interval = 1.0 / 60

    /// Frame dates from `now` until `end`.
    static func frames(from now: Double, to end: Double, interval: Double = Self.interval) -> [Date] {
        guard end > now else { return [] }
        return stride(from: now, through: end + interval, by: max(1.0 / 120, interval))
            .map { Date(timeIntervalSinceReferenceDate: $0) }
    }

    var body: some View {
        let now = Date().timeIntervalSinceReferenceDate
        if let end = board.end(reduceMotion: reduceMotion), end > now {
            TimelineView(.explicit(Self.frames(from: now, to: end))) { timeline in
                let wall = timeline.date.timeIntervalSinceReferenceDate
                KaraokeCheerCanvas(floats: board.alive(at: wall, reduceMotion: reduceMotion), wall: wall, lane: lane,
                                   reduceMotion: reduceMotion)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

/// The floats at one moment: each emoji at its pose, with a soft shadow
/// (black 35 %, blur 8 at 1080p).
struct KaraokeCheerCanvas: View {
    let floats: [KaraokeCheerFloat]
    let wall: Double
    let lane: KaraokeCheerLane
    var reduceMotion = false

    var body: some View {
        Canvas(rendersAsynchronously: false) { context, _ in
            let shadow = lane.size / KaraokeCheerLane.sizeShare / 1080
            for float in floats {
                guard let pose = KaraokeCheerMotion.pose(age: wall - float.born, seed: float.seed, lane: lane,
                                                         reduceMotion: reduceMotion), pose.opacity > 0.002 else { continue }
                var layer = context
                layer.opacity = pose.opacity
                layer.translateBy(x: pose.centre.x, y: pose.centre.y)
                layer.rotate(by: .degrees(pose.tilt))
                let text = layer.resolve(Text(float.emoji).font(.system(size: lane.size * pose.scale)))
                layer.drawLayer { inner in
                    inner.addFilter(.shadow(color: .black.opacity(0.35), radius: 8 * shadow, x: 0, y: 4 * shadow))
                    inner.draw(text, at: .zero, anchor: .center)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
