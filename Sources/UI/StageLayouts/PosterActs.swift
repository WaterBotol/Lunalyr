import SwiftUI

// Action words on the layouts of moving type. The letters move exactly as
// they do everywhere else (`LivelyLetters`); here it is their outlines that
// are moved, on the canvas the layout is drawn on. Each layout plays only the
// actions that suit it (the owner, 26 Dec 2026: "if it doesnt fit dont put
// the action word in for that layout"): in a block of type set close, what
// leaves its place runs into its neighbours.

/// An action word's motion on the line being drawn.
struct PosterAct: Equatable {
    var action: WordAction
    var start: Double, hold: Double
    /// Its strength, and the same before the line began to leave.
    var amount: Double, steady: Double
    var seed: Int
    var rightToLeft: Bool
}

extension LyricComposition {
    /// In its place, more or less: no letter goes into the row above or below.
    static let closeActs: Set<WordAction> = [.shake, .ring, .flip, .spin, .tick, .breathe, .closer, .wake, .heavy, .sleep]

    /// The actions this layout plays; all that move letters but those here are sung like any other word.
    var posterActs: Set<WordAction> {
        switch self {
        case .swell: return Self.closeActs
        // (Letters as tall as the screen and a few stripes wide.)
        case .squeeze: return [.shake, .ring, .spin, .heavy]
        // (Of these, those that the layout a line is in plays: `WeldedLayout.draw`.)
        case .elbowRoom, .freshPaint, .everyLine: return Self.closeActs
        case .heavy: return Self.closeActs.union([.pluck])
        case .dive: return Self.closeActs.union([.wave, .pluck, .float, .swing, .flutter, .stop])
        // (Closed on the edge its bands meet at: sideways and up, both halves go together.)
        case .shear: return Self.closeActs.union([.pulse, .volume, .hop, .wave, .pluck, .float, .dip, .swing, .flutter, .teeter])
        // (Its rows are faint, and an em apart.)
        case .slant: return Self.closeActs.union([.pulse, .volume, .hop, .wave, .pluck, .float, .dip, .swing, .flutter, .teeter, .stop])
        // (On its pages of close rows, only what stays in its place: `TypesetLayout.plays`.)
        case .typeset, .dynamic: return Self.closeActs.union([.pulse, .volume, .hop, .wave, .pluck, .float, .dip, .swing, .flutter, .teeter, .stop])
        // (Rise's words are solid blocks, whose sides are worked out for letters that stand still.)
        default: return []
        }
    }
}

extension StageLyricView {
    /// The words of `runs` that are moving now, by their place on the line.
    /// Empty on nearly every frame.
    func posterActs(_ runs: [StageRun], exit: Double) -> [Int: PosterAct] {
        guard !reduceMotion, !accents.isEmpty else { return [:] }
        var acts: [Int: PosterAct] = [:]
        for (index, run) in runs.enumerated() where time > run.start {
            guard let accent = accent(run), let action = accent.action, composition.posterActs.contains(action) else { continue }
            let hold = max(0.05, run.end - run.start)
            guard time < run.start + LivelyAction.length(action, hold: hold) else { continue }
            let steady = settings.actionWordStrength.amount * accent.share * (accent.gentle ? LivelyAction.gentleShare : 1)
            acts[index] = PosterAct(action: action, start: run.start, hold: hold, amount: steady * WordActionEffect.settling(at: time, lineExit: exit), steady: steady,
                                    seed: WordActionEffect.seed(run.start), rightToLeft: accent.rightToLeft)
        }
        return acts
    }
}

extension PosterPen {
    /// A word as its action has it: the letters that are all there in one
    /// path, and those that are fading or shaking on their own.
    struct Acted {
        var path = Path()
        var loose: [(path: Path, opacity: Double)] = []
    }

