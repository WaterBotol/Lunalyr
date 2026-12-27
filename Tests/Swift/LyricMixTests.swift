import XCTest
@testable import VersoCustom

/// Layouts that take turns within a song (`LyricMix`). Every lyric here is invented.
@MainActor
final class LyricMixTests: XCTestCase {
    /// Lines a word every `beat`, `rest` apart; "|" is a break of `pause`.
    static func song(_ text: String, beat: Double = 0.4, rest: Double = 0.4, pause: Double = 6) -> [LyricsFetcher.Line] {
        var now = 5.0, lines: [LyricsFetcher.Line] = []
        for row in text.split(separator: "/") {
            guard row != "|" else { now += pause; continue }
            let words = row.split(separator: " ").enumerated().map { LyricsFetcher.Word(text: String($1), start: now + Double($0) * beat, end: now + Double($0 + 1) * beat) }
            lines.append(LyricsFetcher.Line(start: now, end: words.last!.end, text: String(row), words: words, isInstrumental: false, wordTimed: true))
            now = words.last!.end + rest
        }
        return lines
    }
    static let verseOne = "tiny harbours rattle by the garden/paper compasses are turning north/marble engines follow every river/nobody has counted all the bridges/copper kettles hum beneath the window/somebody is walking to the door"
    static let verseTwo = "wooden bicycles are leaning over/velvet ladders lead into the trees/seven sparrows argue on the railing/winter packs its cases by the stairs/silver ferries carry in the evening/almost everyone is almost there"
    static let chorus = "carry the lantern home/louder than thunder under the harbour/carry the lantern over the water/carry it home again"
    static let bridge = "hollow umbrellas bloom without weather/amber orchards sleep without sound/quiet windmills gather up the distance/gentle engines turn themselves around"
    static let whole = [verseOne, chorus, verseTwo, chorus, bridge, chorus].joined(separator: "/")

    func testThePartsOfASongAreFoundFromItsWords() {
        // (With pauses between them, and without any.)
        for text in [Self.whole, [Self.verseOne, Self.chorus, Self.verseTwo, Self.chorus, Self.bridge, Self.chorus].joined(separator: "/|/")] {
            let parts = SongParts.of(Self.song(text)), quiet = text.contains("|")
            XCTAssertEqual(Array(parts[0..<4]), [.verse, .verse, .verse, .verse])
            if !quiet { XCTAssertEqual(Array(parts[4..<6]), [.build, .build]) }
            XCTAssertEqual(Array(parts[6..<10]), [.chorus, .chorus, .chorus, .chorus]); XCTAssertEqual(parts[10], .verse)
            XCTAssertEqual(Array(parts[16..<20]), [.chorus, .chorus, .chorus, .chorus]); XCTAssertEqual(parts[20], .bridge)
            XCTAssertEqual(Array(parts[24..<28]), [.chorus, .chorus, .chorus, .chorus])
        }
    }

    /// A line said twice in a row is no chorus, nor is a song that is all refrain, nor one with nothing that comes back.
    func testNoChorusWhereThereIsNone() {
        for text in [Self.verseOne + "/" + Self.verseTwo, "hey now hey now/hey now hey now/" + Self.verseOne, [Self.chorus, Self.chorus, Self.chorus, Self.chorus].joined(separator: "/")] {
            XCTAssertFalse(SongParts.of(Self.song(text)).contains(.chorus), text)
        }
        XCTAssertEqual(SongParts.of([]), []); XCTAssertEqual(SongParts.of(Self.song("one line")), [.verse])
    }

    /// What comes back ahead of the chorus, but not every time, leads into it.
    func testALeadInThatComesBackIsNoChorus() {
        let lead = "and the evening leans against the glass/and the evening will not let us pass"
        let parts = SongParts.of(Self.song([Self.verseOne, lead, Self.chorus, Self.verseTwo, lead, Self.chorus, Self.bridge, Self.chorus].joined(separator: "/")))
        XCTAssertEqual(Array(parts[6..<12]), [.build, .build, .chorus, .chorus, .chorus, .chorus])
    }

