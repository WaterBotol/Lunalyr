import Combine
import XCTest
@testable import VersoCustom

/// The notes ahead on the strip, through the model, published board by
/// board as a singer sings: a learned tune with a low verse and a high
/// chorus (no real song; the test song's made-up lines).
@MainActor
final class KaraokeGuideModelTests: XCTestCase {
    typealias Fake = KaraokeScoringTests.FakeInput
    var host = 0.0
    var inputs: [Fake] = []
    let music = FakeMusicSource()
    var position = 0.5

    private var folder: URL!

    override func setUp() {
        super.setUp()
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("KaraokeGuideModelTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
        super.tearDown()
    }

    /// The lyrics run this far ahead of the player (as the tune tests have it).
    static let lyricLead = 0.2

    /// One note a word: the first four lines low (G3 and round it), the
    /// last four an octave and more higher (A♯4 and round it).
    static let written: [KaraokeTuneNote] = {
        let song = KaraokeScoringSong(lines: KaraokeScoringTests.song)
        let verse: [Double] = [55, 57, 55, 59], chorus: [Double] = [70, 72, 70, 74]
        return song.words.enumerated().map { index, word in
            let line = song.lines[word.line]
            let place = index - line.words.lowerBound
            let tune = word.line < 4 ? verse : chorus
            return KaraokeTuneNote(start: word.start, end: word.end, midi: tune[place % tune.count])
        }
    }()

    private func model(_ store: KaraokeTuneStore) -> KaraokeScoringModel {
        music.permitted = true
        return KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mic")] },
                                   makeInput: { [unowned self] _ in let input = Fake(); self.inputs.append(input); return input },
                                   nowPlaying: { [unowned self] in
                                       KaraokeNowPlaying(title: "Lantern Street", artist: "The Paper Boats", duration: 300,
                                                         position: self.position)
                                   },
                                   hostNow: { [unowned self] in self.host }, music: music,
                                   makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) }, guides: store)
    }

    private func play(_ model: KaraokeScoringModel, at time: Double) {
        host = time + 1000
        position = time - Self.lyricLead
        model.update(song: "a", lines: KaraokeScoringTests.song, time: time, playing: true)
    }

    /// Keeps the tune as learned on an earlier play (in the player's time).
    private func store() -> KaraokeTuneStore {
        let store = KaraokeTuneStore(folder: folder)
        let notes = Self.written.map { KaraokeTuneNote(start: $0.start - Self.lyricLead, end: $0.end - Self.lyricLead, midi: $0.midi) }
        XCTAssertTrue(store.keepLearned(KaraokeTune(source: .learned, title: "Lantern Street", artist: "The Paper Boats",
                                                    duration: 300, notes: notes, hearing: 1)))
        return store
    }

    /// Sings the song note for note, `octaves` away from the tune, a quarter
    /// second at a time, and gathers every note ahead each board drew: by
    /// its start (ms), the notes it was drawn on.
    private func sing(octaves: Int) throws -> [Int: Set<Double>] {
        let model = model(store())
        play(model, at: 0.5)
        var drawn: [Int: Set<Double>] = [:]
        let watch = model.$live.sink { board in
            for note in board.guide ?? [] { drawn[Int((note.start * 1000).rounded()), default: []].insert(note.midi) }
        }
        defer { watch.cancel() }
        let end = (KaraokeScoringTests.song.last?.end ?? 40) + 0.5
        var time = 0.5
        while time < end {
            let next = time + 0.25
            play(model, at: next)
            let input = try XCTUnwrap(inputs.last)
            var t = time
            while t < next {
                let note: KaraokeTuneNote? = Self.written.first { $0.start <= t && t < $0.end - 0.03 }
                let midi: Double? = note.map { (sung: KaraokeTuneNote) -> Double in sung.midi + Double(12 * octaves) }
                let hz: Double? = midi.map { (midi: Double) -> Double in KaraokeKeyFitTests.hz(midi) }
                input.onFrame?(KaraokeInputFrame(hostTime: t + 1000,
                                                 reading: KaraokePitchReading(hz: hz, clarity: 1, rms: hz == nil ? 0.001 : 0.1)))
                t += KaraokePitch.hopSeconds
            }
            model.drain()
            RunLoop.main.run(until: Date().addingTimeInterval(0.04))
            time = next
        }
        XCTAssertEqual(model.guideStatus, .learned)
        XCTAssertFalse(drawn.isEmpty, "the strip had the notes ahead")
        return drawn
    }

    /// The owner's "it jumps pitches a lot": sung right where the tune is
    /// written, a low verse and a high chorus, each note is drawn on one
    /// lane, its own, from when it comes in until it has gone.
    func testANoteOnceDrawnNeverMovesAndATuneSungAsWrittenIsDrawnAsWritten() throws {
        let drawn = try sing(octaves: 0)
        for note in Self.written {
            let key = Int((note.start * 1000).rounded())
            guard let lanes = drawn[key] else { continue }
            XCTAssertEqual(lanes.count, 1, "the note at \(note.start) s was drawn on \(lanes.sorted())")
            XCTAssertEqual(lanes.first ?? 0, note.midi, accuracy: 0.01, "the note at \(note.start) s, written \(note.midi)")
        }
    }

    /// Sung an octave under the record all through: the tune moves down to
    /// the singer once, at a phrase not yet on the strip, and no note drawn
    /// moves.
    func testATuneSungAnOctaveDownMovesDownOnceAtAPhraseNotYetShown() throws {
        let drawn = try sing(octaves: -1)
        var octaves: [Int] = []
        for note in Self.written {
            guard let lanes = drawn[Int((note.start * 1000).rounded())] else { continue }
            XCTAssertEqual(lanes.count, 1, "the note at \(note.start) s was drawn on \(lanes.sorted())")
            octaves.append(Int((((lanes.first ?? note.midi) - note.midi) / 12).rounded()))
        }
        XCTAssertEqual(octaves.first, 0, "as written until the singing says otherwise")
        XCTAssertEqual(octaves.last, -1, "then with the singer")
        let changes = zip(octaves, octaves.dropFirst()).filter { $0 != $1 }.count
        XCTAssertEqual(changes, 1, "one move for the song: \(octaves)")
    }

    /// Found while paused, before the lyrics' offset is known: the tune is
    /// put in phrases only once it is, so the bars sit on the words, not a
    /// whole offset beside them.
    func testPhrasesWaitForTheLyricsOffset() throws {
        let model = model(store())
        host = 1000.5
        position = 0.3
        model.update(song: "a", lines: KaraokeScoringTests.song, time: 0.5, playing: false)
        var drawn: [KaraokeTuneNote] = []
        let watch = model.$live.sink { drawn += $0.guide ?? [] }
        defer { watch.cancel() }
        var time = 0.5
        for _ in 0..<16 {
            let next = time + 0.25
            play(model, at: next)
            let input = try XCTUnwrap(inputs.last)
            var t = time
            while t < next {
                input.onFrame?(KaraokeInputFrame(hostTime: t + 1000, reading: KaraokePitchReading(hz: nil, clarity: 0, rms: 0.001)))
                t += KaraokePitch.hopSeconds
            }
            model.drain()
            RunLoop.main.run(until: Date().addingTimeInterval(0.04))
            time = next
        }
        XCTAssertFalse(drawn.isEmpty, "the strip had the notes ahead")
        let starts = Self.written.map(\.start)
        for note in drawn {
            XCTAssertTrue(starts.contains { abs($0 - note.start) < 0.02 }, "a bar at \(note.start) s is on no word")
        }
    }
}

