import AppKit
import Combine
import XCTest
@testable import VersoCustom

/// The owner, 26 Dec 2026: "its wrong and then corrects itself slowly after".
/// A cover belongs to one song. Whatever its sources do -- answer late, in the
/// wrong order, for another song or not at all -- no song is ever shown with
/// another's, and each gets its own in one change.
@MainActor
final class SongCoverTests: XCTestCase {
    /// Invented songs, each album's cover a colour of its own.
    private enum Disc: String, CaseIterable {
        case red = "Low Water", green = "Copper Lanterns", blue = "Velvet Hour", yellow = "Harbour Hits"
        var picture: Data { FakeImages.plain(hue: [0, 1.0 / 3, 2.0 / 3, 1.0 / 6][Self.allCases.firstIndex(of: self)!]) }
        func song(_ title: String, _ n: Int, has: Bool = true, artist: String = "The Harbour Lights", seconds: Double = 200) -> FakeMusicApp.Song {
            FakeMusicApp.Song(id: String(format: "%016X", n), name: title, artist: artist, album: rawValue, duration: seconds, artwork: has ? picture : nil)
        }
        /// Which disc's cover this is.
        static func of(_ image: NSImage?) -> Disc? {
            guard let image, let bitmap = image.cgImage(forProposedRect: nil, context: nil, hints: nil).map(NSBitmapImageRep.init(cgImage:)),
                  let c = bitmap.colorAt(x: bitmap.pixelsWide / 2, y: bitmap.pixelsHigh / 2)?.usingColorSpace(.deviceRGB) else { return nil }
            let r = c.redComponent > 0.5, g = c.greenComponent > 0.5, b = c.blueComponent > 0.5
            return r && g ? .yellow : r ? .red : g ? .green : b ? .blue : nil
        }
    }