    func testEveryMixDealsOutAWholeSong() {
        let songs = [Self.song(Self.whole), Self.song(Self.whole, beat: 0.17, rest: 0.1), Self.song(Self.whole, beat: 0.8, rest: 1.5), Self.song(Self.verseOne + "/|/" + Self.verseTwo), Self.song("one line"), []]
        for mix in LyricMix.all { for (s, lines) in songs.enumerated() { for seed in [0, 7, 90_001] {
            let plan = LyricMixPlan.make(mix, lines: lines, seed: seed), note = "\(mix.name), song \(s)"
            XCTAssertEqual(plan.layouts.count, lines.count, note)
            XCTAssertTrue(Set(plan.layouts).isSubset(of: mix.layouts), note)
            // A seam wherever the layout changes and nowhere else.
            for row in lines.indices.dropFirst() { XCTAssertEqual(plan.seams[row] != nil, plan.layouts[row] != plan.layouts[row - 1], "\(note), line \(row)") }
            // None is shown for a moment only.
            var from = 0
            for row in lines.indices.dropFirst() where plan.layouts[row] != plan.layouts[row - 1] {
                XCTAssertGreaterThanOrEqual(lines[row].start - lines[from].start, s == 1 ? 1.5 : 3, "\(note), line \(row)"); from = row
            }
            XCTAssertEqual(plan, LyricMixPlan.make(mix, lines: lines, seed: seed), "the same every time")
        } } }
    }

    /// A chorus is its own, and the same each time it comes back; the verses go on through theirs.
    func testAChorusLooksTheSameEachTime() {
        let lines = Self.song(Self.whole)
        for mix in LyricMix.all where !mix.isOne {
            let plan = LyricMixPlan.make(mix, lines: lines, seed: 3)
            XCTAssertEqual(Array(plan.layouts[6..<10]), Array(plan.layouts[16..<20]), mix.name); XCTAssertEqual(Array(plan.layouts[6..<10]), Array(plan.layouts[24..<28]), mix.name)
            XCTAssertTrue(plan.layouts[6..<10].allSatisfy(mix.chorus.contains), mix.name)
            XCTAssertGreaterThanOrEqual(Set(plan.layouts).count, 3, mix.name)
            XCTAssertEqual(plan.seams[6], mix.into, mix.name); XCTAssertEqual(plan.seams[10], mix.out, mix.name)
        }
    }

    /// A mix that is one layout: all of a song in it, no seams, and each line told where in the song it is.
    func testAMixThatIsOneLayoutKnowsItsPlaceInTheSong() {
        let lines = Self.song(Self.whole), ones = LyricMix.all.filter(\.isOne)
        XCTAssertEqual(ones.map(\.id), ["elbowRoom", "freshPaint", "everyLine", "dynamic"])
        for mix in ones {
            let plan = LyricMixPlan.make(mix, lines: lines, seed: 3)
            XCTAssertEqual(Set(plan.layouts), mix.layouts); XCTAssertTrue(plan.seams.isEmpty); XCTAssertEqual(plan.places.count, lines.count)
            XCTAssertTrue(LyricMixPlan.make(mix, lines: [], seed: 3).places.isEmpty)
            // (Dynamic hears the parts of a song in its own way: `DynamicLayoutTests`.)
            if mix.id == "dynamic" { continue }
            XCTAssertEqual(plan.places.map(\.part), plan.parts)
            XCTAssertEqual(plan.places[6..<10].map(\.row), [0, 1, 2, 3]); XCTAssertEqual(plan.places[6..<10].map(\.visit), [0, 0, 0, 0]); XCTAssertEqual(plan.places[24].visit, 2)
            XCTAssertEqual(plan.places[6].last, .build); XCTAssertEqual(plan.places[9].next, .verse); XCTAssertNil(plan.places[27].next)
            // Where no chorus can be told there is one all the same, and a song that is not there has nothing.
            XCTAssertTrue(LyricMixPlan.make(mix, lines: Self.song(Self.verseOne + "/|/" + Self.verseTwo), seed: 3).places.contains { $0.part == .chorus })
        }
        XCTAssertTrue(LyricMixPlan.make(LyricMix.all[0], lines: lines, seed: 3).places.isEmpty)
    }

