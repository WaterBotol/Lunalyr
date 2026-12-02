import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// "Below lyrics" readings fill in syllable by syllable with the sung word
/// in every layout, not only the stage ones: Scattered, Editorial,
/// Constellation and Echo (one shaped run per glued word), the rolling
/// stages Spoken and Cutout (one rolling word per run), and lyric
/// cards. Each token keeps its share of its run's reading; the shares
/// written together are exactly the reading drawn before, so nothing
/// reads or measures differently, and each share shows as its token is
/// sung. Uses the real Apple Music lines of `StageReadingRevealTests`.
@MainActor
final class ReadingSyllableRevealTests: XCTestCase {
    static let lines = StageReadingRevealTests.lines
    static let options = RomanizationOptions.Snapshot(display: .below, language: .automatic, toneMarks: true,
                                                      preferSaved: true)
    static let readings = LyricRomanizer.readings(lines, options: options)
    static let font = Font.system(size: 20)

    /// The part of `ink` that has come in given `reveal` (nil: the whole
    /// reading). A share only previewed (a quarter) is not in yet.
    static func shown(_ ink: LyricReadingInk?, _ reveal: [Double]?) -> String {
        guard let ink else { return "" }
        guard let reveal = ink.revealing(reveal).reveal else { return ink.text }
        return zip(ink.shares, reveal).filter { $0.1 > 0.251 }.map(\.0.text).joined()
    }

    // MARK: The text is what it was

    /// For every line and every way a layout groups it (the line's runs,
    /// a constellation's phrases, a rolling stage's words), each run's
    /// shares written together are the reading `match` wrote on its first
    /// token before.
    func testSharesReadAsTheRunsReadingDid() {
        for (index, line) in Self.lines.enumerated() {
            let readings = Self.readings[index]
            let joined = LyricRuns.glue(line: line, words: line.words)
            for glue in [joined, LyricRuns.splittingWords(line.words, glue: joined),
                         LyricRuns.rollingGlue(line: line, words: line.words)] {
                let before = LyricReadingPairs.match(readings, to: line.words, glue: glue)
                let shares = LyricReadingPairs.shares(readings, to: line.words, glue: glue)
                for range in LyricRuns.ranges(glue, count: line.words.count) {
                    let tokens = Array(line.words[range])
                    let ink = LyricReadingInk(tokens: tokens, readings: shares, font: Self.font)
                    XCTAssertEqual(ink?.text, before[tokens[0].presentationID], "\(line.text) \(glue)")
                }
            }
        }
    }

    /// The reading draws at exactly the same size however much of it shows.
    func testAPartRevealedReadingMeasuresAsTheWholeOne() throws {
        let line = Self.lines[1]
        let glue = LyricRuns.glue(line: line, words: line.words)
        let shares = LyricReadingPairs.shares(Self.readings[1], to: line.words, glue: glue)
        let ink = try XCTUnwrap(LyricReadingInk(tokens: line.words, readings: shares, font: Self.font))
        func size(_ view: some View) throws -> CGSize {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 1
            return try XCTUnwrap(renderer.nsImage).size
        }
        let whole = try size(LyricReadingInk(text: ink.text, font: Self.font))
        for time in [18.0, 19.8, 20.7, 21.0, 22.0] {
            let reveal = ink.shareOpacities(at: time, reduceMotion: false)
            XCTAssertEqual(try size(ink.revealing(reveal)), whole, "at \(time)")
            XCTAssertEqual(try size(ink.revealing(reveal).wrapping(at: 120)),
                           try size(LyricReadingInk(text: ink.text, font: Self.font).wrapping(at: 120)))
        }
    }

    // MARK: Scattered, Editorial, Constellation, Echo

    /// The run's reading at `time`, as `ScatteredLyricText` draws it.
    private func scattered(line index: Int, composition: LyricComposition, at time: Double,
                           reduceMotion: Bool = false) -> [String] {
        let line = Self.lines[index]
        let glue = LyricRuns.glue(line: line, words: line.words)
        let key = ScatteredTypography.Key(words: line.words, baseSize: 60, style: .forLine(index), mood: .neutral,
            composition: composition, fontIdentity: LyricFontIdentity(settings: .shared),
            readings: LyricReadingPairs.shares(Self.readings[index], to: line.words, glue: glue),
            lineEnd: line.end, glue: glue)
        let layout = ScatteredTypography.layout(key, settings: .shared)
        let prepared = layout.words
        let next = prepared.firstIndex { $0.source.start > time }
        let states = prepared.map {
            ScatteredWordFrame.state($0, nextIndex: next, time: time, composition: composition,
                                     reduceMotion: reduceMotion)
        }
        let reveals = Settings.shared.revealsWords(in: composition)
        return layout.runs.map { run in
            let frame = ScatteredRunFrame.make(run, states: states, reveals: reveals, ink: .white, time: time,
                                               reduceMotion: reduceMotion)
            return frame.readingOpacity > 0 ? Self.shown(run.reading, frame.readingReveal) : ""
        }
    }

