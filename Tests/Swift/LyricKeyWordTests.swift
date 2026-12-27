import XCTest
@testable import VersoCustom

/// The word a line is about has a colour of its own (`LyricWordPart`). Every lyric here is invented.
@MainActor
final class LyricKeyWordTests: XCTestCase {
    private func ink(_ mode: LyricColourMode, _ colours: [OKLab]) -> LyricInk {
        var ink = LyricInk(); ink.mode = mode; ink.stopCount = colours.count
        ink.stops = (colours[0], colours[1 % colours.count], colours[2 % colours.count], colours[3 % colours.count]); return ink
    }
    private let cover = [OKLab(l: 0.80, chroma: 0.12, hue: 0.4), OKLab(l: 0.80, chroma: 0.12, hue: 1.6), OKLab(l: 0.80, chroma: 0.12, hue: 2.8), OKLab(l: 0.80, chroma: 0.12, hue: 4.4)]
    private func rgb(_ sample: LyricInkSample) -> SIMD3<Double> {
        let colour = sample.sweeps ? sample.sung : sample.rest, c = colour.resolve(in: .init()); return SIMD3(Double(c.red), Double(c.green), Double(c.blue))
    }
    private func far(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Double { let d = a - b; return (d * d).sum().squareRoot() }

    func testALineIsAboutOneWordThatCarriesSomething() {
        let line = PosterStageTests.line("carry the lantern over the harbour", beat: 0.4)
        XCTAssertNotNil(line.star); XCTAssertEqual(line.part(1), .slight); XCTAssertEqual(line.part(4), .slight)
        XCTAssertTrue(["lantern", "harbour", "carry"].contains(line.words[line.star!].text.lowercased()))
        XCTAssertNil(PosterStageTests.line("oh no", beat: 0.4).star, "too short to be about one of them"); XCTAssertNil(PosterStageTests.line("and it is what it was", beat: 0.4).star, "nothing in it that carries anything")
        var other = line; other.words = Array(line.words.prefix(3)); XCTAssertNil(other.star); XCTAssertEqual(other.part(1), .plain)
    }

    /// Wherever the colours have drifted to, the word it is about is told from the word beside it, and drifts without a leap.
    func testItsColourIsNoneOfTheOthers() {
        for mode in [LyricColourMode.albumDrift, .sungSweep] {
            var ink = ink(mode, cover), last: SIMD3<Double>?
            for step in 0...2000 {
                ink.phase = Double(step) / 2000
                let star = rgb(ink.sample(slot: 0.5, seed: 7, back: 0, odd: false, part: .star))
                for slot in [0.3, 0.5, 0.7] { XCTAssertGreaterThan(far(star, rgb(ink.sample(slot: slot, seed: 7, back: 0, odd: false, part: .other))), 0.15, "\(mode) at \(step), \(slot)") }
                if let last { XCTAssertLessThan(far(star, last), 0.03, "\(mode) at \(step)") }
                last = star
            }
        }
    }

    /// In one colour, in white, and in the user's own there is nothing to add; and small words are quieter, not gone.
    func testNothingIsAddedToWhatWasPicked() {
        let one = ink(.albumDrift, [cover[0]]); XCTAssertEqual(rgb(one.sample(slot: 0.5, back: 0, odd: false, part: .star)), rgb(one.sample(slot: 0.5, back: 0, odd: false)))
        XCTAssertEqual(rgb(LyricInk().sample(slot: 0.5, back: 0, odd: false, part: .star)), rgb(LyricInk().sample(slot: 0.5, back: 0, odd: false)))
        var own = ink(.customGradient, cover); own.asPicked = true
        XCTAssertEqual(rgb(own.sample(slot: 0.2, back: 0, odd: false, part: .slight)), rgb(own.sample(slot: 0.2, back: 0, odd: false)))
        let album = ink(.albumDrift, cover), plain = rgb(album.sample(slot: 0.2, back: 0, odd: false, part: .other)), quiet = rgb(album.sample(slot: 0.2, back: 0, odd: false, part: .slight))
        XCTAssertLessThan(quiet.sum(), plain.sum()); XCTAssertGreaterThan(quiet.max(), 0.45)
    }

    /// A small word stays as quiet as it was sung, also where a cover's colours lie so near one another that its words step
    /// back: it lit up as the next word began.
    func testASmallWordDoesNotLightUpOnceItIsSung() {
        for mode in [LyricColourMode.albumDrift, .sungSweep] {
            let near = ink(mode, [OKLab(l: 0.80, chroma: 0.10, hue: 0.4), OKLab(l: 0.80, chroma: 0.10, hue: 1.7)])
            XCTAssertGreaterThan(near.sameness, 0.05); XCTAssertLessThan(near.sameness, 0.9)
            var last = rgb(near.sample(slot: 0.3, seed: 7, back: 0, odd: false, part: .slight))
            for step in 1...100 {
                let now = rgb(near.sample(slot: 0.3, seed: 7, back: Double(step) / 100, odd: false, part: .slight))
                XCTAssertLessThan(far(now, last), 0.03, "\(mode) at \(step)"); XCTAssertLessThan(now.sum(), last.sum() + 0.01, "\(mode) at \(step)"); last = now
            }
        }
    }

    /// On paint every word is in one of the poster's colours, whole, and the next is in another.
    func testWordsOnPaintAreInThePostersOwnColours() {
        for mode in [LyricColourMode.albumDrift, .sungSweep] {
            var ink = ink(mode, cover); ink.clean = true
            let own = (0..<cover.count).map { rgb(ink.sample(slot: 0, seed: UInt64($0))) }
            XCTAssertEqual(Set(own.map { "\($0)" }).count, cover.count)
            for word in 0..<12 { for part in [LyricWordPart.plain, .slight, .other, .star] {
                let there = rgb(ink.sample(slot: Double(word) / 11, seed: UInt64(word), back: 1, odd: word % 2 == 1, part: part))
                XCTAssertEqual(far(there, own[word % cover.count]), 0, accuracy: 0.001, "\(mode), word \(word), \(part)")
            } }
        }
    }
}