    /// Every Line: another layout for each line, none of them twice in a row, those of its part, and never one that hides the
    /// wallpaper. Fresh Paint lies on paint from the first line to the last, in another colour in each part.
    func testEveryLineIsNewAndPaintIsAllOrNothing() throws {
        let lines = Self.song(Self.whole), every = try XCTUnwrap(LyricMix.all.first { $0.id == "everyLine" }), fresh = try XCTUnwrap(LyricMix.all.first { $0.id == "freshPaint" })
        for seed in 0..<12 {
            let places = LyricMixPlan.make(every, lines: lines, seed: seed).places, kinds = places.map { Weld.kind(.everyLine, $0) }
            for i in kinds.indices.dropFirst() where lines[i].start - lines[i - 1].start >= 2 { XCTAssertNotEqual(kinds[i], kinds[i - 1], "seed \(seed), line \(i)") }
            for (place, kind) in zip(places, kinds) { XCTAssertTrue(Weld.kinds(.everyLine, place.part).contains(kind)); XCTAssertFalse(Weld.paints(.everyLine, place)) }
            XCTAssertGreaterThanOrEqual(Set(kinds).count, 10)
        }
        XCTAssertEqual(LyricMix.all.flatMap(\.layouts).filter(Weld.based), [.freshPaint])
        let sections = LyricMixPlan.make(fresh, lines: lines, seed: 3).places.map(\.section), parts = LyricMixPlan.make(fresh, lines: lines, seed: 3).parts
        XCTAssertEqual(sections.first, 0)
        for i in sections.indices.dropFirst() { XCTAssertEqual(sections[i], sections[i - 1] + (parts[i] == parts[i - 1] ? 0 : 1), "line \(i)") }
    }

    func testAMixIsFoundForEveryGenre() {
        let named: [String: [String]] = ["Rock": ["headliner"], "Hard Rock": ["headliner"], "Pop/Rock": ["headliner"], "Pop": ["showtime"], "K-Pop": ["showtime"], "J-Pop": ["showtime"], "Dance": ["club"], "Electronic": ["club"],
                                         "Dance Pop": ["club"], "Hip-Hop/Rap": ["block"], "R&B/Soul": ["afterHours"], "Jazz": ["afterHours"], "Singer/Songwriter": ["daydream"], "Folk": ["daydream"], "Indie Folk": ["daydream"],
                                         "Classical": ["daydream"], "Country": ["daydream"], "Dream Pop": ["afterHours", "daydream"],
                                         // (These say nothing: any but the plainly wrong ones, by the song.)
                                         "Alternative": ["headliner", "showtime", "afterHours", "daydream"], "Indie Pop": ["headliner", "showtime", "afterHours", "daydream"]]
        for (genre, ids) in named {
            XCTAssertEqual(Set((0..<40).map { LyricMix.matching(MusicKind.of(genre), mood: .neutral, seed: $0 * 7919 + 3).id }), Set(ids), genre)
            XCTAssertEqual(LyricMix.matching(MusicKind.of(genre), mood: .neutral, seed: 12), LyricMix.matching(MusicKind.of(genre), mood: .neutral, seed: 12), "a song is the same every time")
        }
        // With no genre, by the mood: always one of them.
        for energy in stride(from: 0.0, through: 1, by: 0.1) { for organic in stride(from: 0.0, through: 1, by: 0.1) {
            var mood = TrackMood.neutral; mood.energy = energy; mood.organic = organic
            XCTAssertFalse(LyricMix.matching(nil, mood: mood).paints); XCTAssertNil(MusicKind.of("Spoken Word"))
        } }
        XCTAssertEqual(Set(MusicKind.allCases), Set(LyricMix.all.flatMap(\.suits)))
    }

    /// Artists Apple files under "Alternative", by the styles MusicBrainz has for them (as it gave them on 27 Dec 2026).
    func testAnArtistsStylesSayMoreThanAlternative() {
        XCTAssertEqual(MusicKind.of(styles: ["dream pop": 18, "indie pop": 9, "shoegaze": 6, "pop": 2, "slowcore": 2, "indie rock": 1]), .dream)
        XCTAssertEqual(MusicKind.of(styles: ["indie pop": 7, "dream pop": 7, "neo-psychedelia": 3, "bedroom pop": 3, "downtempo": 2, "alternative": 2, "pop": 1]), .dream)
        XCTAssertEqual(MusicKind.of(styles: ["alternative rock": 19, "indie rock": 9, "pop rock": 6, "new wave": 5, "post-punk revival": 5, "rock": 3]), .rock)
        XCTAssertEqual(MusicKind.of(styles: ["singer-songwriter": 11, "indie rock": 9, "indie folk": 9, "folk": 4, "chamber pop": 3, "indie": 2, "female vocals": 2]), .acoustic)
        XCTAssertEqual(MusicKind.of(styles: ["psychedelic rock": 15, "neo-psychedelia": 14, "psychedelic pop": 10, "alternative rock": 5, "indie rock": 4]), .dream)
        XCTAssertNil(MusicKind.of(styles: [:])); XCTAssertNil(MusicKind.of(styles: ["indie": 5, "alternative": 3, "female vocals": 9, "icon": 11]))
    }

