import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// Text messages (`TextThread`, `TextThreadView`): the thread's model and
/// how it draws.
@MainActor
final class TextMessagesLayoutTests: XCTestCase {
    typealias Word = LyricsFetcher.Word

    static func words(_ text: String, at start: Double, step: Double = 0.3) -> [Word] {
        text.split(separator: " ").enumerated().map { i, part in
            Word(text: String(part), start: start + Double(i) * step, end: start + Double(i) * step + step * 0.85)
        }
    }

    static func flat(_ words: [Word]) -> [Bool] { [Bool](repeating: false, count: words.count) }

    static func message(_ text: String, at start: Double, line: Int = 0, liftsBacking: Bool = true,
                        symbols: Bool = true) -> [TextThread.Message] {
        let words = words(text, at: start)
        var plan = WordAccentPlan()
        if symbols {
            for word in words {
                if let symbol = LyricWordIcons.symbol(for: word.text) { plan.accents[word.presentationID] = WordAccent(symbol: symbol) }
            }
        }
        return TextThread.messages(line: line, words: words, glue: flat(words), wordTimed: true,
                                   liftsBacking: liftsBacking, accents: plan)
    }

    // MARK: Model

    func testBracketedBackingVocalsBecomeRepliesOfTheirOwn() {
        let messages = Self.message("Are you coming home (coming home)", at: 1)
        XCTAssertEqual(messages.count, 2)
        XCTAssertFalse(messages[0].backing)
        XCTAssertEqual(messages[0].words.map(\.text), ["Are", "you", "coming", "home"])
        XCTAssertTrue(messages[1].backing)
        XCTAssertEqual(messages[1].words.map(\.text), ["coming", "home"])
        XCTAssertNotEqual(messages[0].id, messages[1].id)
    }

