import SwiftUI

/// The road under Road's words (`RoadLayout.swift`): drawn once under the
/// whole stage, not per line, so it streams on through line changes and
/// instrumental gaps without fading or doubling. Only light is drawn -- no
/// tarmac, scenery or sky -- so the wallpaper shows through everywhere.
///
/// The road is the words' motion; nothing is drawn by default (owner, 5 Dec
/// 2026: "the roadlike bit is only how it animates"). Two optional looks
/// (`RoadMarkings`): star dashes, streaks of light flying past all round,
/// out of the words' way; or lane dashes streaming past under a faint sheen
/// of road (the first render, kept for comparison).
enum RoadMarkings: String, CaseIterable, Identifiable {
    case none, stars, lanes

    var id: String { rawValue }

    static let settingKey = "custom.roadMarkings"
    /// The saved look; nothing drawn until one is chosen.
    static var chosen: RoadMarkings {
        UserDefaults.standard.string(forKey: settingKey).flatMap(RoadMarkings.init(rawValue:)) ?? .none
    }
}

struct RoadLayer: View {
    let time: Double
    let stageSize: CGSize
    /// The song's energy (`TrackMood.energy`): the road's cruising speed.
    let energy: Double
    /// The word onsets near `time` (each gives the road a short surge).
    let onsets: [Double]
    /// When lines go over a crest (each new line's first word, less its lead).
    let crests: [Double]
    var markings: RoadMarkings = .none
    /// The light's colour; nil takes the lyrics' own (`lyricInk`).
    var tint: Color? = nil
    var reduceMotion = false
    @Environment(\.lyricInk) private var ink

    var body: some View {
        let tint = tint ?? ink.sample(slot: 0.5).sung
        let frame = RoadGeometry.Frame(stage: stageSize, time: reduceMotion ? nil : time)
        let travel = reduceMotion ? 0 : RoadGeometry.travel(at: time, energy: energy, onsets: onsets, crests: crests)
        Canvas { context, _ in
            // The canvas reaches past the stage to the screen's sides.
            context.translateBy(x: stageSize.width * Self.sideReach, y: 0)
            // The camera leans into the bend, as it does for the words.
            context.translateBy(x: frame.centre, y: frame.front)
            context.rotate(by: .radians(frame.roll))
            context.translateBy(x: -frame.centre, y: -frame.front)
            let road = RoadProjection(frame: frame, bottom: stageSize.height * Self.reach)
            switch markings {
            case .none: break
            case .lanes: Self.drawLanes(&context, road: road, travel: travel, tint: tint)
            case .stars: Self.drawStars(&context, road: road, travel: travel, tint: tint)
            }
        }
        // The road runs on past the stage to the screen's foot and sides
        // (the stage is 80 % by 72 % of the screen, centred).
        .frame(width: stageSize.width * (1 + 2 * Self.sideReach), height: stageSize.height * Self.reach)
        .frame(width: stageSize.width, height: stageSize.height, alignment: .top)
        .allowsHitTesting(false)
    }

    /// How far down the road is drawn, as a share of the stage's height.
    static let reach: CGFloat = 1.19
    /// How far past each side of the stage, as a share of its width.
    static let sideReach: CGFloat = 0.125

    // MARK: Lanes

    /// Lane dashes on both sides of the words' lane, a fainter shoulder line
    /// beyond each, and a faint sheen on the road between.
    static func drawLanes(_ context: inout GraphicsContext, road: RoadProjection, travel: Double, tint: Color) {
        // The sheen: the road surface, barely there, brightest near the front.
        var sheen = Path()
        sheen.move(to: road.vanishingPoint)
        sheen.addLine(to: road.point(x: -1, z: road.nearest))
        sheen.addLine(to: road.point(x: 1, z: road.nearest))
        sheen.closeSubpath()
        context.fill(sheen, with: .linearGradient(
            Gradient(stops: [.init(color: tint.opacity(0), location: 0),
                             .init(color: tint.opacity(0.05), location: 0.55),
                             .init(color: tint.opacity(0), location: 1)]),
            startPoint: road.vanishingPoint, endPoint: CGPoint(x: road.vanishingPoint.x, y: road.bottom)))
        // Shoulder lines: continuous, faint, out at the road's edge.
        for side in [-1.35, 1.35] {
            for z in stride(from: road.farthest, to: road.nearest, by: -0.25) {
                let next = max(road.nearest, z - 0.25)
                let alpha = 0.16 * road.light(z: (z + next) / 2)
                guard alpha > 0.004 else { continue }
                var segment = Path()
                segment.move(to: road.point(x: side, z: z))
                segment.addLine(to: road.point(x: side, z: next))
                context.stroke(segment, with: .color(tint.opacity(alpha)),
                               style: StrokeStyle(lineWidth: max(0.6, 1.6 * road.k(z: next)), lineCap: .round))
            }
        }
        // Lane dashes streaming past: a dash and its gap make one road unit.
        let phase = travel.truncatingRemainder(dividingBy: 1)
        var z = road.farthest + 1 - phase
        while z > road.nearest - 0.5 {
            let far = z, near = z - Self.dashLength
            if near < road.farthest, far > road.nearest {
                let alpha = 0.5 * road.light(z: max(road.nearest, (far + near) / 2))
                if alpha > 0.004 {
                    for side in [-1.0, 1.0] {
                        context.fill(road.quad(x: side, width: 0.035, from: max(near, road.nearest * 0.6), to: far),
                                     with: .color(tint.opacity(alpha)))
                    }
                }
            }
            z -= 1
        }
    }