    /// Asked for only where the genre says nothing, again when there was no answer, and then never more.
    func testAnArtistsStylesAreAskedForOnce() async throws {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.ArtistStyles")
        actor Count { var asked = 0; func next() -> Int { asked += 1; return asked } }
        let count = Count(), genres = SongGenres(defaults: defaults, find: { _, _ in .failed }, styles: { _ in await count.next() < 3 ? nil : ["dream pop": 4] }, retries: [0.01, 0.01, 0.01])
        XCTAssertEqual(genres.kind("Rock", artist: "The Made Ups"), .rock); XCTAssertNil(genres.kind(nil, artist: "The Made Ups"))
        let before = await count.asked; XCTAssertEqual(before, 0)
        for _ in 0..<5 { XCTAssertEqual(genres.kind("Alternative", artist: "The Made Ups"), .indie) }
        for _ in 0..<200 where genres.styled.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        for _ in 0..<5 { XCTAssertEqual(genres.kind("Alternative", artist: "The Made Ups"), .dream) }
        let asked = await count.asked; XCTAssertEqual(asked, 3)
        let again = SongGenres(defaults: defaults, find: { _, _ in .failed }, styles: { _ in XCTFail("asked again"); return nil }, retries: [])
        XCTAssertEqual(again.kind("Indie Rock", artist: "The Made Ups"), .dream)
    }

    /// A song has nearly all its mix has to give, and none for long. (There were three to five to a mix, the same in every song.)
    func testASongHasManyLayouts() {
        let lines = Self.song(Self.whole)
        for mix in LyricMix.all where !mix.paints && !mix.isOne {
            XCTAssertGreaterThanOrEqual(mix.layouts.count, 9, mix.name)
            var openings: Set<LyricComposition> = []
            for seed in 0..<8 {
                let plan = LyricMixPlan.make(mix, lines: lines, seed: seed); openings.insert(plan.layouts[0])
                XCTAssertGreaterThanOrEqual(Set(plan.layouts).count, 7, "\(mix.name), \(seed)")
                var run = 1; for row in lines.indices.dropFirst() { run = plan.layouts[row] == plan.layouts[row - 1] ? run + 1 : 1; XCTAssertLessThanOrEqual(run, 4, "\(mix.name), \(seed), line \(row)") }
            }
            XCTAssertGreaterThanOrEqual(openings.count, 3, "songs of \(mix.name) do not all begin alike")
        }
    }

    /// A big move says that the song has gone on to another part; inside one, layouts change quietly.
    func testOnlyANewPartIsMadeMuchOf() {
        let lines = Self.song(Self.whole), begins = SongParts.begin(lines), plain = Self.song(Self.verseOne + "/|/" + Self.verseTwo)
        for mix in LyricMix.all where !mix.isOne { for seed in 0..<12 {
            let plan = LyricMixPlan.make(mix, lines: lines, seed: seed)
            for (row, seam) in plan.seams { XCTAssertEqual(seam == mix.within, mix.paints || !begins.contains(row), "\(mix.name), \(seed), line \(row): \(seam)") }
            XCTAssertEqual(plan.seams[20] == mix.out && !mix.seams.contains(mix.out), false, "on to a bridge by a way of its own")
            // With no part to be told, it is where a chorus's layout has its turn.
            guard !mix.paints else { continue }
            let large = LyricMixPlan.make(mix, lines: plain, seed: seed).seams.values.filter { $0 != mix.within }.count; XCTAssertLessThanOrEqual(large, 2, mix.name)
        } }
    }

