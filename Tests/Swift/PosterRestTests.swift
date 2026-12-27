import SwiftUI
import XCTest
@testable import VersoCustom

/// What goes with the words in a layout of moving type (the owner, 26 Dec
/// 2026: romanising, background vocals and instrumentals are to be part of
/// each layout): what a line hands its layout, and a break's own clock.
@MainActor
final class PosterRestTests: XCTestCase {
    private func words(_ text: String, from start: Double = 1, each: Double = 0.5) -> [LyricsFetcher.Word] {
        text.split(separator: " ").enumerated().map { .init(text: String($1), start: start + Double($0) * each, end: start + Double($0) * each + each * 0.9) }
    }
    private func line(_ text: String, reading: [SungCaption.Word] = [], answers: [BackingVocals.Group] = []) -> PosterLine {
        let words = words(text)
        return PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 0, loud: false, reading: reading, answers: answers)
    }
    private func rest(_ time: Double, takes: Double = 10, gives: Double = 20, bands: [Double] = []) -> PosterRest {
        PosterRest(time: time, takes: takes, gives: gives, before: line("paper boats"), after: line("made of glass"),
                   room: PosterRoom(stage: CGSize(width: 1280, height: 648), unit: 88), reduceMotion: false, bands: bands)
    }

    func testEachWordHasItsOwnReading() {
        let reading = [("yozora-o", 1.0), ("oyogu", 1.5), ("fune", 2.5)].enumerated().map { SungCaption.Word(id: $0, text: $1.0, start: $1.1, end: $1.1 + 0.4) }
        let read = line("夜空を 泳ぐ 紙の 舟", reading: reading)
        XCTAssertEqual(read.words.map(\.reading), ["yozora-o", "oyogu", nil, "fune"])
        XCTAssertTrue(read.reads); XCTAssertFalse(line("paper boats").reads)
        XCTAssertNotEqual(read, line("夜空を 泳ぐ 紙の 舟"), "a plan with readings is another plan")
        // Two of them within one word written together.
        XCTAssertEqual(line("夜空を", reading: [.init(id: 0, text: "yozora", start: 1, end: 1.2), .init(id: 1, text: "o", start: 1.25, end: 1.4)]).words[0].reading, "yozora o")
    }

    func testAnswersKnowTheWordTheyFollow() throws {
        let sung = words("paper boats (oh oh) don't sink (hold on)"), split = BackingVocals.split(sung, glue: sung.map { _ in false })
        let line = PosterLine(runs: StageRun.make(split.main, glue: split.mainGlue), seed: 0, loud: false, answers: split.backing)
        XCTAssertEqual(line.words.map(\.text), ["paper", "boats", "don't", "sink"])
        XCTAssertEqual(line.answers.map(\.text), ["oh oh", "hold on"])
        XCTAssertEqual(line.answers.map(\.after), [1, 3])
        XCTAssertEqual(try XCTUnwrap(line.answers.first).words.map(\.id), [0, 1]); XCTAssertEqual(try XCTUnwrap(line.answers.first).start, 2, accuracy: 0.001)
        // Before anything the lead sings.
        let first = BackingVocals.Group(id: 0, text: "ooh", start: 0.2, end: 0.6, words: [.init(text: "ooh", start: 0.2, end: 0.6)], glue: [false])
        XCTAssertEqual(self.line("paper boats", answers: [first]).answers.first?.after, -1)
    }

    func testABreakTakesTheStageAndGivesItUp() {
        XCTAssertEqual(rest(10).here, 0, accuracy: 0.001, "it starts as the line before stands")
        XCTAssertEqual(rest(15).here, 1, accuracy: 0.001)
        XCTAssertEqual(rest(20).here, 0, accuracy: 0.001, "and is gone as the next one comes")
        let values = stride(from: 10.0, through: 20, by: 0.02).map { rest($0).here }
        for (a, b) in zip(values, values.dropFirst()) { XCTAssertLessThan(abs(a - b), 0.05, "no jump") }
        // A short one never gets as far as leaving before it has come.
        XCTAssertGreaterThan(rest(10.6, gives: 11.2).here, 0.5)
        XCTAssertEqual(rest(500, gives: .infinity).here, 1, "the end of a song")
    }

    func testAVoiceForEveryPartOfTheMusic() {
        let bands = (0..<16).map { Double($0) / 15 }, loud = rest(15, bands: bands)
        XCTAssertEqual(loud.voice(0), 0); XCTAssertEqual(loud.voice(1), 1); XCTAssertEqual(loud.voice(0.5), 0.5, accuracy: 0.001); XCTAssertEqual(loud.voice(3), 1)
        // Not heard: it still moves, and stays in range.
        for t in stride(from: 10.0, to: 20, by: 0.1) { for slot in stride(from: 0.0, through: 1, by: 0.1) { XCTAssertTrue((0...1).contains(rest(t).voice(slot))) } }
        XCTAssertGreaterThan(abs(rest(12).voice(0.3) - rest(13).voice(0.3)), 0.01)
    }

    func testTheEarRisesAtOnceAndFallsGently() {
        var ear = PosterRest.Ear(); let loud = [Float](repeating: 1, count: 64), still = [Float](repeating: 0, count: 64)
        ear.hear(still, level: 0, beat: 0, wall: 0)
        for f in 1...6 { ear.hear(loud, level: 1, beat: f == 1 ? 1 : 0, wall: Double(f) / 60) }
        let up = ear.bands[3]; XCTAssertGreaterThan(up, 0.9)
        for f in 7...12 { ear.hear(still, level: 0, beat: 0, wall: Double(f) / 60) }
        XCTAssertGreaterThan(ear.bands[3], up * 0.5); XCTAssertLessThan(ear.bands[3], up)
        XCTAssertGreaterThan(ear.beat, 0.3); XCTAssertLessThan(ear.beat, 0.9)
        let before = ear.bands; ear.hear(loud, level: 1, beat: 1, wall: 12 / 60); XCTAssertEqual(ear.bands, before, "the same frame twice")
    }

    /// A line whose layout draws the break does not fade: it is there until that takes over.
    func testTheLineStandsUntilTheBreakTakesOver() {
        let line = line("paper boats"), room = PosterRoom(stage: CGSize(width: 1280, height: 648), unit: 88)
        func fades(_ t: Double, _ rests: Bool) -> Double { PosterStage(time: t, line: line, comes: nil, goes: nil, exitStart: 4, room: room, reduceMotion: false, rests: rests).fades }
        XCTAssertEqual(fades(3.99, true), 1); XCTAssertEqual(fades(4, true), 0)
        XCTAssertEqual(fades(4.1, false), 1 - Easing.smoothstep(0.1 / WallpaperMotion.lineExit), accuracy: 0.001)
    }

    /// Whatever a layout says it sets, it draws, and nothing it is given is lost where it does not.
    func testEveryLayoutDrawsWhatItSays() throws {
        let answers = [BackingVocals.Group(id: 0, text: "oh oh", start: 1.7, end: 2.4, words: [.init(text: "oh", start: 1.7, end: 2.0), .init(text: "oh", start: 2.0, end: 2.4)], glue: [false, false])]
        let reading = [SungCaption.Word(id: 0, text: "yozora-o", start: 1, end: 1.4), SungCaption.Word(id: 1, text: "oyogu", start: 1.5, end: 1.9)]
        func ink(_ view: some View) throws -> Int {
            let renderer = ImageRenderer(content: view.environment(\.lyricGround, .none).environment(\.lyricInk, LyricInk()).frame(width: 720, height: 400).background(Color(white: 0.5))); renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage); var bytes = [UInt8](repeating: 0, count: 720 * 400)
            CGContext(data: &bytes, width: 720, height: 400, bitsPerComponent: 8, bytesPerRow: 720, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!.draw(image, in: CGRect(x: 0, y: 0, width: 720, height: 400))
            // (On grey: a shadow is something drawn as well.)
            let ground = Int(bytes[0])
            return bytes.reduce(0) { $0 + (abs(Int($1) - ground) > 10 ? 1 : 0) }
        }
        for layout in LyricComposition.allCases where layout.isPoster {
            XCTAssertNotNil(layout.posterLayout, layout.title)
            let stage = CGSize(width: 640, height: 324), sets = layout.posterSets
            func words(_ reading: [SungCaption.Word], _ groups: [BackingVocals.Group], at time: Double) -> some View {
                StageLyricView(words: self.words("夜空を 泳ぐ"), glue: [false, false], time: time, stageSize: stage, baseSize: 40, mood: .neutral, composition: layout, seed: 1, exitStart: 6, reading: reading, answers: groups)
            }
            let plain = try ink(words([], [], at: 2.1))
            if sets.contains(.readings) { XCTAssertNotEqual(try ink(words(reading, [], at: 2.1)), plain, "\(layout.title) sets the reading") }
            if sets.contains(.answers) { XCTAssertNotEqual(try ink(words([], answers, at: 2.1)), plain, "\(layout.title) sets the answer") }
            if sets.contains(.rests) {
                for (before, after) in [(line("paper boats"), line("made of glass")), (nil, line("made of glass")), (line("paper boats"), nil)] as [(PosterLine?, PosterLine?)] {
                    let rest = PosterRest(time: 14, takes: 10, gives: after == nil ? .infinity : 20, before: before, after: after, room: PosterRoom(stage: stage, unit: 40), reduceMotion: false, bands: (0..<16).map { _ in 0.5 }, level: 0.5, beat: 0.4)
                    XCTAssertGreaterThan(try ink(layout.posterRest(rest).frame(width: stage.width, height: stage.height)), 200, "\(layout.title) draws its break")
                }
            }
        }
    }
}
