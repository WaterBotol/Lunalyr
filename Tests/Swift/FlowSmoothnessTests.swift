import SwiftUI
import XCTest
@testable import VersoCustom

/// Dead stops and steps in the flow and rolling layouts, from the 27 Nov
/// 2026 smoothness audit (findings 4, 5, 7, 9 and 15).
final class FlowSmoothnessTests: XCTestCase {
    typealias Word = LyricsFetcher.Word

    static func even(_ text: String, step: Double, from start: Double = 1) -> [Word] {
        text.split(separator: " ").enumerated().map { pair -> Word in
            let begin: Double = start + Double(pair.offset) * step
            return Word(text: String(pair.element), start: begin, end: begin + step * 0.88)
        }
    }

    // MARK: Finding 4: the swell's cap has a soft knee

    func testTheSwellComesUpToItsCapWithoutStopping() {
        for cap in [CGFloat(1.06), 1.09, 1.12] {
            let room: CGFloat = cap - 1
            let joins: CGFloat = 1 + SwellCap.knee * room
            // Unchanged below the knee: short words keep their swell.
            for scale in [CGFloat(0.9), 1, 1 + 0.25 * room, joins] {
                XCTAssertEqual(SwellCap.apply(scale, cap: cap), scale, accuracy: 1e-9)
            }
            var previous: CGFloat = SwellCap.apply(joins, cap: cap)
            var previousSpeed: CGFloat = 1
            let step: CGFloat = 0.0005
            var scale: CGFloat = joins + step
            while scale < 1.6 {
                let value: CGFloat = SwellCap.apply(scale, cap: cap)
                let speed: CGFloat = (value - previous) / step
                XCTAssertLessThan(value, cap, "never past the cap")
                XCTAssertGreaterThan(value, previous, "still rising, more and more slowly")
                XCTAssertLessThanOrEqual(speed, previousSpeed + 1e-6)
                XCTAssertLessThan(previousSpeed - speed, 0.02, "no corner at \(scale) under cap \(cap)")
                previous = value; previousSpeed = speed
                scale += step
            }
            XCTAssertGreaterThan(previous, cap - 0.01 * room, "a strong swell still reaches its cap")
        }
    }

    // MARK: Finding 5: the calm layouts land without clipping a spring

    @MainActor
    func testScatteredWordsLandWithoutPassingTheirRest() throws {
        let settings = Settings.shared
        let savedReveal = settings.wordRevealByStyle
        defer { settings.wordRevealByStyle = savedReveal }
        let words = Self.even("we run it back and turn it up til the lights go", step: 0.15)
        var echoPassed = false
        for composition in [LyricComposition.scattered, .constellation, .echo] {
            settings.wordRevealByStyle[composition.rawValue] = true
            let key = ScatteredTypography.Key(words: words, baseSize: 46, style: .forLine(3), mood: .neutral,
                composition: composition, spread: settings.constellationSpread,
                fontIdentity: LyricFontIdentity(settings: settings), lineEnd: nil, glue: [])
            let layout = ScatteredTypography.layout(key, settings: settings)
            for token in layout.words {
                var previous = 0.0
                var age = 0.0
                while age < 1.2 {
                    let time: Double = token.source.start + age
                    let energy: Double = OrganicMotion.vocalIntensity(words, at: time)
                    let state = ScatteredWordFrame.state(token, nextIndex: words.firstIndex { $0.start > time },
                        time: time, composition: composition, energy: energy, settings: settings)
                    let arrival: Double = state.frame.presentation.arrival
                    if composition == .echo {
                        if arrival > 1.001 { echoPassed = true }
                    } else {
                        XCTAssertLessThanOrEqual(arrival, 1 + 1e-9, "\(composition) \(token.source.text) at \(age)")
                        XCTAssertGreaterThanOrEqual(arrival, previous - 1e-12, "one way only")
                    }
                    previous = arrival
                    age += 1.0 / 240
                }
                if composition != .echo { XCTAssertEqual(previous, 1, accuracy: 0.002, "\(token.source.text) lands") }
            }
        }
        XCTAssertTrue(echoPassed, "Echo keeps its small overshoot")
    }

    // MARK: Finding 9: the preview finishes its ramp by the word's onset

