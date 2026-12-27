import SwiftUI
import XCTest
@testable import VersoCustom

/// The speed of a layout and of a word entrance (`LyricTempo`): everything that moves goes at it, and every word still lands
/// as it is sung.
@MainActor
final class LyricTempoTests: XCTestCase {
    private typealias Line = LyricsFetcher.Line
    private typealias Word = LyricsFetcher.Word

    private func line(_ text: String, from start: Double, beat: Double = 0.37) -> Line {
        let words = text.split(separator: " ").enumerated().map { Word(text: String($0.element), start: start + Double($0.offset) * beat, end: start + Double($0.offset) * beat + beat * 0.9) }
        return Line(start: start, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
    }
    private var song: [Line] {
        [line("paper boats go down the river", from: 3.217), line("and every lamp goes with them", from: 5.94), line("nobody asked where", from: 13.08),
         line("nobody asked where", from: 14.905)]
    }

    func testAtOneNothingIsTouched() {
        let paced = LyricTempo.Song(song, romanized: [0: song[0].words], speed: 1)
        XCTAssertEqual(paced.lines, song); XCTAssertEqual(paced.romanized, [0: song[0].words])
        for time in [0, 0.1, 12.345, .infinity, -1] { XCTAssertEqual(LyricTempo.scaled(time, by: 1), time); XCTAssertEqual(LyricTempo.entering(time, from: 3, speed: 1), time) }
    }

    /// What a word does at a moment of the song it does at that moment times the speed, to less than a millionth of a second.
    func testEveryWordKeepsItsMomentAndItsPlace() {
        for speed in [0.5, 0.85, 1.35, 2] {
            let paced = LyricTempo.Song(song, romanized: [1: song[1].words], speed: speed)
            for (now, was) in zip(paced.lines + [Line(start: 0, end: 0, text: "", words: paced.romanized[1]!, isInstrumental: false)],
                                  song + [Line(start: 0, end: 0, text: "", words: song[1].words, isInstrumental: false)]) {
                XCTAssertEqual(now.start / speed, was.start, accuracy: 1e-6); XCTAssertEqual(now.end / speed, was.end, accuracy: 1e-6)
                XCTAssertEqual(now.text, was.text); XCTAssertEqual(now.words.map(\.text), was.words.map(\.text))
                for (a, b) in zip(now.words, was.words) { XCTAssertEqual(a.start / speed, b.start, accuracy: 1e-6); XCTAssertEqual(a.end / speed, b.end, accuracy: 1e-6) }
                XCTAssertEqual(now.words.map(\.start), now.words.map(\.start).sorted())
            }
            XCTAssertTrue(paced.isOf(song, [1: song[1].words], speed))
            XCTAssertFalse(paced.isOf(song, [:], speed)); XCTAssertFalse(paced.isOf(song, [1: song[1].words], speed + 0.05))
        }
    }

    /// The slider does not deal the screen anew: a word's colour, side and entrance are the same at every speed, also while a
    /// scene at another speed is still leaving.
    func testWhatIsDrawnByLotStaysAtEverySpeed() {
        let slow = LyricTempo.Song(song, romanized: [:], speed: 0.6), fast = LyricTempo.Song(song, romanized: [:], speed: 1.9)
        withExtendedLifetime((slow, fast)) { for paced in [slow, fast] {
            for (now, was) in zip(paced.lines, song) {
                XCTAssertEqual(LyricTempo.original(now.start), was.start); XCTAssertEqual(LyricPhraseTiming.timeSeed(now.start), LyricPhraseTiming.timeSeed(was.start))
                for (a, b) in zip(now.words, was.words) { XCTAssertEqual(a.presentationID.visualSeed, b.presentationID.visualSeed, a.text) }
            }
        } }
        // A time nobody multiplied is itself.
        XCTAssertEqual(LyricTempo.original(4.2), 4.2); XCTAssertEqual(LyricTempo.original(slow.lines[0].start + 0.25), slow.lines[0].start + 0.25)
    }

    func testAPauseIsAsLongAtAnySpeed() {
        let was = LyricPhraseRuns(lines: song)
        XCTAssertEqual(Set(was.lines.compactMap { $0?.run }).count, 2, "the song has a pause in it")
        for speed in [0.5, 0.8, 1.5, 2] {
            // (Kept to the end, as the layer keeps it: what its times were is known for as long as it is.)
            let paced = LyricTempo.Song(song, romanized: [:], speed: speed), now = LyricPhraseRuns(lines: paced.lines, tempo: speed)
            withExtendedLifetime(paced) {
                XCTAssertEqual(now.lines.map { $0?.run }, was.lines.map { $0?.run }, "\(speed)"); XCTAssertEqual(now.lines.map { $0?.seed }, was.lines.map { $0?.seed })
            }
        }
    }

    /// An entrance never starts before its word is sung, and is over in its own time over its speed.
    func testAnEntrancePlaysAtItsSpeedFromItsWord() throws {
        XCTAssertEqual(LyricTempo.entering(3, from: 4, speed: 2), 3); XCTAssertEqual(LyricTempo.entering(4, from: 4, speed: 2), 4)
        XCTAssertEqual(LyricTempo.entering(4.5, from: 4, speed: 2), 5); XCTAssertEqual(LyricTempo.entering(4.5, from: 4, speed: 0.5), 4.25)
        let styles = WordArrival.allCases.filter { LetterEntrance.applies($0, text: "lanterns", whole: false) }
        XCTAssertFalse(styles.isEmpty)
        for style in styles {
            func over(_ speed: Double) throws -> Double { try XCTUnwrap(LetterEntrance.over(style, text: "lanterns", start: 4, end: 4.6, whole: false, speed: speed)) - 4 }
            func plays(_ time: Double, _ speed: Double) -> Bool { LetterEntrance.make(style, text: "lanterns", start: 4, end: 4.6, at: time, size: 90, seed: 7, whole: false, speed: speed) != nil }
            for speed in [0.5, 2] {
                XCTAssertEqual(try over(speed) * speed, try over(1), accuracy: 1e-9, style.title)
                XCTAssertTrue(plays(4 + (try over(speed)) * 0.9, speed), "\(style.title) at \(speed)"); XCTAssertFalse(plays(4 + (try over(speed)) * 1.02, speed), "\(style.title) at \(speed)")
            }
            XCTAssertLessThanOrEqual(try over(1), LetterEntrance.longest, style.title)
        }
    }

    /// However fast a layout plays, quick words stand together as they do at its own speed: its stage turns over no more often,
    /// which is never more than three times a second where it was so.
    func testAFastLayoutDoesNotFlash() {
        let text = "one two three four five six seven eight nine ten eleven twelve"
        func groups(_ line: PosterLine) -> [(String, [Range<Int>])] {
            let dive = DiveLayout.groups(line)
            return [("Strobe", StrobeLayout.stops(line)), ("Register", RegisterLayout.stops(line)), ("Shear", ShearLayout.stops(line)), ("Spill", SpillLayout.stops(line)),
                    ("Both ways", BothWaysLayout.cards(line)), ("Shadow", ShadowLayout.groups(line)), ("Fine Print", FinePrintLayout.shared(line)),
                    ("Dive", Set(dive).sorted().map { group in dive.firstIndex(of: group)!..<dive.lastIndex(of: group)! + 1 })]
        }
        // (None of them a whole part of a limit: on the limit itself it is as good either way.)
        for beat in [0.083, 0.151, 0.207, 0.263, 0.298, 0.337, 0.507] {
            // (Not as even as a clock: two ways to part such a line would be as good as each other.)
            var one = line(text, from: 2, beat: beat); for i in one.words.indices { one.words[i].start += [0, 0.0031, 0.0012, 0.0047, 0.0023][i % 5]; one.words[i].end += 0.005 }
            let sung = [one], was = groups(PosterLine(runs: StageRun.make(sung[0].words, glue: sung[0].words.map { _ in false }), seed: 3, loud: false))
            for speed in [1.25, 1.5, 2] {
                let song = LyricTempo.Song(sung, romanized: [:], speed: speed), words = song.lines[0].words
                let now = groups(PosterLine(runs: StageRun.make(words, glue: words.map { _ in false }), seed: 3, loud: false, tempo: speed))
                for (now, was) in zip(now, was) { XCTAssertEqual(now.1, was.1, "\(now.0) at \(speed), a word every \(beat)") }
            }
            for (name, stops) in was.prefix(2) {
                let turns = stops.map { sung[0].words[$0.lowerBound].start }
                for at in turns { XCTAssertLessThanOrEqual(turns.filter { $0 >= at && $0 < at + 1 }.count, 3, "\(name), a word every \(beat)") }
            }
        }
    }

    /// A line is parted into the same phrases at every speed: it goes by how it is sung, not by how fast it moves.
    func testALineIsPartedTheSameAtEverySpeed() {
        let words = [("nobody", 1.0, 1.3), ("asked", 1.32, 1.6), ("where", 1.62, 2.7), ("we", 3.1, 3.2), ("were", 3.22, 3.36), ("going", 3.4, 3.6), ("tonight", 3.62, 5.0)].map { Word(text: $0.0, start: $0.1, end: $0.2) }
        let sung = Line(start: 1, end: 5, text: "", words: words, isInstrumental: false, wordTimed: true)
        func phrasing(_ words: [Word]) -> StagePhrasing { StagePhrases.phrasing(words: words, glue: words.map { _ in false }) }
        let was = phrasing(words)
        XCTAssertGreaterThan(was.phrases.count, 1); XCTAssertTrue(was.words.contains(where: \.isHeld))
        for speed in [0.5, 0.75, 1.6, 2] {
            let song = LyricTempo.Song([sung], romanized: [:], speed: speed)
            withExtendedLifetime(song) {
                XCTAssertEqual(LyricTempo.speed(of: song.lines[0].words[2].start), speed)
                let now = phrasing(song.lines[0].words)
                XCTAssertEqual(now.phrases.map(\.runs), was.phrases.map(\.runs), "\(speed)"); XCTAssertEqual(now.phrases.map(\.focal), was.phrases.map(\.focal), "\(speed)")
                XCTAssertEqual(now.words.map(\.role), was.words.map(\.role), "\(speed)"); XCTAssertEqual(now.words.map(\.isHeld), was.words.map(\.isHeld), "\(speed)")
                for (a, b) in zip(now.words, was.words) { XCTAssertEqual(a.duration / speed, b.duration, accuracy: 1e-6) }
            }
        }
        XCTAssertEqual(LyricTempo.speed(of: 1.62), 1); XCTAssertEqual(LyricTempo.speed(of: nil), 1)
    }

    /// In Text messages a verse keeps its side at every speed, and the typing bubble comes in the same pauses.
    func testAConversationIsTheSameAtEverySpeed() {
        // Pauses of 1.3, 2.4 and 4.5 seconds, and one that is none.
        let sung = [line("paper boats go down", from: 3.217), line("and every lamp goes too", from: 6), line("nobody asked where", from: 10.2), line("under the bridge", from: 11.4), line("out to the sea", from: 17)]
        let was = TextThread.sides(sung), pauses = stride(from: 0.0, to: 19, by: 0.05).filter { TextThread.typing(sung, at: $0) }
        XCTAssertGreaterThan(Set(was.chunks.values).count, 1); XCTAssertFalse(pauses.isEmpty)
        for speed in [0.5, 0.75, 1.6, 2] {
            let song = LyricTempo.Song(sung, romanized: [:], speed: speed)
            withExtendedLifetime(song) {
                let now = TextThread.sides(song.lines)
                XCTAssertEqual(now.chunks, was.chunks, "\(speed)"); XCTAssertEqual(now.mainSent, was.mainSent, "\(speed)")
                // It is up in as many pauses, and well before each of the lines after them.
                for row in sung.indices { XCTAssertEqual(TextThread.typing(song.lines, at: (sung[row].start - 0.1) * speed), TextThread.typing(sung, at: sung[row].start - 0.1), "line \(row) at \(speed)") }
            }
        }
    }

    /// Book's camera goes from line to line at the speed, stands on each as it is sung, and never leaves one that is still read.
    func testBooksCameraGoesAtTheSpeed() throws {
        let view = CGSize(width: 1728, height: 1117)
        var page = BookLayoutTests().page()
        let was = BookCamera.stops(page, view: view, framing: .closeUp)
        XCTAssertGreaterThan(was.count, 2)
        for speed in [0.5, 2.0] {
            page.tempo = speed
            let now = BookCamera.stops(page, view: view, framing: .closeUp)
            XCTAssertEqual(now.map(\.focus), was.map(\.focus))
            for (index, (a, b)) in zip(now, was).enumerated() where index > 0 && b.roam == nil && !b.lands && b.set < b.focus {
                XCTAssertLessThanOrEqual(a.set, a.focus); XCTAssertGreaterThanOrEqual(a.set, min(b.set, a.earliest) - 1e-9)
                if speed > 1 { XCTAssertEqual(a.span, b.span / speed, accuracy: 1e-9) } else { XCTAssertGreaterThanOrEqual(a.span, b.span - 1e-9) }
                // As far on its way as the line is sung.
                XCTAssertEqual((a.focus - a.set) / a.span, (b.focus - b.set) / b.span, accuracy: 1e-9)
            }
        }
    }

    func testEachLayoutAndEntranceKeepsItsOwnSpeed() {
        let d = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.LyricTempo"), s = VersoCustom.Settings(defaults: d, notifications: NotificationCenter())
        s.lyricComposition = .squeeze
        XCTAssertEqual(s.layoutSpeed(s.layoutSpeedKey), 1)
        s.layoutSpeeds[s.layoutSpeedKey] = 1.4
        XCTAssertEqual(s.layoutSpeed("squeeze"), 1.4); XCTAssertEqual(s.layoutSpeed("heavy"), 1)
        s.lyricComposition = nil; s.lyricMix = "dynamic"
        XCTAssertEqual(s.layoutSpeed(s.layoutSpeedKey), 1, "a mix has a speed of its own")
        s.layoutSpeeds[s.layoutSpeedKey] = 0.7
        XCTAssertEqual(s.layoutSpeeds, ["squeeze": 1.4, "mix.dynamic": 0.7])

        s.lyricComposition = .scattered; s.wordArrivalByStyle["scattered"] = WordArrival.automatic.rawValue
        s.entranceSpeeds[s.entranceSpeedKey(in: .scattered)] = 0.5
        XCTAssertEqual(s.entranceSpeed(in: .scattered), 0.5)
        s.wordArrivalByStyle["scattered"] = WordArrival.fade.rawValue
        XCTAssertEqual(s.entranceSpeed(in: .scattered), 1, "another entrance has its own")
        s.lyricComposition = .spoken; s.wordArrivalByStyle["spoken"] = WordArrival.automatic.rawValue
        XCTAssertEqual(s.entranceSpeed(in: .spoken), 1, "Match the style is another entrance in another layout")
        // Layouts of moving type have no entrance to set, whatever is chosen elsewhere.
        for layout in LyricComposition.allCases where !EntranceSupport.playsEntrances(layout) { XCTAssertEqual(s.entranceSpeed(in: layout), 1) }

        // They are there after a restart, and nonsense is not.
        let again = VersoCustom.Settings(defaults: d, notifications: NotificationCenter())
        XCTAssertEqual(again.layoutSpeeds, s.layoutSpeeds); XCTAssertEqual(again.entranceSpeeds, s.entranceSpeeds)
        for (stored, used) in [(0.1, 0.5), (9, 2), (Double.nan, 1), (1, 1), (0.75, 0.75)] { XCTAssertEqual(LyricTempo.kept(stored), used) }
        XCTAssertEqual(LyricTempo.kept(nil), 1)
    }
}