/// The register on its own, and the learned tune tidied (pure).
final class KaraokeGuideRegisterTests: XCTestCase {
    /// Phrases of four 0.4 s notes, 0.1 s apart, with 1 s between phrases,
    /// for `seconds`; G3 to D4.
    static func tune(seconds: Double = 60) -> [KaraokeTuneNote] {
        var notes: [KaraokeTuneNote] = []
        var t = 1.0
        let pitches: [Double] = [55, 57, 59, 62]
        while t < seconds {
            for (index, midi) in pitches.enumerated() {
                let start = t + Double(index) * 0.5
                notes.append(.init(start: start, end: start + 0.4, midi: midi))
            }
            t += 3
        }
        return notes
    }

    /// The tune sung `octaves` away from `from` to `to` (s), 10 ms a point.
    static func sung(_ notes: [KaraokeTuneNote], octaves: Int, from: Double, to: Double) -> [(time: Double, midi: Double)] {
        notes.filter { $0.start >= from && $0.end <= to }.flatMap { note in
            stride(from: note.start, to: note.end, by: KaraokePitch.hopSeconds).map { ($0, note.midi + Double(12 * octaves)) }
        }
    }

    /// Feeds the singing a third of a second at a time, as the board comes,
    /// settling as the model does; returns the register.
    static func run(_ notes: [KaraokeTuneNote], _ sung: [(time: Double, midi: Double)], until end: Double,
                    register start: KaraokeGuideRegister = .init()) -> KaraokeGuideRegister {
        var register = start
        var time = 0.0
        while time < end {
            let next = time + 0.033
            register.hear(sung.filter { $0.time > time && $0.time <= next }, until: next, notes: notes)
            register.settle(from: KaraokeGuideRegister.nextPhrase(in: notes, from: next + KaraokeScoringModel.guideAhead + 0.01))
            time = next
        }
        return register
    }

