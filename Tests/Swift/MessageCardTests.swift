import XCTest
@testable import VersoCustom

/// Text messages' picture cards. Every line here is invented.
@MainActor
final class MessageCardTests: XCTestCase {
    private func name(_ text: String) -> String? { MessageCard.kind(of: text)?.name }

    func testLinesThatPictureSomething() {
        let expected: [(String, String)] = [
            ("the moon came up for you", "moon"), ("お月様が見ていた", "moon"), ("달빛 아래 우리 둘", "moon"),
            ("it rained on all our letters", "rain"), ("駅に雨が降る", "rain"), ("빗속의 우산 하나", "rain"),
            ("first snow on the old town", "snow"), ("雪の朝", "snow"),
            ("you and me and the fire", "fire"), ("焚き火の前で", "fire"),
            ("carry me out to the sea", "sea"), ("海へ行く道", "sea"),
            ("we drove until the radio slept", "drive"), ("lost on the highway", "drive"), ("I'll drive", "drive"),
            ("I\u{2019}m on the next plane home", "flight"), ("空港のベンチ", "flight"),
            ("I can hear your heartbeat", "heart"), ("my heart is beating in the hall", "heart"), ("鼓動を数えて", "heart"),
            ("spent my money on a map", "money"), ("お金なら少し", "money"),
            ("nobody sang on my birthday", "birthday"), ("誕生日の歌", "birthday"),
            ("call me when the lights go down", "call"), ("don't call me", "call"), ("電話を待つ", "call"),
            ("wake me up at seven", "time"), ("3 in the morning again", "time"), ("half past nine", "time"), ("5時の鐘", "time"),
            ("Friday never felt so far away", "day"), ("日曜の庭", "day"),
        ]
        for (text, kind) in expected { XCTAssertEqual(name(text), kind, text) }
    }

    func testLinesThatDoNot() {
        for text in ["I love you tonight", "you drive me crazy", "it drives me wild", "you can call me crazy", "call me yours",
                     "cease fire", "open fire", "花火が上がる", "we could fly", "so cold", "burn it down", "all the time", "one of these days",
                     "ring ring", "what a plain old song", "season of rest", "raincoat weather", "two of us", "at one with you",
                     "no one am I", "3時間だけ", "上海で会おう", "moonshine", "monkey business", "Romeo stood there", "Georgia in my head", "nice and easy"] {
            XCTAssertNil(name(text), text)
        }
    }

    func testPlaces() {
        func landmark(_ text: String) -> String? {
            guard case .place(let place)? = MessageCard.kind(of: text) else { return nil }
            return place.landmark
        }
        XCTAssertEqual(landmark("Meet me by the water in Lisbon"), "Praça do Comércio, Lisbon")
        XCTAssertEqual(landmark("東京の空"), "Tokyo Tower")
        XCTAssertEqual(landmark("東京都の朝"), "Tokyo Tower", "not Kyoto")
        XCTAssertEqual(landmark("lost in Shibuya, Tokyo"), "Shibuya Crossing, Tokyo")
        XCTAssertEqual(landmark("back in L.A. again"), "Griffith Observatory, Los Angeles")
        XCTAssertNil(landmark("la la la"))
        for place in MessagePlace.all {
            XCTAssertTrue((-90...90).contains(place.latitude) && (-180...180).contains(place.longitude), place.landmark)
            XCTAssertFalse(place.names.isEmpty)
            XCTAssertNotNil(NSImage(systemSymbolName: place.symbol, accessibilityDescription: nil), place.symbol)
            XCTAssertNotNil(landmark(place.names[0]), place.names[0])
        }
        XCTAssertEqual(Set(MessagePlace.all.map(\.landmark)).count, MessagePlace.all.count)
    }

    func testClockTimes() {
        func time(_ text: String) -> Int? { MessageCard.time(in: .init(text)) }
        XCTAssertEqual(time("3:05 and wide awake"), 185)
        XCTAssertEqual(time("3am"), 180)
        XCTAssertEqual(time("4 a.m. again"), 240)
        XCTAssertEqual(time("two o'clock"), 120)
        XCTAssertEqual(time("quarter past ten"), 615)
        XCTAssertEqual(time("quarter to one"), 45, "12:45")
        XCTAssertEqual(time("twelve o'clock"), 0)
        XCTAssertEqual(time("meet at midnight"), 0)
        XCTAssertEqual(time("7時半"), 450)
        XCTAssertEqual(time("十時"), 600)
        XCTAssertNil(time("seven summers"))
        XCTAssertEqual(MessageCard.kind(of: "wake me up at seven"), .time(minutes: 420, alarm: true))
        XCTAssertEqual(MessageCard(kind: .time(minutes: 30, alarm: false)).caption.text, "12:30")
        XCTAssertEqual(MessageCard.kind(of: "Sundays with you"), .day(6))
        XCTAssertEqual(MessageCard(kind: .day(6)).caption.text, "Sunday")
    }

    private func song(_ texts: [Int: String], count: Int, chunk: (Int) -> Int = { _ in 0 }) -> [(row: Int, text: String, section: Int)] {
        (0..<count).map { ($0, texts[$0] ?? "plain line \($0)", chunk($0)) }
    }

