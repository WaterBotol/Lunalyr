import XCTest
@testable import VersoCustom

/// A translation wider than its line does not widen what is fitted to the
/// stage, so the sung words keep their size.
final class LineAndTranslationsTests: XCTestCase {
    func testTheStackIsAsWideAsTheLineNotItsTranslation() {
        let size = LineAndTranslations.size(of: [CGSize(width: 400, height: 80), CGSize(width: 900, height: 40)],
                                            spills: [false, true], spacing: 10)
        XCTAssertEqual(size.width, 400)
        XCTAssertEqual(size.height, 130, "still tall enough for both")
    }

    func testAWideLineKeepsItsOwnWidth() {
        let size = LineAndTranslations.size(of: [CGSize(width: 40, height: 20), CGSize(width: 1000, height: 80),
                                                 CGSize(width: 600, height: 20)],
                                            spills: [true, false, true], spacing: 0)
        XCTAssertEqual(size.width, 1000)
        XCTAssertEqual(size.height, 120)
    }

    func testOnlyTranslationsStillHaveAWidth() {
        XCTAssertEqual(LineAndTranslations.size(of: [CGSize(width: 300, height: 20)], spills: [true], spacing: 4).width, 300)
        XCTAssertEqual(LineAndTranslations.size(of: [], spills: [], spacing: 4), .zero)
    }
}

/// Translations lean, readings and CJK translations do not.
final class TranslationSlantTests: XCTestCase {
    func testLatinCyrillicAndGreekTranslationsLean() {
        XCTAssertTrue(TranslationSlant.leans("The moon is beautiful"))
        XCTAssertTrue(TranslationSlant.leans("Луна прекрасна"))
        XCTAssertTrue(TranslationSlant.leans("Το φεγγάρι"))
    }

    func testChineseJapaneseAndKoreanStayUpright() {
        XCTAssertFalse(TranslationSlant.leans("月色真美"))
        XCTAssertFalse(TranslationSlant.leans("月が綺麗ですね"))
        XCTAssertFalse(TranslationSlant.leans("달이 예쁘네요"))
        XCTAssertFalse(TranslationSlant.leans(""), "a reading passes no text and stays upright")
    }
}

/// Echo's repeats step back on the side a translation sits at.
final class EchoUnderTranslationTests: XCTestCase {
    func testRepeatsOnTheTranslationsSideAreQuieted() {
        XCTAssertEqual(EchoBackdrop.strength(flipped: true, translationEdge: .bottom), EchoBackdrop.quietUnderTranslation)
        XCTAssertEqual(EchoBackdrop.strength(flipped: false, translationEdge: .bottom), 1)
        XCTAssertEqual(EchoBackdrop.strength(flipped: false, translationEdge: .top), EchoBackdrop.quietUnderTranslation)
        XCTAssertEqual(EchoBackdrop.strength(flipped: true, translationEdge: .top), 1)
        XCTAssertEqual(EchoBackdrop.strength(flipped: true, translationEdge: nil), 1)
    }

    /// A translation fitted with its line is set before the fit's user
    /// scale, so on screen it is the share of the base size every layout
    /// uses: Scattered, Constellation and Echo counted the scale twice.
    func testAFittedTranslationIsOneSizeOnScreen() {
        let base: CGFloat = 69.5, scale: CGFloat = 1.5
        let onScreen = base * LyricLayer.translationShare * scale
        let fitted = LyricLayer.fittedTranslation(size: onScreen, width: 1000, fitScale: scale)
        XCTAssertEqual(fitted.size * scale, onScreen, accuracy: 1e-9)
        XCTAssertEqual(fitted.width * scale, 1000, accuracy: 1e-9, "no wider on screen than elsewhere")
        // Stage and rolling layouts are drawn as they are.
        XCTAssertEqual(LyricLayer.fittedTranslation(size: onScreen, width: 1000, fitScale: 1).size, onScreen)
    }

    /// Echo quiets its repeats on the side of a translation next to the
    /// line as well as at the screen's edge.
    func testEchoQuietsTheSideATranslationSitsOn() {
        XCTAssertEqual(LyricLayer.echoQuietSide(rolls: false, place: .below, has: true), .bottom)
        XCTAssertEqual(LyricLayer.echoQuietSide(rolls: false, place: .bottom, has: true), .bottom)
        XCTAssertEqual(LyricLayer.echoQuietSide(rolls: false, place: .above, has: true), .top)
        XCTAssertEqual(LyricLayer.echoQuietSide(rolls: false, place: .top, has: true), .top)
        XCTAssertNil(LyricLayer.echoQuietSide(rolls: false, place: .below, has: false))
        XCTAssertNil(LyricLayer.echoQuietSide(rolls: true, place: .below, has: true))
    }

    /// Echo's repeats stay on screen once the line is fitted (scaled by up
    /// to the user scale), and above a kept title card.
    func testEchosRepeatsStayOnScreenAfterTheFit() {
        let stage = CGSize(width: 1210, height: 707)
        let fit = EchoStageFit(fit: LyricLineStack.Fit(available: stage, userScale: 1.5, neutral: 0.75))
        // A long line's repeat, much wider than the stage, beside a short
        // line, which the fit scales up by the whole user scale.
        let line = CGSize(width: 400, height: 120)
        XCTAssertEqual(fit.scale(for: line), 1.5, accuracy: 1e-9)
        let room = EchoBackdrop.room(stage: stage, line: line, fit: fit, drift: 5)
        let ink = CGSize(width: 2400, height: 40)
        let shift = CGPoint(x: 21, y: -60)
        let scale = EchoBackdrop.fit(ink: ink, shift: shift, room: room)
        let reach: CGFloat = ink.width * scale / 2 + abs(shift.x) + 5
        let screenHalfWidth: CGFloat = reach * 1.5
        XCTAssertLessThanOrEqual(screenHalfWidth, stage.width * 0.45 + 1e-6, "inside the title-safe area once fitted")
        // A repeat may always be as wide as its line, which the fit keeps on screen.
        let wide = EchoBackdrop.room(stage: stage, line: CGSize(width: 1100, height: 120), fit: EchoStageFit(), drift: 0)
        XCTAssertEqual(wide.halfWidth, 550)
        // Below the line, it keeps above a kept title card.
        let card = EchoBackdrop.room(stage: stage, line: line, fit: EchoStageFit(foot: 200), drift: 0)
        XCTAssertEqual(card.below, stage.height / 2 - 200, accuracy: 1e-9)
        XCTAssertEqual(EchoBackdrop.fit(ink: CGSize(width: 100, height: 40), shift: CGPoint(x: 0, y: card.below + 10),
                                        room: card), 0, "a repeat that would sit on the card is not drawn")
        // Unfitted, no card: the title-safe area as before.
        let plain = EchoBackdrop.room(stage: stage, line: .zero, fit: EchoStageFit(), drift: 0)
        XCTAssertEqual(plain.halfWidth, stage.width * 0.45, accuracy: 1e-9)
        XCTAssertEqual(plain.below, stage.height * 0.45, accuracy: 1e-9)
    }
}