    func testAsWrittenUntilTheSingingSaysOtherwise() {
        let notes = Self.tune()
        XCTAssertEqual(KaraokeGuideRegister().octave(at: 10), 0)
        let along = Self.run(notes, Self.sung(notes, octaves: 0, from: 0, to: 60), until: 60)
        XCTAssertEqual(along.changes, [], "sung where it is written: never moved")
        let silent = Self.run(notes, [], until: 60)
        XCTAssertEqual(silent.changes, [], "nobody sings: as written")
    }

    func testOneMoveAtAPhraseNotYetShown() throws {
        let notes = Self.tune()
        let register = Self.run(notes, Self.sung(notes, octaves: -1, from: 0, to: 60), until: 60)
        XCTAssertEqual(register.changes.count, 1)
        let change = try XCTUnwrap(register.changes.first)
        XCTAssertEqual(change.octave, -1)
        XCTAssertTrue(notes.contains { $0.start == change.from }, "at a note's start")
        let index = try XCTUnwrap(notes.firstIndex { $0.start == change.from })
        XCTAssertGreaterThanOrEqual(notes[index].start - notes[index - 1].end, KaraokeGuideRegister.phraseRest, "a phrase's first note")
        // Enough singing to be sure first: more than `evidence` s of it, and
        // the move lands past what the strip showed by then.
        XCTAssertGreaterThan(change.from, KaraokeGuideRegister.evidence + KaraokeScoringModel.guideAhead)
        XCTAssertLessThan(change.from, 20, "and not long after")
    }

    /// A singer wandering between octaves note by note (an octave error in
    /// the tracker, a slip, a harmony) never moves it; nor does a short
    /// stretch in another octave.
    func testAFewNotesElsewhereDoNotMoveIt() {
        let notes = Self.tune()
        var wandering: [(time: Double, midi: Double)] = []
        for (index, note) in notes.enumerated() where note.end < 60 {
            wandering += Self.sung([note], octaves: index % 3 == 0 ? -1 : 0, from: 0, to: 60)
        }
        XCTAssertEqual(Self.run(notes, wandering, until: 60).changes, [])
        // Two phrases an octave down in a song otherwise sung as written.
        let brief = Self.sung(notes, octaves: 0, from: 0, to: 21.5) + Self.sung(notes, octaves: -1, from: 21.5, to: 26)
            + Self.sung(notes, octaves: 0, from: 26, to: 60)
        XCTAssertEqual(Self.run(notes, brief, until: 60).changes, [])
    }

    /// Off the tune (another song's notes, talking) says nothing.
    func testSingingOffTheTuneSaysNothing() {
        let notes = Self.tune()
        let off = Self.sung(notes, octaves: 0, from: 0, to: 60).map { ($0.time, $0.midi + 5) }
        XCTAssertEqual(Self.run(notes, off, until: 60).changes, [])
        XCTAssertNil(KaraokeGuideRegister.octave(of: 60, at: 1.2, notes: notes))
        XCTAssertEqual(KaraokeGuideRegister.octave(of: 43.3, at: 1.2, notes: notes), -1)
        XCTAssertNil(KaraokeGuideRegister.octave(of: 55, at: 3.4, notes: notes), "between phrases")
    }

    /// Once moved, a note's octave is fixed by its start alone: it doesn't
    /// change as time goes on or after a skip back.
    func testANotesOctaveDependsOnlyOnItsStart() throws {
        let notes = Self.tune()
        let register = Self.run(notes, Self.sung(notes, octaves: -1, from: 0, to: 60), until: 60)
        let from = try XCTUnwrap(register.changes.first?.from)
        XCTAssertEqual(register.octave(at: from - 0.01), 0)
        XCTAssertEqual(register.octave(at: from), -1)
        // Back to the start and sung as written again: the earlier notes are
        // as they were; it comes back to 0 only with enough singing again.
        let again = Self.run(notes, Self.sung(notes, octaves: 0, from: 0, to: 4), until: 4, register: register)
        XCTAssertEqual(again.octave(at: 1), 0)
        XCTAssertEqual(again.octave(at: from), -1, "a few seconds of singing are not enough to move back")
    }