    func testCardsAreSpacedOut() {
        // Within one section: 16 lines apart.
        XCTAssertEqual(MessageCard.cards(song([0: "the moon", 8: "the rain", 16: "the snow"], count: 20)).keys.sorted(), [0, 16])
        // A new section: 6.
        XCTAssertEqual(MessageCard.cards(song([0: "the moon", 5: "the rain", 7: "the snow"], count: 20) { $0 / 4 }).keys.sorted(), [0, 7])
        // The same thing: 30; another place: no such wait.
        XCTAssertEqual(MessageCard.cards(song([0: "the moon", 20: "a moon", 31: "my moon"], count: 40)).keys.sorted(), [0, 31])
        XCTAssertEqual(MessageCard.cards(song([0: "in Paris", 17: "in London"], count: 20)).keys.sorted(), [0, 17])
        // A line sung before is a plain bubble, even when its first time had no card.
        XCTAssertEqual(MessageCard.cards(song([0: "in Paris", 3: "the rain, again", 20: "The rain again"], count: 30)).keys.sorted(), [0])
    }

    func testThePictureSlowsToAStop() {
        XCTAssertEqual(MessageCard.clock(-1, still: false), 0)
        XCTAssertEqual(MessageCard.clock(2, still: false), 2)
        let end = MessageCard.clock(MessageCard.span, still: false)
        XCTAssertEqual(MessageCard.clock(MessageCard.span + 60, still: false), end)
        XCTAssertEqual(MessageCard.clock(MessageCard.span - 0.01, still: false), end, accuracy: 0.001, "no jump at the end")
        var last = 0.0
        for step in 1...100 {
            let now = MessageCard.clock(Double(step) * 0.1, still: false)
            XCTAssertGreaterThanOrEqual(now, last)
            XCTAssertLessThanOrEqual(now - last, 0.1001)
            last = now
        }
        XCTAssertEqual(MessageCard.clock(0, still: true), MessageCard.clock(9, still: true), "Reduce Motion: still")
    }

    func testALateOrMissingPictureLeavesAPlainBubble() async throws {
        let pictures = MessageCardPictures()
        var asked = 0
        var online = false
        pictures.snapshot = { _ in asked += 1; return online ? NSImage(size: CGSize(width: 4, height: 2)) : nil }
        func settle() async { for _ in 0..<20 { await Task.yield() } }
        let cards = [2: MessageCard(kind: .sea), 9: MessageCard(kind: .rain)]
        let starts = { (row: Int) -> Double in Double(row) * 10 }
        var show = MessageCardShow()
        XCTAssertEqual(show.shown(cards, starts: starts, at: 5, pictures: pictures), [:])
        await settle()
        XCTAssertEqual(asked, 1)
        // Offline as the line comes: a plain bubble, and it stays one.
        XCTAssertEqual(show.shown(cards, starts: starts, at: 19.5, pictures: pictures), [:])
        pictures.keep(NSImage(size: CGSize(width: 4, height: 2)), as: .aerial(.sea))
        XCTAssertEqual(show.shown(cards, starts: starts, at: 21, pictures: pictures), [:], "never turns into a card while it shows")
        // Back before it: decided again. A drawn card needs no picture.
        XCTAssertEqual(show.shown(cards, starts: starts, at: 10, pictures: pictures), [:])
        XCTAssertEqual(show.shown(cards, starts: starts, at: 21, pictures: pictures).keys.sorted(), [64])
        XCTAssertEqual(show.shown(cards, starts: starts, at: 91, pictures: pictures).keys.sorted(), [64, 288])
        // Offline isn't asked again at once.
        online = true
        pictures.prepare([MessageCard(kind: .flight)])
        await settle()
        XCTAssertTrue(pictures.ready(MessageCard(kind: .flight)))
        for n in 0..<MessageCardPictures.kept + 3 {
            XCTAssertNotNil(pictures.image(.aerial(.flight)), "one being drawn stays")
            var aerial = MessageCardPictures.Aerial.sea
            aerial.heading = Double(n)
            pictures.keep(NSImage(), as: .aerial(aerial))
        }
        XCTAssertFalse(pictures.ready(MessageCard(kind: .sea)), "only the newest are kept")
    }

    func testTheBundledPhotographsAreThere() async {
        let pictures = MessageCardPictures()
        let kinds: [MessageCard.Kind] = [.moon, .snow, .fire, .birthday]
        pictures.prepare(kinds.map { MessageCard(kind: $0) })
        for _ in 0..<50 { await Task.yield() }
        for kind in kinds { XCTAssertTrue(pictures.ready(MessageCard(kind: kind)), kind.name) }
        for kind in [MessageCard.Kind.rain, .call, .day(0), .heart, .money, .time(minutes: 0, alarm: false)] {
            XCTAssertNil(MessageCardPictures.picture(for: kind))
        }
    }

    func testBackingWordsNeverMakeACard() {
        func word(_ text: String, _ at: Double) -> LyricsFetcher.Word { .init(text: text, start: at, end: at + 0.4) }
        let line = LyricsFetcher.Line(start: 0, end: 4, text: "stay a while (in the rain)",
                                      words: [word("stay", 0), word("a", 0.5), word("while", 1), word("(in", 1.5), word("the", 2), word("rain)", 2.5)],
                                      isInstrumental: false, wordTimed: true)
        XCTAssertEqual(MessageCard.cards(MessageCard.leads([line], lifts: true, chunks: [:])).count, 0)
        XCTAssertEqual(MessageCard.cards(MessageCard.leads([line], lifts: false, chunks: [:])).count, 1)
    }

    func testTheNewestCardStaysSharp() {
        let height: CGFloat = 600, em: CGFloat = 38
        let plain = TextThread.TopEdge.free(em: em, height: height), card = TextThread.TopEdge.free(em: em, height: height, card: 1)
        XCTAssertLessThan(card.zone, plain.zone)
        XCTAssertGreaterThanOrEqual(height - card.zone, em * MessageCard.sharpEms - 0.01)
        XCTAssertEqual(TextThread.TopEdge.free(em: em, height: height, card: 0), plain)
    }
}
