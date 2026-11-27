import SwiftUI
import XCTest
@testable import VersoCustom

/// Action words: the 27 Nov 2026 audit fixes (smoothness, Hide, phrases in
/// other languages, right-to-left Rush, Reduce Motion cues, Dark).
@MainActor
final class ActionWordSmoothnessTests: XCTestCase {
    typealias L = LivelyAction

    // MARK: Spin

    /// The line leaving mid-spin no longer changes the number of turns, so
    /// the turn never snaps (it jumped 64-299° in one frame).
    func testSpinKeepsItsTurnsAsTheLineLeaves() {
        for hold in [0.9, 1.2, 2.5] {
            let D = L.duration(.spin, hold: hold)
            for exit in stride(from: 0.2, through: 1.4, by: 0.2) {
                var previous: Double?
                for k in 0...Int(D * 960) {
                    let t = Double(k) / 960
                    let settling = WordActionEffect.settling(at: t, lineExit: exit)
                    let A = L.intensity(amount: settling, hold: hold)
                    let steady = L.intensity(amount: 1, hold: hold)
                    let pose = LivelyPose.make(.spin, t: t, duration: D, intensity: A, hold: hold, steady: steady)
                    if let previous, t < D - 0.01 {
                        XCTAssertLessThan(abs(pose.turn - previous), 3, "hold \(hold) exit \(exit) t \(t)")
                    }
                    previous = pose.turn
                }
            }
        }
    }

    /// After the turn, the lift no longer bobs with the swing past: it
    /// rises once and comes down once.
    func testSpinLiftRisesOnceAndSettlesOnce() {
        for hold in [0.6, 1.2, 2.5] {
            let D = L.duration(.spin, hold: hold)
            let A = L.intensity(amount: 1, hold: hold)
            var reversals = 0, lastSign = 0
            var previous = LivelyPose.make(.spin, t: 0.4, duration: D, intensity: A, hold: hold).dy
            for k in 1...Int((D - 0.4) * 240) {
                let dy = LivelyPose.make(.spin, t: 0.4 + Double(k) / 240, duration: D, intensity: A, hold: hold).dy
                let d = dy - previous
                if abs(d) > 1e-6 {
                    let sign = d > 0 ? 1 : -1
                    if lastSign != 0, sign != lastSign { reversals += 1 }
                    lastSign = sign
                }
                previous = dy
            }
            XCTAssertLessThanOrEqual(reversals, 1, "hold \(hold)")
        }
    }

    // MARK: Shatter, Dip

    func testShatterGlowRisesFromNothing() {
        let D = L.duration(.shatter, hold: 1.2)
        let A = L.intensity(amount: 1, hold: 1.2)
        XCTAssertLessThan(LivelyPose.make(.shatter, t: 1.0 / 960, duration: D, intensity: A, hold: 1.2).glow, 0.01)
        var last = 0.0
        for k in 1...Int(D * 960) {
            let glow = LivelyPose.make(.shatter, t: Double(k) / 960, duration: D, intensity: A, hold: 1.2).glow
            // It rises over 40 ms (0.155 in one step before).
            XCTAssertLessThan(abs(glow - last), 0.03, "t \(Double(k) / 960)")
            last = glow
        }
    }

    /// Dip's squash and stretch changes speed smoothly as the word crosses
    /// the line (its speed jumped 1.2 a second at 0.32 s and 0.83 s), and
    /// the stretch coming back up peaks about where it did.
    func testDipStretchHasNoKink() {
        let D = L.duration(.dip, hold: 1.2)
        let A = L.intensity(amount: 1, hold: 1.2)
        func sy(_ t: Double) -> Double { LivelyPose.make(.dip, t: t, duration: D, intensity: A, hold: 1.2).sy }
        let h = 1.0 / 960
        var peak = 1.0, rise = 0.0
        for k in 2...Int(D * 960) - 2 {
            let t = Double(k) * h
            let ahead: Double = (sy(t + h) - sy(t)) / h
            let behind: Double = (sy(t) - sy(t - h)) / h
            let kink: Double = abs(ahead - behind)
            // The audit's floor for a dead stop in size: 0.5 a second.
            XCTAssertLessThan(kink, 0.5, "t \(t)")
            peak = max(peak, sy(t))
            rise = max(rise, -L.dip(t, A: A, duration: D) / (0.1 * A))
        }
        // Until 27 Nov the stretch was 0.03·A·u, u = the rise over 0.1·A.
        XCTAssertEqual(peak, 1 + 0.03 * A * rise, accuracy: 0.004, "the rebound's stretch")
    }

    // MARK: Symbols

