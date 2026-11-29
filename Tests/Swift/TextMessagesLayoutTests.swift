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

    func testATranslationRidesWithTheLeadBubbleOnly() {
        let words = Self.words("I love you (love you)", at: 1)
        let messages = TextThread.messages(line: 0, words: words, glue: Self.flat(words), wordTimed: true,
                                           liftsBacking: true, translation: " Je t’aime ")
        XCTAssertEqual(messages.first?.translation, "Je t’aime")
        XCTAssertNil(messages.last?.translation)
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

    func testABubblePopsInWithASmallSpringAndSettles() {
        let messages = Self.message("hi", at: 2)
        let appear = TextThread.appear(messages[0])
        let before = TextThread.pose(.message(0), messages: messages, time: appear - 0.01, reduceMotion: false)
        XCTAssertFalse(before.shown)
        let peak = stride(from: 0.0, through: 0.6, by: 0.01).map {
            TextThread.pose(.message(0), messages: messages, time: appear + $0, reduceMotion: false).scale
        }.max()!
        XCTAssertGreaterThan(peak, 1.0)
        XCTAssertLessThan(peak, 1.08)
        let settled = TextThread.pose(.message(0), messages: messages, time: appear + 1.5, reduceMotion: false)
        XCTAssertEqual(settled.scale, 1, accuracy: 0.001)
        XCTAssertEqual(settled.room, 1)
        XCTAssertEqual(settled.opacity, 1)
        // Reduce Motion: no spring, a fade.
        let still = TextThread.pose(.message(0), messages: messages, time: appear + 0.05, reduceMotion: true)
        XCTAssertEqual(still.scale, 1)
        XCTAssertLessThan(still.opacity, 1)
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
        XCTAssertEqual(TextThread.dockType, 21, accuracy: 1e-9)
        let width: CGFloat = 1400
        let dock = TextThread.dockGeometry(width: width, em: TextThread.dockType)
        XCTAssertEqual(dock.leading, (16 + 28 + 8) * 1.4, accuracy: 1e-9)
        XCTAssertEqual(dock.column, width - dock.leading - 16 * 1.4, accuracy: 1e-9)
        XCTAssertEqual(dock.maxBubble, width * 0.6, accuracy: 1e-9)
        // The size slider scales it all.
        XCTAssertEqual(TextThread.dockGeometry(width: width, em: 42).leading, dock.leading * 2, accuracy: 1e-9)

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
        XCTAssertEqual(CGFloat(try XCTUnwrap(reply.max())), width - 16 * 1.4, accuracy: 3, "against the right edge")
        // The picture column holds the song's picture beside the singer's last bubble.
        let picture = (0..<Int(dock.leading)).filter { x in
            (0..<rep.pixelsHigh).contains { y in
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                return abs(c.redComponent - 0.2) < 0.04 && abs(c.greenComponent - 0.2) < 0.04
            }
        }
        XCTAssertGreaterThan(picture.count, 30)
    }

    /// Match the style types each word into its bubble over most of its
    /// own length, within 0.12 to 0.32 s.
    func testAWordIsTypedInOverMostOfItsLength() {
        func thread(_ text: String, _ start: Double, _ end: Double) -> TextThread.Word {
            let word = LyricsFetcher.Word(text: text, start: start, end: end)
            return TextThread.Word(text: text, start: start, end: end, key: word.presentationID)
        }
        let word = thread("home", 2, 2.3)
        XCTAssertEqual(TextThread.typed(word, at: 1.99), 0)
        XCTAssertEqual(TextThread.typed(word, at: 2), 0)
        XCTAssertEqual(TextThread.typed(word, at: 2 + 0.21 / 2), 0.5, accuracy: 1e-9)
        XCTAssertEqual(TextThread.typed(word, at: 2.21), 1, accuracy: 1e-9)
        let long = thread("tonight", 0, 3)
        XCTAssertEqual(TextThread.typed(long, at: 0.32), 1, accuracy: 1e-9, "never slower than 0.32 s")
        let quick = thread("a", 0, 0.05)
        XCTAssertEqual(TextThread.typed(quick, at: 0.06), 0.5, accuracy: 1e-9, "never faster than 0.12 s")
    }

    /// Typed livelier: each letter pops up in turn from under its baseline,
    /// overshooting a little, then settles; nothing shows before the word.
    func testLettersPopInOneAfterAnother() {
        let source = LyricsFetcher.Word(text: "home", start: 2, end: 2.3)
        let word = TextThread.Word(text: "home", start: 2, end: 2.3, key: source.presentationID)
        XCTAssertEqual(TextThread.letter(0, of: 4, word: word, at: 2).opacity, 0)
        let first = TextThread.letter(0, of: 4, word: word, at: 2.02)
        XCTAssertGreaterThan(first.opacity, 0)
        XCTAssertEqual(TextThread.letter(3, of: 4, word: word, at: 2.02).opacity, 0, "the last waits its turn")
        // The span is 0.21 s here: the last letter starts 3/4 of the way in.
        XCTAssertEqual(TextThread.letter(3, of: 4, word: word, at: 2 + 0.21 * 0.75 - 0.001).opacity, 0)
        XCTAssertGreaterThan(TextThread.letter(3, of: 4, word: word, at: 2 + 0.21 * 0.75 + 0.02).opacity, 0)
        let peak = (1...40).map { TextThread.letter(0, of: 4, word: word, at: 2 + Double($0) * 0.01).scale }.max()!
        XCTAssertGreaterThan(peak, 1.05, "it overshoots")
        let settled = TextThread.letter(0, of: 4, word: word, at: 3)
        XCTAssertEqual(settled.scale, 1, accuracy: 0.01)
        XCTAssertEqual(settled.drop, 0, accuracy: 0.01)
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
                    if Self.isSingerGrey(c) { row += 1 }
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
        XCTAssertFalse(ThreadBubbleStyle.violet(LayoutColourMatrixTests.ink(.standard)).sweeps)
    }

    /// Plain white type in every colour mode, as a chat app sets it (owner, 30 Nov).
    func testBubbleTypeIsPlainWhiteWhateverTheLyricColours() {
        for mode in [LyricColourMode.standard, .sungSweep, .customGradient] {
            let ink = mode == .customGradient
                ? LayoutColourMatrixTests.ink(mode, custom: [LyricColourOptions.oklab(hex: "#1E6B3A")!], pastel: false)
                : LayoutColourMatrixTests.ink(mode)
            for style in [ThreadBubbleStyle.grey(ink), ThreadBubbleStyle.violet(ink)] {
                XCTAssertEqual(style.rest, .white, "\(mode)")
                XCTAssertEqual(style.sung, .white, "\(mode)")
                XCTAssertFalse(style.sweeps, "\(mode)")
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