    /// A catalogue that answers when it is told to.
    private final class SlowCatalogue: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: [(title: String, answer: CheckedContinuation<Data?, Never>)] = []
        private(set) var asked: [String] = []
        func search(_ track: NowPlayingMonitor.Track) async -> Data? {
            await withCheckedContinuation { answer in lock.withLock { asked.append(track.title); waiting.append((track.title, answer)) } }
        }
        func answer(_ title: String, _ data: Data?) {
            let due = lock.withLock { () -> [CheckedContinuation<Data?, Never>] in
                defer { waiting.removeAll { $0.title == title } }
                return waiting.filter { $0.title == title }.map(\.answer)
            }
            due.forEach { $0.resume(returning: data) }
        }
        func waits(_ title: String) -> Bool { lock.withLock { waiting.contains { $0.title == title } } }
    }

    /// A player, and every cover published for each song it plays.
    @MainActor
    private final class Deck {
        let h: PlayerHarness, catalogue = SlowCatalogue(), covers: SongCovers
        private(set) var published: [(title: String, disc: Disc?)] = []
        private var watch: AnyCancellable?

        init(_ songs: [FakeMusicApp.Song], covers: SongCovers = SongCovers(), system: Bool = false, split: Bool = false) {
            self.covers = covers
            let catalogue = catalogue
            var services = NowPlayingServices.offline
            services.covers = covers
            services.catalogueArtwork = { await catalogue.search($0) }
            services.followsSystem = Just(system).eraseToAnyPublisher()
            let music = FakeMusicApp()
            music.queue = songs
            h = PlayerHarness(music: music, services: services, split: split)
            watch = h.monitor.$cover.dropFirst().sink { [weak self] cover in
                guard let cover, let self else { return }
                self.published.append((cover.track.title, Disc.of(cover.image)))
            }
            h.start()
        }
        var monitor: NowPlayingMonitor { h.monitor }
        /// The cover drawn for the song on, as any view reads it.
        var shown: Disc? { Disc.of(monitor.currentTrackArtwork) }
        /// Music moves on and says so; its scripts have not been answered yet.
        func turns(to k: Int) { h.music.index = k; h.postMusic(h.music.queue[k], "Playing") }
        func plays(_ k: Int) { turns(to: k); h.scheduler.drain() }
        func settle(_ done: () -> Bool) async { await h.settle(until: done) }
        /// Time enough for whatever is on its way to land.
        func rest() async { await h.settle(until: { false }, timeout: 0.12) }
        func changes(_ title: String) -> [Disc?] { published.filter { $0.title == title }.map(\.disc) }
    }

    // MARK: In the player

    func testEachSongGetsItsOwnCoverInOneChange() async {
        for split in [false, true] {
            let deck = Deck([Disc.red.song("One", 1), Disc.green.song("Two", 2), Disc.blue.song("Three", 3)], split: split)
            for (k, disc) in [(1, Disc.green), (2, .blue), (0, .red)] {
                deck.turns(to: k)
                XCTAssertTrue([nil, disc].contains(deck.shown), "its own or none, never the last song's")
                deck.h.scheduler.drain()
                XCTAssertEqual(deck.shown, disc)
            }
            await deck.rest()
            XCTAssertEqual(deck.changes("Two"), [.green]); XCTAssertEqual(deck.changes("Three"), [.blue])
        }
    }

    /// Several skips, the covers of the songs passed answering last.
    func testAnswersInAnyOrderEndOnTheRightCover() async {
        let songs = [Disc.red.song("One", 1), Disc.green.song("Two", 2, has: false), Disc.blue.song("Three", 3, has: false), Disc.yellow.song("Four", 4, has: false)]
        let deck = Deck(songs)
        for k in 1...3 { deck.plays(k); await deck.settle { deck.catalogue.waits(songs[k].name) } }
        deck.catalogue.answer("Four", Disc.yellow.picture)
        await deck.settle { deck.shown == .yellow }
        deck.catalogue.answer("Two", Disc.green.picture); deck.catalogue.answer("Three", Disc.blue.picture)
        await deck.rest()
        XCTAssertEqual(deck.shown, .yellow)
        XCTAssertEqual(deck.published.filter { $0.title != "One" }.map(\.disc), [.yellow], "nothing else was ever put up")
    }

    func testARunOfSkipsPublishesOnlyTheLastSongsCover() async {
        let songs = Disc.allCases.enumerated().map { $0.element.song("Song \($0.offset)", $0.offset + 1) }
        let deck = Deck(songs)
        for k in 1...3 { deck.turns(to: k) }
        deck.h.scheduler.drain()
        await deck.rest()
        XCTAssertEqual(deck.shown, .yellow)
        XCTAssertEqual(deck.published.map(\.title), ["Song 0", "Song 3"])
    }

    /// Once it has played, a song has its cover before anything is asked.
    func testACoverKeptIsThereOnTheFirstFrame() async {
        let deck = Deck([Disc.red.song("One", 1), Disc.green.song("Two", 2, has: false)])
        deck.plays(1)
        await deck.settle { deck.catalogue.waits("Two") }
        deck.catalogue.answer("Two", Disc.green.picture)
        await deck.settle { deck.shown == .green }
        deck.turns(to: 0)
        XCTAssertEqual(deck.shown, .red, "with the title, in the same turn")
        deck.h.scheduler.drain()
        deck.turns(to: 1)
        XCTAssertEqual(deck.shown, .green, "a streamed one as well, whose cover Music never has")
        deck.h.scheduler.drain()
        await deck.rest()
        XCTAssertEqual(deck.catalogue.asked, ["Two"], "and it is not searched for again")
        XCTAssertEqual(deck.changes("Two"), [.green, .green])
    }

    func testTheNextSongOfAnAlbumKeepsItsCover() async {
        let deck = Deck([Disc.red.song("One", 1), Disc.red.song("Two", 2), Disc.red.song("Three", 3, has: false, artist: "The Harbour Lights & Fen")])
        let cover = deck.monitor.artwork
        for k in 1...2 {
            deck.turns(to: k)
            XCTAssertTrue(deck.monitor.currentTrackArtwork === cover, "the same picture, not another copy of it")
            XCTAssertFalse(deck.monitor.awaitsArtwork)
            deck.h.scheduler.drain()
            await deck.rest()
            XCTAssertTrue(deck.monitor.currentTrackArtwork === cover)
        }
        deck.catalogue.answer("Three", nil)
        await deck.rest()
        XCTAssertTrue(deck.monitor.currentTrackArtwork === cover, "Music and the catalogue have none: it is the album's still")
    }

    /// Two albums by one artist can share a name. Music's own word settles it.
    func testAnAlbumOfTheSameNameGetsItsOwnCover() {
        var other = Disc.green.song("Two", 2)
        other.album = Disc.red.rawValue
        let deck = Deck([Disc.red.song("One", 1), other])
        deck.plays(1)
        XCTAssertEqual(deck.shown, .green)
    }

    // MARK: Late, and from elsewhere

    /// Music may have a cover only a moment after its song. It used to be asked
    /// once, and a guess was shown for good.
    func testMusicIsAskedAgainForACoverItDidNotHaveYet() async {
        let deck = Deck([Disc.red.song("One", 1), Disc.green.song("Two", 2, has: false)])
        deck.plays(1)
        XCTAssertNil(deck.shown)
        XCTAssertTrue(deck.monitor.awaitsArtwork)
        deck.h.scheduler.fireDelayed()
        XCTAssertNil(deck.shown)
        deck.h.music.queue[1].artwork = Disc.green.picture
        deck.h.scheduler.fireDelayed()
        XCTAssertEqual(deck.shown, .green)
        await deck.settle { deck.catalogue.waits("Two") }
        deck.catalogue.answer("Two", Disc.yellow.picture)
        await deck.rest()
        XCTAssertEqual(deck.changes("Two"), [.green], "the first sure answer is the one it keeps")
        let asked = deck.h.music.count("music.artwork.data")
        deck.h.scheduler.fireDelayed()
        XCTAssertEqual(deck.h.music.count("music.artwork.data"), asked, "and nobody is asked any more")
    }

    /// Music's notification can be ahead of its scripting: the last song came
    /// back, title, cover and all, and the new one only with the next re-sync.
    func testMusicsScriptingBehindItsNotificationBringsNothingBack() {
        let deck = Deck([Disc.red.song("One", 1), Disc.green.song("Two", 2)])
        deck.h.postMusic(deck.h.music.queue[1], "Playing")
        deck.h.scheduler.drain()
        XCTAssertEqual(deck.monitor.current?.title, "Two"); XCTAssertNil(deck.shown)
        deck.h.music.index = 1
        deck.h.scheduler.fireDelayed()
        XCTAssertEqual(deck.monitor.current?.title, "Two"); XCTAssertEqual(deck.shown, .green)
        XCTAssertEqual(deck.published.map(\.title), ["One", "Two"])
        // It says so still after a while: it did go back.
        deck.h.music.index = 0
        deck.h.clock.now += NowPlayingMonitor.scriptingLag + 0.1
        deck.monitor.refresh(); deck.h.scheduler.drain()
        XCTAssertEqual(deck.monitor.current?.title, "One"); XCTAssertEqual(deck.shown, .red)
    }

    func testAskingEndsForASongWithoutACover() async {
        let deck = Deck([Disc.red.song("One", 1), Disc.green.song("Two", 2, has: false)])
        deck.plays(1)
        await deck.settle { deck.catalogue.waits("Two") }
        deck.catalogue.answer("Two", nil)
        await deck.settle { !deck.monitor.awaitsArtwork }
        XCTAssertNil(deck.monitor.artwork, "none, rather than a guess")
        for _ in 0..<20 { deck.h.scheduler.fireDelayed() }
        XCTAssertEqual(deck.h.music.count("music.artwork.data"), 2 + NowPlayingMonitor.coverRetries.count)
        XCTAssertEqual(NowPlayingMonitor.coverRetries, NowPlayingMonitor.coverRetries.sorted(), "quickly at first, then slowly")
    }

    /// The catalogue's cover, found before the song is on, is the song's only
    /// once Music has said that it has none of its own.
    func testACoverFoundAheadWaitsForMusicsWord() async {
        for has in [false, true] {
            let covers = SongCovers(catalogue: { _ in FakeImages.plain(hue: 1.0 / 6) }), next = Disc.green.song("Two", 2, has: has)
            let deck = Deck([Disc.red.song("One", 1), next], covers: covers)
            let found = await covers.ahead(of: .init(title: "Two", artist: next.artist, duration: 201.4, genre: nil, album: next.album))
            XCTAssertEqual(Disc.of(found?.image), .yellow)
            deck.turns(to: 1)
            XCTAssertNil(deck.shown)
            deck.h.scheduler.drain()
            XCTAssertEqual(deck.shown, has ? .green : .yellow)
            XCTAssertEqual(deck.monitor.currentTrackArtwork === found?.image, !has, "the picture the swiped card has, not a copy: nothing changes as it lands")
            await deck.rest()
            XCTAssertEqual(deck.catalogue.asked, [], "known already")
            XCTAssertEqual(deck.changes("Two").count, 1)
        }
    }

    /// One from the library is the song's own already: on the card a swipe
    /// brings and on the player it is the same picture, from the first frame.
    func testACoverFromTheLibraryIsThereBeforeMusicSaysSo() async {
        let next = Disc.green.song("Two", 2), covers = SongCovers(library: { $0 == next.id ? FakeImages.plain(hue: 1.0 / 3) : nil })
        let deck = Deck([Disc.red.song("One", 1), next], covers: covers)
        let found = await covers.ahead(of: .init(title: "Two", artist: next.artist, duration: 200, genre: nil, album: next.album, persistentID: next.id))
        deck.turns(to: 1)
        XCTAssertTrue(found != nil && deck.monitor.currentTrackArtwork === found?.image)
        deck.h.scheduler.drain()
        await deck.rest()
        XCTAssertTrue(deck.monitor.currentTrackArtwork === found?.image)
        XCTAssertEqual(deck.changes("Two"), [.green])
    }

    private func reading(_ title: String, _ disc: Disc, key: String?, client: String = SystemNowPlaying.airPlayReceiver) -> SystemNowPlaying {
        SystemNowPlaying(title: title, artist: "The Harbour Lights", album: disc.rawValue, duration: 201, elapsed: 0, timestamp: nil, rate: 1,
                         playing: true, client: client, parent: nil, name: "Music", identifier: nil, artworkKey: key)
    }

    /// A streamed song's cover, from macOS's own Now Playing: only for that
    /// song, and not while it is still the last one's.
    func testASongMusicHasNoCoverForTakesMacOSsOwn() async {
        let deck = Deck([Disc.red.song("One", 1), Disc.green.song("Two", 2, has: false)], system: true)
        let music = PlayerKind.appleMusic.bundleID
        deck.monitor.receiveSystem(reading("One", .red, key: "a", client: music), artwork: Disc.red.picture)
        deck.plays(1)
        deck.monitor.receiveSystem(reading("Two", .green, key: "a", client: music), artwork: Disc.red.picture)
        await deck.rest()
        XCTAssertNil(deck.shown, "the last song's still")
        deck.monitor.receiveSystem(reading("Three", .blue, key: "c", client: music), artwork: Disc.blue.picture)
        await deck.rest()
        XCTAssertNil(deck.shown, "another song's")
        deck.monitor.receiveSystem(reading("Two", .green, key: "b", client: music), artwork: Disc.green.picture)
        await deck.settle { deck.shown != nil }
        XCTAssertEqual(deck.shown, .green, "with the catalogue still to answer")
        XCTAssertEqual(deck.changes("Two"), [.green])
    }

    /// AirPlay sends the next song's title with the last one's cover for a
    /// moment: it was shown, and then the right one.
    func testAirPlaysLastCoverIsNotTheNextSongs() async {
        let deck = Deck([], system: true)
        deck.monitor.receiveSystem(reading("One", .red, key: "a"), artwork: Disc.red.picture)
        await deck.settle { deck.shown == .red }
        deck.monitor.receiveSystem(reading("Two", .green, key: "a"), artwork: Disc.red.picture)
        await deck.rest()
        XCTAssertNil(deck.shown); XCTAssertTrue(deck.monitor.awaitsArtwork); XCTAssertEqual(Disc.of(deck.monitor.artwork), .red, "the wallpaper keeps its colours meanwhile")
        deck.monitor.receiveSystem(reading("Two", .green, key: "b"), artwork: Disc.green.picture)
        await deck.settle { deck.shown != nil }
        XCTAssertEqual(deck.changes("Two"), [.green])
        // Still the same after a while, it is this song's as well. None at all: there is none.
        deck.monitor.receiveSystem(reading("Three", .blue, key: "b"), artwork: Disc.green.picture)
        await deck.rest()
        XCTAssertNil(deck.shown)
        deck.h.scheduler.fireDelayed()
        await deck.settle { deck.shown != nil }
        XCTAssertEqual(deck.shown, .green)
        deck.monitor.receiveSystem(reading("Four", .yellow, key: nil), artwork: nil)
        XCTAssertTrue(deck.monitor.awaitsArtwork)
        deck.h.scheduler.fireDelayed()
        XCTAssertFalse(deck.monitor.awaitsArtwork); XCTAssertNil(deck.monitor.artwork)
    }

    func testASpotifyAlbumsCoverIsDownloadedOnceAndAFailedOneAgain() async {
        let downloads = CallCounter(), spotify = FakeSpotifyApp()
        var services = NowPlayingServices.offline
        services.downloadArtwork = { url in
            downloads.record(url.lastPathComponent)
            return url.lastPathComponent == "red" ? FakeImages.plain(hue: 0) : downloads.values.filter { $0 == "blue" }.count > 1 ? FakeImages.plain(hue: 2.0 / 3) : nil
        }
        spotify.queue = [("One", Disc.red, "red"), ("Two", .red, "red"), ("Three", .blue, "blue")].enumerated().map { n, song in
            .init(id: "spotify:track:\(n)", name: song.0, artist: "The Harbour Lights", album: song.1.rawValue, artworkURL: "https://i.scdn.co/image/\(song.2)")
        }
        let h = PlayerHarness(spotify: spotify, running: ["com.spotify.client"], services: services)
        h.start()
        await h.settle { Disc.of(h.monitor.currentTrackArtwork) == .red }
        for k in 1...2 { spotify.index = k; h.postSpotify(spotify.queue[k], "Playing", at: 0); h.scheduler.drain(); await h.settle(until: { false }, timeout: 0.1) }
        XCTAssertEqual(downloads.values, ["red", "blue"])
        XCTAssertNil(h.monitor.currentTrackArtwork)
        h.scheduler.fireDelayed()
        await h.settle { h.monitor.currentTrackArtwork != nil }
        XCTAssertEqual(Disc.of(h.monitor.currentTrackArtwork), .blue)
    }

    // MARK: Whose it is

    func testACoverIsKeptUnderTheVerySong() {
        func track(_ title: String, _ album: String?, _ seconds: Double = 200, id: String? = nil) -> NowPlayingMonitor.Track {
            .init(title: title, artist: "Fen & Fable", duration: seconds, genre: nil, album: album, persistentID: id)
        }
        let covers = SongCovers(), cover = SongCover(DecodedCover(Disc.red.picture)!)
        covers.keep(cover, for: track("Low Tide Radio", "Low Water", id: "A"), own: true)
        XCTAssertNotNil(covers.kept(for: track("Low Tide Radio", "Low Water", 202.4)), "the queue's word for its length, and no identifier")
        XCTAssertNil(covers.kept(for: track("Low Tide Radio", "Low Water", 260)), "another recording")
        XCTAssertNil(covers.kept(for: track("Low Tide Radio", "Low Tide Radio - Single")), "the single")
        XCTAssertNil(covers.kept(for: track("Low Tide Radio", "Low Water (Deluxe Edition)")))
        XCTAssertNil(covers.kept(for: track("Low Tide Radio", nil)))
        covers.keep(cover, for: track("Untitled", nil, id: "B"), own: true)
        XCTAssertNotNil(covers.kept(for: track("Untitled", "", id: "B")))
        XCTAssertNil(covers.kept(for: track("Untitled", nil, id: "C")), "without an album, the player's identifier says which")
        // The catalogue's never takes the place of the song's own.
        covers.keep(SongCover(DecodedCover(Disc.blue.picture)!), for: track("Low Tide Radio", "Low Water"), own: false)
        XCTAssertEqual(Disc.of(covers.kept(for: track("Low Tide Radio", "Low Water"))?.cover.image), .red)
    }

    func testCoversAreKeptOnDisk() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SongCoverTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let song = NowPlayingMonitor.Track(title: "Paper Petals", artist: "Halcyon Bay", duration: 200, genre: nil, album: "Low Water")
        let first = SongCovers(folder: CoverFolder(folder))
        first.keep(SongCover(DecodedCover(Disc.green.picture)!), for: song, own: true)
        var other = song
        other.album = "Velvet Hour"
        first.keep(SongCover(DecodedCover(Disc.blue.picture)!), for: other, own: false)
        let later = SongCovers(folder: CoverFolder(folder))
        var found: SongCovers.Kept?
        for _ in 0..<100 where found == nil { found = await later.find(song); if found == nil { try await Task.sleep(nanoseconds: 10_000_000) } }
        XCTAssertEqual(Disc.of(found?.cover.image), .green); XCTAssertEqual(found?.own, true)
        let guess = await later.find(other)
        XCTAssertNil(guess, "one that was never shown as the song's is not saved")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(names.count, 1); XCTAssertEqual(names.first?.count, 64, "a name that says nothing of the song")
        // On again after a launch: there before Music has answered.
        let deck = Deck([Disc.red.song("One", 1), Disc.green.song("Paper Petals", 2, has: false, artist: "Halcyon Bay")], covers: SongCovers(folder: CoverFolder(folder)))
        deck.h.music.queue[1].album = "Low Water"
        deck.turns(to: 1)
        for _ in 0..<100 where deck.shown == nil { try await Task.sleep(nanoseconds: 5_000_000) }
        XCTAssertEqual(deck.shown, .green)
    }

    /// The songs either side: from the library by the song's own identifier,
    /// from the album on now, else from the catalogue.
    func testTheNextSongsCoverIsSurelyItsOwn() async {
        let asked = CallCounter()
        let covers = SongCovers(library: { id in asked.record(id); return id == "LIB" ? FakeImages.plain(hue: 1.0 / 3) : nil },
                                catalogue: { asked.record($0.title); return $0.album == "Velvet Hour" ? FakeImages.plain(hue: 2.0 / 3) : nil })
        func track(_ title: String, _ album: String, id: String? = nil) -> NowPlayingMonitor.Track { .init(title: title, artist: "Halcyon Bay", duration: 200, genre: nil, album: album, persistentID: id) }
        let on = track("One", "Low Water")
        covers.keep(SongCover(DecodedCover(Disc.red.picture)!), for: on, own: true)
        let own = await covers.ahead(of: track("Two", "Low Water", id: "LIB"), beside: on), album = await covers.ahead(of: track("Three", "Low Water"), beside: on)
        let found = await covers.ahead(of: track("Four", "Velvet Hour"), beside: on), none = await covers.ahead(of: track("Five", "Harbour Hits"), beside: on)
        XCTAssertEqual([own, album, found, none].map { Disc.of($0?.image) }, [.green, .red, .blue, nil])
        XCTAssertEqual(asked.values, ["LIB", "Four", "Five"])
        let again = await covers.ahead(of: track("Four", "Velvet Hour"), beside: on)
        XCTAssertTrue(again === found, "one picture for as long as it is in hand")
    }

    // MARK: The cards

    /// A card made with another cover than the player has for the song is made
    /// again: it came back wrong with every swipe.
    func testACardIsMadeAgainInTheRightCover() async throws {
        let faces = PlayerFaces.shared, song = PlayerFaces.Song(title: "Paper Petals", artist: "Halcyon Bay", album: "Low Water")
        faces.forget()
        defer { faces.forget() }
        func top(_ face: PlayerFace?) throws -> Disc? {
            let picture = try XCTUnwrap(face).picture
            return Disc.of(NSImage(cgImage: try XCTUnwrap(picture.cropping(to: CGRect(x: 100, y: 60, width: 60, height: 60))), size: NSSize(width: 60, height: 60)))
        }
        let wrong = NSImage(data: Disc.red.picture)!, right = NSImage(data: Disc.green.picture)!
        await faces.prepare([song], scale: 1, look: PlayerLook()) { _ in wrong }
        XCTAssertEqual(try top(faces.face(song.key)), .red)
        XCTAssertEqual(try top(faces.now(song, scale: 1, look: PlayerLook(), style: .standard, cover: right)), .green)
        faces.forget()
        await faces.prepare([song], scale: 1, look: PlayerLook()) { _ in wrong }
        faces.keep(right, of: song)
        XCTAssertNil(faces.face(song.key))
        XCTAssertEqual(try top(faces.now(song, scale: 1, look: PlayerLook(), style: .standard)), .green)
        // The same name on another album: another card, another cover.
        var single = song
        single.album = "Paper Petals - Single"
        XCTAssertNil(faces.now(single, scale: 1, look: PlayerLook(), style: .standard)?.sleeve)
        faces.plays(single)
        XCTAssertNil(faces.face(song.key)); XCTAssertFalse(faces.holds(song.key))
    }
}