    /// Symbol entrances overshoot by 10 % or less (they wobbled 20-35 %),
    /// apart from Shake's shiver and Heartbeat's thumps.
    func testSymbolEntrancesBarelyOvershoot() {
        for action in [nil] + WordAction.allCases.map(Optional.some) where action != .shake && action != .pulse {
            for k in 1..<Int(SymbolEntrancePose.duration * 240) {
                let e = Double(k) / 240
                let p = SymbolEntrancePose.make(action, elapsed: e)
                let label = "\(String(describing: action)) at \(e)"
                // Growing in: at most 10 % past full size. (Hop and Dip's
                // landing squash is a designed impact; Shrink and Freeze
                // come in from large.)
                if ![.hop, .dip, .shrink, .frost].contains(action) { XCTAssertLessThan(p.sx, 1.105, label) }
                // Falling in from above: lands at most 0.1 em past its place.
                if [.hop, .dip, .bleed, .melt].contains(action) { XCTAssertLessThan(p.dy, 0.1, label) }
                // Coming in from large: at most 8 % below once in.
                if [.shrink, .frost].contains(action), e > 0.3 { XCTAssertGreaterThan(p.sx, 0.92, label) }
            }
        }
    }

    // MARK: Glitch

    /// 20 steps a second: every step holds the same whole number of frames
    /// at 60 Hz and 120 Hz; the bursts keep their times.
    func testGlitchStepsHoldEvenly() {
        XCTAssertEqual(L.glitchSteps, 20)
        XCTAssertEqual((60 / L.glitchSteps).truncatingRemainder(dividingBy: 1), 0)
        let bursts = L.glitchBursts(duration: 1.45)
        XCTAssertEqual(bursts.map(\.first), [4, 10, 16])
        XCTAssertEqual(bursts.map { $0.last + 1 - $0.first }, [4, 3, 2], "four, three and two cuts")
        XCTAssertEqual(Double(bursts[0].first) / L.glitchSteps, 0.2, accuracy: 0.01)
        XCTAssertEqual(L.glitchBursts(duration: 0.9).count, 2)
    }

    // MARK: Hide (N1)

    /// Hide's drop follows the strength with no floor, and as its line
    /// leaves the word comes back up.
    func testHideFollowsStrengthAndTheSettle() {
        let hold = 1.2, D = L.duration(.hide, hold: hold)
        let wild = L.hideDepth(1.0, duration: D, intensity: L.intensity(amount: L.wild, hold: hold))
        let subtle = L.hideDepth(1.0, duration: D, intensity: L.intensity(amount: L.subtle, hold: hold))
        XCTAssertEqual(subtle / wild, L.subtle, accuracy: 0.001)
        XCTAssertEqual(L.hideDepth(1.0, duration: D, intensity: 0), 0)
        let exit = 0.6
        let after = L.hideDepth(exit + 0.4, duration: D,
                                intensity: L.intensity(amount: WordActionEffect.settling(at: exit + 0.4, lineExit: exit), hold: hold))
        XCTAssertEqual(after, 0, accuracy: 0.001, "back up as the line leaves (was 1.05 em down)")
    }

