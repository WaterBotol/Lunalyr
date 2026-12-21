import XCTest
@testable import VersoCustom

/// A song's tune known ahead: learning it, UltraStar charts, placing them,
/// keeping them, and the model's use of them.
@MainActor
final class KaraokeTuneTests: XCTestCase {
    private func store() -> KaraokeTuneStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KaraokeTuneTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return KaraokeTuneStore(folder: folder)
    }

    // MARK: Learning

    private func frames(_ from: Double, _ to: Double, _ midi: (Double) -> Double) -> [KaraokeMelody.Frame] {
        stride(from: from, to: to - 1e-9, by: 0.01).map {
            .init(time: $0, midi: midi($0), confidence: 1, confident: true, margin: -3)
        }
    }

    func testNotesAreLearnedFromWhatWasHeard() {
        // A held note with vibrato, a step, a breath, a leap, then a blip.
        var heard = frames(1, 2) { 60.2 + 0.5 * sin(2 * .pi * 5.6 * $0) }
        heard += frames(2, 2.5) { _ in 62.2 }
        heard += frames(3, 3.5) { _ in 62.2 }
        heard += frames(3.5, 4) { _ in 70.2 }
        heard += frames(5, 5.04) { _ in 50 }
        let notes = KaraokeTune.notes(heard, shift: 0.5)
        XCTAssertEqual(notes.map { $0.midi.rounded() }, [60, 62, 62, 70], "vibrato is one note; the blip is none: \(notes)")
        XCTAssertEqual(notes[0].start, 0.5, accuracy: 0.02, "in the player's time")
        XCTAssertEqual(notes[1].start, 1.5, accuracy: 0.1)
        XCTAssertEqual(notes[3].start, 3.0, accuracy: 0.02)
        XCTAssertEqual(notes[1].midi, 62.2, accuracy: 0.05, "the song's own tuning is kept")
        // Frames that weren't confident teach nothing.
        var unsure = heard
        for k in unsure.indices { unsure[k].confident = false }
        XCTAssertTrue(KaraokeTune.notes(unsure).isEmpty)
        XCTAssertTrue(KaraokeTune.notes([]).isEmpty)
    }

    // MARK: Charts

    static let text = """
    #TITLE:Neon Harbour
    #ARTIST:The Lanterns
    #BPM:300,5
    #GAP:1500
    : 0 4 0 Ne
    * 4 4 2 on
    : 8 2 4 ~
    F 12 4 0 hey
    - 20
    R 24 4 0  yo
    : 30 6 -3  night
    E
    : 99 4 0 after
    """

    /// USDB shows a chart as text: copied, it is kept for the song it was
    /// looked for, whatever the text calls it.
    func testACopiedChartIsAddedForItsSong() throws {
        let store = store()
        guard case .success(let chart) = store.addChart(text: "\r\n" + Self.text.replacingOccurrences(of: "\n", with: "\r\n"), as: ("夜の港", "ランタンズ"))
        else { return XCTFail("not added") }
        XCTAssertEqual(chart.title, "Neon Harbour")
        XCTAssertEqual(store.chartCount, 1)
        XCTAssertEqual(KaraokeMelodiesCopy.pasted(.success(chart), for: "Neon harbour"), "Chart added for “Neon harbour”.")
        XCTAssertEqual(KaraokeMelodiesCopy.pasted(.success(chart), for: "夜の港"),
                       "Chart added for “夜の港”. It calls the song “Neon Harbour”.")
        // Anything else copied adds nothing.
        for (text, why) in [("", KaraokeUltraStar.Failure.notAChart), ("夜の港", .notAChart), ("https://usdb.animux.de/", .notAChart),
                            ("#TITLE:A\n#BPM:300\nE", .notAChart), (String(repeating: "x", count: KaraokeUltraStar.maximumBytes + 1), .notAChart),
                            ("#TITLE:A\n#BPM:300\nF 0 4 0 a\nE", .noNotes)] {
            guard case .failure(let failure) = store.addChart(text: text, as: ("B", "C")) else { XCTFail("added \(text.prefix(40))"); continue }
            XCTAssertEqual(failure, why)
        }
        XCTAssertEqual(store.chartCount, 1)
    }

    func testAChartIsRead() throws {
        let chart = try KaraokeUltraStar.chart(Self.text)
        let beat = 60 / (300.5 * 4)
        XCTAssertEqual(chart.title, "Neon Harbour")
        XCTAssertEqual(chart.artist, "The Lanterns")
        XCTAssertEqual(chart.notes.map(\.midi), [60, 62, 64, 57], "rap and freestyle have no pitch; nothing after E")
        XCTAssertEqual(chart.notes[1].start, 1.5 + 4 * beat, accuracy: 1e-9)
        XCTAssertEqual(chart.notes[1].end, 1.5 + 8 * beat, accuracy: 1e-9)
        XCTAssertEqual(chart.phrases, [1.5, 1.5 + 24 * beat])
        XCTAssertEqual(chart.syllables.count, 5, "a held “~” is no new syllable")
        // Windows line ends, a byte-order mark, and an old encoding.
        let windows = Self.text.replacingOccurrences(of: "\n", with: "\r\n").replacingOccurrences(of: "Neon", with: "Néon")
        XCTAssertEqual(try KaraokeUltraStar.chart(Data([0xEF, 0xBB, 0xBF]) + Data(windows.utf8)).notes, chart.notes)
        let old = try KaraokeUltraStar.chart(XCTUnwrap(windows.data(using: .windowsCP1252)))
        XCTAssertEqual(old.title, "Néon Harbour")
        XCTAssertEqual(old.notes, chart.notes)
    }

    func testDuetsAndRelativeCharts() throws {
        let duet = "#TITLE:A\n#ARTIST:B\n#BPM:300\nP1\n: 0 4 0 a\n- 8\n: 10 4 1 b\nP2\n: 2 4 7 c\nE"
        XCTAssertEqual(try KaraokeUltraStar.chart(duet).notes.map(\.midi), [60, 67, 61], "both singers, in time order")
        let relative = "#TITLE:A\n#ARTIST:B\n#BPM:300\n#RELATIVE:yes\n: 0 4 0 a\n- 8 10\n: 0 4 1 b\n- 6 8\n: 1 4 2 c\nE"
        XCTAssertEqual(try KaraokeUltraStar.chart(relative).notes.map { ($0.start / 0.05).rounded() }, [0, 10, 19])
    }

    func testWhatIsNoChartIsRefused() {
        func failure(_ text: String) -> KaraokeUltraStar.Failure? {
            do { _ = try KaraokeUltraStar.chart(text); return nil } catch { return error as? KaraokeUltraStar.Failure }
        }
        XCTAssertEqual(failure("Dear diary"), .notAChart)
        XCTAssertEqual(failure(""), .notAChart)
        XCTAssertEqual(failure("- a list\n- of things"), .notAChart)
        XCTAssertEqual(failure("#TITLE:A\n: 0 4 0 a\nE"), .noTiming)
        XCTAssertEqual(failure("#TITLE:A\n#BPM:0\n: 0 4 0 a\nE"), .noTiming)
        XCTAssertEqual(failure("#TITLE:A\n#BPM:nan\n: 0 4 0 a\nE"), .noTiming)
        XCTAssertEqual(failure("#TITLE:A\n#BPM:300\nF 0 4 0 a\nE"), .noNotes)
        XCTAssertEqual(failure("#TITLE:A\n#BPM:300\n: 0 4 0 a\nB 8 200\nE"), .changesSpeed)
        XCTAssertNil(failure("#TITLE:A\n#BPM:300\n: x y z a\n: 1e99 4 0 b\n: 0 4 0 c\nE"), "a bad line is skipped")
    }

    // MARK: Placing a chart

    struct Random {
        var state: UInt64
        mutating func next(_ low: Double, _ high: Double) -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return low + (high - low) * Double(state >> 33) / Double(1 << 31)
        }
    }

    /// A song of `count` lines with irregular words, as lyrics.
    static func song(seed: UInt64, lines count: Int = 30, wordTimed: Bool = true) -> [LyricsFetcher.Line] {
        var random = Random(state: seed)
        var time = random.next(5, 20)
        return (0..<count).map { _ in
            let start = time
            var words: [LyricsFetcher.Word] = []
            for _ in 0..<Int(random.next(3, 9)) {
                let length = random.next(0.15, 0.7)
                words.append(.init(text: "la", start: time, end: time + length))
                time += length + random.next(0, 0.08)
            }
            let end = time
            time += random.next(0.2, 2.5)
            return .init(start: start, end: end, text: words.map(\.text).joined(separator: " "), words: words,
                         isInstrumental: false, wordTimed: wordTimed)
        }
    }

    /// Someone's chart of `lines`: `late` s later, `jitter` s off here and
    /// there, some words of two syllables, every `joined`th phrase run on.
    static func chart(of lines: [LyricsFetcher.Line], late: Double, jitter: Double, seed: UInt64 = 5,
                      joined: Int = 6) -> KaraokeTune {
        var random = Random(state: seed)
        var guide = KaraokeTune(source: .chart, title: "Song", artist: "Singer", duration: nil, notes: [])
        for (n, line) in lines.enumerated() {
            for (k, word) in line.words.enumerated() {
                let start = word.start + late + random.next(-jitter, jitter)
                if k == 0, n % joined != joined - 1 { guide.phrases.append(start) }
                guide.syllables.append(start)
                let middle = (start + word.end + late) / 2
                if random.next(0, 1) < 0.35 { guide.syllables.append(middle) }
                guide.notes.append(.init(start: start, end: max(start + 0.05, word.end + late), midi: 60 + Double(k % 5)))
            }
        }
        guide.phrases.sort()
        guide.syllables.sort()
        return guide
    }

    func testAChartOfTheSongIsPlacedWithinAFewHundredths() throws {
        for seed in 1...12 as ClosedRange<UInt64> {
            for wordTimed in [true, false] {
                let lines = Self.song(seed: seed, wordTimed: wordTimed)
                let chart = Self.chart(of: lines, late: Double(seed) * 2.1 - 13, jitter: 0.05, seed: seed)
                let fit = try XCTUnwrap(KaraokeChartFit.best(chart, on: KaraokeScoringSong(lines: lines)))
                XCTAssertTrue(fit.accepted, "seed \(seed), words \(wordTimed): \(fit)")
                XCTAssertEqual(fit.offset, 13 - Double(seed) * 2.1, accuracy: 0.05, "seed \(seed), words \(wordTimed)")
            }
        }
    }

    func testAnotherSongsChartIsNotUsed() throws {
        for seed in 1...20 as ClosedRange<UInt64> {
            for wordTimed in [true, false] {
                let other = Self.chart(of: Self.song(seed: seed + 100), late: 0, jitter: 0.03)
                let fit = try XCTUnwrap(KaraokeChartFit.best(other, on: KaraokeScoringSong(lines: Self.song(seed: seed, wordTimed: wordTimed))))
                XCTAssertFalse(fit.accepted, "seed \(seed), words \(wordTimed): \(fit)")
            }
        }
        // The same song at another speed (a live take) fits nowhere either.
        let lines = Self.song(seed: 3)
        var slower = Self.chart(of: lines, late: 0, jitter: 0)
        slower.phrases = slower.phrases.map { $0 * 1.04 }
        slower.syllables = slower.syllables.map { $0 * 1.04 }
        XCTAssertFalse(try XCTUnwrap(KaraokeChartFit.best(slower, on: KaraokeScoringSong(lines: lines))).accepted)
        XCTAssertNil(KaraokeChartFit.best(slower, on: KaraokeScoringSong(lines: Array(lines.prefix(3)))), "too little to go by")
    }

    // MARK: Keeping

    func testLearnedTunesAreKeptPerRecording() {
        let store = store()
        func guide(_ seconds: Double, duration: Double = 200) -> KaraokeTune {
            KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: duration,
                         notes: [.init(start: 10, end: 10 + seconds, midi: 60)])
        }
        XCTAssertTrue(store.keepLearned(guide(20)))
        XCTAssertTrue(store.keepLearned(guide(15)), "another listen")
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.listens.count, 2)
        XCTAssertEqual(store.learned(title: "neon harbour", artist: "The Lanterns", duration: 201)?.seconds ?? 0, 20, accuracy: 0.05,
                       "one listen fills in what the other missed")
        XCTAssertNil(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 240), "a music video: other timing")
        XCTAssertNil(store.learned(title: "Another", artist: "The Lanterns", duration: 200))
        XCTAssertTrue(store.keepLearned(guide(5, duration: 240)), "another version has its own")
        XCTAssertFalse(store.keepLearned(KaraokeTune(source: .learned, title: "x", artist: "y", duration: 9, notes: [])))
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.listens.count, 2, "the first one's stay")
        XCTAssertEqual(store.learnedCount, 2)
        XCTAssertEqual(KaraokeTuneStore(folder: store.folder).learnedCount, 2, "kept across launches")
        store.clear()
        XCTAssertEqual(store.learnedCount, 0)
        XCTAssertNil(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 240))
    }

    // MARK: Several listens

    /// Notes of a little tune, `late` seconds late.
    private func listen(_ late: Double = 0, skipping: Set<Int> = [], wrong: [Int: Double] = [:]) -> [KaraokeTuneNote] {
        let tune: [Double] = [60, 62, 64, 65, 67, 65, 64, 62, 60, 67]
        return tune.indices.filter { !skipping.contains($0) }.map {
            .init(start: 10 + Double($0) + late, end: 10.8 + Double($0) + late, midi: wrong[$0] ?? tune[$0])
        }
    }

    func testListensAreMergedIntoWhatTheyAgreeOn() {
        // Two: gaps are filled, and nothing is kept where they disagree.
        let two = KaraokeTune.merged([listen(skipping: [2]), listen(0.12, wrong: [5: 70])])
        XCTAssertEqual(two.map { $0.midi.rounded() }, [60, 62, 64, 65, 67, 64, 62, 60, 67])
        // Three, one 0.2 s late: an odd note out is outvoted, and one that
        // only a single listen heard stays (the others heard nothing there:
        // agreement only settles conflicts).
        var odd = listen(0.2, wrong: [4: 55])
        odd.append(.init(start: 25, end: 26, midi: 50))
        odd.append(.init(start: 30, end: 30.8, midi: 60))
        var others = [listen(), listen(0.02)]
        for index in others.indices { others[index].append(.init(start: 30, end: 30.8, midi: 60)) }
        let three = KaraokeTune.merged(others + [odd])
        XCTAssertEqual(three.map { $0.midi.rounded() }, [60, 62, 64, 65, 67, 65, 64, 62, 60, 67, 50, 60])
        XCTAssertEqual(three[0].start, 10.02, accuracy: 0.04, "on the middle listen's time")
        XCTAssertEqual(three[4].end - three[4].start, 0.8, accuracy: 0.06)
        // A listen that only covers the start has no say over the rest.
        let part = Array(listen().prefix(3))
        XCTAssertEqual(KaraokeTune.merged([part, part, listen()]).count, 10)
        XCTAssertEqual(KaraokeTune.merged([listen()]), listen())
        XCTAssertTrue(KaraokeTune.merged([]).isEmpty)
    }

    /// A listen with a skip in it has no say over what it skipped.
    func testASkippedPartIsNotHeardAsSilence() {
        // Two that skipped the middle (notes 3…6), and one that heard it all.
        let gaps = listen(skipping: [3, 4, 5, 6]), parts = [9.0, 12.9, 17.0, 21.0]
        XCTAssertEqual(KaraokeTune.merged(listens: [(gaps, parts), (gaps, parts), (listen(), [9, 21])]).count, 10)
        // Without their parts (older files) too: hearing nothing there
        // doesn't outvote a listen that heard it.
        XCTAssertEqual(KaraokeTune.merged([gaps, gaps, listen()]).count, 10)
        XCTAssertEqual(KaraokeTune.heardTwice([(gaps, parts), (listen(), [9, 21])]), [9...12.9, 17...21])
        XCTAssertEqual(KaraokeTune.heardTwice([(listen(), [9, 21])]), [])
    }

    /// The same part heard over and over doesn't make a song known, and the
    /// listens that fill in the rest aren't the ones dropped.
    func testASongIsKnownByWhatWasHeardOfIt() throws {
        let store = store(), sung = stride(from: 10.0, to: 190, by: 6).map { $0...($0 + 5) }
        func keep(_ from: Double, _ to: Double) {
            let notes = stride(from: from, to: to - 1, by: 1).map { KaraokeTuneNote(start: $0, end: $0 + 0.8, midi: 60) }
            XCTAssertTrue(store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200,
                                                        notes: notes, heard: [[from, to]])))
        }
        func wanting() -> [ClosedRange<Double>] {
            store.wanting(title: "Neon Harbour", artist: "The Lanterns", duration: 200, sung: sung)
        }
        XCTAssertEqual(wanting().count, sung.count, "never heard")
        for _ in 0..<3 { keep(0, 70) }
        XCTAssertEqual(wanting().count, sung.count)
        keep(0, 70)
        XCTAssertEqual(wanting().first?.lowerBound ?? 0, 70, accuracy: 6, "only the rest")
        keep(60, 200)
        XCTAssertFalse(wanting().isEmpty)
        keep(60, 200)
        XCTAssertEqual(wanting(), [], "all of it twice")
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.takes?.count, KaraokeTune.mostKept)
    }

    /// Listens a better way are tried until four that heard most of the
    /// song couldn't replace the old tune: partial plays don't count, and a
    /// listen the old way in between doesn't lose them.
    func testABetterWayIsTriedOnFullListensOnly() throws {
        let store = store(), sung = [10.0...190.0]
        func keep(_ to: Double, hearing: Int?) {
            store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200,
                                          notes: [.init(start: 10, end: min(to, 60), midi: 60)], hearing: hearing, heard: [[10, to]]))
        }
        func wanting() -> [ClosedRange<Double>] {
            store.wanting(title: "Neon Harbour", artist: "The Lanterns", duration: 200, hearing: KaraokeTune.stemHearing, sung: sung)
        }
        store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200,
                                      notes: [.init(start: 10, end: 150, midi: 60)], heard: [[10, 190]]))
        for _ in 0..<KaraokeTune.mostTakes { keep(40, hearing: KaraokeTune.stemHearing) }
        XCTAssertEqual(wanting(), sung, "four partial plays: still trying")
        keep(190, hearing: nil)
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.newer?.count,
                       KaraokeTune.mostTakes, "a listen the old way keeps the tries")
        for _ in 0..<KaraokeTune.mostTakes { keep(190, hearing: KaraokeTune.stemHearing) }
        XCTAssertEqual(wanting(), [], "four full ones that hold less: the old tune stays, and the song is known")
        XCTAssertNil(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.hearing)
    }

    /// A song learned by YIN on SCNet's vocal (hearing 2, the gentler gates)
    /// is learned again by SwiftF0 (3); its tune stays until SwiftF0's
    /// listens hold as much, and then they replace it.
    func testATuneHeardByYINIsHeardAgainBySwiftF0() throws {
        XCTAssertEqual(KaraokeTune.stemHearing, 3)
        XCTAssertEqual(KaraokeTune.yinStemHearing, 2)
        let store = store(), sung = [10.0...190.0]
        func tune(_ end: Double, hearing: Int) -> KaraokeTune {
            KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200,
                        notes: [.init(start: 10, end: end, midi: 60)], hearing: hearing, heard: [[10, 190]])
        }
        func kept() -> KaraokeTune? { store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200) }
        for _ in 0..<KaraokeTune.mostTakes { store.keepLearned(tune(150, hearing: KaraokeTune.yinStemHearing)) }
        XCTAssertEqual(store.wanting(title: "Neon Harbour", artist: "The Lanterns", duration: 200, hearing: KaraokeTune.yinStemHearing, sung: sung),
                       [], "known the old way")
        XCTAssertEqual(store.wanting(title: "Neon Harbour", artist: "The Lanterns", duration: 200, hearing: KaraokeTune.stemHearing, sung: sung),
                       sung, "heard again by SwiftF0")
        store.keepLearned(tune(100, hearing: KaraokeTune.stemHearing))
        XCTAssertEqual(kept()?.hearing, KaraokeTune.yinStemHearing, "a thinner listen waits")
        XCTAssertEqual(kept()?.seconds ?? 0, 140, accuracy: 0.05)
        XCTAssertEqual(kept()?.newerHearing, KaraokeTune.stemHearing)
        store.keepLearned(tune(160, hearing: KaraokeTune.stemHearing))
        XCTAssertEqual(kept()?.hearing, KaraokeTune.stemHearing, "one holding more replaces it")
        XCTAssertEqual(kept()?.seconds ?? 0, 150, accuracy: 0.05)
        XCTAssertNil(kept()?.newer)
    }

    func testListeningGoesOnWhileListensStillAddTune() throws {
        let store = store(), sung = stride(from: 10.0, to: 110, by: 10).map { $0...($0 + 8) }
        // Every listen hears the whole song, but finds a tune in one line.
        func keep(line: Int) {
            let at = 10 + Double(line) * 10
            let notes = stride(from: at, to: at + 8, by: 1).map { KaraokeTuneNote(start: $0, end: $0 + 0.9, midi: 60 + Double(line)) }
            XCTAssertTrue(store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200,
                                                        notes: notes, heard: [[0, 200]])))
        }
        func wanting() -> [ClosedRange<Double>] {
            store.wanting(title: "Neon Harbour", artist: "The Lanterns", duration: 200, sung: sung)
        }
        for line in 0..<4 { keep(line: line) }
        XCTAssertEqual(wanting(), Array(sung[4...]), "heard twice, but the tune is thin past the 4th line")
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.unchanged, 0)
        keep(line: 4)
        XCTAssertEqual(wanting().first, sung[5], "the 5th added a line")
        keep(line: 0)
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.unchanged, 1)
        XCTAssertFalse(wanting().isEmpty, "one listen that added nothing isn't the end")
        keep(line: 1)
        XCTAssertEqual(wanting(), [], "two in a row: what can be heard of it is heard")
        // A tune kept before listens were counted is heard again where thin.
        let old = store.folder.appendingPathComponent("old")
        try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
        let before = KaraokeTuneStore(folder: old)
        for line in 0..<4 { before.keepLearned(KaraokeTune(source: .learned, title: "x", artist: "y", duration: 200,
                                                           notes: [.init(start: 10 + Double(line) * 10, end: 18 + Double(line) * 10, midi: 60)],
                                                           heard: [[0, 200]])) }
        var tune = try XCTUnwrap(before.learned(title: "x", artist: "y", duration: 200))
        tune.unchanged = nil
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: old, includingPropertiesForKeys: nil).first)
        try JSONEncoder().encode(tune).write(to: file)
        XCTAssertEqual(KaraokeTuneStore(folder: old).wanting(title: "x", artist: "y", duration: 200, sung: sung).count, 6)
    }

    func testTheOddListenGoesOnceThereAreEnough() throws {
        let store = store()
        func keep(_ notes: [KaraokeTuneNote]) {
            store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200, notes: notes))
        }
        let junk = listen().map { KaraokeTuneNote(start: $0.start, end: $0.end, midi: $0.midi + 5) }
        keep(junk)
        for late in [0, 0.01, 0.02, 0.03, 0.04, 0.05] { keep(listen(late)) }
        let kept = try XCTUnwrap(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200))
        XCTAssertEqual(kept.takes?.count, KaraokeTune.mostKept)
        XCTAssertEqual(kept.takes?.contains(junk), false)
        XCTAssertEqual(kept.notes.map { $0.midi.rounded() }, listen().map(\.midi))
    }

    /// A saved note is three whole numbers; notes saved by name still load.
    func testNotesAreSavedSmallAndOldOnesStillLoad() throws {
        let old = #"{"source":"learned","title":"Neon Harbour","artist":"The Lanterns","duration":200,"phrases":[],"syllables":[],"notes":[{"start":12.345678,"end":12.9,"midi":60.12345}]}"#
        let read = try JSONDecoder().decode(KaraokeTune.self, from: Data(old.utf8))
        XCTAssertEqual(read.notes, [.init(start: 12.345678, end: 12.9, midi: 60.12345)])
        let again = try JSONDecoder().decode(KaraokeTune.self, from: JSONEncoder().encode(read))
        XCTAssertEqual(again.notes[0].start, 12.346, accuracy: 1e-9)
        XCTAssertEqual(again.notes[0].end, 12.9, accuracy: 1e-9)
        XCTAssertEqual(again.notes[0].midi, 60.12, accuracy: 1e-9)
        // A long song with many notes, heard four times: what the welcome says.
        let notes = (0..<500).map { k -> KaraokeTuneNote in
            let start = 10 + Double(k) * 0.4713
            return .init(start: start, end: start + 0.3071, midi: 55.1234 + Double(k % 17))
        }
        let whole = KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 245, notes: notes,
                                takes: Array(repeating: notes, count: 4))
        let bytes = try JSONEncoder().encode(whole).count
        print("ZZ tune file", bytes, "bytes")
        XCTAssertLessThan(bytes, 55_000)
    }

    func testLearningIsOnUnlessTurnedOff() throws {
        let suite = "LunalyrLearnTunes-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let options = KaraokeOptions(defaults: defaults)
        XCTAssertTrue(options.learnTunes)
        options.learnTunes = false
        XCTAssertFalse(KaraokeOptions(defaults: defaults).learnTunes, "an off stays off")
    }

    func testATuneSavedByBuild194StillLoads() throws {
        let store = store()
        XCTAssertTrue(store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200,
                                                    notes: listen())))
        let file = try XCTUnwrap(FileManager.default.contentsOfDirectory(at: store.folder, includingPropertiesForKeys: nil).first)
        try Data(#"{"source":"learned","title":"Neon Harbour","artist":"The Lanterns","duration":200,"phrases":[],"syllables":[],"notes":[{"start":10,"end":11,"midi":60}]}"#.utf8)
            .write(to: store.folder.appendingPathComponent(file.lastPathComponent.replacingOccurrences(of: "-200.json", with: ".json")))
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.notes.count, 1)
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.listens.count, 1)
        XCTAssertTrue(store.keepLearned(KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200,
                                                    notes: listen())))
        XCTAssertEqual(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.takes?.count, 2)
    }

    // MARK: Listens kept aside

    /// A song of 40 lines, one 2 s word each, 3 s apart.
    private var longSong: KaraokeScoringSong {
        KaraokeScoringSong(lines: (0..<40).map { index -> LyricsFetcher.Line in
            let start = 5 + Double(index) * 3
            return LyricsFetcher.Line(start: start, end: start + 2, text: "la",
                                      words: [LyricsFetcher.Word(text: "la", start: start, end: start + 2)],
                                      isInstrumental: false, wordTimed: true)
        })
    }

    func testAThinListenIsJudgedWorthKeepingAside() {
        let song = longSong, end = 130.0
        // Heard all along; a pitch only in the first `lines` lines.
        func heard(_ lines: Int) -> [KaraokeMelody.Frame] {
            frames(0, end) { 60 + Double(Int($0 / 3) % 5) }.map { frame in
                var frame = frame
                frame.confident = frame.time < 5 + Double(lines) * 3
                return frame
            }
        }
        func judged(_ lines: Int) -> (tune: KaraokeTune?, partial: KaraokeTune?, heard: Double, sung: Double) {
            KaraokeTune.judged(title: "a", artist: "b", duration: end, frames: heard(lines), song: song, shift: 0, framesShift: 0)
        }
        let thin = judged(4)
        XCTAssertNil(thin.tune, "8 s of 80 s sung is too little alone")
        XCTAssertGreaterThanOrEqual(thin.partial?.seconds ?? 0, KaraokeTune.leastPartial, "but it is kept aside")
        XCTAssertNil(KaraokeTune.learned(title: "a", artist: "b", duration: end, frames: heard(4), song: song, shift: 0,
                                         framesShift: 0).tune)
        XCTAssertNil(judged(1).partial, "a scrap is neither")
        XCTAssertNil(judged(1).tune)
        XCTAssertNotNil(judged(30).tune, "enough alone")
        XCTAssertNil(judged(30).partial)
        // Only a few seconds of the song heard at all: nothing to keep aside.
        let glimpse = Array(heard(40).prefix(1_500))
        XCTAssertNil(KaraokeTune.judged(title: "a", artist: "b", duration: end, frames: glimpse, song: song, shift: 0,
                                        framesShift: 0).partial)
    }

    /// A thin listen: the little tune three times over, `late` s late.
    private func thin(_ late: Double = 0, hearing: Int = 3, wrong: Double = 0) -> KaraokeTune {
        let notes = [0.0, 12, 24].flatMap { at in listen(late + at).map { KaraokeTuneNote(start: $0.start, end: $0.end, midi: $0.midi + wrong) } }
        var tune = KaraokeTune(source: .learned, title: "Neon Harbour", artist: "The Lanterns", duration: 200, notes: notes)
        tune.hearing = hearing
        return tune
    }

    private func asideFiles(_ store: KaraokeTuneStore) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: store.folder.path)) ?? []).filter { $0.hasPrefix("aside-") }
    }

    func testThinListensBecomeTheTuneOnceTwoAgree() {
        let store = store()
        XCTAssertEqual(store.keepPartial(thin()), .waiting(1))
        XCTAssertNil(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200), "one alone isn't the tune")
        XCTAssertEqual(store.learnedCount, 0)
        XCTAssertEqual(asideFiles(store).count, 1)
        // The next launch: the listen aside is still there to agree with.
        let again = KaraokeTuneStore(folder: store.folder)
        XCTAssertEqual(again.keepPartial(thin(0.05)), .agreed(2))
        let tune = again.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)
        XCTAssertEqual(tune?.listens.count, 2)
        XCTAssertEqual(tune?.hearing, 3)
        XCTAssertEqual(tune?.notes.count, 30)
        XCTAssertEqual(again.learnedCount, 1)
        XCTAssertTrue(asideFiles(again).isEmpty, "nothing left aside")
        // With the tune kept, a thin listen adds to it.
        XCTAssertEqual(again.keepPartial(thin(0.02)), .added)
        XCTAssertEqual(again.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 201)?.listens.count, 3)
    }

    func testThinListensThatDisagreeStayAside() {
        let first = store()
        let other = store()
        XCTAssertEqual(first.keepPartial(thin()), .waiting(1))
        XCTAssertEqual(first.keepPartial(thin(wrong: 3)), .waiting(2), "a third apart: not the same tune")
        XCTAssertNil(first.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200))
        XCTAssertEqual(first.keepPartial(thin(0.03)), .agreed(3), "two of three agree")
        XCTAssertEqual(first.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 200)?.notes.map { $0.midi.rounded() }.prefix(3),
                       [60, 62, 64])
        // Heard another way: the listens aside before don't count.
        XCTAssertEqual(other.keepPartial(thin(hearing: 2)), .waiting(1))
        XCTAssertEqual(other.keepPartial(thin(hearing: 3)), .waiting(1))
        XCTAssertEqual(other.keepPartial(KaraokeTune(source: .learned, title: "x", artist: "y", duration: 9, notes: [])), .failed)
        // At most `mostTakes` stay aside, the newest.
        for wrong in 1...5 { other.keepPartial(thin(wrong: Double(wrong) * 2)) }
        XCTAssertEqual(asideFiles(other).count, 1)
        other.clear()
        XCTAssertTrue(asideFiles(other).isEmpty, "cleared with the rest")
    }

    func testListensAgreeOnWhatBothHeard() {
        let same = KaraokeTune.agreement([listen(), listen(0.1)])
        XCTAssertEqual(same.shared, 8, accuracy: 0.3)
        XCTAssertEqual(same.share, 1, accuracy: 0.02)
        let apart = KaraokeTune.agreement([listen(), listen(wrong: [0: 63, 1: 65, 2: 67, 3: 68, 4: 70])])
        XCTAssertEqual(apart.share, 0.5, accuracy: 0.05)
        XCTAssertEqual(KaraokeTune.agreement([listen()]).shared, 0)
        XCTAssertEqual(KaraokeTune.agreement([Array(listen().prefix(2)), Array(listen().suffix(2))]).shared, 0, "nothing heard by both")
    }

    func testTheLogSaysWhatBecameOfAThinListen() {
        let partial = thin()
        XCTAssertEqual(KaraokeLog.tuneText((nil, 24, 120), saved: false, while: "x", aside: .waiting(1), partial: partial),
                       "tune heard while x: 30 notes, 24 s of 120 s of singing; too little alone, kept aside (1 of them so far)")
        XCTAssertTrue(KaraokeLog.tuneText((nil, 24, 120), saved: true, while: "x", aside: .agreed(2), partial: partial)
            .hasSuffix("too little alone, but 2 listens kept aside agree: saved"))
        XCTAssertTrue(KaraokeLog.tuneText((nil, 24, 120), saved: true, while: "x", aside: .added, partial: partial)
            .hasSuffix("merged into the tune kept"))
    }

    func testOnlyTheLinesOwnStretchesAreLearned() {
        let song = KaraokeScoringSong(lines: KaraokeScoringTests.song)
        let end = (song.lines.last?.end ?? 0) + 30
        // A voice and a synth lead that never stops, the lyrics 0.2 s ahead.
        let found = KaraokeTune.learned(title: "a", artist: "b", duration: end, frames: frames(0, end) { _ in 60 },
                                        song: song, shift: 0.2, framesShift: 0)
        XCTAssertLessThanOrEqual(found.tune?.notes.last?.end ?? .infinity, song.lines.last!.end - 0.2 + KaraokeTune.lineTail + 0.02)
        XCTAssertGreaterThanOrEqual(found.tune?.notes.first?.start ?? -1, song.lines[0].start - 0.2 - KaraokeTune.lineLead - 0.02)
        XCTAssertNil(KaraokeTune.learned(title: "a", artist: "b", duration: end, frames: frames(0, end) { _ in 60 },
                                         song: KaraokeScoringSong(lines: []), shift: 0, framesShift: 0).tune, "no timed lyrics")
    }

    func testChartsAreAddedFromFilesAndFolders() throws {
        let store = store()
        let source = FileManager.default.temporaryDirectory.appendingPathComponent("Charts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: source) }
        // A folder per song, as UltraStar libraries keep them.
        let song = source.appendingPathComponent("The Lanterns - Neon Harbour")
        try FileManager.default.createDirectory(at: song, withIntermediateDirectories: true)
        try Data(Self.text.utf8).write(to: song.appendingPathComponent("a.txt"))
        try Data("Dear diary".utf8).write(to: source.appendingPathComponent("b.txt"))
        try Data("not looked at".utf8).write(to: source.appendingPathComponent("c.md"))
        let result = store.addCharts([source])
        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(result.problems, ["b.txt isn’t an UltraStar chart"])
        XCTAssertEqual(store.chartCount, 1)
        XCTAssertEqual(store.charts(title: "Neon Harbour (2011 Remaster)", artist: "The Lanterns").count, 1)
        XCTAssertTrue(store.charts(title: "Neon Harbour", artist: "Someone Else").isEmpty)
        XCTAssertTrue(store.charts(title: "Harbour", artist: "The Lanterns").isEmpty)
        // Added for the song playing: a title spelled another way.
        XCTAssertEqual(store.addCharts([song.appendingPathComponent("a.txt")], as: ("夜の港", "ランタンズ")).added, 1)
        XCTAssertEqual(store.charts(title: "夜の港", artist: "ランタンズ").count, 1)
        XCTAssertEqual(store.chartCount, 2)
    }

    func testTheControlsSayWhatHappened() {
        typealias Copy = KaraokeMelodiesCopy
        XCTAssertNil(Copy.count(learned: 0, charts: 0))
        XCTAssertEqual(Copy.count(learned: 12, charts: 1), "12 learned, 1 chart")
        XCTAssertEqual(Copy.added((2, [])), "2 charts added.")
        XCTAssertEqual(Copy.added((1, ["b.txt has no notes"])), "1 chart added. Not added: b.txt has no notes.")
        XCTAssertNil(Copy.status(.none))
        XCTAssertNotNil(Copy.status(.chartDoesNotFit(learned: true)))
    }

    // MARK: Judging

    func testLearnedNotesFillInWhereNothingWasHeard() {
        let guide = KaraokeTune(source: .learned, title: "", artist: "", duration: 60,
                                 notes: [.init(start: 1, end: 2, midi: 60), .init(start: 5, end: 6, midi: 64)])
        let heard = KaraokeMelody.Reference(frames: frames(1, 2) { _ in 61 })
        let filled = guide.reference(heard: heard)
        XCTAssertTrue(filled.frames(in: 1.1...1.9).allSatisfy { $0.midi == 61 }, "what was heard this time counts")
        XCTAssertTrue(filled.frames(in: 5.1...5.9).allSatisfy { $0.midi == 64 })
        XCTAssertEqual(filled.frames(in: 5.1...5.9).count, 80, accuracy: 2)
        var chart = guide
        chart.source = .chart
        XCTAssertTrue(chart.reference(heard: heard).frames(in: 1.1...1.9).allSatisfy { $0.midi == 60 }, "a chart stands alone")
        XCTAssertEqual(chart.reference(heard: nil).confidentCount, 200, accuracy: 2)
    }
}

