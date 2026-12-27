import SwiftUI

/// Where a line is in the seam between two layouts of a mix (`MixSeam`):
/// how far it has come on, and how far it has gone.
struct MixSeamPose: Equatable {
    var comes: MixSeam = .cut, goes: MixSeam = .cut
    /// Seconds since either set out; nil: not yet, or never.
    var since: Double?, until: Double?
    /// Every other seam goes the other way.
    var turned = false

    static let none = MixSeamPose()

    struct Shape: Equatable {
        /// In shares of the stage's width and height.
        var x = 0.0, y = 0.0
        var scale = 1.0, opacity = 1.0
        /// Degrees: in the plane, and about an upright axis on one side.
        var tilt = 0.0, turn = 0.0, hinge = 0.5
    }

    /// How far a whip carries it, across and down in shares of the stage, while the shutter is open: what is smeared.
    /// Nothing in any other seam, and nothing once it stands.
    var smear: (x: Double, y: Double) {
        guard goes == .whip && until != nil || comes == .whip && since != nil else { return (0, 0) }
        var before = self
        before.since = since.map { max(0, $0 - MixSeam.shutter) }; before.until = until.map { max(0, $0 - MixSeam.shutter) }
        let now = shape, then = before.shape
        return (now.x - then.x, now.y - then.y)
    }

    var shape: Shape {
        var s = Shape()
        let side: Double = turned ? -1 : 1
        if let t = until {
            let p = min(1, max(0, t / goes.span)), away = p * p * (3 - 2 * p), quick = p * p
            switch goes {
            case .cut: break
            case .sheet: s.opacity = 1 - Easing.smoothstep(p / 0.7)
            case .push: s.x = -1.15 * side * away
            case .drop: s.y = 1.15 * quick; s.tilt = 5 * side * quick
            case .lift: s.y = -0.22 * away; s.opacity = 1 - p
            case .through: s.scale = 1 + 1.9 * quick; s.opacity = 1 - Easing.smoothstep((p - 0.25) / 0.65)
            case .turn: s.turn = -88 * side * away; s.hinge = turned ? 1 : 0; s.x = -0.5 * side * away; s.opacity = 1 - Easing.smoothstep((p - 0.7) / 0.3)
            case .slam: s.scale = 1 - 0.30 * away; s.opacity = 1 - Easing.smoothstep(p / 0.8)
            case .step: s.x = -0.03 * side * away; s.opacity = 1 - Easing.smoothstep(p)
            case .whip: s.x = -1.3 * side * p * p * (0.35 + 0.65 * p); s.tilt = -2.2 * side * p * p
            }
        }
        if let t = since {
            // A spring's way home: there within a third of a second, still within a half.
            let rest = 1 - StageCurve.settle(t, 2 * .pi * 2.1, damping: comes == .slam ? 0.62 : 0.86)
            switch comes {
            case .cut, .sheet: break
            case .push: s.x += 0.55 * side * rest
            case .drop: s.y -= 0.40 * rest
            case .lift: s.y += 0.14 * rest
            case .through: s.scale *= max(0.05, 1 - 0.34 * rest)
            case .turn: s.turn += 70 * side * rest; s.hinge = turned ? 0 : 1; s.x += 0.32 * side * rest
            case .slam: s.scale *= 1 + 0.42 * rest
            case .step: s.x += 0.035 * side * (1 - StageCurve.spring(t, 2 * .pi * 3.4))
            case .whip:
                // Out of the side the old one did not go to: fast, and stopped at once.
                let left = 1 - StageCurve.spring(t, 2 * .pi * 3.4)
                s.x += 1.05 * side * left; s.tilt += 2.2 * side * left
            }
        }
        return s
    }
}

extension MixSeam {
    /// How long a line takes to go.
    var span: Double {
        switch self {
        case .cut: return 0.01
        case .push, .turn: return 0.46
        case .drop: return 0.44
        case .lift: return 0.40
        case .through: return 0.42
        case .slam: return 0.30
        case .whip: return 0.24
        case .step: return 0.16
        case .sheet: return 0.30
        }
    }
    /// How far ahead of the new line's first word the old one sets out at the latest: it is gone just as that is sung.
    var lead: Double { self == .sheet ? 0.56 : span - 0.02 }
    /// How much sooner it goes where it has been sung by then: the change is over before the voice is back.
    static let sooner = 0.13
    /// When it sets out, `sung` being when all of it has been. (Under a sheet it goes sooner than that already.)
    func sets(_ onset: Double, sung: Double) -> Double { max(onset - max(span + Self.sooner, lead), min(sung, onset - lead)) }
    /// And how far ahead the new one sets out, its first word in its place already (`PosterWaits`): before the old one has
    /// gone, so that there is never nothing. `soon`: the old one goes as much sooner as it can.
    /// (In a quiet step the two lie over each other: for as short as can be.)
    func arrives(_ soon: Bool) -> Double {
        switch self {
        case .whip: return soon ? 0.22 : 0.17
        case .step: return soon ? 0.20 : 0.15
        // (Once its paper is all but laid.)
        case .sheet: return 0.12
        default: return soon ? 0.30 : 0.22
        }
    }
    /// How long the shutter is open: what goes by meanwhile is smeared.
    static let shutter = 1.0 / 48
}

/// Moves a line through a seam. There for every line of a song in a mix,
/// so that none is taken for another view as its seam begins.
struct MixSeamEffect: ViewModifier {
    let pose: MixSeamPose
    let stage: CGSize

    func body(content: Content) -> some View {
        let s = pose.shape, smear = pose.smear, motion = CGSize(width: smear.x * stage.width, height: smear.y * stage.height), moves = hypot(motion.width, motion.height) > 1.5
        content
            // (There all the time, and off but for the few frames of a whip: put on and taken off, it would be another view.)
            .layerEffect(ShaderLibrary.wlWhip(.float2(motion)), maxSampleOffset: moves ? CGSize(width: abs(motion.width), height: abs(motion.height)) : .zero, isEnabled: moves)
            .rotationEffect(.degrees(s.tilt))
            .rotation3DEffect(.degrees(s.turn), axis: (0, 1, 0), anchor: UnitPoint(x: s.hinge, y: 0.5), perspective: 0.5)
            .scaleEffect(s.scale)
            .offset(x: s.x * stage.width, y: s.y * stage.height)
            .opacity(s.opacity)
    }
}