    /// Review 2, #4: as its line left, the hole shrank with the settle
    /// while the word was still down in it, and the mask (everything above
    /// the ground, plus the hole) cut the word's sides off along a straight,
    /// invisible ground line. Whenever any of the word is below the ground,
    /// the hole now spans the whole word; and it is shut once the line has gone.
    func testHidesWordIsNeverCutOutsideItsHole() {
        let size: CGFloat = 40
        for hold in [0.3, 1.2, 2.5] {
            let D = L.duration(.hide, hold: hold)
            for strength in [L.subtle, L.middle, L.wild] {
                for exit in [Double.infinity, 0.2, 0.45, 0.6, 0.8, 1.0, D - 0.9, D - 0.5] {
                    for letters in [1, 4, 12] {
                        // A word `letters` wide (about 0.55 em a letter).
                        let frame = CGRect(x: 0, y: 0, width: size * 0.55 * CGFloat(letters), height: size * 1.2)
                        for step in 0...Int(D * 240) {
                            let t = Double(step) / 240
                            let settling = WordActionEffect.settling(at: t, lineExit: exit)
                            let hide = LivelyActionEffect.hideFrame(elapsed: t, duration: D, hold: hold, steady: strength,
                                                                    settling: settling)
                            // The word's foot (anchored at its bottom) against the ground.
                            let below = CGFloat(hide.depth) * size - LivelyHole.ground * size
                            guard below > 0.5 else { continue }
                            let rim = LivelyHole.rim(frame: frame, open: hide.open, size: size)
                            XCTAssertGreaterThanOrEqual(rim.width, frame.width,
                                "hold \(hold), strength \(strength), exit \(exit), \(letters) letters, t \(t): "
                                + "\(below) pt under the ground, the hole \(rim.width) wide")
                            if rim.width < frame.width { return }
                        }
                        if exit.isFinite {
                            let gone = exit + WordActionEffect.settle
                            if gone < D {
                                let hide = LivelyActionEffect.hideFrame(elapsed: gone, duration: D, hold: hold,
                                    steady: strength, settling: WordActionEffect.settling(at: gone, lineExit: exit))
                                XCTAssertEqual(hide.open, 0, accuracy: 0.0001, "The hole is shut once the line has gone")
                                XCTAssertEqual(hide.depth, 0, accuracy: 0.0001, "and the word is back")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Picker (N2)

    func testCandidatesAreMarkedInThePicker() {
        XCTAssertEqual(WordAction.hide.pickerTitle, "Hide (candidate)")
        for action in WordAction.allCases where !WordAction.candidates.contains(action) {
            XCTAssertEqual(action.pickerTitle, action.title)
        }
    }

    // MARK: Phrases in other languages (N3)

    static func line(_ words: [String]) -> [LyricsFetcher.Word] {
        var line: [LyricsFetcher.Word] = []
        for (index, text) in words.enumerated() {
            let start: Double = 10 + Double(index) * 0.4
            line.append(LyricsFetcher.Word(text: text, start: start, end: start + 0.3))
        }
        return line
    }

    func testPhraseKeysFoldEachWord() {
        XCTAssertEqual(ActionPhrases.key("Déjame  ir"), "dejame ir")
        XCTAssertEqual(ActionPhrases.key("Lass mich los"), "lass mich los")
        XCTAssertEqual(ActionPhrases.key("laisse-moi partir"), "laissemoi partir")
        XCTAssertEqual(ActionPhrases.key("let - go"), "let go", "a word of punctuation alone is left out")
        XCTAssertEqual(WordAccentsSection.actionKey("Déjame ir"), "dejame ir")
        // Chinese, Japanese and Korean: one word, as before.
        XCTAssertNil(ActionPhrases.key("放 手"))
        XCTAssertNil(ActionPhrases.key("심장 소리"))
        XCTAssertNil(ActionPhrases.key("放手"))
        XCTAssertEqual(WordAccentsSection.actionKey("放 手"), "放手")
    }

    func testAPhraseInAnotherLanguageMoves() {
        let list: [String: WordAction] = ["dejame ir": .free]
        let words = Self.line(["Ya", "déjame", "ir,", "amor"])
        let plan = WordAccentPlan.make(words: words, glue: [Bool](repeating: false, count: words.count), symbols: nil, actions: list)
        XCTAssertEqual(plan[words[2].presentationID]?.action, .free, "on the phrase's last word")
        XCTAssertNil(plan[words[1].presentationID]?.action)
        // Not when the words are apart.
        let apart = Self.line(["déjame", "y", "ir"])
        XCTAssertTrue(WordAccentPlan.make(words: apart, glue: [false, false, false], symbols: nil, actions: list).isEmpty)
        // English phrases as before.
        let english = Self.line(["we", "fall", "apart"])
        let plan2 = WordAccentPlan.make(words: english, glue: [false, false, false], symbols: nil,
                                        actions: ["fall apart": .shatter, "fall": .dip])
        XCTAssertEqual(plan2[english[2].presentationID]?.action, .shatter)
    }

    /// Chinese, Japanese and Korean words added without spaces (or with,
    /// folded away) still move where a run contains them.
    func testCJKPhrasesWithoutSpacesStillMove() {
        let key = WordAccentsSection.actionKey("放 手")!
        let list: [String: WordAction] = [key: .free, "심장소리": .pulse]
        let zh = Self.line(["我", "要", "放手吧"])
        let plan = WordAccentPlan.make(words: zh, glue: [false, false, false], symbols: nil, actions: list)
        XCTAssertEqual(plan[zh[2].presentationID]?.action, .free)
        let ko = Self.line(["내", "심장소리가"])
        let plan2 = WordAccentPlan.make(words: ko, glue: [false, false], symbols: nil, actions: list)
        XCTAssertEqual(plan2[ko[1].presentationID]?.action, .pulse)
    }

    // MARK: Rush right to left (N8)

    func testRushDashesInReadingDirection() {
        let D = L.duration(.rush, hold: 1.2), A = L.intensity(amount: 1, hold: 1.2)
        for t in stride(from: 0.05, to: D, by: 0.05) {
            let ltr = LivelyPose.make(.rush, t: t, duration: D, intensity: A, hold: 1.2)
            let rtl = LivelyPose.make(.rush, t: t, duration: D, intensity: A, hold: 1.2, rightToLeft: true)
            XCTAssertEqual(rtl.dx, -ltr.dx, accuracy: 1e-12)
            XCTAssertEqual(rtl.tilt, -ltr.tilt, accuracy: 1e-12)
            XCTAssertEqual(rtl.sx, ltr.sx); XCTAssertEqual(rtl.sy, ltr.sy)
        }
        XCTAssertGreaterThan(LivelyPose.make(.rush, t: 0.5, duration: D, intensity: A, hold: 1.2).dx, 0.2)
        let hebrew = Self.line(["אני", "rush"])
        let plan = WordAccentPlan.make(words: hebrew, glue: [false, false], symbols: nil, actions: ["rush": .rush, "מהר": .rush])
        XCTAssertEqual(plan[hebrew[1].presentationID]?.rightToLeft, false)
        let fast = Self.line(["רץ", "מהר"])
        let plan2 = WordAccentPlan.make(words: fast, glue: [false, false], symbols: nil, actions: ["מהר": .rush])
        XCTAssertEqual(plan2[fast[1].presentationID]?.action, .rush)
        XCTAssertEqual(plan2[fast[1].presentationID]?.rightToLeft, true)
    }

    // MARK: Right to left for the other directed actions (D11)

    /// Dark, Freeze, Sunlight (and Moonlight, its pair) and Free run from a
    /// right-to-left word's right; Free's whole word leans the other way.
    /// Nothing changes for a left-to-right word.
    func testDirectedActionsFollowTheReadingDirection() {
        XCTAssertEqual(WordAction.allCases.filter(\.followsReadingDirection), [.frost, .dark, .sunlight, .moonlight, .free])
        let D = L.duration(.free, hold: 1.2), A = L.intensity(amount: 1, hold: 1.2)
        for t in stride(from: 0.05, to: D, by: 0.05) {
            let ltr = LivelyPose.make(.free, t: t, duration: D, intensity: A, hold: 1.2)
            let rtl = LivelyPose.make(.free, t: t, duration: D, intensity: A, hold: 1.2, rightToLeft: true)
            XCTAssertEqual(rtl.dx, -ltr.dx, accuracy: 1e-12)
            XCTAssertEqual(rtl.tilt, -ltr.tilt, accuracy: 1e-12)
            XCTAssertEqual(rtl.dy, ltr.dy); XCTAssertEqual(rtl.sx, ltr.sx); XCTAssertEqual(rtl.sy, ltr.sy)
            XCTAssertEqual(LivelyPose.make(.free, t: t, duration: D, intensity: A, hold: 1.2, rightToLeft: false).dx, ltr.dx)
        }
        if #available(macOS 15.0, *) {
            func renderer(_ action: WordAction, rtl: Bool) -> LivelyGlyphRenderer {
                LivelyGlyphRenderer(state: LivelyGlyphs(action: action, t: 0.5, duration: 2, intensity: 1, hold: 1.2, size: 40,
                                                        glow: .white, seed: 11, lift: 0, rightToLeft: rtl), particles: true)
            }
            for action in WordAction.allCases {
                XCTAssertFalse(renderer(action, rtl: false).readsBackwards, "\(action) left to right is unchanged")
                XCTAssertEqual(renderer(action, rtl: true).readsBackwards, action.followsReadingDirection)
            }
        }
    }

    // MARK: Reduce Motion cues (N9)

    /// Each of the seven actions of 23 Nov has a cue of its own: it differs
    /// from every other action's in tint, glow, bloom or timing.
    func testReduceMotionCuesDiffer() {
        func signature(_ action: WordAction) -> [Double] {
            let D = L.duration(action, hold: 1.2)
            return [0.1, 0.25, 0.5, 0.75].flatMap { (p: Double) -> [Double] in
                let pose = L.reduceMotionCue(action, elapsed: D * p, duration: D)
                return [pose.warm, pose.cool, pose.red, pose.dim, pose.glow, pose.bloom]
            }
        }
        let seven: [WordAction] = [.sunlight, .moonlight, .rush, .glitch, .sparkle, .free, .stretch]
        for action in seven {
            for other in WordAction.allCases where other != action {
                let distance = zip(signature(action), signature(other)).map { abs($0 - $1) }.max() ?? 0
                XCTAssertGreaterThan(distance, 0.1, "\(action) against \(other)")
            }
        }
    }

    // MARK: Dark

    func testDarkVignetteFadesOverBrightBackdrops() {
        XCTAssertEqual(L.vignetteShare(backdrop: LyricInk().backdrop, darkText: 0), 1, "unchanged over a dark backdrop")
        XCTAssertEqual(L.vignetteShare(backdrop: 0.12, darkText: 0), 1)
        XCTAssertEqual(L.vignetteShare(backdrop: 0.35, darkText: 0), 0)
        XCTAssertEqual(L.vignetteShare(backdrop: 0.08, darkText: 1), 0, "none with dark text")
        var last = 1.0
        for k in 0...100 {
            let share = L.vignetteShare(backdrop: Double(k) / 100, darkText: 0)
            XCTAssertLessThanOrEqual(share, last)
            last = share
        }
    }
}