/// The model learns a song's tune on one play and knows it on the next.
@MainActor
final class KaraokeTuneModelTests: XCTestCase {
    typealias Fake = KaraokeScoringTests.FakeInput
    var host = 0.0
    var inputs: [Fake] = []
    let music = FakeMusicSource()
    var position = 0.5
    var title = "Neon Harbour"

    private func make(_ store: KaraokeTuneStore, hearing: @escaping @MainActor () -> Bool = { false }) -> KaraokeScoringModel {
        music.permitted = true
        return KaraokeScoringModel(enabled: { true }, picks: { [KaraokeMicPick(uid: "mic")] },
                                   makeInput: { [unowned self] _ in let input = Fake(); self.inputs.append(input); return input },
                                   nowPlaying: { [unowned self] in
                                       KaraokeNowPlaying(title: self.title, artist: "The Lanterns", duration: 300, position: self.position)
                                   },
                                   hostNow: { [unowned self] in self.host }, music: music,
                                   makeSeparator: { KaraokeMelodyTests.PassThrough(rate: $0) }, micsAudible: hearing, guides: store)
    }

    /// Song time `time`, the lyrics 0.2 s ahead of the player.
    private func play(_ model: KaraokeScoringModel, at time: Double, song: String = "a") {
        host = time + 1000
        position = time - 0.2
        model.update(song: song, lines: KaraokeScoringTests.song, time: time, playing: true)
    }