    /// The lyrics' offset settling moves the guide a little; its moves go
    /// with it, so no note shown changes octave.
    func testMovesGoWithTheGuide() {
        var register = KaraokeGuideRegister()
        register.hear([], until: 0, notes: [])
        let notes = Self.tune()
        register = Self.run(notes, Self.sung(notes, octaves: -1, from: 0, to: 30), until: 30)
        let from = register.changes.first?.from ?? 0
        let moved = register.shifted(by: -0.08)
        XCTAssertEqual(moved.octave(at: from - 0.08), -1, "the phrase's first note, moved with it")
        XCTAssertEqual(moved.octave(at: from - 0.2), 0)
    }

    func testTheNextPhrase() {
        let notes = Self.tune()
        XCTAssertEqual(KaraokeGuideRegister.nextPhrase(in: notes, from: 0), 1)
        XCTAssertEqual(KaraokeGuideRegister.nextPhrase(in: notes, from: 1.2), 4)
        XCTAssertEqual(KaraokeGuideRegister.nextPhrase(in: notes, from: 100), 100, "past the end")
        // One long run with no rest: the next note.
        let legato = (0..<40).map { KaraokeTuneNote(start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.45, midi: 60) }
        XCTAssertEqual(KaraokeGuideRegister.nextPhrase(in: legato, from: 3.1), 3.5)
    }

    // MARK: Tidying a learned tune

    func testAnOctaveSlipIsMovedBackAndARealLeapIsKept() {
        // A run round A3, one short note heard an octave down.
        var notes: [KaraokeTuneNote] = [.init(start: 0, end: 0.4, midi: 57), .init(start: 0.5, end: 0.9, midi: 59),
                                        .init(start: 1.0, end: 1.3, midi: 48), .init(start: 1.4, end: 1.8, midi: 57),
                                        .init(start: 1.9, end: 2.3, midi: 55)]
        XCTAssertEqual(KaraokeTune.calm(notes).map(\.midi), [57, 59, 60, 57, 55])
        // A held note an octave up (a chorus's leap) stays where it is.
        notes[2] = .init(start: 1.0, end: 1.9, midi: 69)
        notes[3] = .init(start: 2.0, end: 2.4, midi: 57)
        notes[4] = .init(start: 2.5, end: 2.9, midi: 55)
        XCTAssertEqual(KaraokeTune.calm(notes).map(\.midi), [57, 59, 69, 57, 55])
    }

    func testScrapsJoinOrGoAndABreathIsBridged() {
        let notes: [KaraokeTuneNote] = [
            .init(start: 0, end: 0.5, midi: 60),
            .init(start: 0.55, end: 0.62, midi: 60.8),   // a scrap touching it, near its pitch: joins
            .init(start: 0.7, end: 1.2, midi: 62.2),
            .init(start: 1.28, end: 1.7, midi: 61.8),    // the same lane after a breath: one note
            .init(start: 3.0, end: 3.06, midi: 70),      // a scrap alone (nothing within 0.3 s): goes
            .init(start: 4.0, end: 4.5, midi: 64),
        ]
        let calm = KaraokeTune.calm(notes)
        XCTAssertEqual(calm.count, 3, "\(calm)")
        XCTAssertEqual(calm[0].start, 0)
        XCTAssertEqual(calm[0].end, 0.62, accuracy: 1e-9)
        XCTAssertEqual(calm[0].midi, 60)
        XCTAssertEqual(calm[1].start, 0.7)
        XCTAssertEqual(calm[1].end, 1.7, accuracy: 1e-9)
        XCTAssertEqual(calm[1].midi.rounded(), 62)
        XCTAssertEqual(calm[2].midi, 64)
    }