    func testWithBackingVocalsOffTheBracketsStayInTheBubble() {
        let messages = Self.message("Stay (stay)", at: 1, liftsBacking: false)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0].words.map(\.text), ["Stay", "(stay)"])
    }

    func testGluedTokensJoinIntoOneBubbleWordWithTheirReading() {
        let tokens = ["夜", "空", "に", "消", "え", "た"].enumerated().map { i, t in
            Word(text: t, start: 1 + Double(i) * 0.2, end: 1.18 + Double(i) * 0.2)
        }
        let glue = [false, true, true, false, true, true]
        let readings = [tokens[0].presentationID: "yozora ni", tokens[3].presentationID: "kieta"]
        let messages = TextThread.messages(line: 3, words: tokens, glue: glue, wordTimed: true, liftsBacking: true,
                                           readings: readings)
        XCTAssertEqual(messages.count, 1)
        XCTAssertEqual(messages[0].words.map(\.text), ["夜空に", "消えた"])
        XCTAssertEqual(messages[0].words.map(\.reading), ["yozora ni", "kieta"])
        XCTAssertEqual(messages[0].words[0].start, 1)
        XCTAssertEqual(messages[0].words[0].end, tokens[2].end, accuracy: 1e-9)
    }

    /// Owner, 3 Dec: a bubble's romaji had double spaces between words and
    /// single ones inside them ("touku e  yu ku"), each share joined with a
    /// space on top of its own.
    func testABubblesRomajiIsSpacedByWordHoweverItIsTimed() {
        // An invented line.
        for pieces in [["窓", "を", "開", "け", "て"], ["窓を", "開けて"], ["窓", "を", "開けて"]] {
            let words = pieces.enumerated().map { Word(text: $1, start: 1 + Double($0) * 0.4, end: 1.4 + Double($0) * 0.4) }
            let line = LyricsFetcher.Line(start: 1, end: 4, text: pieces.joined(), words: words, isInstrumental: false, wordTimed: true)
            let options = RomanizationOptions.Snapshot(display: .below, language: .automatic, toneMarks: true, preferSaved: true)
            let glue = LyricRuns.glue(line: line, words: words)
            let pairs = LyricReadingPairs.shares(LyricRomanizer.readings([line], options: options)[0], to: words, glue: glue)
            let messages = TextThread.messages(line: 0, words: words, glue: glue, wordTimed: true, liftsBacking: true, readings: pairs)
            XCTAssertEqual(messages[0].words.map(\.reading), ["mado o akete"], "\(pieces)")
        }
    }

    /// Owner, 3 Dec: "for translations of other languages, make it reply to
    /// the original on the other side instead of being under it".
    func testATranslationRepliesFromAcrossItsLine() throws {
        let words = Self.words("I love you (love you)", at: 1)
        func build(_ translation: String?, _ words: [Word] = words) -> [TextThread.Message] {
            TextThread.messages(line: 0, words: words, glue: Self.flat(words), wordTimed: true,
                                liftsBacking: true, translation: translation)
        }
        let messages = build(" Je t’aime ")
        XCTAssertEqual(messages.map(\.translation), [nil, "Je t’aime", nil], "after its line, before a later backing reply")
        let reply = messages[1]
        XCTAssertEqual(Set(messages.map(\.id)).count, 3)
        XCTAssertEqual(TextThread.appear(reply), 1 + TextThread.translationDelay, accuracy: 1e-9)
        XCTAssertEqual(reply.quote, "I love you", "the line it answers over it, without the backing vocals")
        let japanese = TextThread.messages(line: 0, words: [Word(text: "窓を", start: 1, end: 2), Word(text: "開けて", start: 2, end: 3),
                                                            Word(text: "baby", start: 3, end: 4)],
                                           glue: [false, false, false], wordTimed: true, liftsBacking: true, translation: "Open it")
        XCTAssertEqual(japanese.last?.quote, "窓を開けて baby")
        XCTAssertNil(TextThread.reaction(for: reply))
        XCTAssertEqual(TextThread.size(of: reply, em: 40), 40 * TextThread.translationShare, "small beside the line")
        XCTAssertLessThan(TextThread.translationShare, 0.65)
        // A backing reply already there comes first.
        XCTAssertEqual(build("Je t’aime", Self.words("(ooh) I love you", at: 1)).map(\.part), [0, 1, TextThread.translationPart])
        // None for nothing, for a line said again, or for a line of backing vocals.
        XCTAssertEqual(build("  ").count, 2)
        XCTAssertEqual(build("I love you, love you!").count, 2)
        XCTAssertEqual(build("Oh", Self.words("(ooh)", at: 1)).count, 1)
        // Across from its line, whoever sings it.
        let song = [Self.songLine("dejé la puerta abierta", 0), Self.songLine("ya te escucho desde el mar", 2, part: .duet),
                    Self.songLine("después de tanto esperar", 12)]
        let sides = TextThread.sides(song)
        for (row, expected) in [[0, 1], [1, 0], [1, 0]].enumerated() {
            let line = song[row]
            let placed = TextThread.messages(line: row, words: line.words, glue: Self.flat(line.words), wordTimed: true,
                                             liftsBacking: true, translation: "said in English").map(sides.placed)
            XCTAssertEqual(placed.map { TextThreadView.side($0) }, expected, "row \(row)")
        }
        // It neither makes a typing bubble nor puts one off.
        let late = Self.message("after the break", at: 8, line: 1)
        XCTAssertEqual(TextThread.elements(build("Je t’aime") + late, typing: true, songStart: false),
                       [.message(0), .message(1), .message(2), .typing(from: words.last!.end + TextThread.typingDelay, to: 8 - 0.04),
                        .message(3)])
    }

    /// A translation with no spaces wraps into its bubble at the size of the rest.
    func testALongTranslationWithoutSpacesWraps() throws {
        let words = Self.words("hi", at: 1)
        func height(_ translation: String) throws -> Int {
            let rep = try Self.render(TextThread.messages(line: 0, words: words, glue: Self.flat(words), wordTimed: true,
                                                          liftsBacking: true, translation: translation), time: 5)
            return Self.violetPixels(rep)
        }
        // An invented line.
        XCTAssertGreaterThan(try height("窓をあけて海の音を聞きながら朝まで君の手紙を読んでいた夏の夜"), try height("窓をあけて") * 3)
    }

    func testOneReactionPerBubbleStrongestFirst() {
        // "light" is a weak match before the strong "tonight": the moon, not the bulb.
        let porch = Self.message("leave the porch light on tonight", at: 1)[0]
        XCTAssertEqual(TextThread.reaction(for: porch)?.symbol, "moon.fill")
        XCTAssertEqual(TextThread.reaction(for: porch)?.emoji, "🌙")
        XCTAssertEqual(TextThread.reaction(for: porch)?.start, porch.words.last?.start)
        // Two strong matches: the first sung.
        let phone = Self.message("my phone at midnight", at: 1)[0]
        XCTAssertEqual(TextThread.reaction(for: phone)?.symbol, "iphone")
        // Only a weak match: that one.
        XCTAssertEqual(TextThread.reaction(for: Self.message("in the light", at: 1)[0])?.symbol, "lightbulb.fill")
        // None without a symbol, none with Word symbols off, none on a backing reply.
        XCTAssertNil(TextThread.reaction(for: Self.message("on my way", at: 1)[0]))
        XCTAssertNil(TextThread.reaction(for: Self.message("love", at: 1, symbols: false)[0]))
        let replies = Self.message("home (home)", at: 1)
        XCTAssertNotNil(TextThread.reaction(for: replies[0]))
        XCTAssertNil(TextThread.reaction(for: replies[1]))
    }

    func testEveryWordSymbolHasAColourEmoji() {
        let symbols = Set(LyricWordIcons.strong.values).union(LyricWordIcons.weak.values)
            .union(LyricWordIcons.defaultSymbolList.map(\.symbol))
        let missing = symbols.filter { TextThread.emoji(for: $0) == nil }.sorted()
        XCTAssertEqual(missing, [], "Word symbols with no reaction emoji")
        XCTAssertEqual(TextThread.emoji(for: "house"), "🏠")
        XCTAssertEqual(TextThread.emoji(for: "house.fill"), "🏠")
        XCTAssertNil(TextThread.emoji(for: "custom.symbol.of.their.own"))
    }

    // MARK: Typing and timing

    func testTypingBubbleFillsALongGapBeforeTheSinger() {
        let first = Self.message("hello there", at: 1)
        let late = Self.message("after the break", at: 8, line: 1)
        let soon = Self.message("right away", at: 9.2, line: 2)
        let messages = first + late + soon
        let elements = TextThread.elements(messages, typing: true, songStart: false)
        XCTAssertEqual(elements.count, 4)
        guard case .typing(let from, let to) = elements[1] else { return XCTFail("no typing bubble in the gap") }
        XCTAssertEqual(from, first[0].end + TextThread.typingDelay, accuracy: 1e-9)
        XCTAssertEqual(to, TextThread.appear(late[0]), accuracy: 1e-9)
        // A short gap has none, and the Interludes setting off turns them off.
        XCTAssertFalse(elements[3...].contains { if case .typing = $0 { return true }; return false })
        XCTAssertEqual(TextThread.elements(messages, typing: false, songStart: false).count, 3)
    }

    func testBackingRepliesNeverGetATypingBubble() {
        let lead = Self.message("we wait", at: 1)
        let reply = [TextThread.Message(line: 1, part: 1, words: Self.message("ooh", at: 7)[0].words, backing: true, wordTimed: true)]
        let elements = TextThread.elements(lead + reply, typing: true, songStart: false)
        XCTAssertEqual(elements, [.message(0), .message(1)])
    }

    func testTheSongsLeadInShowsTheTypingBubble() {
        let messages = Self.message("first line", at: 12)
        XCTAssertEqual(TextThread.elements(messages, typing: true, songStart: true).first,
                       .typing(from: TextThread.typingDelay, to: TextThread.appear(messages[0])))
        XCTAssertEqual(TextThread.elements(messages, typing: true, songStart: false), [.message(0)])
    }

    func testTheFrameClockKnowsWhenTheDotsAreUp() {
        let a = StageLayoutVideoTests.line(Self.words("one two", at: 1))
        let b = StageLayoutVideoTests.line(Self.words("three four", at: 8))
        let lines = [a, b]
        let end = a.words.map(\.end).max()!
        XCTAssertFalse(TextThread.typing(lines, at: end + 0.1))
        XCTAssertTrue(TextThread.typing(lines, at: end + 1))
        XCTAssertTrue(TextThread.typing(lines, at: 7.5))
        XCTAssertFalse(TextThread.typing(lines, at: 9))
    }

    /// Owner, 3 Dec: "i dont like how they come in n out". It opens or flies
    /// in and glides to a stop: no bounce, no step from frame to frame, all
    /// but landed as its first word is sung, and exactly itself after that.
    func testABubbleGlidesInWithoutABounceAndSettles() {
        let messages = Self.message("hi", at: 2)
        for flies in [false, true] {
            let opens = TextThread.opens(messages[0], flies: flies)
            let sections = TextThread.Sections(leaves: [nil], flies: flies ? [0] : [])
            func pose(_ time: Double, still: Bool = false) -> TextThread.Pose {
                TextThread.pose(.message(0), messages: messages, time: time, reduceMotion: still, sections: sections)
            }
            XCTAssertFalse(pose(opens - 0.01).shown)
            XCTAssertEqual(pose(opens).opacity, 0)
            XCTAssertEqual(pose(opens).room, 0)
            var last = pose(opens)
            for step in 1...120 {
                let next = pose(opens + Double(step) / 120)
                XCTAssertGreaterThanOrEqual(next.width, last.width)
                XCTAssertLessThanOrEqual(next.width, 1)
                XCTAssertLessThanOrEqual(next.height, 1)
                XCTAssertGreaterThanOrEqual(next.room, last.room)
                XCTAssertLessThanOrEqual(abs(next.dropEms - last.dropEms), 0.45)
                last = next
            }
            XCTAssertEqual(pose(opens + 0.6), TextThread.Pose())
            // The first word is sung in a bubble that is there to read.
            let sung = pose(2)
            XCTAssertGreaterThan(sung.width, flies ? 0.97 : 0.9)
            XCTAssertGreaterThan(sung.open, 0.85)
            XCTAssertLessThan(abs(sung.tilt), 1.7)
            XCTAssertLessThan(abs(sung.out), 0.1)
            XCTAssertLessThan(sung.dropEms, 0.1)
            XCTAssertEqual(sung.opacity, 1)
            // Reduce Motion: a fade.
            let still = pose(opens + 0.05, still: true)
            XCTAssertEqual([still.width, still.height, still.tilt, still.out, still.drop, still.dropEms, still.blur], [1, 1, 0, 0, 0, 0, 0])
            XCTAssertLessThan(still.opacity, 1)
        }
    }

    /// At a new verse or chorus the old one's bubbles leave together, once
    /// they are sung, and the first new one flies in.
    func testASectionLeavesTogetherOnceItIsSung() throws {
        func at(_ text: String, _ start: Double, line: Int, chunk: Int) -> [TextThread.Message] {
            Self.message(text, at: start, line: line).map { var m = $0; m.chunk = chunk; return m }
        }
        let verse = at("one two three", 1, line: 0, chunk: 0) + at("four five six", 2, line: 1, chunk: 0)
        let chorus = at("seven eight", 4, line: 2, chunk: 1) + at("nine ten", 5, line: 3, chunk: 1)
        let messages = verse + chorus
        let sections = TextThread.sections(messages, songStart: true)
        XCTAssertEqual(sections.flies, [0, 2])
        let leave = try XCTUnwrap(sections.leave(0))
        XCTAssertEqual(leave, TextThread.appear(chorus[0]) - TextThread.leaveLead, accuracy: 1e-9)
        XCTAssertEqual(sections.leaves, [leave, leave, nil, nil])
        // Sung up to (or past) the chorus: not before its last word.
        let tight = TextThread.sections(at("one two three", 3.2, line: 0, chunk: 0) + chorus)
        XCTAssertEqual(try XCTUnwrap(tight.leave(0)), 3.2 + 0.855 + 0.04, accuracy: 1e-9)
        XCTAssertEqual(tight.flies, [1], "a thread picked up mid-song starts as it is")
        // Up, fading, and gone; from nothing, without a step.
        func pose(_ time: Double, still: Bool = false) -> TextThread.Pose {
            TextThread.pose(.message(1), messages: messages, time: time, reduceMotion: still, sections: sections)
        }
        XCTAssertEqual(pose(leave), TextThread.Pose())
        XCTAssertLessThan(pose(leave + 1 / 60.0).lift, 0.01)
        XCTAssertGreaterThan(pose(leave + TextThread.leaveSpan * 0.8).lift, 0.3)
        XCTAssertLessThan(pose(leave + TextThread.leaveSpan * 0.98).opacity, 0.02)
        XCTAssertFalse(pose(leave + TextThread.leaveSpan + 0.001).shown)
        XCTAssertEqual(pose(leave + 0.2, still: true).lift, 0)
        // A credit goes with the bubbles it came among, whatever its chunk,
        // and is spelled out first.
        let cue = LyricCreditCues.Cue(id: 0, text: "Written by Juniper Hale", start: 2.5, end: 5,
                                      words: LyricsFetcher.distributeWords(in: "Written by Juniper Hale", from: 2.5, to: 4.2))
        let credited = TextThread.sections(verse + TextThread.credits([cue]) + chorus)
        XCTAssertEqual(credited.leave(0), leave)
        XCTAssertGreaterThan(try XCTUnwrap(credited.leave(2)), 4.2)
        XCTAssertNil(credited.leave(3))
    }

    /// A line of a word or two, held, slams down now and then: landed as it
    /// is sung, and the bubbles over it are knocked, the nearest most.
    func testAShortHeldLineSlamsNowAndThen() {
        func line(_ text: String, _ index: Int, _ held: Double = 0.3) -> [TextThread.Message] {
            Self.message(text, at: 1 + Double(index) * 3, line: index).map { var m = $0; m.words[m.words.count - 1].end = m.words[m.words.count - 1].start + held; return m }
        }
        let messages = line("we keep dreaming under neon rain", 0) + line("leave the window open", 1) + line("stay", 2, 1.2) + line("hold on", 3, 1.2) + line("the road is patient tonight", 4)
            + line("and every map", 5) + line("oh", 6, 0.3) + line("go on", 7, 1) + line("stay", 8, 1.2)
        XCTAssertEqual(TextThread.slams(messages), [2, 7])
        var sections = TextThread.Sections(leaves: messages.map { _ in nil }); sections.slams = [2]
        func pose(_ index: Int, _ time: Double) -> TextThread.Pose { TextThread.pose(.message(index), messages: messages, time: time, reduceMotion: false, sections: sections) }
        let hit = messages[2].start
        XCTAssertGreaterThan(pose(2, hit - 0.12).width, 1.2)
        XCTAssertEqual(pose(2, hit).width, 1, accuracy: 1e-9)
        XCTAssertLessThan(pose(1, hit + 0.06).dropEms, -0.2)
        XCTAssertLessThan(pose(1, hit + 0.06).dropEms, pose(0, hit + 0.09).dropEms)
        XCTAssertEqual(pose(1, hit + 1).dropEms, 0, accuracy: 0.001)
        // Reduce Motion: neither.
        XCTAssertEqual(TextThread.pose(.message(1), messages: messages, time: hit + 0.06, reduceMotion: true, sections: sections).dropEms, 0)
    }

    /// The typing bubble grows into its message: the same place and size at
    /// the hand-over, no fade between them, and it does not fly in.
    func testTheTypingBubbleGrowsIntoItsMessage() {
        let messages = Self.message("hello there", at: 1) + Self.message("after the break", at: 8, line: 1).map { var m = $0; m.chunk = 1; return m }
        let elements = TextThread.elements(messages, typing: true, songStart: false)
        let sections = TextThreadView.sections(elements, messages: messages, songStart: false, docked: false, karaoke: false)
        XCTAssertEqual(sections.dots, [1]); XCTAssertFalse(sections.fliesIn(1))
        let opens = TextThread.opens(messages[1], flies: false)
        func pose(_ element: Int, _ time: Double) -> TextThread.Pose { TextThread.pose(elements[element], messages: messages, time: time, reduceMotion: false, sections: sections) }
        XCTAssertEqual(pose(1, opens - 0.001).opacity, 1, accuracy: 0.01); XCTAssertEqual(pose(1, opens + 0.001).opacity, 0)
        XCTAssertEqual(pose(2, opens + 0.001).opacity, 1); XCTAssertLessThan(pose(2, opens + 0.001).open, 0.01)
        XCTAssertEqual(pose(2, opens + 0.001).dropEms, 0)
    }

    /// Bubbles further up the thread start a moment later, and none is ever
    /// over the one under it by more than the gap between them.
    func testTheThreadMovesUpAsAChain() {
        let messages = Self.message("hello", at: 1) + Self.message("again", at: 4, line: 1)
        let opens = TextThread.opens(messages[1])
        func room(_ time: Double) -> Double { TextThread.pose(.message(1), messages: messages, time: time, reduceMotion: false).room }
        for step in 0...60 {
            let time = opens + Double(step) / 60
            XCTAssertLessThanOrEqual(room(time - TextThread.chainLag), room(time))
            // A bubble of one row is two ems: well inside a third of one.
            XCTAssertLessThan((room(time) - room(time - TextThread.chainLag)) * 2.1, 0.3)
        }
        XCTAssertFalse(TextThread.moving(.message(1), messages: messages, sections: .none, at: opens + 1))
    }

    /// The dots give up their room exactly as their bubble takes it, so the
    /// thread above doesn't hop between them.
    func testTheDotsHandTheirRoomToTheirBubble() {
        let messages = Self.message("hello there", at: 1) + Self.message("after the break", at: 8, line: 1).map { var m = $0; m.chunk = 1; return m }
        for sections in [TextThread.Sections.none, TextThread.sections(messages)] {
            let elements = TextThread.elements(messages, typing: true, songStart: false)
            XCTAssertEqual(elements.count, 3)
            for still in [false, true] {
                for step in 0...90 {
                    let time = 7.4 + Double(step) / 90
                    let rooms = elements[1...].map {
                        TextThread.pose($0, messages: messages, time: time, reduceMotion: still, sections: sections).room
                    }
                    XCTAssertEqual(rooms.reduce(0, +), 1, accuracy: 1e-9, "\(time)")
                }
            }
        }
    }

    /// Karaoke and the chat screen keep the sections before.
    func testOnlyTheLyricLayoutClearsASection() throws {
        func at(_ text: String, _ start: Double, line: Int, chunk: Int) -> [TextThread.Message] {
            Self.message(text, at: start, line: line, symbols: false).map { var m = $0; m.chunk = chunk; m.sent = chunk == 1; return m }
        }
        let messages = at("one two three four", 1, line: 0, chunk: 0) + at("five six", 4, line: 1, chunk: 1)
        func grey(karaoke: Bool = false, docked: Bool = false) throws -> Int {
            let painter = StageLayoutVideoTests.Painter(size: Self.stage, renderer: .image)
            defer { painter.close() }
            let rep = try painter.draw(
                TextThreadView(messages: messages, time: 6, stageSize: Self.stage, baseSize: 64, typing: false, karaoke: karaoke)
                    .background(Color.black)
                    .environment(\.textThreadDocked, docked)
                    .environment(\.lyricInk, LayoutColourMatrixTests.ink(.sungSweep))
                    .environment(\.lyricReduceMotion, false))
            return Self.singerColumns(rep).count
        }
        XCTAssertLessThan(try grey(), 5)
        XCTAssertGreaterThan(try grey(karaoke: true), 100)
        XCTAssertGreaterThan(try grey(docked: true), 100)
    }

    /// The thread's top edge: sharp below the zone, then blurrier the higher
    /// it is, all the way up, and gone at the top. Reduce Motion only fades.
    func testTheThreadBlursMoreAndMoreTowardsItsTop() throws {
        let edge = TextThread.TopEdge(zone: 200, fade: 60, radius: 12)
        /// How far one row swings between the stripes, 0 to 255.
        func swings(still: Bool) throws -> [Int: Int] {
            let painter = StageLayoutVideoTests.Painter(size: CGSize(width: 240, height: 300), renderer: .image)
            defer { painter.close() }
            let rep = try painter.draw(HStack(spacing: 0) {
                ForEach(0..<40, id: \.self) { i in Rectangle().fill(i % 2 == 0 ? Color.white : Color.black) }
            }.modifier(ThreadTopEdge(edge: edge, top: 0, still: still)).background(Color.black))
            var out: [Int: Int] = [:]
            for y in [1, 80, 110, 140, 250] {
                let row = try (60..<180).map { try Int(XCTUnwrap(rep.colorAt(x: $0, y: y)?.usingColorSpace(.sRGB)).greenComponent * 255) }
                out[y] = try XCTUnwrap(row.max()) - XCTUnwrap(row.min())
            }
            return out
        }
        let moving = try swings(still: false), still = try swings(still: true)
        XCTAssertGreaterThan(moving[250]!, 250)
        XCTAssertGreaterThan(moving[140]!, moving[110]!)
        XCTAssertGreaterThan(moving[110]!, moving[80]! + 20)
        XCTAssertLessThan(moving[1]!, 8)
        XCTAssertGreaterThan(still[80]!, 250)
        XCTAssertLessThan(still[1]!, 8)
    }

    func testTheThreadIsCentredOnTheSingersWidestBubble() {
        let stage = CGSize(width: 1400, height: 520), em: CGFloat = 34.56
        let g = TextThread.geometry(stage: stage, em: em)
        // The singer is on the received side: the column's left edge is
        // centre − widest bubble / 2.
        XCTAssertEqual(TextThread.singerSide, 0)
        XCTAssertEqual(stage.width / 2 + g.offset - g.column / 2, stage.width / 2 - g.maxBubble / 2, accuracy: 0.001)
        // Room for replies on the right, and all of it on the stage.
        XCTAssertGreaterThan(g.column, g.maxBubble)
        XCTAssertLessThanOrEqual(stage.width / 2 + g.offset + g.column / 2, stage.width)
        // Karaoke's large type: the replies keep clear of the stage's edge.
        let karaoke = TextThread.geometry(stage: CGSize(width: 1280, height: 720), em: 0.068 * 720)
        XCTAssertLessThanOrEqual(640 + karaoke.offset + karaoke.column / 2, 1280 * 0.95 + 0.001)
        XCTAssertGreaterThanOrEqual(640 + karaoke.offset - karaoke.column / 2, 0)
        let small = TextThread.geometry(stage: CGSize(width: 640, height: 360), em: 24.84)
        XCTAssertGreaterThanOrEqual(320 + small.offset - small.column / 2, 0)
        XCTAssertLessThanOrEqual(320 + small.offset + small.column / 2, 640)
    }

    /// The reaction comes in lively: the emoji pops up big over the bubble
    /// (overshooting), wobbles, then drops into its badge and is gone as the
    /// badge's own takes over.
    func testAReactionPopsUpBigThenDropsIntoItsBadge() {
        XCTAssertFalse(TextThread.flight(-0.01).shown)
        let start = TextThread.flight(0)
        XCTAssertTrue(start.shown)
        XCTAssertEqual(start.scale, 0, accuracy: 1e-9)
        let peak = (1...40).map { TextThread.flight(Double($0) * 0.01) }.max { $0.scale < $1.scale }!
        XCTAssertGreaterThan(peak.scale, TextThread.flightScale, "it overshoots its big size")
        XCTAssertEqual(peak.travel, 0, "still over the bubble at its biggest")
        XCTAssertNotEqual(TextThread.flight(0.1).angle, 0, "it wobbles")
        let landed = TextThread.flight(TextThread.reactionLand)
        XCTAssertEqual(landed.travel, 1, accuracy: 1e-9)
        XCTAssertEqual(landed.scale, 1, accuracy: 0.08, "badge-sized as it lands")
        XCTAssertFalse(TextThread.flight(TextThread.flightEnd).shown)
        XCTAssertLessThan(TextThread.reactionLand, TextThread.flightEnd)
    }

    func testTheReactionCarriesItsWordsActionForTheEmojisEntrance() {
        let words = Self.words("watch it burn", at: 1)
        var plan = WordAccentPlan()
        plan.accents[words[2].presentationID] = WordAccent(symbol: "flame", action: .flicker)
        let message = TextThread.messages(line: 0, words: words, glue: Self.flat(words), wordTimed: true,
                                          liftsBacking: true, accents: plan)[0]
        XCTAssertEqual(TextThread.reaction(for: message), TextThread.Reaction(symbol: "flame", start: words[2].start, action: .flicker))
        XCTAssertEqual(TextThread.reaction(for: message)?.emoji, "🔥")
    }

    /// A line that only just fits one row stays one row inside its bubble
    /// (the bubble is as tall as the rows it draws): measured across sizes.
    func testABubbleIsAsTallAsTheRowsItDraws() throws {
        let words = Self.words("Are you coming home tonight", at: 1)
        for type in stride(from: 30.0, through: 56.0, by: 1.3) {
            let message = TextThread.messages(line: 0, words: words, glue: Self.flat(words), wordTimed: true,
                                              liftsBacking: true)[0]
            var whole = message
            whole.arrive = 0
            let painter = StageLayoutVideoTests.Painter(size: CGSize(width: 1280, height: 720), renderer: .image)
            defer { painter.close() }
            let rep = try painter.draw(TextThreadView(messages: [whole], time: 5, stageSize: CGSize(width: 1280, height: 720),
                                                      baseSize: 64, typeSize: CGFloat(type))
                .background(Color.black).environment(\.lyricInk, LayoutColourMatrixTests.ink(.standard)))
            // White type rows must all lie inside the singer's bubble's rows.
            var violetRows = Set<Int>(), whiteRows = Set<Int>()
            for y in 0..<rep.pixelsHigh {
                for x in stride(from: 300, to: 1100, by: 3) {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    if c.redComponent > 0.9, c.greenComponent > 0.9, c.blueComponent > 0.9 { whiteRows.insert(y) }
                    if Self.isSingerGrey(c) { violetRows.insert(y) }
                }
            }
            let top = try XCTUnwrap(violetRows.min()), bottom = try XCTUnwrap(violetRows.max())
            XCTAssertTrue(whiteRows.allSatisfy { $0 >= top && $0 <= bottom }, "type \(type): words run out of the bubble")
        }
    }

    /// Docked (the chat screen): placed as a chat app's conversation, 1.4x
    /// its sizes: received bubbles after the edge and the picture column,
    /// sent ones against the right edge.
    func testADockedThreadLinesUpAsAChatAppsConversation() throws {
        XCTAssertEqual(TextThread.dockType, 30, accuracy: 1e-9)
        let width: CGFloat = 1400
        let dock = TextThread.dockGeometry(width: width, em: TextThread.dockType)
        XCTAssertEqual(dock.leading, (16 + 28 + 8) * 2, accuracy: 1e-9)
        XCTAssertEqual(dock.column, width - dock.leading - 16 * 2, accuracy: 1e-9)
        XCTAssertEqual(dock.maxBubble, width * 0.6, accuracy: 1e-9)
        // The size slider scales it all.
        XCTAssertEqual(TextThread.dockGeometry(width: width, em: 60).leading, dock.leading * 2, accuracy: 1e-9)

        let settings = Settings.shared
        let savedScale = settings.lyricScale
        defer { settings.lyricScale = savedScale }
        settings.lyricScale = ShippedDefaults.lyricScale
        let stage = CGSize(width: width, height: 700)
        let messages = Self.message("Are you coming home (coming home)", at: 1)
        let painter = StageLayoutVideoTests.Painter(size: stage, renderer: .image)
        defer { painter.close() }
        let rep = try painter.draw(
            TextThreadView(messages: messages, time: 6, stageSize: stage, baseSize: 64)
                .background(Color.black)
                .environment(\.textThreadDocked, true)
                .environment(\.lyricInk, LayoutColourMatrixTests.ink(.standard)))
        // (The picture's empty stand-in is grey too: look past its column.)
        let singer = Self.singerColumns(rep).filter { CGFloat($0) > dock.leading - 8 }
        XCTAssertEqual(CGFloat(try XCTUnwrap(singer.min())), dock.leading, accuracy: 3, "after the picture column")
        let reply = Self.violetColumns(rep)
        XCTAssertEqual(CGFloat(try XCTUnwrap(reply.max())), width - 16 * 2, accuracy: 3, "against the right edge")
        // The picture column holds the song's picture beside the singer's last bubble.
        let picture = (0..<Int(dock.leading)).filter { x in
            (0..<rep.pixelsHigh).contains { y in
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                return abs(c.redComponent - 0.2) < 0.04 && abs(c.greenComponent - 0.2) < 0.04
            }
        }
        XCTAssertGreaterThan(picture.count, 30)
    }

    /// Match the style glides each word in softly for as long as it is
    /// sung: no overshoot, still moving until it ends.
    func testAWordGlidesInForAsLongAsItIsSung() {
        func thread(_ text: String, _ start: Double, _ end: Double) -> TextThread.Word {
            let word = LyricsFetcher.Word(text: text, start: start, end: end)
            return TextThread.Word(text: text, start: start, end: end, key: word.presentationID)
        }
        let word = thread("home", 2, 2.8)
        XCTAssertEqual(TextThread.glide(word, at: 2), 0)
        XCTAssertEqual(TextThread.glide(word, at: 2.4), 0.5, accuracy: 1e-9, "its own length")
        XCTAssertEqual(TextThread.glide(word, at: 2.8), 1, accuracy: 1e-9)
        XCTAssertEqual(TextThread.glide(thread("a", 0, 0.05), at: 0.1), 0.5, accuracy: 1e-9, "at least 0.2 s")
        XCTAssertEqual(TextThread.glide(thread("long", 0, 5), at: 0.8), 0.5, accuracy: 1e-9, "at most 1.6 s")
        XCTAssertEqual(TextThread.glidePose(0).opacity, 0)
        var last = TextThread.glidePose(0.001)
        for step in 2...100 {
            let pose = TextThread.glidePose(Double(step) / 100)
            XCTAssertLessThanOrEqual(pose.scale, 1.0000001, "never overshoots")
            XCTAssertGreaterThanOrEqual(pose.scale, last.scale)
            XCTAssertLessThanOrEqual(pose.drop, last.drop)
            last = pose
        }
        // Still moving near the end, settled only at it.
        XCTAssertGreaterThan(TextThread.glidePose(0.85).drop, 0)
        XCTAssertEqual(TextThread.glidePose(1).drop, 0, accuracy: 1e-9)
        XCTAssertEqual(TextThread.glidePose(1).scale, 1, accuracy: 1e-9)
        XCTAssertEqual(TextThread.glidePose(TextThread.glideFade).opacity, 1, accuracy: 1e-9)
    }

    static func songLine(_ text: String, _ start: Double, part: LyricsFetcher.Line.Part? = nil) -> LyricsFetcher.Line {
        var line = StageLayoutVideoTests.line(Self.words(text, at: start))
        line.part = part
        return line
    }

    /// The main voice goes back and forth by verse and chorus, with or
    /// without backing vocals (owner, 1 Dec: "always alternate every like
    /// verse").
    func testTheMainVoiceAlternatesByChunkAlways() {
        let line = { (text: String, start: Double) in Self.songLine(text, start) }
        let rest = LyricsFetcher.Line(start: 9, end: 11, text: "", words: [], isInstrumental: true)
        let song = [line("first verse line", 0), line("second verse line", 1.5),   // verse
                    line("this is the hook", 3), line("sing it back", 4.5),      // chorus (repeated below)
                    line("a quieter verse", 6), line("still the verse", 7.2),    // verse
                    rest,
                    line("this is the hook", 12), line("sing it back", 13.5)]   // chorus, after a rest
        XCTAssertEqual(TextThread.sides(song).mainSent, [2, 3, 7, 8], "verse, chorus, verse, then the chorus again after the break")
        XCTAssertEqual(TextThread.sides(song).chunks, [0: 0, 1: 0, 2: 1, 3: 1, 4: 2, 5: 2, 7: 3, 8: 3])
        // A gap long enough for the typing bubble starts a chunk too.
        let gapped = [line("one line here", 0), line("another line", 1.5), line("after a long wait", 8)]
        XCTAssertEqual(TextThread.sides(gapped).mainSent, [2])
        // Backing vocals no longer hold the singer on one side.
        let backed = [line("are you coming home (coming home)", 0), line("still out on the road", 1.5),
                      line("after a long wait (wait)", 8)]
        XCTAssertEqual(TextThread.sides(backed).mainSent, [2])
        // One repeated line inside a verse (or a new one inside a chorus)
        // stays with its chunk rather than flipping on its own.
        let lone = [line("walking down the street", 0), line("this is the hook", 1.5), line("a verse goes on", 3),
                    line("and on it goes", 4.5), line("this is the hook", 6), line("this is the hook", 7.5),
                    line("one new line here", 9), line("this is the hook", 10.5)]
        XCTAssertEqual(TextThread.sides(lone).mainSent, [4, 5, 6, 7],
                       "the verse holds through its lone hook; the chorus holds through its one new line")
    }

    /// Backing replies, credits and a duet's second singer always sit
    /// across from the main voice, and flip with it (owner, 1 Dec).
    func testBackingCreditsAndDuetSitAcrossFromTheMainVoice() {
        let song = [Self.songLine("are you coming home (coming home)", 0),
                    Self.songLine("I hear you from the bay", 1.5, part: .duet),
                    Self.songLine("both of us together", 3, part: .both),
                    Self.songLine("after a long wait (wait)", 8),
                    Self.songLine("I am on my way", 9.5, part: .duet)]
        let sides = TextThread.sides(song)
        XCTAssertEqual(sides.mainSent, [3, 4], "the duet's parts don't start a chunk")
        func messages(_ row: Int) -> [TextThread.Message] {
            let line = song[row]
            return TextThread.messages(line: row, words: line.words, glue: Self.flat(line.words), wordTimed: true,
                                       liftsBacking: true).map { var m = $0; m.sent = sides.sent(m); return m }
        }
        // First chunk: main received, its backing reply and the duet sent; both sing on the main side.
        XCTAssertEqual(messages(0).map { TextThreadView.side($0) }, [0, 1])
        XCTAssertEqual(messages(1).map { TextThreadView.side($0) }, [1])
        XCTAssertEqual(messages(2).map { TextThreadView.side($0) }, [0])
        // Second chunk: everything flips.
        XCTAssertEqual(messages(3).map { TextThreadView.side($0) }, [1, 0])
        XCTAssertEqual(messages(4).map { TextThreadView.side($0) }, [0])
        XCTAssertTrue(messages(3)[1].backing, "a reply on the left is still a backing bubble")
        // A credit goes across from whoever is singing when it comes.
        let cue = { (id: Int, at: Double) in
            LyricCreditCues.Cue(id: id, text: "Written by Juniper Hale", start: at, end: at + 2,
                                words: LyricsFetcher.distributeWords(in: "Written by Juniper Hale", from: at, to: at + 1.5))
        }
        let credits = TextThread.credits([cue(0, 0.5), cue(1, 8.6)]).map { var m = $0; m.sent = sides.sent(m); return m }
        XCTAssertEqual(credits.map { TextThreadView.side($0) }, [1, 0])
        XCTAssertTrue(credits.allSatisfy(\.backing))
        XCTAssertEqual(credits[0].words.map(\.text), ["Written", "by", "Juniper", "Hale"])
        XCTAssertGreaterThanOrEqual(credits[0].line, TextThread.creditLines)
        // On their own (a preview), the lead is received and replies sent.
        let alone = Self.message("are you coming home (coming home)", at: 1)
        XCTAssertEqual(alone.map { TextThreadView.side($0) }, [0, 1])
        XCTAssertEqual(TextThreadView.side(TextThread.credits([cue(0, 0.5)])[0]), 1)
    }

    /// Every backing vocal replies at full size from across the bubble of
    /// the line it belongs to, whoever sings that line (owner, 2 Dec: "why
    /// cant it just be normal sized but on the opposite side to the
    /// corresponding main line?"). Credits stay small.
    func testBackingRepliesAcrossFromTheirOwnLineAtFullSize() {
        let song = [Self.songLine("hear my thoughts in every note (yeah yeah come on)", 0, part: .duet),
                    Self.songLine("(uh huh)", 2.6, part: .duet),
                    Self.songLine("make me your radio (turn it up)", 3.4),
                    Self.songLine("(turn it up)", 5.6)]
        let sides = TextThread.sides(song)
        XCTAssertEqual(sides.leads, [0: 0, 1: 0, 2: 2, 3: 2], "a line of backing vocals answers the line before it")
        func placed(_ row: Int) -> [Int] {
            let line = song[row]
            return TextThread.messages(line: row, words: line.words, glue: Self.flat(line.words), wordTimed: true,
                                       liftsBacking: true).map { TextThreadView.side(sides.placed($0)) }
        }
        // The second singer's line on the right, its backing vocals on the left.
        XCTAssertEqual(placed(0), [1, 0])
        XCTAssertEqual(placed(1), [0], "a line of backing vocals: across from the line it follows")
        // The main voice on the left, its backing vocals on the right.
        XCTAssertEqual(placed(2), [0, 1])
        XCTAssertEqual(placed(3), [1])
        // Full size, like the line; a credit stays small.
        let em: CGFloat = 40
        let backing = TextThread.messages(line: 2, words: song[2].words, glue: Self.flat(song[2].words), wordTimed: true,
                                          liftsBacking: true)[1]
        XCTAssertTrue(backing.backing)
        XCTAssertEqual(TextThread.size(of: backing, em: em), em)
        let credit = TextThread.credits([LyricCreditCues.Cue(id: 0, text: "Written by Juniper Hale", start: 0, end: 2,
            words: LyricsFetcher.distributeWords(in: "Written by Juniper Hale", from: 0, to: 1.5))])[0]
        XCTAssertEqual(TextThread.size(of: credit, em: em), em * TextThread.backingShare)
    }

    /// A run of identical lines wears its reaction once, and no emoji
    /// shows twice within a few bubbles (owner, 1 Dec: ☎️ under eight
    /// "Send the call out" bubbles).
    func testReactionsDontRepeatBackToBack() {
        var thread: [TextThread.Message] = []
        for i in 0..<8 { thread += Self.message("send the call out, send the call out", at: Double(i) * 3, line: i) }
        XCTAssertNotNil(TextThread.reaction(for: thread[1]), "each would wear the phone on its own")
        let reactions = TextThread.reactions(thread)
        XCTAssertEqual(reactions.map(\.key), [thread[0].id], "only the first of the run")
        XCTAssertEqual(reactions[thread[0].id]?.emoji, "☎️")
        // Different lines with the same emoji: once in a run of a few.
        let texts = ["I call your name", "you call me back", "we call it off", "the call is lost",
                     "nothing much here", "the night goes on", "a quiet street", "another long road", "call me again"]
        let mixed = texts.enumerated().flatMap { i, text in Self.message(text, at: Double(i) * 3, line: i) }
        let worn = TextThread.reactions(mixed)
        XCTAssertNotNil(worn[mixed[0].id])
        XCTAssertNil(worn[mixed[1].id]); XCTAssertNil(worn[mixed[2].id]); XCTAssertNil(worn[mixed[3].id])
        XCTAssertEqual(worn[mixed[8].id]?.emoji, "☎️", "four bubbles without it, and it can come back")
        // A bubble with another symbol wears that one instead of a repeat.
        let two = Self.message("I call your name", at: 0, line: 0) + Self.message("call me under the moon", at: 3, line: 1)
        XCTAssertEqual(TextThread.reactions(two)[two[1].id]?.emoji, "🌙")
        // The same line after a verse in between wears it again.
        let back = Self.message("send the call out", at: 0, line: 0)
            + texts[4...7].enumerated().flatMap { i, text in Self.message(text, at: Double(i + 1) * 3, line: i + 1) }
            + Self.message("send the call out", at: 15, line: 5)
        XCTAssertNotNil(TextThread.reactions(back)[back.last!.id])
        // A chorus coming back after a short verse wears it again: the
        // look-back starts afresh with each chunk.
        func chunked(_ text: String, _ line: Int, _ chunk: Int) -> TextThread.Message {
            var message = Self.message(text, at: Double(line) * 3, line: line)[0]
            message.chunk = chunk
            return message
        }
        let returning = [chunked("send the call out", 0, 0), chunked("send the call out", 1, 0),
                         chunked("nothing much here", 2, 1), chunked("the night goes on", 3, 1),
                         chunked("send the call out", 4, 2), chunked("send the call out", 5, 2)]
        let again = TextThread.reactions(returning)
        XCTAssertEqual(returning.filter { again[$0.id] != nil }.map(\.line), [0, 3, 4], "once per chorus, and the verse's moon")
        // A bubble's reaction doesn't change as the lines before it leave
        // the thread, as long as `reactionRun` lead bubbles come before it.
        let all = TextThread.reactions(mixed), tail = TextThread.reactions(Array(mixed[4...]))
        for message in mixed[(4 + TextThread.reactionRun)...] { XCTAssertEqual(all[message.id], tail[message.id]) }
    }

    /// Show next word: a word not sung yet waits faintly where its glide
    /// starts, below its place, not settled in it (owner, 1 Dec).
    func testAPreviewedWordWaitsWhereItsGlideStarts() throws {
        XCTAssertTrue(VersoCustom.Settings.shared.previewsNextWord(in: .textMessages))
        let tokens = ["Come", "back", "to", "me"]
        let words = tokens.enumerated().map { i, t in Word(text: t, start: 1 + Double(i) * 0.6, end: 1.5 + Double(i) * 0.6) }
        let messages = TextThread.messages(line: 0, words: words, glue: Self.flat(words), wordTimed: true, liftsBacking: true)
        let early = try Self.render(messages, time: words[1].start - 0.1), late = try Self.render(messages, time: 6)
        func luma(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Double {
            guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return 0 }
            return Double(0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent)
        }
        // "Come" is sung white: "back" starts just right of it.
        var comeEnd = 0
        for x in 0..<early.pixelsWide { for y in 0..<early.pixelsHigh where luma(early, x, y) > 0.7 { comeEnd = max(comeEnd, x) } }
        XCTAssertGreaterThan(comeEnd, 0)
        let band = (comeEnd + 10)..<min(early.pixelsWide, comeEnd + 40)
        /// The text's centre, down the band: luma over the bubble's grey.
        func centre(_ rep: NSBitmapImageRep) -> Double {
            var buckets: [Int: Int] = [:]
            for x in band { for y in 0..<rep.pixelsHigh { let l = luma(rep, x, y); if l > 0.05 { buckets[Int(l * 100), default: 0] += 1 } } }
            let grey = Double(buckets.max { $0.value < $1.value }?.key ?? 0) / 100
            var weight = 0.0, sum = 0.0
            for x in band { for y in 0..<rep.pixelsHigh {
                let excess = luma(rep, x, y) - grey - 0.02
                if excess > 0 { weight += excess; sum += excess * Double(y) }
            } }
            XCTAssertGreaterThan(weight, 0.5, "text in the band")
            return sum / max(weight, 1e-9)
        }
        let em = Double(TextThread.typeSize(base: 64, stage: Self.stage))
        XCTAssertGreaterThan(centre(early), centre(late) + 0.25 * em, "the preview sits lower than the settled word")
    }

    func testWordsWrapIntoRowsWithinTheBubble() {
        XCTAssertEqual(ThreadFlow.rows([40, 40, 40], maxWidth: 200, spacing: 10), [[0, 1, 2]])
        XCTAssertEqual(ThreadFlow.rows([80, 80, 80], maxWidth: 200, spacing: 10), [[0, 1], [2]])
        // A word wider than the bubble keeps a row of its own.
        XCTAssertEqual(ThreadFlow.rows([300, 20], maxWidth: 200, spacing: 10), [[0], [1]])
        // A row that fits exactly still fits when summed a hair over (52.4 + 10.2 + 62.4...).
        let widths: [CGFloat] = [62, 65, 131, 99, 127]
        let exact = widths.reduce(0, +) + 4 * 10.206
        XCTAssertEqual(ThreadFlow.rows(widths, maxWidth: exact - 0.0001, spacing: 10.206).count, 1)
    }

    // MARK: Settings

    func testTheLayoutIsListedAndRevealsWordsAsSung() {
        XCTAssertEqual(LyricComposition.textMessages.title, "Text messages")
        XCTAssertTrue(LyricCompositionGroup.playful.layouts.contains(.textMessages))
        XCTAssertTrue(LyricLayoutRotation.order.contains(.textMessages))
        // In the rotation's list, but left out of a mix until the user adds it.
        let defaults = LunalyrTestEnvironment.isolatedDefaults("TextMessagesRotation")
        XCTAssertEqual(LyricLayoutRotation(defaults: defaults).count(for: .textMessages), 0)
        XCTAssertFalse(LyricLayoutRotation(defaults: defaults).sequence.contains(.textMessages))
        defaults.set(["textMessages": 2], forKey: LyricLayoutRotation.countsKey)
        XCTAssertEqual(LyricLayoutRotation(defaults: defaults).count(for: .textMessages), 2)
        XCTAssertEqual(LyricComposition.saved("textMessages"), .textMessages)
        XCTAssertEqual(Settings.shared.wordRevealLock(in: .textMessages), .layout(.textMessages))
        XCTAssertTrue(Settings.shared.revealsWords(in: .textMessages))
        XCTAssertEqual(WordArrival.automatic.resolved(for: .textMessages), .lift)
        for arrival in WordArrival.allCases {
            XCTAssertTrue(EntranceSupport.appliesToSungWords(arrival, in: .textMessages), arrival.rawValue)
        }
    }

    // MARK: Drawing

    static let stage = CGSize(width: 1400, height: 520)

    static func render(_ messages: [TextThread.Message], time: Double) throws -> NSBitmapImageRep {
        let painter = StageLayoutVideoTests.Painter(size: stage, renderer: .image)
        defer { painter.close() }
        return try painter.draw(
            TextThreadView(messages: messages, time: time, stageSize: stage, baseSize: 64, typing: true)
                .background(Color.black)
                .environment(\.lyricInk, LayoutColourMatrixTests.ink(.sungSweep))
                .environment(\.lyricReduceMotion, false)
        )
    }

    /// Violet bubble pixels (every second row and column).
    static func violetPixels(_ rep: NSBitmapImageRep) -> Int {
        var count = 0
        for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if abs(c.redComponent - 0x74 / 255.0) < 0.06, abs(c.greenComponent - 0x7A / 255.0) < 0.06,
                   abs(c.blueComponent - 0xF2 / 255.0) < 0.06 { count += 1 }
            }
        }
        return count
    }

    /// Clearly violet-blue pixels, whatever colour space the renderer used.
    static func bluePixels(_ rep: NSBitmapImageRep) -> Int {
        var count = 0
        for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.alphaComponent > 0.5 else { continue }
                if c.blueComponent > 0.6, c.blueComponent - c.redComponent > 0.25, c.blueComponent - c.greenComponent > 0.2 {
                    count += 1
                }
            }
        }
        return count
    }

    /// Whether a pixel is the singer's grey glass over black.
    static func isSingerGrey(_ c: NSColor) -> Bool {
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        return r > 0.07 && r < 0.22 && abs(r - g) < 0.015 && abs(g - b) < 0.015
    }

    /// Columns holding the singer's grey bubble pixels.
    static func singerColumns(_ rep: NSBitmapImageRep) -> [Int] {
        var columns: [Int] = []
        for x in 0..<rep.pixelsWide {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), isSingerGrey(c) else { continue }
                columns.append(x); break
            }
        }
        return columns
    }

    /// Columns holding violet bubble pixels.
    static func violetColumns(_ rep: NSBitmapImageRep) -> [Int] {
        var columns: [Int] = []
        for x in 0..<rep.pixelsWide {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if abs(c.redComponent - 0x74 / 255.0) < 0.06, abs(c.greenComponent - 0x7A / 255.0) < 0.06,
                   abs(c.blueComponent - 0xF2 / 255.0) < 0.06 {
                    columns.append(x); break
                }
            }
        }
        return columns
    }

    func testTheSingersBubblesSitFlushLeftEvenWhenALineJustWraps() throws {
        let settings = Settings.shared
        let saved = (settings.fontChoice, settings.randomizeLyricFonts)
        defer { settings.fontChoice = saved.0; settings.randomizeLyricFonts = saved.1 }
        settings.fontChoice = ShippedDefaults.fontChoice
        settings.randomizeLyricFonts = false
        let em = 64 * TextThread.typeShare
        // The singer's widest bubble is centred on the stage.
        let left = Self.stage.width / 2 - TextThread.geometry(stage: Self.stage, em: em).maxBubble / 2
        for text in ["Leave the porch light on tonight", "I'm on my way, just leave the porch light on tonight", "Stay"] {
            let messages = Self.message(text, at: 1)
            let rep = try Self.render(messages, time: 8)
            let columns = Self.singerColumns(rep)
            let edge = try XCTUnwrap(columns.min(), "no bubble drawn for \(text)")
            XCTAssertEqual(CGFloat(edge), left, accuracy: 3, "\(text): the bubble's left edge left the column's")
            if text.count > 40 {
                // A line that fills the bubble sits centred.
                let right = try XCTUnwrap(columns.max())
                XCTAssertEqual((CGFloat(right) + CGFloat(edge)) / 2, Self.stage.width / 2, accuracy: 0.03 * Self.stage.width)
            }
        }
    }

    /// The bubble arrives its whole size; its words come in one by one.
    func testTheWholeBubbleShowsFirstAndItsWordsComeInAsSung() throws {
        let messages = Self.message("every word you send me falls like rain", at: 1)
        // Early: two words in, the bubble's pop settled.
        let early = try Self.render(messages, time: 1.5), late = try Self.render(messages, time: 4)
        let earlyColumns = Self.singerColumns(early), lateColumns = Self.singerColumns(late)
        XCTAssertGreaterThan(earlyColumns.count, 100)
        XCTAssertEqual(earlyColumns.min(), lateColumns.min())
        XCTAssertEqual(Double(earlyColumns.max() ?? 0), Double(lateColumns.max() ?? 0), accuracy: 2)
        XCTAssertGreaterThan(Self.textPixels(late), Self.textPixels(early) * 3 + 50)
    }

    /// Light text pixels (every second row and column).
    static func textPixels(_ rep: NSBitmapImageRep) -> Int {
        var count = 0
        for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if c.redComponent > 0.8, c.greenComponent > 0.8, c.blueComponent > 0.8 { count += 1 }
            }
        }
        return count
    }

    func testTheThreadIsSetInTheChatFaceNotTheLyricFont() {
        XCTAssertEqual(TextThread.font(size: 30), Font.system(size: 30, weight: .regular))
        // Round corners, short of a pill (a one-row bubble is about 2 ems tall).
        XCTAssertLessThan(TextThread.cornerEms, 0.8)
        XCTAssertLessThan(TextThread.tightEms, TextThread.cornerEms)
    }

    func testOwnColoursFillTheRepliesBubbleAsPicked() throws {
        let picked = LyricColourOptions.oklab(hex: "#1E6B3A")!
        let ink = LayoutColourMatrixTests.ink(.customGradient, backdrop: 0.6, custom: [picked], pastel: false)
        XCTAssertTrue(ink.asPicked)
        // The backing reply's bubble (the sent side) takes the colour.
        let messages = Self.message("our own colour here (all of it)", at: 1)
        XCTAssertTrue(messages.contains { $0.backing })
        let painter = StageLayoutVideoTests.Painter(size: Self.stage, renderer: .image)
        defer { painter.close() }
        let rep = try painter.draw(
            TextThreadView(messages: messages, time: 6, stageSize: Self.stage, baseSize: 64)
                .background(Color.black)
                .environment(\.lyricInk, ink)
        )
        let target = try XCTUnwrap(NSColor(Perceptual.color(picked)).usingColorSpace(.sRGB))
        var matches = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 3) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if abs(c.redComponent - target.redComponent) < 0.02, abs(c.greenComponent - target.greenComponent) < 0.02,
                   abs(c.blueComponent - target.blueComponent) < 0.02 { matches += 1 }
            }
        }
        XCTAssertGreaterThan(matches, 300, "the reply's bubble is the colour as picked")
        XCTAssertTrue(Self.violetColumns(rep).isEmpty, "no violet with the user's own colour")
    }

    func testTypeFitsASmallStage() {
        XCTAssertEqual(TextThread.typeSize(base: 64, stage: CGSize(width: 1400, height: 520)), 64 * TextThread.typeShare)
        // The floating lyrics' small window: narrower type, so a bubble holds words.
        let small = TextThread.typeSize(base: 60, stage: CGSize(width: 350, height: 180))
        XCTAssertLessThanOrEqual(small, 350 / 18)
        XCTAssertLessThanOrEqual(small, 180 / 7)
    }

    func testAVeryLongWordShrinksIntoItsBubble() throws {
        let messages = Self.message("supercalifragilisticexpialidociousandthensome", at: 1)
        let columns = Self.singerColumns(try Self.render(messages, time: 4))
        let em = TextThread.typeSize(base: 64, stage: Self.stage)
        let widest = TextThread.geometry(stage: Self.stage, em: em).maxBubble
        let drawn = CGFloat((columns.max() ?? 0) - (columns.min() ?? 0))
        XCTAssertGreaterThan(drawn, 0)
        XCTAssertLessThanOrEqual(drawn, widest + 4)
    }

    /// The wallpaper's own lyric layer draws the thread: nothing before the
    /// first line, the thread through a gap (over instrumental rows) with
    /// its typing bubble, and still there after the last line.
    func testTheLyricLayerDrawsTheThread() throws {
        let music = FakeMusicApp()
        music.queue = [.init(id: "00000000000000A7", name: "Thread", duration: 40)]
        music.position = 10
        let harness = PlayerHarness(music: music)
        harness.start()
        let model = LyricsViewModel.shared, settings = Settings.shared, extras = LunalyrExtras.shared
        let saved = (lines: model.lines, plain: model.plainLines, notFound: model.notFound, loading: model.isLoading,
                     mode: settings.backgroundMode, dots: settings.showInterludes, hidden: extras.lyricsHidden,
                     layout: settings.lyricComposition)
        defer {
            model.lines = saved.lines
            model.plainLines = saved.plain
            model.notFound = saved.notFound
            model.isLoading = saved.loading
            settings.backgroundMode = saved.mode
            settings.showInterludes = saved.dots
            extras.lyricsHidden = saved.hidden
            settings.lyricComposition = saved.layout
        }
        let rest = { (start: Double) in
            LyricsFetcher.Line(start: start, end: start + 2, text: "", words: [], isInstrumental: true)
        }
        model.lines = [StageLayoutVideoTests.line(Self.words("one two three", at: 1)), rest(4), rest(6),
                       StageLayoutVideoTests.line(Self.words("four five six", at: 12))]
        model.plainLines = []
        model.notFound = false
        model.isLoading = false
        extras.lyricsHidden = false
        settings.backgroundMode = .desktop
        settings.lyricComposition = .textMessages
        /// The singer's grey pixels (every second row and column).
        func thread(_ time: Double, dots: Bool = true) throws -> Int { try measure(time, dots: dots).pixels }
        /// The grey pixels, and the widest of the lowest grey rows (the
        /// bottom element's width, in samples).
        func measure(_ time: Double, dots: Bool = true) throws -> (pixels: Int, bottomWidth: Int) {
            settings.showInterludes = dots
            let renderer = ImageRenderer(content: LyricLayer(time: time, baseSize: 60, maxWidth: 700, maxHeight: 300,
                mood: .neutral, accent: .orange, trackSeed: 0, animating: false)
                .environmentObject(harness.monitor)
                .frame(width: 760, height: 360)
                .background(Color.black))
            renderer.scale = 1
            let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            var pixels = 0, rows: [Int] = []
            for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
                var row = 0
                for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                    // Either side: a song with no backing vocals alternates.
                    if Self.isSingerGrey(c) || (c.blueComponent > 0.6 && c.blueComponent - c.redComponent > 0.25) { row += 1 }
                }
                pixels += row
                if row > 3 { rows.append(row) }
            }
            return (pixels, rows.suffix(12).max() ?? 0)
        }
        // (Counts, not bands: the kept title card's glow and the top fade
        // pass through the bubble's grey too.)
        XCTAssertEqual(try thread(0.3), 0, "nothing before the first line")
        XCTAssertGreaterThan(try thread(2.0), 200, "the first bubble")
        // Over the instrumental rows the thread stays, and the typing bubble
        // joins it, waiting for the next sung line (past the rest rows).
        let gap = try measure(5, dots: false), typing = try measure(5)
        XCTAssertGreaterThan(gap.pixels, 200, "the thread holds through the gap")
        // With the dots, the lowest element is the narrow typing bubble, under the line's.
        XCTAssertGreaterThan(gap.bottomWidth, 100)
        XCTAssertLessThan(typing.bottomWidth, 70, "the typing bubble under it")
        XCTAssertGreaterThan(typing.bottomWidth, 20)
        XCTAssertGreaterThan(try thread(30), 200, "the thread after the last line")
    }

    // MARK: Karaoke

    static func karaokeLine(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Line {
        let tokens = text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(tokens.count)
        let words = tokens.enumerated().map { i, t in
            Word(text: t, start: start + Double(i) * step, end: start + Double(i + 1) * step - 0.02)
        }
        return LyricsFetcher.Line(start: start, end: end + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    /// Two lines, a break, a verse with backing vocals.
    static var karaokeSong: [LyricsFetcher.Line] {
        [karaokeLine("City lights are calling", 4, 6.6), karaokeLine("Every window burning gold", 7, 9.6),
         LyricsFetcher.Line(start: 9.9, end: 15, text: "", words: [], isInstrumental: true),
         karaokeLine("Hold me close (so close) tonight", 15, 18)]
    }

    func testKaraokeBubblesArriveWholeAheadOfTheirSinging() {
        let song = Self.karaokeSong
        let schedule = KaraokeSchedule(lines: song)
        // While the first line is sung the second has arrived: the line ahead, to read.
        let during = TextThread.karaoke(song, readings: [:], schedule: schedule, time: 6.0, keep: 10)
        XCTAssertTrue(during.songStart)
        let leads = during.messages.filter { !$0.backing }
        XCTAssertEqual(leads.map(\.line), [0, 1, 3], "the arrived lines and the next")
        XCTAssertEqual(leads[1].arrive, schedule.entries[1].appear)
        XCTAssertLessThan(leads[1].arrive!, 6.0)
        XCTAssertTrue(leads.allSatisfy(\.whole))
        // Backing vocals reply, without a countdown; the verse after the
        // break counts in.
        let later = TextThread.karaoke(song, readings: [:], schedule: schedule, time: 16, keep: 10)
        let reply = later.messages.first { $0.backing }
        XCTAssertEqual(reply?.words.map(\.text), ["so", "close"])
        XCTAssertNil(reply?.countdown)
        let verse = later.messages.first { $0.line == 3 && !$0.backing }
        XCTAssertEqual(verse?.countdown, schedule.entries[2].countdown)
        XCTAssertNotNil(verse?.countdown)
    }

    func testKaraokeCountsThreeTwoOneIntoAVerse() throws {
        let schedule = KaraokeSchedule(lines: Self.karaokeSong)
        let verse = try XCTUnwrap(TextThread.karaoke(Self.karaokeSong, readings: [:], schedule: schedule, time: 14,
                                                     keep: 10).messages.first { $0.line == 3 && !$0.backing })
        let from = try XCTUnwrap(verse.countdown)
        XCTAssertNil(TextThread.count(verse, at: from - 0.1))
        XCTAssertEqual(TextThread.count(verse, at: 12.5), 3)
        XCTAssertEqual(TextThread.count(verse, at: 13.5), 2)
        XCTAssertEqual(TextThread.count(verse, at: 14.5), 1)
        XCTAssertNil(TextThread.count(verse, at: 15.0))
    }

    func testKaraokeTypingDotsFillTheBreak() {
        let schedule = KaraokeSchedule(lines: Self.karaokeSong)
        XCTAssertFalse(TextThread.typing(schedule, at: 8))
        XCTAssertTrue(TextThread.typing(schedule, at: 11))
        XCTAssertTrue(schedule.moves(at: 11, look: .textMessages))
        XCTAssertFalse(schedule.moves(at: 11, look: .stage))
    }

    func testKaraokeShowsTheWholeLineBeforeItIsSung() throws {
        let song = Self.karaokeSong
        let schedule = KaraokeSchedule(lines: song)
        func draw(_ time: Double) throws -> NSBitmapImageRep {
            let thread = TextThread.karaoke(song, readings: [:], schedule: schedule, time: time, keep: 10)
            let painter = StageLayoutVideoTests.Painter(size: Self.stage, renderer: .image)
            defer { painter.close() }
            return try painter.draw(
                TextThreadView(messages: thread.messages, time: time, stageSize: Self.stage, baseSize: 64,
                               songStart: thread.songStart, karaoke: true, typeSize: 34)
                    .background(Color.black)
                    .environment(\.lyricInk, LayoutColourMatrixTests.ink(.standard))
                    .environment(\.lyricReduceMotion, false))
        }
        // Before its first word, the first line's bubble is already whole.
        let ahead = Self.singerColumns(try draw(3.5)).count
        let sung = Self.singerColumns(try draw(5.0)).count
        XCTAssertGreaterThan(ahead, 100)
        XCTAssertEqual(Double(ahead), Double(sung), accuracy: Double(sung) * 0.05, "whole, not growing")
        // Karaoke sweeps even with Static white: the words ahead are to sing.
        XCTAssertTrue(ThreadBubbleStyle.karaokeGrey.sweeps)
        XCTAssertTrue(ThreadBubbleStyle.violet(LayoutColourMatrixTests.ink(.standard), karaoke: true).sweeps)
        XCTAssertTrue(ThreadBubbleStyle.violet(LayoutColourMatrixTests.ink(.standard)).sweeps)
    }

    /// White type in every colour mode, as a chat app sets it, swept from
    /// faint to white as it is sung (owner, 30 Nov).
    func testBubbleTypeSweepsFaintToWhiteWhateverTheLyricColours() {
        for mode in [LyricColourMode.standard, .sungSweep, .customGradient] {
            let ink = mode == .customGradient
                ? LayoutColourMatrixTests.ink(mode, custom: [LyricColourOptions.oklab(hex: "#1E6B3A")!], pastel: false)
                : LayoutColourMatrixTests.ink(mode)
            for style in [ThreadBubbleStyle.grey(ink), ThreadBubbleStyle.violet(ink)] {
                XCTAssertEqual(style.rest, .white.opacity(LyricHighlight.unsweptText), "\(mode)")
                XCTAssertEqual(style.sung, .white, "\(mode)")
                XCTAssertTrue(style.sweeps, "\(mode)")
            }
        }
    }

    func testNothingIsDrawnBeforeTheFirstBubbleWithoutALeadIn() throws {
        let messages = Self.message("later on", at: 5)
        let rep = try Self.render(messages, time: 1)
        XCTAssertTrue(Self.singerColumns(rep).isEmpty)
        XCTAssertTrue(Self.violetColumns(rep).isEmpty)
    }
}