    func testTheMixesAreWellMade() {
        XCTAssertEqual(Set(LyricMix.all.map(\.id)).count, LyricMix.all.count); XCTAssertEqual(Set(LyricMix.all.map(\.name)).count, LyricMix.all.count)
        for mix in LyricMix.all {
            if mix.isOne { XCTAssertEqual(mix.layouts.count, 1, mix.name) } else { XCTAssertGreaterThanOrEqual(mix.layouts.count, 3, mix.name); XCTAssertGreaterThanOrEqual(mix.verse.count, 2, mix.name) }
            // Only layouts that take the two typefaces of the mix, and those are on every Mac.
            XCTAssertTrue(mix.layouts.allSatisfy(\.isPoster), mix.name)
            for name in [mix.type.large, mix.type.small] where !name.isEmpty { XCTAssertNotNil(NSFont(name: name, size: 12), "\(mix.name): \(name)") }
            if mix.paints { XCTAssertTrue(mix.layouts.allSatisfy(\.canPaint), mix.name) } else { XCTAssertFalse(mix.layouts.contains { $0.paintsGround }, mix.name) }
        }
        XCTAssertNil(LyricMix.playing(nil, kind: .pop, mood: .neutral)); XCTAssertNil(LyricMix.playing("gone", kind: .pop, mood: .neutral))
        XCTAssertEqual(LyricMix.playing("club", kind: .acoustic, mood: .neutral)?.id, "club"); XCTAssertEqual(LyricMix.playing(LyricMix.automatic, kind: .acoustic, mood: .neutral)?.id, "daydream")
    }

    /// Kept with the layout, and played only while no one layout is chosen.
    func testTheSettingIsKept() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.LyricMix"), s = VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter())
        XCTAssertNil(s.lyricMix); s.lyricMix = "club"; s.lyricComposition = nil; XCTAssertEqual(s.playingMix, "club")
        s.lyricComposition = .heavy; XCTAssertNil(s.playingMix); XCTAssertNil(s.lyricMix); s.lyricComposition = nil; s.lyricMix = "club"
        XCTAssertEqual(VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter()).lyricMix, "club")
        defaults.set("gone", forKey: VersoCustom.Settings.lyricMixKey); XCTAssertNil(VersoCustom.Settings(defaults: defaults, notifications: NotificationCenter()).lyricMix)
    }

    /// Two songs in one mix do not turn the same pages in the same order, and a song always turns its own.
    func testEachSongHasAnOrderOfItsOwn() {
        let lines = Self.song(Self.whole), mix = LyricMix.all[0]
        XCTAssertNotEqual(LyricMixPlan.make(mix, lines: lines, seed: 5).turn, LyricMixPlan.make(mix, lines: lines, seed: 6).turn)
        XCTAssertEqual(LyricMixPlan.make(mix, lines: lines, seed: -5), LyricMixPlan.make(mix, lines: lines, seed: -5)); XCTAssertGreaterThanOrEqual(LyricMixPlan.make(mix, lines: lines, seed: .min + 1).turn, 0)
    }

    /// Both lines are home and whole outside the seam, and nothing jumps in it.
    func testASeamBeginsAndEndsAtRest() {
        for seam in MixSeam.allCases { for turned in [false, true] {
            XCTAssertEqual(MixSeamPose(comes: seam, goes: seam, turned: turned).shape, MixSeamPose.Shape())
            XCTAssertEqual(MixSeamPose(goes: seam, until: 0, turned: turned).shape.x, 0); XCTAssertEqual(MixSeamPose(goes: seam, until: 0, turned: turned).shape.scale, 1)
            let there = MixSeamPose(comes: seam, since: 1.5, turned: turned).shape
            XCTAssertEqual(there.x, 0, accuracy: 0.002); XCTAssertEqual(there.y, 0, accuracy: 0.002); XCTAssertEqual(there.scale, 1, accuracy: 0.002); XCTAssertEqual(there.opacity, 1)
            guard seam != .cut else { continue }
            let gone = MixSeamPose(goes: seam, until: seam.span, turned: turned).shape
            XCTAssertTrue(gone.opacity < 0.01 || abs(gone.x) > 1 || abs(gone.y) > 1, "\(seam) is gone")
            var last = MixSeamPose(goes: seam, until: 0, turned: turned).shape
            for t in stride(from: 0.0, through: seam.span, by: 1.0 / 60) {
                let now = MixSeamPose(goes: seam, until: t, turned: turned).shape
                XCTAssertLessThan(abs(now.x - last.x), seam == .whip ? 0.30 : 0.13); XCTAssertLessThan(abs(now.y - last.y), 0.13); XCTAssertLessThan(abs(now.scale - last.scale), 0.15); last = now
            }
        } }
    }

    /// A whip smears what goes by, as far as it goes while the shutter is open, and nothing that stands; no other seam does.
    func testOnlyAWhipSmears() {
        for seam in MixSeam.allCases {
            XCTAssertEqual(MixSeamPose(goes: seam, until: 0).smear.x, 0); XCTAssertEqual(MixSeamPose(comes: seam, since: 1.2).smear.x, 0, accuracy: 0.002)
            let going = MixSeamPose(goes: seam, until: seam.span * 0.8).smear.x, coming = MixSeamPose(comes: seam, since: 0.05).smear.x
            if seam == .whip { XCTAssertLessThan(going, -0.10); XCTAssertLessThan(coming, -0.10); XCTAssertGreaterThan(MixSeamPose(goes: seam, until: seam.span * 0.8, turned: true).smear.x, 0.10) } else { XCTAssertEqual(going, 0); XCTAssertEqual(coming, 0) }
        }
    }

    func testAPartBeginsWhereItChanges() {
        XCTAssertEqual(SongParts.begin(Self.song(Self.whole)), [6, 10, 16, 20, 24]); XCTAssertEqual(SongParts.begin(Self.song(Self.verseOne)), []); XCTAssertEqual(SongParts.begin([]), [])
        XCTAssertFalse(LyricComposition.book.whips || LyricComposition.road.whips || LyricComposition.textMessages.whips || LyricComposition.dive.whips); XCTAssertTrue(LyricComposition.strobe.whips)
    }
}