    /// あなたを思い出す is one shaped run; its reading fills in as 思, い,
    /// 出 and す are sung (19.56, 20.57, 20.92, 21.13).
    func testScatteredReadingFillsInWithItsRun() {
        for composition in [LyricComposition.scattered, .echo] {
            XCTAssertEqual(scattered(line: 1, composition: composition, at: 19.0), ["anata o"], "\(composition)")
            XCTAssertEqual(scattered(line: 1, composition: composition, at: 19.8), ["anata o omo"], "\(composition)")
            XCTAssertEqual(scattered(line: 1, composition: composition, at: 20.7), ["anata o omoi"], "\(composition)")
            XCTAssertEqual(scattered(line: 1, composition: composition, at: 21.0), ["anata o omoida"], "\(composition)")
            XCTAssertEqual(scattered(line: 1, composition: composition, at: 21.5), ["anata o omoidasu"], "\(composition)")
        }
        // Reduce Motion: a share is there from its onset, with no fade.
        XCTAssertEqual(scattered(line: 1, composition: .scattered, at: 20.50, reduceMotion: true), ["anata o omo"])
        XCTAssertEqual(scattered(line: 1, composition: .scattered, at: 20.55, reduceMotion: true), ["anata o omoi"])
    }

    /// A phrase sung over several words fills in over them too.
    func testScatteredReadingOfASharedPhrase() {
        XCTAssertEqual(scattered(line: 3, composition: .scattered, at: 27.8), ["wara"])
        XCTAssertEqual(scattered(line: 3, composition: .scattered, at: 28.4), ["waratte"])
        XCTAssertEqual(scattered(line: 3, composition: .scattered, at: 29.0), ["waratteta"])
    }

    /// A line set loose (Constellation parted it into fragments until it
    /// was merged into Scattered): each run's reading fills in with it.
    func testLooseRunsFillIn() {
        let early = scattered(line: 1, composition: .scattered, at: 19.8)
        let late = scattered(line: 1, composition: .scattered, at: 22.0)
        XCTAssertEqual(late.joined(separator: " "), "anata o omoidasu")
        XCTAssertTrue(early.contains { $0.hasSuffix("omo") }, "\(early)")
        XCTAssertFalse(early.joined().contains("omoi"), "\(early)")
    }

    /// Show next word: a word's reading previews with it, at its strength
    /// and over the same lead, and is handed over at the onset without a
    /// step. Inside a run, each character's share previews with it.
    func testAReadingPreviewsWithItsWord() throws {
        let settings = Settings.shared
        let saved = (settings.nextWordPreviewByStyle, settings.nextWordPreviewLead)
        defer { (settings.nextWordPreviewByStyle, settings.nextWordPreviewLead) = saved }
        settings.nextWordPreviewLead = 0.45
        let words = [LyricsFetcher.Word(text: "夜", start: 10, end: 11), .init(text: "空", start: 12, end: 13),
                     .init(text: "星", start: 13, end: 14)]
        for (ahead, composition) in [(true, LyricComposition.scattered), (true, .echo), (false, .scattered)] {
            for key in [LyricComposition.scattered.rawValue, LyricComposition.echo.rawValue, settings.wordControlsKey] {
                settings.nextWordPreviewByStyle[key] = ahead
            }
            for glue in [[false, false, false], [false, false, true]] {
                let readings = Dictionary(uniqueKeysWithValues: zip(words.map(\.presentationID), ["yoru", "sora", "hoshi"]))
                let layout = ScatteredTypography.layout(.init(words: words, baseSize: 60, style: .forLine(0), mood: .neutral,
                    composition: composition, fontIdentity: LyricFontIdentity(settings: settings), readings: readings,
                    glue: glue), settings: settings)
                /// The second word and its reading as drawn at `time`, and,
                /// glued, the third character and its share.
                func shown(_ time: Double) -> (word: Double, reading: Double, part: Double, share: Double) {
                    let next = words.firstIndex { $0.start > time }
                    let states = layout.words.map {
                        ScatteredWordFrame.state($0, nextIndex: next, time: time, composition: composition,
                                                 eligibleSince: $0.index > 0 ? words[$0.index - 1].start : -.infinity)
                    }
                    let frame = ScatteredRunFrame.make(layout.runs[1], states: states, reveals: true, ink: .white, time: time)
                    let reading = frame.presentation.opacity * frame.readingOpacity
                    return (states[1].frame.presentation.opacity, reading, states[2].frame.presentation.opacity,
                            reading * (frame.readingReveal?.last ?? 0))
                }
                XCTAssertEqual(shown(11.3).reading, 0, accuracy: 1e-6, "before the lead")
                if ahead {
                    XCTAssertEqual(shown(11.95).reading, 0.25, accuracy: 0.01, "previewed at a quarter")
                } else {
                    XCTAssertEqual(shown(11.95).reading, 0, accuracy: 1e-6, "Show next word is off")
                }
                var last = shown(11.4).reading
                for time in stride(from: 11.4, through: 14, by: 1.0 / 120) {
                    let now = shown(time)
                    XCTAssertEqual(now.reading, now.word, accuracy: 1e-6, "the reading is its word's strength at \(time)")
                    XCTAssertLessThan(abs(now.reading - last), 0.12, "no step at \(time)")
                    if glue[2] { XCTAssertEqual(now.share, now.part, accuracy: 0.01, "its share, as its character, at \(time)") }
                    last = now.reading
                }
            }
        }
    }