    /// The strip draws a learned tune as phrases: a word the tune covers is
    /// one note at the median pitch heard in it, a run on one syllable is
    /// drawn as heard, a word heard too little is left alone, and notes of
    /// one pitch in a row are one bar. A whole song's phrasing moves with
    /// it, and a short gap between notes of nearly one pitch is closed.
    func testALearnedTuneIsDrawnAsPhrasesOnItsWords() {
        let words: [ClosedRange<Double>] = [1.0...1.4, 1.45...1.9, 2.0...2.6, 3.0...3.5, 4.0...4.4]
        let heard: [KaraokeTuneNote] = [
            // Word 1: two stubs with a hole, near one pitch.
            .init(start: 1.02, end: 1.12, midi: 60.1), .init(start: 1.2, end: 1.36, midi: 59.8),
            // Word 2: the same pitch: one bar with word 1.
            .init(start: 1.5, end: 1.85, midi: 60.2),
            // Word 3: a run, 62 then 65: drawn as heard.
            .init(start: 2.0, end: 2.25, midi: 62), .init(start: 2.3, end: 2.6, midi: 65),
            // Word 4: heard for 0.1 s of 0.5: left alone.
            .init(start: 3.1, end: 3.2, midi: 67),
            // Word 5: one stub over most of it, a sliver past its end.
            .init(start: 4.05, end: 4.42, midi: 64),
        ]
        let bars = KaraokeTune.phrased(heard, words: words)
        XCTAssertEqual(bars.map { $0.midi.rounded() }, [60, 62, 65, 67, 64], "\(bars)")
        XCTAssertEqual(bars[0].start, 1.0, accuracy: 1e-9)
        XCTAssertEqual(bars[0].end, 1.9, accuracy: 1e-9, "two words on one pitch: one bar")
        XCTAssertEqual(bars[1].end, 2.25, accuracy: 1e-9)
        XCTAssertEqual(bars[3].start, 3.1, accuracy: 1e-9)
        XCTAssertEqual(bars[4].start, 4.0, accuracy: 1e-9)
        XCTAssertEqual(bars[4].end, 4.4, accuracy: 1e-9, "the sliver past the word goes")
        // Moved with the song, the phrasing moves as one.
        let moved = KaraokeTune.phrased(heard.map { .init(start: $0.start + 3, end: $0.end + 3, midi: $0.midi) },
                                        words: words.map { ($0.lowerBound + 3)...($0.upperBound + 3) })
        XCTAssertEqual(moved.count, bars.count)
        for (a, b) in zip(moved, bars) {
            XCTAssertEqual(a.start, b.start + 3, accuracy: 1e-9)
            XCTAssertEqual(a.end, b.end + 3, accuracy: 1e-9)
            XCTAssertEqual(a.midi, b.midi, accuracy: 1e-9)
        }
        // Without word times, only notes of one pitch in a row join.
        XCTAssertEqual(KaraokeTune.phrased(heard, words: []).map { $0.midi.rounded() }, [60, 62, 65, 67, 64])
        // Tidying closes a 0.2 s gap between notes of nearly one pitch, not
        // between two notes a semitone apart.
        let calm = KaraokeTune.calm([.init(start: 0, end: 0.5, midi: 60.2), .init(start: 0.7, end: 1.2, midi: 60.6),
                                     .init(start: 1.4, end: 1.9, midi: 61.6)])
        XCTAssertEqual(calm.count, 2, "\(calm)")
        XCTAssertEqual(calm[0].end, 1.2, accuracy: 1e-9)
    }

    func testAChartIsNotTidied() {
        let notes: [KaraokeTuneNote] = [.init(start: 0, end: 0.05, midi: 60), .init(start: 2, end: 2.5, midi: 62)]
        let chart = KaraokeTune(source: .chart, title: "", artist: "", duration: nil, notes: notes)
        XCTAssertEqual(chart.calmed(), chart)
        var learned = chart
        learned.source = .learned
        XCTAssertEqual(learned.calmed().notes.count, 1)
    }

    func testTheWindowKeepsTheNotesAheadInView() {
        // Nobody sings yet: the window starts on the notes ahead.
        var follow = KaraokeViewFollow()
        follow.step([], dt: 0.03, guide: 40...46)
        XCTAssertEqual(follow.centre, 43, accuracy: 1e-9)
        XCTAssertTrue(follow.started)
        // A voice an octave over them: the window sits between, both in view.
        let voice = KaraokeViewFollow.Voice(id: "a", index: 0, median: 55, head: 55)
        for _ in 0..<200 { follow.step([voice], dt: 0.03, guide: 40...46) }
        XCTAssertLessThanOrEqual(follow.low, 40)
        XCTAssertGreaterThanOrEqual(follow.high, 55)
        XCTAssertEqual(follow.chevrons, [], "the notes ahead are never a chevron")
        // Without notes ahead, the follow is as it was.
        var plain = KaraokeViewFollow()
        plain.step([voice], dt: 0.03)
        XCTAssertEqual(plain.centre, 55, accuracy: 1e-9)
    }
}
