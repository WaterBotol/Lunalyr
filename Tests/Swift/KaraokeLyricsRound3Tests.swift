import AppKit
import CoreText
import SwiftUI
import XCTest
@testable import VersoCustom

/// Karaoke lyrics, round 3: duet parts from the lyrics (TTML `ttm:agent`,
/// Lyrics+'s singer), their colours, the readings choice, the rows' stack
/// spacing and voice-lit words.
final class KaraokeLyricsRound3Tests: XCTestCase {
    // MARK: Helpers

    private func line(_ text: String, _ start: Double, _ end: Double, tokens: [String]? = nil) -> LyricsFetcher.Line {
        let tokens = tokens ?? text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(tokens.count)
        let words = tokens.enumerated().map { index, token in
            LyricsFetcher.Word(text: token, start: start + Double(index) * step, end: start + Double(index + 1) * step - 0.02)
        }
        return LyricsFetcher.Line(start: start, end: end + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    private func ttml(_ body: String, agents: String) -> String {
        """
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" \
        xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word" xml:lang="en"><head><metadata>\
        \(agents)</metadata></head><body dur="1:00.000">\(body)</body></tt>
        """
    }

    private func paragraph(_ text: String, _ start: Int, agent: String?) -> String {
        let attribute = agent.map { " ttm:agent=\"\($0)\"" } ?? ""
        return "<p begin=\"\(start)\" end=\"\(start + 2)\"\(attribute)><span begin=\"\(start)\" end=\"\(start + 1)\">\(text)</span></p>"
    }

    private static let font: (CGFloat) -> CTFont = { KaraokeType.font(.lyric, size: $0) }
    private static let readingFont: (CGFloat) -> CTFont = { KaraokeType.font(.reading, size: $0) }

    @MainActor
    private func stage(_ lines: [LyricsFetcher.Line], at time: Double, look: KaraokeLook = .stage,
                       readings: [Int: [LyricsFetcher.Word]] = [:], translations: [Int: String] = [:],
                       reduceMotion: Bool = false, partColours: [Int: Color] = [:],
                       voice: KaraokeVoiceLight? = nil) -> KaraokeStage {
        KaraokeStage(lines: lines, readings: readings, schedule: KaraokeSchedule(lines: lines), time: time, look: look,
                     reduceMotion: reduceMotion, font: Self.font, readingFont: Self.readingFont,
                     cache: KaraokeTextCache(), translations: translations, partColours: partColours, voice: voice)
    }

    // MARK: Duet parts from TTML

    func testAppleAgentsBecomeMainDuetAndBothParts() {
        let xml = ttml("""
        <div begin="0" end="60">\(paragraph("One", 1, agent: "v1"))\(paragraph("Two", 4, agent: "v2"))\
        \(paragraph("Both", 7, agent: "v1000"))\(paragraph("Again", 10, agent: "v1"))</div>
        """, agents: #"<ttm:agent type="person" xml:id="v1"/><ttm:agent type="person" xml:id="v2"/><ttm:agent type="group" xml:id="v1000"/>"#)
        let lines = TTMLLyricParser.parse(xml, duration: 60)
        XCTAssertEqual(lines.map(\.text), ["One", "Two", "Both", "Again"])
        XCTAssertEqual(lines.map(\.part), [.main, .duet, .both, .main])
        XCTAssertTrue(LyricParts.hasParts(lines))
    }

    func testOneSingerIsNoParts() {
        let xml = ttml("<div>\(paragraph("One", 1, agent: "v1"))\(paragraph("Two", 4, agent: "v1"))</div>",
                       agents: #"<ttm:agent type="person" xml:id="v1"/>"#)
        let lines = TTMLLyricParser.parse(xml, duration: 60)
        XCTAssertEqual(lines.map(\.part), [nil, nil])
        XCTAssertFalse(LyricParts.hasParts(lines))
        // No agents at all, as most sources: no parts.
        let plain = TTMLLyricParser.parse(ttml("<div>\(paragraph("One", 1, agent: nil))</div>", agents: ""), duration: 60)
        XCTAssertEqual(plain.map(\.part), [nil])
    }

    func testTheFirstDeclaredPersonIsMainEvenWhenTheOtherSingsFirst() {
        let xml = ttml("<div>\(paragraph("Her", 1, agent: "v2"))\(paragraph("Him", 4, agent: "v1"))</div>",
                       agents: #"<ttm:agent type="person" xml:id="v1"/><ttm:agent type="person" xml:id="v2"/>"#)
        XCTAssertEqual(TTMLLyricParser.parse(xml, duration: 60).map(\.part), [.duet, .main])
    }

    func testADivsAgentReachesItsLinesAndAnUndeclaredGroupIsBoth() {
        let xml = ttml("""
        <div begin="0" end="6" ttm:agent="v1">\(paragraph("One", 1, agent: nil))</div>\
        <div begin="6" end="20" ttm:agent="v2">\(paragraph("Two", 7, agent: nil))\(paragraph("All", 10, agent: "v1000"))</div>
        """, agents: "")
        XCTAssertEqual(TTMLLyricParser.parse(xml, duration: 60).map(\.part), [.main, .duet, .both])
    }

    func testPartsByTheDeclaredTypeNotTheName() {
        let parts = LyricParts.parts(lines: ["lead", "crowd", "guest", nil],
                                     declared: [.init(id: "lead", type: "person"), .init(id: "crowd", type: "group"),
                                                .init(id: "guest", type: "person")])
        XCTAssertEqual(parts, [.main, .both, .duet, nil])
    }

    func testAPartLessCacheStillDecodesAndPartsRoundTrip() throws {
        let old = #"{"start":1,"end":2,"text":"Hi","words":[],"isInstrumental":false,"wordTimed":false}"#
        let decoded = try JSONDecoder().decode(LyricsFetcher.Line.self, from: Data(old.utf8))
        XCTAssertNil(decoded.part)
        var duet = decoded
        duet.part = .both
        let again = try JSONDecoder().decode(LyricsFetcher.Line.self, from: JSONEncoder().encode(duet))
        XCTAssertEqual(again.part, .both)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(decoded), as: UTF8.self).contains("part"),
                       "a line without a part writes none")
    }

    // MARK: Duet parts from Lyrics+

    private final class Node: URLProtocol {
        nonisolated(unsafe) static var body = ""
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func startLoading() {
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [:])!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
        override func stopLoading() {}
    }

    func testLyricsPlusSingersBecomeParts() async throws {
        Node.body = #"""
        {"type":"Line","metadata":{"source":"Apple","agents":{"v2":{"type":"person"},"v1":{"type":"person"},"v1000":{"type":"group"}}},
        "lyrics":[{"time":1000,"duration":1500,"text":"Mine","element":{"key":"L1","singer":"v1"}},
        {"time":3000,"duration":1500,"text":"Yours","element":{"key":"L2","singer":"v2"}},
        {"time":5000,"duration":1500,"text":"Ours","element":{"key":"L3","singer":"v1000"}},
        {"time":7000,"duration":1500,"text":"Odd","element":"not an object"}]}
        """#
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [Node.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let host = "kpoe-parts-\(UUID().uuidString.prefix(8).lowercased()).test"
        let hit = try await KPoeLyricsProvider.lookup(title: "Song", artist: "Artist", album: nil, duration: 60,
                                                      hosts: ["https://" + host], session: session)
        XCTAssertEqual(hit?.lines.map(\.text), ["Mine", "Yours", "Ours", "Odd"])
        XCTAssertEqual(hit?.lines.map(\.part), [.main, .duet, .both, nil])
    }

    // MARK: Duet colours

    private var duetSong: [LyricsFetcher.Line] {
        var lines = [line("one two", 4, 6), line("three four", 7, 9), line("five six", 10, 12), line("seven eight", 13, 15)]
        lines[1].part = .duet
        lines[2].part = .both
        lines[3].part = .main
        return lines
    }

    func testDuetAndBothLinesTakeTheDuetColourAndMainLinesKeepTheLooks() {
        let lines = duetSong
        let schedule = KaraokeSchedule(lines: lines)
        let coral = KaraokeRGB.coral.color
        let colours = KaraokeDuet.colours(lines, schedule: schedule, parts: .fromLyrics, duet: coral)
        XCTAssertEqual(colours.keys.sorted(), [1, 2], "the owner chose plain coral for lines both sing")
        XCTAssertEqual(colours[1], coral)
        XCTAssertTrue(KaraokeDuet.colours(lines, schedule: schedule, parts: .off, duet: coral).isEmpty)
    }

    func testAlternateLinesGivesTheBottomRowTheDuetColour() {
        let lines = [line("one", 4, 6), line("two", 7, 9), line("three", 10, 12),
                     LyricsFetcher.Line(start: 12.5, end: 20, text: "", words: [], isInstrumental: true),
                     line("four", 20, 22), line("five", 23, 25)]
        let schedule = KaraokeSchedule(lines: lines)
        let colours = KaraokeDuet.colours(lines, schedule: schedule, parts: .alternateLines, duet: .red)
        XCTAssertEqual(colours.keys.sorted(), [1, 5], "each verse starts on the main part")
        XCTAssertTrue(KaraokeDuet.colours(lines, schedule: schedule, parts: .fromLyrics, duet: .red).isEmpty,
                      "lyrics without parts are sung in one colour by default")
    }

    func testAPickedDuetColourIsKeptExactly() throws {
        let picked = KaraokeRGB(red: 0.2, green: 0.8, blue: 0.4)
        let back = try XCTUnwrap(KaraokeRGB(picked.color))
        XCTAssertEqual(back.red, 0.2, accuracy: 1e-6)
        XCTAssertEqual(back.green, 0.8, accuracy: 1e-6)
        XCTAssertEqual(back.blue, 0.4, accuracy: 1e-6)
        XCTAssertEqual(KaraokeRGB.coral, KaraokeRGB(red: 1.0, green: 0.43, blue: 0.36))
    }

    @MainActor
    func testADuetLineIsWipedInCoralAsPicked() throws {
        let lines = [line("HHHH HHHH", 1, 2)]
        let bitmap = try render(stage(lines, at: 2.5, partColours: [0: KaraokeRGB.coral.color]))
        let swatchRenderer = ImageRenderer(content: Rectangle().fill(KaraokeRGB.coral.color).frame(width: 8, height: 8))
        swatchRenderer.scale = 1
        guard let swatchImage = swatchRenderer.cgImage else { throw XCTSkip("no render") }
        let reference = try XCTUnwrap(NSBitmapImageRep(cgImage: swatchImage).colorAt(x: 4, y: 4)?.usingColorSpace(.sRGB))
        var coral = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let p = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if abs(p.redComponent - reference.redComponent) < 0.004,
                   abs(p.greenComponent - reference.greenComponent) < 0.004,
                   abs(p.blueComponent - reference.blueComponent) < 0.004 { coral += 1 }
            }
        }
        XCTAssertGreaterThan(coral, 50, "the sung letters are filled with coral exactly")
    }

    // MARK: Readings choice

    func testReadingsFollowSettingsUntilPickedAndKeepReplacing() {
        XCTAssertEqual(KaraokeReadingsMode.effective(nil, settings: .off), .off)
        XCTAssertEqual(KaraokeReadingsMode.effective(nil, settings: .below), .romanisation)
        XCTAssertEqual(KaraokeReadingsMode.effective(.translation, settings: .below), .translation)
        XCTAssertEqual(KaraokeReadingsMode.display(.both, settings: .off), .below, "romaji even with Settings' off")
        XCTAssertEqual(KaraokeReadingsMode.display(.translation, settings: .below), .off)
        XCTAssertEqual(KaraokeReadingsMode.display(.off, settings: .replace), .replace, "in place of the line, as today")
        XCTAssertEqual(LyricsViewModel.karaokeReadingDisplays([.off, .below], karaoke: true, picked: .romanisation),
                       [.below, .below])
        XCTAssertEqual(LyricsViewModel.karaokeReadingDisplays([.off], karaoke: false, picked: .both), [])
        XCTAssertTrue(KaraokeReadingsMode.both.romanises && KaraokeReadingsMode.both.translates)
        XCTAssertFalse(KaraokeReadingsMode.translation.romanises)
    }

    func testTranslationsComeFromTheSourceElseThisMacAndOnlyOnStageAndNeon() {
        var content = LyricSceneContent()
        content.lines = [line("夜空", 1, 2), line("星", 3, 4), line("月", 5, 6)]
        content.lines[0].translation = "Night sky"
        content.machineTranslations = [0: "ignored", 1: "Star"]
        XCTAssertEqual(LyricLayer.karaokeTranslations(content, mode: .both, look: .stage), [0: "Night sky", 1: "Star"])
        XCTAssertEqual(LyricLayer.karaokeTranslations(content, mode: .translation, look: .neon).count, 2)
        XCTAssertTrue(LyricLayer.karaokeTranslations(content, mode: .romanisation, look: .stage).isEmpty)
        XCTAssertTrue(LyricLayer.karaokeTranslations(content, mode: .both, look: .band).isEmpty, "Band shows romaji only")
        XCTAssertTrue(LyricLayer.karaokeTranslations(content, mode: .both, look: .scroll).isEmpty)
    }

    @MainActor
    func testTheChoicesAreRemembered() throws {
        let suite = "karaoke-r3-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let options = KaraokeOptions(defaults: defaults)
        XCTAssertNil(options.readings)
        XCTAssertEqual(options.duetParts, .fromLyrics)
        XCTAssertNil(options.duetColour)
        XCTAssertTrue(options.voiceLit)
        options.readings = .both
        options.duetParts = .alternateLines
        options.duetColour = KaraokeRGB(red: 0.1, green: 0.2, blue: 0.3)
        options.voiceLit = false
        let again = KaraokeOptions(defaults: defaults)
        XCTAssertEqual(again.readings, .both)
        XCTAssertEqual(again.duetParts, .alternateLines)
        XCTAssertEqual(again.duetColour, KaraokeRGB(red: 0.1, green: 0.2, blue: 0.3))
        XCTAssertFalse(again.voiceLit)
        again.readings = nil
        XCTAssertNil(KaraokeOptions(defaults: defaults).readings, "back to following Settings")
    }

    // MARK: Stack spacing (features README §1)

    private func rows(reading: Bool, translation: Bool, backing: Bool) -> (pitch: CGFloat, rows: [CGFloat]) {
        let stack = KaraokeStack(reading: reading, translation: translation, backing: backing)
        let plan = KaraokeStackPlan(stacks: [0: stack], spaced: reading || translation || backing)
        return (plan.pitch, KaraokeStage.baselines(height: 1080, type: 92, plan: plan, footInset: 0))
    }

    /// The features README's table, with its drops (0.62, 0.46).
    private func featuresPitch(reading: Bool, translation: Bool, backing: Bool) -> CGFloat {
        KaraokeStackPlan(stacks: [0: KaraokeStack(reading: reading, translation: translation, backing: backing,
                                                  readingDrop: 0.62, translationGap: 0.46)], spaced: true).pitch
    }

    func testRowsPartByTheSongsDeepestStack() {
        XCTAssertEqual(featuresPitch(reading: true, translation: false, backing: false), 1.85, accuracy: 1e-6)
        XCTAssertEqual(featuresPitch(reading: true, translation: false, backing: true), 2.24, accuracy: 1e-6)
        XCTAssertEqual(featuresPitch(reading: true, translation: true, backing: false), 2.08, accuracy: 1e-6)
        XCTAssertEqual(featuresPitch(reading: true, translation: true, backing: true), 2.73, accuracy: 1e-6)
        // With the rounded faces' drops (0.64, 0.48), at 1080p.
        let romaji = rows(reading: true, translation: false, backing: false)
        XCTAssertEqual(romaji.pitch, 1.85, accuracy: 1e-6, "romaji only: the pitch is unchanged")
        XCTAssertEqual(romaji.rows[0], 759.1, accuracy: 0.5)
        XCTAssertEqual(romaji.rows[1], 929.3, accuracy: 0.5)
        let backed = rows(reading: true, translation: false, backing: true)
        XCTAssertEqual(backed.pitch, 2.26, accuracy: 1e-6)
        XCTAssertEqual(backed.rows[0], 670.8, accuracy: 0.5)
        XCTAssertEqual(backed.rows[1], 878.7, accuracy: 0.5)
        XCTAssertEqual(rows(reading: true, translation: true, backing: false).pitch, 2.12, accuracy: 1e-6)
        let deepest = rows(reading: true, translation: true, backing: true)
        XCTAssertEqual(deepest.pitch, 2.77, accuracy: 1e-6)
        XCTAssertEqual(deepest.rows[0], 577.0, accuracy: 0.5)
        XCTAssertEqual(deepest.rows[1], 831.8, accuracy: 0.5)
        let plain = rows(reading: false, translation: false, backing: false)
        XCTAssertEqual(plain.rows, KaraokeStage.baselines(height: 1080, type: 92, readings: false, footInset: 0),
                       "a song with nothing under its lines sits as before")
    }

    func testTheBackingLineClearsTheNextRowsCapitals() {
        for (reading, translation) in [(true, false), (false, true), (true, true), (false, false)] {
            let stack = KaraokeStack(reading: reading, translation: translation, backing: true)
            let plan = KaraokeStackPlan(stacks: [0: stack], spaced: true)
            // The next row's capitals and edge reach 0.84 type above its baseline.
            XCTAssertGreaterThanOrEqual(plan.pitch - stack.depth, 0.84, "\(reading) \(translation)")
        }
    }

    @MainActor
    func testTheSpacingIsTheSongsNotTheLinesOnScreen() {
        let lines = [line("夜空", 1, 2, tokens: ["夜空"]), line("星", 3, 4, tokens: ["星"]),
                     line("月 (月)", 30, 32, tokens: ["月", "(月)"])]
        let readings: [Int: [LyricsFetcher.Word]] = [0: [.init(text: "yozora", start: 1, end: 1.98)]]
        let early = stage(lines, at: 1.5, readings: readings).stackPlan()
        let late = stage(lines, at: 31, readings: readings).stackPlan()
        XCTAssertEqual(early, late)
        // Stage sets backing words on their own lane (KaraokeBackingLane),
        // so the deepest stack is the first line's reading, counted at 31 s too.
        XCTAssertEqual(late.depth, KaraokeStack(reading: true, translation: false, backing: false).depth,
                       accuracy: 1e-6, "the reading early in the song is counted at its end")
    }

    @MainActor
    func testTheReadingRowLeavesOutTheBackingWords() {
        let lead = line("遠い (揺れて)", 1, 3, tokens: ["遠い", "(揺れて)"])
        let readings: [Int: [LyricsFetcher.Word]] = [0: [.init(text: "tōi", start: lead.words[0].start, end: lead.words[0].end),
                                                         .init(text: "(yurete)", start: lead.words[1].start,
                                                               end: lead.words[1].end)]]
        let stage = stage([lead], at: 1.5, readings: readings)
        let entry = stage.schedule.entries[0]
        let shown = stage.readingWords(entry, line: stage.schedule.lead(entry, in: stage.lines))
        XCTAssertEqual(shown?.text, "tōi")
        // A reading written whole over the line is kept.
        let whole = KaraokeStage.leadReadings([.init(text: "tōi yurete", start: 1, end: 3)], backing: stage.schedule.backing[0])
        XCTAssertEqual(whole.count, 1)
    }

    func testBandMovesItsLineUpOnlyForADeepStack() {
        let top: CGFloat = 788, foot: CGFloat = 1080, type: CGFloat = 76
        let plain = KaraokeStackPlan(stacks: [0: KaraokeStack(reading: false, translation: false, backing: false)], spaced: false)
        XCTAssertEqual(KaraokeStage.bandMain(top: top, foot: foot, type: type, plan: plain), top + (foot - top) * 0.5)
        let deep = KaraokeStackPlan(stacks: [0: KaraokeStack(reading: true, translation: false, backing: true,
                                                             readingDrop: KaraokeStage.bandReadingDrop)], spaced: true)
        let main = KaraokeStage.bandMain(top: top, foot: foot, type: type, plan: deep)
        let next = top + (foot - top) * 0.82
        XCTAssertLessThan(main, top + (foot - top) * 0.5)
        // The stack's ink ends above the next line's capitals.
        XCTAssertLessThanOrEqual(main + deep.depth * type, next - KaraokeStage.bandNextShare * 0.84 * type)
    }

    // MARK: Readings motion (round2e e)

    @MainActor
    func testTheReadingsComeInAfterTheirLineAndRiseUnlessReduced() {
        let lines = [line("one two", 4, 6)]
        let moving = stage(lines, at: 0)
        let entry = moving.schedule.entries[0]
        func at(_ time: Double, reduce: Bool = false) -> KaraokeStage { stage(lines, at: time, reduceMotion: reduce) }
        let mid = entry.appear + 0.09
        XCTAssertGreaterThan(at(mid).subPresence(entry, order: 0), at(mid).subPresence(entry, order: 1))
        XCTAssertGreaterThan(at(mid).subPresence(entry, order: 1), at(mid).subPresence(entry, order: 2))
        XCTAssertGreaterThan(at(mid).subDrop(entry, order: 1, type: 92), 0)
        XCTAssertEqual(at(entry.appear + 0.31).subPresence(entry, order: 2), 1, accuracy: 1e-9)
        XCTAssertEqual(at(entry.appear + 0.31).subDrop(entry, order: 2, type: 92), 0, accuracy: 1e-9)
        XCTAssertEqual(at(mid, reduce: true).subPresence(entry, order: 2), KaraokeSchedule.presence(entry, at: mid))
        XCTAssertEqual(at(mid, reduce: true).subDrop(entry, order: 2, type: 92), 0)
        XCTAssertLessThanOrEqual(at(entry.appear - 0.01).subDrop(entry, order: 1, type: 92), KaraokeStage.subRise * 92 + 1e-9)
        // The stagger's tail still counts as movement.
        XCTAssertTrue(moving.schedule.moves(at: entry.appear + KaraokeSchedule.fadeIn + 0.1))
    }

    // MARK: Voice-lit maths (features README §3, round2e g)

    func testTheLevelMapsFromMinusFortyToMinusTenDecibels() {
        XCTAssertEqual(KaraokeVoiceLight.level(rms: pow(10, -40.0 / 20)), 0, accuracy: 1e-9)
        XCTAssertEqual(KaraokeVoiceLight.level(rms: pow(10, -10.0 / 20)), 1, accuracy: 1e-9)
        XCTAssertEqual(KaraokeVoiceLight.level(rms: pow(10, -25.0 / 20)), 0.5, accuracy: 1e-9)
        XCTAssertEqual(KaraokeVoiceLight.level(rms: 0), 0)
        XCTAssertEqual(KaraokeVoiceLight.level(rms: 1), 1)
    }

    func testTheGlowFollowsTheTable() {
        // Quiet, medium, loud: opacity 34 %, 54 %, 77 %; blur 8, 11, 14 px on 92 px type.
        for (level, opacity, blur) in [(0.2, 0.336, 8.1), (0.55, 0.539, 11.0), (0.95, 0.771, 14.3)] {
            XCTAssertEqual(KaraokeVoiceLight.glowOpacity(level), opacity, accuracy: 0.001)
            XCTAssertEqual(Double(KaraokeVoiceLight.glowRadius(level) * 92), blur, accuracy: 0.1)
        }
    }

    func testTheLevelRisesOnTheAttackAndFallsOnTheRelease() {
        var follower = KaraokeLevelFollower()
        follower.step(to: 0.12, at: 0)
        XCTAssertEqual(follower.level(at: 2), 0.12, accuracy: 1e-6)
        follower.step(to: 0.95, at: 2)
        // The storyboard's 0.32 / 0.78 / 0.94 at +20 / +100 / +250 ms.
        XCTAssertEqual(follower.level(at: 2.02), 0.32, accuracy: 0.05)
        XCTAssertEqual(follower.level(at: 2.10), 0.78, accuracy: 0.05)
        XCTAssertEqual(follower.level(at: 2.25), 0.94, accuracy: 0.02)
        let peak = follower.level(at: 2.45)
        follower.step(to: 0.20, at: 2.45)
        XCTAssertEqual(follower.level(at: 2.45), peak, accuracy: 1e-9, "a new sample never jumps")
        XCTAssertEqual(follower.level(at: 2.70), 0.20 + (peak - 0.20) * exp(-1), accuracy: 1e-9, "τ = 250 ms")
        // The same samples always give the same frame.
        var twin = KaraokeLevelFollower()
        twin.step(to: 0.12, at: 0); twin.step(to: 0.95, at: 2); twin.step(to: 0.2, at: 2.45)
        XCTAssertEqual(twin.level(at: 2.6), follower.level(at: 2.6))
    }

    @MainActor
    private func setText(_ lines: [LyricsFetcher.Line]) -> KaraokeText {
        let set = stage(lines, at: 0), entry = set.schedule.entries[0], lead = set.schedule.lead(entry, in: lines)
        return set.cache.text(lead.text, words: lead.words, start: entry.start, end: entry.end, size: 92, font: Self.font)
    }

    @MainActor
    func testTheWordBeingSungLightsAndItsGlowFades() throws {
        let text = setText([line("one two three", 4, 7)])
        let voice = KaraokeVoiceLight(level: 0.8)
        XCTAssertTrue(KaraokeStage.litWords(text, voice: voice, at: 3.9).isEmpty, "nothing before the first word")
        let lit = KaraokeStage.litWords(text, voice: voice, at: 5.5)
        XCTAssertEqual(lit.last?.index, 1)
        XCTAssertEqual(lit.last?.strength ?? 0, 0.8, accuracy: 1e-9)
        let after = try XCTUnwrap(KaraokeStage.litWords(text, voice: voice, at: text.words[2].end + 0.25).last)
        XCTAssertEqual(after.strength, 0.8 * exp(-1), accuracy: 1e-6, "the glow fades on the release")
        XCTAssertTrue(KaraokeStage.litWords(text, voice: voice, at: text.words[2].end + 2).isEmpty, "gaps light nothing")
        XCTAssertTrue(KaraokeStage.litWords(text, voice: KaraokeVoiceLight(level: 0), at: 5.5).isEmpty)
    }

    /// No word's glow snaps on or off as the next begins.
    @MainActor
    func testGlowsComeInAndGoWithoutAStep() {
        let text = setText([line("one two three", 4, 7)])
        let voice = KaraokeVoiceLight(level: 1)
        var last = [Int: Double](), largest = 0.0
        for frame in 0..<300 {
            var now = [Int: Double]()
            for lit in KaraokeStage.litWords(text, voice: voice, at: 3.9 + Double(frame) / 60) { now[lit.index] = lit.strength }
            for word in 0..<3 { largest = max(largest, abs((now[word] ?? 0) - (last[word] ?? 0))) }
            last = now
        }
        XCTAssertLessThan(largest, 0.25, "over at least a few frames, each way")
    }

    /// The glow lights what the sweep has passed, never the letters ahead.
    @MainActor
    func testTheGlowNeverRunsAheadOfTheSweep() throws {
        let lines = [line("HHHHHHHHHHHH", 1, 3)]
        let plain = try render(stage(lines, at: 2))
        let lit = try render(stage(lines, at: 2, voice: KaraokeVoiceLight(level: 1)))
        var furthest = 0, columns = [Int]()
        for x in 0..<plain.pixelsWide {
            let changed = (0..<plain.pixelsHigh).contains { y in
                guard let a = plain.colorAt(x: x, y: y), let b = lit.colorAt(x: x, y: y) else { return false }
                return b.blueComponent > a.blueComponent + 0.02 || b.greenComponent > a.greenComponent + 0.02
                    || b.redComponent > a.redComponent + 0.02
            }
            if changed { furthest = x; columns.append(x) }
        }
        let text = setText(lines)
        XCTAssertGreaterThan(columns.count, 20, "something lights")
        let set = stage(lines, at: 2)
        let size = CGSize(width: plain.pixelsWide, height: plain.pixelsHigh)
        let type = KaraokeStage.typeSize(height: size.height, scale: 1)
        let wipe = size.width * KaraokeStage.margin + text.wipe(at: 2) * type / 92
        XCTAssertLessThanOrEqual(CGFloat(furthest), wipe + 2, "\(set.look)")
    }

    func testVibratoIsReadFromTheNoteBeingHeld() {
        var state = KaraokeLiveState()
        state.voiced = true
        state.events = [KaraokeTechniqueEvent(kind: .vibrato, time: 10, noteStart: 9, rate: 6, extent: 30)]
        let light = KaraokeVoiceMeter.light(state: state, level: 0.5, at: 10.4, motion: true)
        XCTAssertEqual(light.vibrato, 0.5, accuracy: 1e-9)
        XCTAssertEqual(light.vibratoRate, 6)
        XCTAssertEqual(KaraokeVoiceMeter.light(state: state, level: 0.5, at: 13, motion: true).vibrato, 0, "long gone")
        state.voiced = false
        XCTAssertEqual(KaraokeVoiceMeter.light(state: state, level: 0.5, at: 10.4, motion: true).vibrato, 0)
    }

    @MainActor
    func testWithReduceMotionTheGlowOnlyAddsLight() throws {
        let lines = [line("HHHH HHHH", 1, 3)]
        let plain = try render(stage(lines, at: 2.5))
        var voice = KaraokeVoiceLight(level: 0.9, vibrato: 0.8)
        voice.motion = false
        let lit = try render(stage(lines, at: 2.5, voice: voice))
        var brighter = 0, darker = 0
        for y in 0..<plain.pixelsHigh {
            for x in 0..<plain.pixelsWide {
                guard let a = plain.colorAt(x: x, y: y), let b = lit.colorAt(x: x, y: y) else { continue }
                let before = [a.redComponent, a.greenComponent, a.blueComponent]
                let after = [b.redComponent, b.greenComponent, b.blueComponent]
                if zip(before, after).contains(where: { $1 < $0 - 0.01 }) { darker += 1 }
                if zip(before, after).contains(where: { $1 > $0 + 0.05 }) { brighter += 1 }
            }
        }
        XCTAssertEqual(darker, 0, "letter colours are never darkened")
        XCTAssertGreaterThan(brighter, 100, "the word being sung lights")
    }

    /// Words timed over each other: the wipe never leaps or goes back.
    @MainActor
    func testTheWipeRunsSmoothlyThroughOverlappingWords() {
        var sung = line("alpha bravo", 1, 3)
        sung.words[0].end = 2.6
        sung.words[1].start = 2.0
        sung.words[1].end = 3
        let text = setText([sung])
        var last = text.wipe(at: 1.001), largest: CGFloat = 0
        for frame in 1..<119 {
            let now = text.wipe(at: 1.001 + Double(frame) / 60)
            XCTAssertGreaterThanOrEqual(now, last)
            largest = max(largest, now - last)
            last = now
        }
        XCTAssertLessThan(largest, text.width * 0.1)
    }

    // MARK: Type tokens

    func testKaraokeTypeIsTheOwnersOptionA() {
        XCTAssertEqual(KaraokeType.edge, 0, "no outline")
        XCTAssertEqual(KaraokeType.shadowOpacity, 0.65)
        XCTAssertEqual(KaraokeType.shadowRadius, 0.07)
        XCTAssertEqual(KaraokeType.shadowDrop, 0.04)
        XCTAssertEqual(KaraokeType.Size.stage, 0.085)
        XCTAssertEqual(KaraokeType.Share.reading, 0.5)
        XCTAssertEqual(KaraokeType.Share.translation, 0.4)
        XCTAssertEqual(KaraokeType.face(for: .lyric).weight, .heavy)
        XCTAssertEqual(KaraokeType.face(for: .reading).weight, .bold)
        XCTAssertEqual(KaraokeType.face(for: .translation).weight, .semibold)
        XCTAssertEqual(KaraokeType.embolden["HiraMaruProN-W4"], 0.075)
        let lyric = CTFontCopyPostScriptName(KaraokeType.font(.lyric, size: 40)) as String
        XCTAssertTrue(lyric.contains("Rounded"), lyric)
        XCTAssertEqual(CTFontCopyPostScriptName(KaraokeFont.face(size: 40, hero: true)) as String, lyric)
        XCTAssertEqual(KaraokePainter.edge, KaraokeType.edge)
    }

    func testTheSongsLanguageComesFirstInTheCascade() {
        XCTAssertEqual(KaraokeType.script(of: ["君の名前を", "呼んでいる"]), .japanese)
        XCTAssertEqual(KaraokeType.script(of: ["노래방에서", "같이 불러"]), .korean)
        XCTAssertEqual(KaraokeType.script(of: ["我们一起唱这首歌", "这是我们的时间"]), .simplifiedChinese)
        XCTAssertEqual(KaraokeType.script(of: ["我們一起唱這首歌", "這是我們的時間"]), .traditionalChinese)
        XCTAssertEqual(KaraokeType.script(of: ["Sing it loud"]), .latin)
        XCTAssertEqual(KaraokeType.cascade(.lyric, script: .korean).first, "AppleSDGothicNeo-Heavy")
        XCTAssertEqual(KaraokeType.cascade(.lyric, script: .simplifiedChinese).first, "PingFangSC-Semibold")
        XCTAssertEqual(KaraokeType.cascade(.lyric, script: .traditionalChinese).first, "PingFangTC-Semibold")
        XCTAssertEqual(KaraokeType.cascade(.reading, script: .japanese).first, "HiraMaruProN-W4")
        // Kana drawn in the thickened Maru Gothic: wider ink, the same advance.
        let font = KaraokeType.font(.lyric, size: 92)
        let text = KaraokeText(text: "の", words: [], start: 0, end: 1, font: font)
        let plain = CTLineCreateWithAttributedString(NSAttributedString(string: "の", attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("HiraMaruProN-W4" as CFString, 92, nil),
        ]))
        let plainInk = CTLineGetBoundsWithOptions(plain, .useGlyphPathBounds).width
        XCTAssertGreaterThan(text.words[0].path.boundingBoxOfPath.width, plainInk + 92 * 0.05, "thickened 0.075 em")
    }

    @MainActor
    func testNoOutlineAndAShadowThatOnlyShadesThePicture() throws {
        // Unsung white over a white picture: with no edge, nothing dark
        // sits on or round the letters' own ink.
        let lines = [line("HHHH", 1, 3)]
        let view = stage(lines, at: 0).frame(width: 640, height: 360).background(Color.white)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw XCTSkip("no render") }
        let bitmap = NSBitmapImageRep(cgImage: image)
        var white = 0, dark = 0
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                guard let p = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let level = max(p.redComponent, p.greenComponent, p.blueComponent)
                if level > 0.99 { white += 1 } else if level < 0.5 { dark += 1 }
            }
        }
        XCTAssertEqual(dark, 0, "no outline: only the soft shadow, never a dark edge")
        XCTAssertGreaterThan(white, 640 * 360 / 2)
    }

    // MARK: Rendering

    @MainActor
    private func render(_ stage: KaraokeStage) throws -> NSBitmapImageRep {
        let view = stage.frame(width: 640, height: 360).background(Color.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw XCTSkip("no render") }
        return NSBitmapImageRep(cgImage: image)
    }
}