    /// A rolling word set as a run (窓辺に) previews, with its reading, as a
    /// single word does: its first character, then up from the onset with
    /// no step. A phrase given as one token still waits for its onset.
    func testARunOfUnspacedWordsPreviewsOnTheRollingStages() throws {
        let settings = Settings.shared
        let saved = (settings.nextWordPreviewByStyle, settings.nextWordPreviewLead)
        defer { (settings.nextWordPreviewByStyle, settings.nextWordPreviewLead) = saved }
        settings.nextWordPreviewLead = 0.45
        // An invented line.
        let words = [LyricsFetcher.Word(text: "青い", start: 10, end: 11), .init(text: "窓", start: 12, end: 12.3),
                     .init(text: "辺", start: 12.3, end: 12.6), .init(text: "に", start: 12.6, end: 13)]
        let readings = zip(words, ["aoi", "mado", "be", "ni"]).map { LyricsFetcher.Word(text: $1, start: $0.start, end: $0.end) }
        let line = LyricsFetcher.Line(start: 10, end: 13, text: "青い 窓辺に", words: words, isInstrumental: false, wordTimed: true)
        for composition in [LyricComposition.spoken, .cutout] {
            settings.nextWordPreviewByStyle[composition.rawValue] = true
            settings.nextWordPreviewByStyle[settings.wordControlsKey] = true
            let window = LyricLayerCache.rollingWindow(around: 0, lines: [line], romanized: [0: readings], time: 11.9,
                                                       lead: 1.2, display: .below)
            let prepared = SpokenTypography.prepare(.init(words: window.words, baseSize: 60, mood: .neutral,
                composition: composition, fontIdentity: LyricFontIdentity(settings: settings), readings: window.readings,
                parts: window.parts), settings: settings)
            let token = try XCTUnwrap(prepared.first { $0.source.text == "窓辺に" }, "\(prepared.map(\.source.text))")
            XCTAssertNotNil(token.reading)
            XCTAssertFalse(LyricRuns.isPreviewWord(token.source.text), "the run that had no preview")
            func shown(_ time: Double) -> Double {
                RollingTokenState.make(token, next: token.source.start > time ? token.index : nil, rank: 0, time: time,
                    composition: composition, baseSize: 60, stageWidth: 1200, intensity: 0, reduceMotion: false,
                    arrival: .glide, eligibleSince: 10, settings: settings).shown
            }
            XCTAssertEqual(shown(11.3), 0, accuracy: 1e-6)
            XCTAssertEqual(shown(11.95), 0.25, accuracy: 0.01, "\(composition)")
            var last = shown(11.4)
            for time in stride(from: 11.4, through: 13, by: 1.0 / 120) {
                let now = shown(time)
                XCTAssertGreaterThan(now, last - 0.01, "\(composition): no dip at \(time)")
                XCTAssertLessThan(now - last, 0.12, "\(composition): no step at \(time)")
                last = now
            }
            let phrase = LyricsFetcher.Word(text: "夕焼けの帰り道", start: 12, end: 13)
            XCTAssertEqual(WordPresentation.make(word: phrase, index: 1, nextIndex: 1, time: 11.95, composition: composition,
                                                 settings: settings).opacity, 0)
        }
    }