    private func sing(_ model: KaraokeScoringModel, vocal: Bool, song: String) throws {
        play(model, at: 0.5, song: song)
        if vocal {
            let seconds = (KaraokeScoringTests.song.last?.end ?? 40) + 2, rate = 48_000.0
            let tone = (0..<Int(seconds * rate)).map { Float(0.2 * sin(2 * .pi * 392 * Double($0) / rate)) }
            music.play(tone, rate: rate, host: 1000)
        }
        let input = try XCTUnwrap(inputs.last)
        for frame in KaraokeScoringTests.perform(KaraokeScoringTests.song, .init()) {
            input.onFrame?(KaraokeInputFrame(hostTime: frame.time + 1000,
                                             reading: KaraokePitchReading(hz: frame.hz, clarity: 1, rms: frame.rms)))
        }
        model.drain()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }

    func testATuneHeardOnceIsKnownAheadTheNextTime() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KaraokeTuneModelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = KaraokeTuneStore(folder: folder)
        let model = make(store)
        try sing(model, vocal: true, song: "a")
        XCTAssertNil(model.live.guide, "nothing known the first time")
        XCTAssertEqual(model.guideStatus, .none)
        play(model, at: KaraokeScoringTests.lastLineGone + 0.1)
        let kept = try XCTUnwrap(store.learned(title: "Neon Harbour", artist: "The Lanterns", duration: 300))
        XCTAssertEqual(kept.median ?? 0, 67, accuracy: 0.1, "G4, as the record's vocal held")
        // Again, with no vocal in the sound: the notes are known, the strip
        // has them, and Pitch is judged by them.
        try sing(model, vocal: false, song: "b")
        XCTAssertEqual(model.guideStatus, .learned)
        let guide = try XCTUnwrap(model.live.guide)
        XCTAssertFalse(guide.isEmpty)
        XCTAssertEqual(guide[0].midi.truncatingRemainder(dividingBy: 12), 67.0.truncatingRemainder(dividingBy: 12), accuracy: 0.1)
        XCTAssertLessThanOrEqual(abs(guide[0].midi - model.live.view.centre), 14, "in the octave nearest the window")
        play(model, at: KaraokeScoringTests.lastLineGone + 0.1, song: "b")
        let score = try XCTUnwrap(model.result?.mics.first?.score)
        XCTAssertEqual(score.pitchDetail.melodyShare, 1)
        XCTAssertTrue(model.referenceNote().hasPrefix("the tune learned before was used; "), model.referenceNote())
        // Another song knows nothing.
        title = "Another"
        play(model, at: 0.5, song: "c")
        XCTAssertEqual(model.guideStatus, .none)
    }

    func testNothingIsLearnedWhileHearMicsPutsTheSingersInTheSound() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KaraokeTuneModelTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = KaraokeTuneStore(folder: folder)
        var hearing = false
        let model = make(store) { hearing }
        try sing(model, vocal: true, song: "a")
        hearing = true
        play(model, at: 20)
        hearing = false
        play(model, at: KaraokeScoringTests.lastLineGone + 0.1)
        XCTAssertEqual(store.learnedCount, 0)
    }
}