@MainActor
final class SongGenresTests: XCTestCase {
    private func result(_ title: String, _ artist: String, _ genre: String?) -> ArtworkProvider.Result {
        ArtworkProvider.Result(artworkUrl100: nil, trackName: title, artistName: artist, collectionName: nil, trackTimeMillis: nil, primaryGenreName: genre)
    }

    func testTheGenreIsThisArtistsForThatSong() {
        let found = [result("Paper Harbour", "Somebody Else", "Country"), result("Paper Harbour", "The Made Ups", "Rock"), result("Paper Harbour (Live)", "The Made Ups & Friends", "Rock"),
                     result("Paper Harbour", "The Made Ups", "Pop"), result("Glass River", "The Made Ups", "Jazz")]
        XCTAssertEqual(ArtworkProvider.genre(in: found, title: "Paper Harbour", artist: "The Made Ups"), "Rock")
        XCTAssertEqual(ArtworkProvider.genre(in: [found[4]], title: "Paper Harbour", artist: "The Made Ups"), "Jazz", "the artist's, where the song is not found")
        XCTAssertNil(ArtworkProvider.genre(in: [found[0]], title: "Paper Harbour", artist: "The Made Ups"), "never somebody else's")
        XCTAssertNil(ArtworkProvider.genre(in: [], title: "Paper Harbour", artist: "The Made Ups"))
    }

    /// Asked once however often the view asks, remembered from then on, "none" too; what failed is not.
    func testASongIsAskedAboutOnce() async throws {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("LunalyrTests.SongGenres")
        actor Count { var asked: [String] = []; func add(_ title: String) { asked.append(title) } }
        let count = Count()
        let genres = SongGenres(defaults: defaults) { title, _ in await count.add(title); return title == "Known" ? .genre("Rock") : title == "Unknown" ? .none : .failed }
        for _ in 0..<5 { for title in ["Known", "Unknown", "Offline"] { XCTAssertNil(genres.genre(title: title, artist: "The Made Ups")) } }
        for _ in 0..<100 where genres.known.count < 2 { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(genres.genre(title: "Known", artist: "The Made Ups"), "Rock"); XCTAssertNil(genres.genre(title: "Unknown", artist: "The Made Ups"))
        XCTAssertNil(genres.genre(title: "Known", artist: "")); XCTAssertNil(genres.genre(title: "", artist: "The Made Ups"))
        let asked = await count.asked.sorted(); XCTAssertEqual(asked, ["Known", "Offline", "Unknown"])
        let again = SongGenres(defaults: defaults) { _, _ in XCTFail("asked again"); return .failed }
        XCTAssertEqual(again.genre(title: "Known", artist: "The Made Ups"), "Rock"); XCTAssertEqual(again.known.count, 2)
    }
}