    /// A line-timed line's previewed first word shows its reading with it,
    /// and only its own; held as the line arrives, the line's own copy of
    /// both is hidden.
    func testALineTimedPreviewDrawsTheFirstReading() throws {
        let words = [LyricsFetcher.Word(text: "青い", start: 10, end: 11), .init(text: "窓", start: 11, end: 12)]
        func ink(_ readings: [TimedWordKey: String], first: Double?, hides: Bool = false) throws -> Int {
            let view = LyricLineView(words: words, time: 10.5, stageSize: CGSize(width: 600, height: 240), baseSize: 70,
                                     composition: .scattered, seed: 1, readings: readings, wordTimed: false,
                                     glue: [false, false], firstRunOnly: first, hidesFirstRun: hides)
                .frame(width: 600, height: 240).background(.black).environment(\.lyricInk, LyricInk())
            let renderer = ImageRenderer(content: view)
            let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            var total = 0
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: rep.pixelsWide, by: 2) where (rep.colorAt(x: x, y: y)?.brightnessComponent ?? 0) > 0.3 { total += 1 }
            }
            return total
        }
        // Clear readings of the same width keep the layout the same.
        let both = [words[0].presentationID: "aoi", words[1].presentationID: "mado"]
        let second = [words[1].presentationID: "mado"]
        XCTAssertGreaterThan(try ink(both, first: 1), try ink(second, first: 1), "the first word's reading shows with it")
        XCTAssertLessThan(try ink(both, first: nil, hides: true), try ink(both, first: nil))
        XCTAssertEqual(try ink(both, first: 1) + ink(both, first: nil, hides: true), try ink(both, first: nil), accuracy: 12,
                       "the held word and the rest make up the line, nothing twice")
    }

    /// The fade matches the stage layouts': a share is clear before its
    /// onset, fades in over `StageMotion.syllableFade`, then holds.
    func testShareFadesInAsAStageSyllableDoes() throws {
        let line = Self.lines[1]
        let shares = LyricReadingPairs.shares(Self.readings[1], to: line.words,
                                              glue: LyricRuns.glue(line: line, words: line.words))
        let ink = try XCTUnwrap(LyricReadingInk(tokens: line.words, readings: shares, font: Self.font))
        let onset = line.words[2].start
        func opacity(_ time: Double) -> Double { ink.shareOpacities(at: time, reduceMotion: false)?[2] ?? -1 }
        XCTAssertEqual(opacity(onset - 0.1), 0)
        XCTAssertGreaterThan(opacity(onset + 0.03), 0)
        XCTAssertLessThan(opacity(onset + 0.03), 1)
        XCTAssertEqual(opacity(onset + 0.5), 1, accuracy: 0.001)
        // A spelled syllable: a kana or Han part now waits faint from its
        // word's first syllable, which a reading never does.
        let stage = StageRun.Part(text: "i", start: onset, source: nil)
        let first = StageRun.Part(text: "omo", start: line.words[1].start, source: nil)
        XCTAssertEqual(opacity(onset + 0.05), StageRun.partOpacity(1, of: [first, stage], at: onset + 0.05),
                       accuracy: 0.0001)
    }

    // MARK: Spoken, Cutout

    /// The rolling word holding 思, and what of its reading shows at `time`.
    private func rolling(line index: Int, containing text: String, composition: LyricComposition,
                         at time: Double) throws -> (reading: String?, shown: String) {
        let line = Self.lines[index]
        let window = LyricLayerCache.rollingWindow(around: 0, lines: [line], romanized: [0: try XCTUnwrap(Self.readings[index])],
                                                   time: time, lead: 1.2, display: .below)
        let prepared = SpokenTypography.prepare(.init(words: window.words, baseSize: 60, mood: .neutral,
            composition: composition, fontIdentity: LyricFontIdentity(settings: .shared), readings: window.readings,
            parts: window.parts), settings: .shared)
        let token = try XCTUnwrap(prepared.first { $0.source.text.contains(text) })
        XCTAssertEqual(token.reading?.text, window.readings[token.source.presentationID], "the reading's text is unchanged")
        let reveal = RollingTokenState.partReveal(token, time: time, composition: composition, runOpacity: 1,
                                                  intensity: 0, reduceMotion: false)
        return (token.reading?.text, Self.shown(token.reading, token.reading?.shareOpacities(at: time, syllables: reveal,
                                                                                             reduceMotion: false)))
    }

    func testRollingWordsReadingFillsIn() throws {
        for composition in [LyricComposition.spoken, .cutout] {
            XCTAssertEqual(try rolling(line: 1, containing: "思", composition: composition, at: 19.8).shown, "omo")
            XCTAssertEqual(try rolling(line: 1, containing: "思", composition: composition, at: 20.7).shown, "omoi")
            XCTAssertEqual(try rolling(line: 1, containing: "思", composition: composition, at: 21.0).shown, "omoida")
            let done = try rolling(line: 1, containing: "思", composition: composition, at: 22.0)
            XCTAssertEqual(done.shown, done.reading)
        }
        XCTAssertEqual(try rolling(line: 3, containing: "笑", composition: .cutout, at: 28.4).shown, "waratte")
    }

    // MARK: Lyric cards

    /// Cards pair readings as the wallpaper does: by run in the stage
    /// layouts (each run its own reading), by share elsewhere.
    func testCardsPairReadingsAsTheWallpaperDoes() {
        let line = Self.lines[1]
        let stage = LyricCard.Animation(line: line, composition: .portal, mood: .neutral, seed: 0,
                                        romanized: Self.readings[1], display: .below)
        XCTAssertEqual(StageRun.make(stage.words, glue: stage.glue).map { StageLyricView.reading(of: $0, in: stage.readings) },
                       ["anata o", "omoidasu"])
        let scattered = LyricCard.Animation(line: line, composition: .scattered, mood: .neutral, seed: 0,
                                            romanized: Self.readings[1], display: .below)
        XCTAssertEqual(LyricReadingInk(tokens: scattered.words, readings: scattered.readings, font: Self.font)?.text,
                       "anata o omoidasu")
    }

    // MARK: Previews

    /// Scattered, Constellation and Cutout part-way through
    /// 思い出す, written to LUNALYR_READING_PREVIEWS (pass it as
    /// TEST_RUNNER_LUNALYR_READING_PREVIEWS=<dir>). Skipped otherwise.
    func testRenderReadingPreviews() throws {
        let environment = ProcessInfo.processInfo.environment
        guard let path = environment["LUNALYR_READING_PREVIEWS"] ?? environment["TEST_RUNNER_LUNALYR_READING_PREVIEWS"],
              !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_LUNALYR_READING_PREVIEWS=<dir> to render the reading previews")
        }
        let folder = URL(fileURLWithPath: path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let line = Self.lines[1]
        let readings = try XCTUnwrap(Self.readings[1])
        let stage = CGSize(width: 900, height: 360)
        let times = [19.2, 19.8, 20.7, 21.05, 21.8]
        for composition in [LyricComposition.scattered, .cutout] {
            let frames = times.map { time -> AnyView in
                let view: AnyView
                if composition.arrivalOnly {
                    let window = LyricLayerCache.rollingWindow(around: 0, lines: [line], romanized: [0: readings],
                                                               time: time, lead: 1.2, display: .below)
                    view = AnyView(LyricLineView(words: window.words, time: time, stageSize: stage, baseSize: 52,
                        composition: composition, seed: 7, readings: window.readings, lineEnd: line.end,
                        rollingHeightInTypeSizes: 6, following: window.following, ordinals: window.ordinals,
                        rollingLineEnds: window.lineEnds, parts: window.parts))
                } else {
                    let glue = LyricRuns.glue(line: line, words: line.words)
                    view = AnyView(LyricLineView(words: line.words, time: time, stageSize: stage, baseSize: 70,
                        composition: composition, seed: 1,
                        readings: LyricReadingPairs.shares(readings, to: line.words, glue: glue),
                        lineEnd: line.end, glue: glue))
                }
                return AnyView(ZStack {
                    LinearGradient(colors: [Color(red: 0.16, green: 0.1, blue: 0.3), Color(red: 0.05, green: 0.05, blue: 0.12)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                    view
                    Text("\(composition.title) · \(String(format: "%.2f", time)) s")
                        .font(.system(size: 16)).foregroundStyle(.white.opacity(0.6))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(8)
                }
                .frame(width: stage.width, height: stage.height)
                .clipped())
            }
            let sheet = VStack(spacing: 4) { ForEach(frames.indices, id: \.self) { frames[$0] } }
                .environment(\.lyricInk, LyricInk())
                .environment(\.colorScheme, .dark)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 1
            let image = try XCTUnwrap(renderer.cgImage)
            let data = try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
            try data.write(to: folder.appendingPathComponent("\(composition.rawValue).png"))
        }
    }
}
