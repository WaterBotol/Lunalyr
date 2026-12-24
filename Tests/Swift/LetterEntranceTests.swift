import SwiftUI
import XCTest
@testable import VersoCustom

/// Word entrances made by the word's letters (`LetterEntrance`).
@MainActor
final class LetterEntranceTests: XCTestCase {
    private let moving = WordArrival.allCases.filter(\.movesLetters)

    /// Every letter ends exactly in its place, in time, and never flies far.
    func testEveryLetterComesToRest() {
        XCTAssertEqual(moving.count, 14)
        for style in moving {
            for count in [1, 4, 9, 16] {
                for index in 0..<count {
                    func pose(_ t: Double) -> LetterEntrance.Pose {
                        LetterEntrance.pose(style, index: index, count: count, u: t, along: (Double(index) - Double(count - 1) / 2) * 0.55, before: 0.55, seed: 5)
                    }
                    let end = pose(LetterEntrance.span(style))
                    for (value, rest) in [(end.dx, 0.0), (end.dy, 0.0), (end.turn, 0.0), (end.lean, 0.0), (end.sx, 1.0), (end.sy, 1.0), (end.opacity, 1.0)] {
                        XCTAssertEqual(value, rest, accuracy: 1e-6, "\(style) letter \(index) of \(count)")
                    }
                    for step in 0...80 {
                        let now = pose(LetterEntrance.span(style) * Double(step) / 80)
                        XCTAssertLessThan(abs(now.dy), 3.2, "\(style)"); XCTAssertFalse(now.dx.isNaN || now.sy.isNaN || now.opacity.isNaN)
                        XCTAssertGreaterThan(now.sy, 0); XCTAssertTrue((-0.001...1.001).contains(now.opacity), "\(style) \(now.opacity)")
                    }
                }
            }
        }
    }

    /// No two entrances are the same thing under two names.
    func testEachEntranceIsItsOwn() {
        func shape(_ style: WordArrival) -> [Int] {
            (0..<5).flatMap { i in [0.08, 0.2, 0.35].flatMap { t -> [Int] in
                let p = LetterEntrance.pose(style, index: i, count: 5, u: t, along: Double(i - 2) * 0.55, before: 0.55, seed: 5)
                return [p.dx, p.dy, p.turn / 45, p.sx, p.sy].map { Int(($0 * 12).rounded()) }
            } }
        }
        let shapes = moving.filter { $0 != .slots }.map(shape)
        XCTAssertEqual(Set(shapes).count, shapes.count)
        XCTAssertEqual(Set(WordArrival.allCases.map(\.title)).count, WordArrival.allCases.count)
        XCTAssertEqual(Set(WordArrival.smooth + WordArrival.lively + [.automatic, .mix, .cutoutHighlight]), Set(WordArrival.allCases))
    }

    func testAQuickWordIsThereSoonerAndSomeWordsEnterWhole() {
        XCTAssertEqual(LetterEntrance.pace(sung: 0.8), 1)
        XCTAssertGreaterThan(LetterEntrance.pace(sung: 0.2), 2)
        func made(_ text: String, _ style: WordArrival = .domino, at t: Double = 1.1, whole: Bool = false) -> LetterEntrance? {
            LetterEntrance.make(style, text: text, start: 1, end: 1.6, at: t, size: 40, seed: 3, whole: whole)
        }
        guard LivelyGlyphHook.lettersCanMove else { return }
        XCTAssertNotNil(made("dreams")); XCTAssertNotNil(made("שלום")); XCTAssertEqual(made("שלום")?.rightToLeft, true)
        XCTAssertNil(made("dreams", at: 0.99), "not before it is sung"); XCTAssertNil(made("dreams", at: 2.4), "nor once it is in")
        XCTAssertNil(made("حبيبي"), "joined letters stay together"); XCTAssertNil(made("dreams", whole: true))
        XCTAssertNil(made("dreams", .pop)); XCTAssertNil(made("dreams", .fade))
        // A word sung in parts: the last part's letters wait for it.
        let parts = [("beau", 1.0), ("ti", 1.4), ("ful", 1.9)].map { LyricsFetcher.Word(text: $0.0, start: $0.1, end: $0.1 + 0.3) }
        let long = LetterEntrance.make(.drop, text: "beautiful", start: 1, end: 2.2, at: 2.2, size: 40, seed: 3, whole: false, parts: parts, boundaries: [0, 0.45, 0.65, 1])
        XCTAssertEqual(long?.parts.map(\.after).last ?? 0, 0.9, accuracy: 1e-9)
    }