    /// `type` with each letter where the word's action puts it, or nil for a
    /// word that is not moving. `em` and `foot`: the size of the type and its
    /// baseline in its own measure (1 and 0 for type in ems).
    func acted(_ type: PosterType, _ word: PosterLine.Word, em: Double = 1, foot: Double = 0, _ map: (PosterPoint) -> PosterPoint) -> Acted? {
        guard let act = acts[word.id], !still, !tiles, em > 0 else { return nil }
        typealias L = LivelyAction
        let duration = L.duration(act.action, hold: act.hold), t = (time - act.start) * L.pace(act.action, hold: act.hold)
        guard t > 0, t < duration else { return nil }
        // Each letter's own ink, from side to side.
        var sides: [(letter: Int, low: Double, high: Double)] = []
        for (index, letter) in type.letters.enumerated() where letter.picture == nil {
            var low = Double.infinity, high = -Double.infinity
            for contour in letter.outline { for point in contour { low = min(low, point.x); high = max(high, point.x) } }
            if low < high { sides.append((index, low + letter.x, high + letter.x)) }
        }
        guard let left = sides.map(\.low).min(), let right = sides.map(\.high).max(), right > left else { return nil }
        let middle = (left + right) / 2, order = sides.indices.sorted { act.rightToLeft ? sides[$0].low > sides[$1].low : sides[$0].low < sides[$1].low }
        var places = [LetterPlace](repeating: LetterPlace(x: 0, width: 1, along: 0, index: 0), count: sides.count)
        for (rank, k) in order.enumerated() {
            let centre = (sides[k].low + sides[k].high) / 2
            places[k] = LetterPlace(x: (centre - middle) / em, width: (sides[k].high - sides[k].low) / em, along: (centre - left) / (right - left), index: rank)
        }
        let read = order.map { places[$0] }
        let strength = L.intensity(amount: act.amount, hold: act.hold), steady = L.intensity(amount: act.steady, hold: act.hold)
        let poses = LivelyLetters.poses(act.action, t: t, duration: duration, intensity: strength, hold: act.hold, steady: steady,
                                        letters: read, seed: act.seed, rightToLeft: act.rightToLeft)
        let whole = LivelyPose.make(act.action, t: t, duration: duration, intensity: strength, hold: act.hold, steady: steady, rightToLeft: act.rightToLeft, lettersMove: true)
        let anchor = PosterPoint(middle, foot - (1 - whole.anchorY) * type.cap * em)
        func all(_ p: PosterPoint) -> PosterPoint { PosterPoint(anchor.x + (p.x - anchor.x) * whole.sx, anchor.y + (p.y - anchor.y) * whole.sy) }
        var out = Acted()
        for (rank, k) in order.enumerated() where poses.indices.contains(rank) {
            let pose = poses[rank], letter = type.letters[sides[k].letter]
            guard pose.opacity > 0.004 else { continue }
            // Sized and moved in the word's own measure, turned on the
            // screen: turned in a word drawn wide or tall, it would lean.
            let pivot = PosterPoint((sides[k].low + sides[k].high) / 2, foot - (pose.middle ? 0.33 * em : 0)), move = PosterPoint(pose.dx, pose.dy) * em
            let sx = abs(pose.sx) < 0.004 ? 0.004 : pose.sx, sy = abs(pose.sy) < 0.004 ? 0.004 : pose.sy
            let stands = map(all(pivot + move)), angle = pose.turn * .pi / 180, c = cos(angle), s = sin(angle)
            var path = Path()
            for contour in letter.outline {
                path.addLines(contour.map { point in
                    let from = PosterPoint(point.x + letter.x, point.y) - pivot
                    let to = map(all(pivot + PosterPoint(from.x * sx, from.y * sy) + move)) - stands
                    return CGPoint(x: stands.x + to.x * c - to.y * s, y: stands.y + to.x * s + to.y * c)
                })
                path.closeSubpath()
            }
            guard pose.blurX + pose.blurY > 0.002 else {
                if pose.opacity > 0.99 { out.path.addPath(path) } else { out.loose.append((path, pose.opacity)) }
                continue
            }
            // As the eye has it while it shakes (`LivelyGlyphRenderer`).
            let across = map(pivot + PosterPoint(em, 0)) - map(pivot), down = map(pivot + PosterPoint(0, em)) - map(pivot)
            for (at, much) in [(-1.0, 0.30), (-0.55, 0.26), (0.55, 0.30), (1.0, 0.36), (0.0, 0.62)] {
                let by = across * (at * pose.blurX) + down * (at * pose.blurY)
                out.loose.append((path.offsetBy(dx: by.x, dy: by.y), pose.opacity * much))
            }
        }
        return out
    }
}