    /// A dash's share of a road unit.
    static let dashLength = 0.42

    // MARK: Stars

    /// Streaks of light flying past in a wide tube round the road, clear of
    /// the words' cone in the middle, each from a steady place of its own.
    static func drawStars(_ context: inout GraphicsContext, road: RoadProjection, travel: Double, tint: Color) {
        let span = road.farthest - road.nearest * 0.5
        for index in 0..<Self.starCount {
            let a = Self.hash(index, 1), b = Self.hash(index, 2), c = Self.hash(index, 3)
            // Round the road, but not across the middle where the words travel.
            let angle = a * 2 * .pi
            let radius = 1.25 + 2.6 * b
            let x = cos(angle) * radius
            // Squashed a little, so more of them stream along the sides.
            let y = 1 - sin(angle) * radius * 0.62
            let offset = (c * span + travel * Self.starPace).truncatingRemainder(dividingBy: span)
            let far = road.farthest - offset
            let near = far - Self.starLength * (0.6 + 0.8 * Self.hash(index, 4))
            guard near > road.nearest * 0.35 else { continue }
            let alpha = 0.7 * road.light(z: far) * (0.5 + 0.5 * Self.hash(index, 5))
            guard alpha > 0.004 else { continue }
            let from = road.point(x: x, y: y, z: far)
            let to = road.point(x: x, y: y, z: near)
            var streak = Path()
            streak.move(to: from)
            streak.addLine(to: to)
            let width = max(0.6, 2.4 * road.k(z: near))
            context.stroke(streak, with: .linearGradient(Gradient(colors: [tint.opacity(0), tint.opacity(alpha)]),
                                                         startPoint: from, endPoint: to),
                           style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    static let starCount = 240
    /// Star streaks fly past faster than the road: they are nearer the eye.
    static let starPace = 1.6
    static let starLength = 0.9

    /// A steady random number, 0..<1, for streak `index`.
    static func hash(_ index: Int, _ salt: Int) -> Double {
        var value = UInt64(truncatingIfNeeded: index &* 2654435761 &+ salt &* 40503 &+ 977)
        value ^= value >> 33
        value = value &* 0xff51afd7ed558ccd
        value ^= value >> 33
        value = value &* 0xc4ceb9fe1a85ec53
        value ^= value >> 33
        return Double(value % 10_000) / 10_000
    }
}

/// The road's projection by distance: `z` is 1 at the front line (where a
/// word lands) and grows into the distance; `x` is across the road (±1 its
/// edges at the front), `y` up from the road (1 on it, 0 at the horizon's
/// height). The same projection as a word's `slot` (`RoadGeometry`):
/// z = depthRatio^slot.
struct RoadProjection {
    let frame: RoadGeometry.Frame
    /// The lowest y drawn (the screen's foot), in the stage.
    let bottom: CGFloat

    var vanishingPoint: CGPoint { frame.vanishingPoint }
    /// Nearest drawn: where the road meets `bottom`.
    var nearest: Double { Double((frame.front - frame.horizon) / max(1, bottom - frame.horizon)) }
    var farthest: Double { 26 }

    func k(z: Double) -> CGFloat { CGFloat(1 / max(0.05, z)) }

    func point(x: Double, y: Double = 1, z: Double) -> CGPoint {
        let k = k(z: z)
        return CGPoint(x: frame.centre + CGFloat(x) * frame.halfRoad * k + frame.bend * (1 - k),
                       y: frame.horizon + (frame.front - frame.horizon) * k * CGFloat(y))
    }

    /// A flat strip on the road at `x`, `width` wide, from `near` to `far`.
    func quad(x: Double, width: Double, from near: Double, to far: Double) -> Path {
        var path = Path()
        path.move(to: point(x: x - width / 2, z: far))
        path.addLine(to: point(x: x + width / 2, z: far))
        path.addLine(to: point(x: x + width / 2, z: near))
        path.addLine(to: point(x: x - width / 2, z: near))
        path.closeSubpath()
        return path
    }

    /// How brightly the road is lit at `z`: fading into the distance and out
    /// at the screen's foot.
    func light(z: Double) -> Double {
        let k = Double(self.k(z: z))
        let distance = Easing.smoothstep((k - 0.04) / 0.3)
        let foot = 1 - Easing.smoothstep((k - 1.15) / max(0.05, 1 / nearest - 1.15))
        return distance * foot
    }
}