    @MainActor
    func testThePreviewNeverStepsUpAtAQuickOnset() {
        let settings = Settings.shared
        let savedPreview = settings.nextWordPreviewByStyle, savedReveal = settings.wordRevealByStyle
        let savedLead = settings.nextWordPreviewLead
        defer {
            settings.nextWordPreviewByStyle = savedPreview; settings.wordRevealByStyle = savedReveal
            settings.nextWordPreviewLead = savedLead
        }
        settings.nextWordPreviewLead = 0.45
        settings.wordRevealByStyle[LyricComposition.scattered.rawValue] = true
        settings.nextWordPreviewByStyle[LyricComposition.scattered.rawValue] = true
        for gap in [0.05, 0.08, 0.12, 0.15, 0.3] {
            let words = Self.even("alpha wordb wordc wordd", step: gap)
            let k = 2
            func opacity(_ time: Double) -> Double {
                WordPresentation.make(word: words[k], index: k, nextIndex: words.firstIndex { $0.start > time },
                                      time: time, composition: .scattered, eligibleSince: words[k - 1].start,
                                      settings: settings).opacity
            }
            let onset: Double = words[k].start
            let before = opacity(onset - 0.0005), at = opacity(onset)
            XCTAssertEqual(at, 0.25, accuracy: 0.01, "the word's own reveal starts at a quarter")
            XCTAssertLessThan(abs(at - before), 0.01, "no step at the onset, words \(gap) s apart")
        }
        XCTAssertEqual(WordPresentation.previewRamp(start: 5, eligibleSince: 4), WallpaperMotion.previewRamp)
        XCTAssertEqual(WordPresentation.previewRamp(start: 5, eligibleSince: 4.92), 0.08, accuracy: 1e-9)
        XCTAssertEqual(WordPresentation.previewRamp(start: 5, eligibleSince: -.infinity), WallpaperMotion.previewRamp)
    }

    // MARK: Finding 7: a rolling word's room follows its steady reveal

    @MainActor
    func testRollingRoomOnlyEverShrinksAsAWordLands() {
        let words = Self.even("we run it back and turn it up til the lights go", step: 0.15)
        for composition in [LyricComposition.spoken, .cascade, .cutout] {
            let prepared = SpokenTypography.prepare(.init(words: words, baseSize: 48, mood: .neutral,
                composition: composition, fontIdentity: LyricFontIdentity(settings: .shared)), settings: .shared)
            for style in [WordArrival.lift, .glide, .orbit, .pop, .fade] {
                for token in prepared.prefix(6) {
                    var previousHeight = CGFloat.infinity, previousTurn = Double.infinity
                    var previousScale = CGFloat.infinity
                    var age = -0.1
                    while age < 0.8 {
                        let time: Double = token.source.start + age
                        let rank: Double = SpokenTypographyView.cursor(prepared, time: time, intensity: 1,
                            reduceMotion: false, composition: composition) - 1 - Double(token.index)
                        let state = RollingTokenState.make(token, next: words.firstIndex { $0.start > time }, rank: rank,
                            time: time, composition: composition, baseSize: 48, stageWidth: 1200, intensity: 1,
                            reduceMotion: false, arrival: style,
                            eligibleSince: token.index > 0 ? prepared[token.index - 1].source.start : -.infinity)
                        let height: CGFloat = abs(state.slot.entrance.height)
                        let turn: Double = abs(state.slot.turn)
                        let scale: CGFloat = max(1, state.slot.entranceScale)
                        let context = "\(composition) \(style) \(token.source.text) at \(age)"
                        XCTAssertLessThanOrEqual(height, previousHeight + 1e-9, context)
                        XCTAssertLessThanOrEqual(turn, previousTurn + 1e-9, context)
                        XCTAssertLessThanOrEqual(scale, previousScale + 1e-9, context)
                        previousHeight = height; previousTurn = turn; previousScale = scale
                        age += 1.0 / 480
                    }
                }
            }
        }
    }

    // MARK: Finding 15: Cutout's label leaves on one curve

    func testCutoutLabelLeavesWithoutAStutter() {
        let handover = 3.0
        // The rank steps back with the stage's lively roll as the next word
        // starts; the label's leave must not change speed in one frame.
        let rise: Double = 0.2
        let spring = VCSpring(omega: 3.36 / rise, zeta: 0.55)
        func leaving(_ time: Double) -> Double {
            let rank: Double = vc_spring_step(time - handover, spring)
            return RollingUnit.labelLeaving(rank: rank, time: time, handover: handover)
        }
        let h = 1.0 / 7680
        var time = handover - 0.05
        var worst = 0.0
        while time < handover + 0.6 {
            let before: Double = (leaving(time) - leaving(time - h)) / h
            let after: Double = (leaving(time + h) - leaving(time)) / h
            worst = max(worst, abs(after - before))
            time += h
        }
        XCTAssertLessThan(worst, 0.5, "the leave's speed changes smoothly")
        XCTAssertEqual(leaving(handover + 1), 1, accuracy: 1e-6, "and finishes")
    }

    // MARK: Cutout's label is never drawn exactly edge on

    func testLabelFlipIsNeverSingular() {
        let size = CGSize(width: 180, height: 64)
        for degrees in [-95.4, -90, -89.9, 89.9, 90, 95.4] {
            let m = LabelFlip(degrees: degrees).effectValue(size: size)
            let det1: CGFloat = m.m22 * m.m33 - m.m23 * m.m32
            let det2: CGFloat = m.m21 * m.m33 - m.m23 * m.m31
            let det3: CGFloat = m.m21 * m.m32 - m.m22 * m.m31
            let det: CGFloat = m.m11 * det1 - m.m12 * det2 + m.m13 * det3
            XCTAssertGreaterThan(abs(det), 1e-4, "\(degrees) degrees")
        }
    }
}