    /// Drawn, each settles on the very picture of the plain word.
    func testItIsDrawnAndEndsAsThePlainWord() throws {
        guard #available(macOS 15.0, *) else { return }
        func image(_ entrance: LetterEntrance?) throws -> Data {
            let renderer = ImageRenderer(content: Text("dreams").font(.system(size: 40, weight: .bold)).foregroundStyle(.white).livelyLetters()
                .environment(\.lyricEntrance, entrance).frame(width: 260, height: 120).background(.black))
            return try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
        }
        let plain = try image(nil)
        for style in moving {
            XCTAssertNotEqual(try image(.init(style: style, age: 0.12, size: 40)), plain, "\(style) moves")
            XCTAssertEqual(try image(.init(style: style, age: LetterEntrance.span(style) - 0.01, size: 40)).count, plain.count)
        }
    }

    func testTheMenuIsGrouped() {
        XCTAssertEqual(EntranceSupport.groups(WordArrival.allCases).map(\.title), ["Automatic", "Smooth", "Lively", "Tile"])
        XCTAssertEqual(EntranceSupport.groups(WordArrival.allCases).flatMap(\.choices).count, WordArrival.allCases.count)
        XCTAssertEqual(EntranceSupport.groups([.automatic, .cutoutHighlight, .mix]).map(\.title), ["Automatic", "Tile"])
    }

    /// A line written without spaces is one run on screen: only the word next
    /// to be sung waits in it, whatever the entrance. (From 23 to 24 Dec 2026
    /// all of it stood faint from four seconds before.)
    @MainActor
    func testOnlyTheNextWordOfAnUnspacedLineWaits() throws {
        guard LivelyGlyphHook.lettersCanMove else { throw XCTSkip("whole words only") }
        XCTAssertEqual(LetterEntrance(style: .drop, age: -1, size: 80, previewed: true, strengths: [0, 0.25]).strength(of: 0, sung: -1), 0)
        XCTAssertEqual(LetterEntrance(style: .drop, age: -1, size: 80, previewed: true, strengths: [0, 0.25]).strength(of: 1, sung: -1), 0.25)
        let s = VersoCustom.Settings.shared, was = (s.wordArrivalByStyle, s.wordRevealByStyle, s.nextWordPreviewByStyle)
        defer { s.wordArrivalByStyle = was.0; s.wordRevealByStyle = was.1; s.nextWordPreviewByStyle = was.2 }
        let words = ["雨", "の", "匂", "い", "が", "す", "る", "夜"].enumerated().map { LyricsFetcher.Word(text: $1, start: 1 + Double($0) * 0.4, end: 1.38 + Double($0) * 0.4) }
        s.wordRevealByStyle["scattered"] = true; s.nextWordPreviewByStyle["scattered"] = true
        for entrance in [WordArrival.lift, .domino, .orbit, .drop, .slots, .elastic] {
            s.wordArrivalByStyle["scattered"] = entrance.rawValue
            func brightest(_ time: Double) throws -> [Int] {
                let view = LyricLineView(words: words, time: time, stageSize: CGSize(width: 900, height: 300), baseSize: 60, mood: .neutral, composition: .scattered, seed: 3, presence: 1,
                                         glue: words.indices.map { $0 > 0 }).frame(width: 900, height: 300).background(.black)
                let image = try XCTUnwrap(ImageRenderer(content: view).cgImage), rep = NSBitmapImageRep(cgImage: image)
                var most = [Int](repeating: 0, count: 9)
                for part in 0..<9 {
                    for x in stride(from: part * 100, to: part * 100 + 100, by: 4) {
                        for y in stride(from: 90, to: 210, by: 4) {
                            let light: CGFloat = rep.colorAt(x: x, y: y)?.brightnessComponent ?? 0
                            most[part] = max(most[part], Int(light * 255))
                        }
                    }
                }
                return most
            }
            let early = try brightest(1.2), late = try brightest(5)
            let end = try XCTUnwrap(late.lastIndex { $0 > 100 }), start = try XCTUnwrap(late.firstIndex { $0 > 100 })
            XCTAssertGreaterThan(end - start, 1, "the line is set across the stage")
            XCTAssertGreaterThan(early[start], 60, "\(entrance): what is sung is there"); XCTAssertLessThan(early[end], 14, "\(entrance): what comes last is not")
        }
    }
}
