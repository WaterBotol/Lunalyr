import Combine
import XCTest
@testable import VersoCustom

/// The system Now Playing source: AirPlay from an iPhone or iPad (Control
/// Center reports it) and other apps that tell macOS what they play.
final class SystemNowPlayingTests: XCTestCase {
    /// A line as the helper printed it for an iPhone AirPlaying YOASOBI (29 Nov).
    static let airPlayLine = #"{"album":"THE BOOK","art":"Music211/v4/7f/cover.jpg","artist":"YOASOBI","client":"com.apple.controlcenter","duration":271.44,"elapsed":0,"id":"776","name":"Music","pid":774,"playing":true,"rate":1,"timestamp":1795888023.079339,"title":"Encore","type":"nowplaying","v":1}"#

    static func airPlay(title: String = "Encore", playing: Bool = true, elapsed: Double = 10,
                        stampedAgo: Double = 5, client: String = SystemNowPlaying.airPlayReceiver) -> SystemNowPlaying {
        SystemNowPlaying(title: title, artist: "YOASOBI", album: "THE BOOK", duration: 271.44, elapsed: elapsed,
                         timestamp: Date().timeIntervalSince1970 - stampedAgo, rate: playing ? 1 : 0, playing: playing,
                         client: client, parent: nil, name: "Music", identifier: "776", artworkKey: nil)
    }

    // MARK: The helper's lines

    func testItReadsTheHelpersLines() throws {
        guard case .nowPlaying(let reading)? = SystemNowPlayingMessage.parse(Self.airPlayLine) else {
            return XCTFail("A now-playing line")
        }
        XCTAssertEqual(reading.title, "Encore")
        XCTAssertEqual(reading.artist, "YOASOBI")
        XCTAssertEqual(reading.album, "THE BOOK")
        XCTAssertEqual(reading.duration, 271.44, accuracy: 0.001)
        XCTAssertEqual(reading.elapsed, 0)
        XCTAssertEqual(try XCTUnwrap(reading.timestamp), 1795888023.079339, accuracy: 0.001)
        XCTAssertTrue(reading.playing)
        XCTAssertTrue(reading.isAirPlay)
        XCTAssertEqual(reading.sourceName, "AirPlay")
        XCTAssertEqual(reading.artworkKey, "Music211/v4/7f/cover.jpg")

        XCTAssertEqual(SystemNowPlayingMessage.parse(#"{"type":"none","v":1}"#), .nothing)
        XCTAssertEqual(SystemNowPlayingMessage.parse(#"{"type":"ready","v":1}"#), .ready)
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        XCTAssertEqual(SystemNowPlayingMessage.parse(#"{"type":"artwork","v":1,"key":"k","data":"\#(png.base64EncodedString())"}"#),
                       .artwork(key: "k", data: png))
        XCTAssertNil(SystemNowPlayingMessage.parse(#"{"type":"nowplaying","v":2,"title":"x"}"#), "Another version")
        XCTAssertNil(SystemNowPlayingMessage.parse(#"{"type":"nowplaying","v":1}"#), "No title")
        XCTAssertNil(SystemNowPlayingMessage.parse("perl: warning"))
    }

    // MARK: Which songs count

    func testAirPlayAndUnfollowedAppsCountButFollowedPlayersAndLunalyrDoNot() {
        let followed: [PlayerKind] = [.appleMusic, .spotify]
        let track = SystemNowPlayingFilter.song(from: Self.airPlay(), followed: followed)
        XCTAssertEqual(track?.title, "Encore")
        XCTAssertEqual(track?.artist, "YOASOBI")
        XCTAssertEqual(track?.album, "THE BOOK")
        XCTAssertNil(track?.persistentID, "MediaRemote's item id is not a song's identity")

        // Music and Spotify are read directly, with their own clock and buttons.
        XCTAssertNil(SystemNowPlayingFilter.song(from: Self.airPlay(client: "com.apple.Music"), followed: followed))
        XCTAssertNil(SystemNowPlayingFilter.song(from: Self.airPlay(client: "com.spotify.client"), followed: followed))
        // Spotify not followed (Player: Apple Music only is never this path, but web players off is).
        XCTAssertNotNil(SystemNowPlayingFilter.song(from: Self.airPlay(client: "com.spotify.client"), followed: [.appleMusic]))
        // A browser's media process names its app as the parent.
        var chrome = Self.airPlay(client: "com.google.Chrome.helper")
        chrome.parent = "com.google.Chrome"
        XCTAssertNil(SystemNowPlayingFilter.song(from: chrome, followed: followed + [.chrome]))
        XCTAssertNotNil(SystemNowPlayingFilter.song(from: chrome, followed: followed))
        // Lunalyr's own music-video wallpaper.
        XCTAssertNil(SystemNowPlayingFilter.song(from: Self.airPlay(client: "local.verso.custom"), followed: followed))
        XCTAssertNil(SystemNowPlayingFilter.song(from: Self.airPlay(client: "local.verso.custom.debug"), followed: followed))
        // Not songs.
        XCTAssertNil(SystemNowPlayingFilter.song(from: Self.airPlay(client: "com.apple.podcasts"), followed: followed))
        var noArtist = Self.airPlay()
        noArtist.artist = " "
        XCTAssertNil(SystemNowPlayingFilter.song(from: noArtist, followed: followed))
        var live = Self.airPlay()
        live.duration = 0
        XCTAssertNil(SystemNowPlayingFilter.song(from: live, followed: followed))
    }

    func testAirPlayChosenLeavesOutTheMacsOwnPlayers() {
        // Player: AirPlay follows no player directly.
        XCTAssertNotNil(SystemNowPlayingFilter.song(from: Self.airPlay(), followed: []))
        for kind in PlayerKind.apps {
            XCTAssertNil(SystemNowPlayingFilter.song(from: Self.airPlay(client: kind.bundleID), followed: []),
                         "\(kind) playing on this Mac is not AirPlay")
        }
        var chrome = Self.airPlay(client: "com.google.Chrome.helper")
        chrome.parent = "com.google.Chrome"
        XCTAssertNotNil(SystemNowPlayingFilter.song(from: chrome, followed: []), "a karaoke video in a browser still counts")
    }

    func testThePositionIsAnchoredAtMediaRemotesStamp() throws {
        let now = Date()
        var reading = Self.airPlay(elapsed: -0.46)
        reading.timestamp = now.timeIntervalSince1970 - 2
        let sample = try XCTUnwrap(SystemNowPlayingFilter.sample(of: reading, now: 500, nowDate: now))
        XCTAssertEqual(sample.position, -0.46, accuracy: 0.0001, "Not clamped before extrapolating")
        XCTAssertEqual(sample.time, 498, accuracy: 0.0001)
        XCTAssertFalse(sample.estimate)

        reading.timestamp = nil
        let unstamped = try XCTUnwrap(SystemNowPlayingFilter.sample(of: reading, now: 500, nowDate: now))
        XCTAssertEqual(unstamped.time, 500)
        XCTAssertTrue(unstamped.estimate)

        reading.timestamp = now.timeIntervalSince1970 + 60
        XCTAssertTrue(try XCTUnwrap(SystemNowPlayingFilter.sample(of: reading, now: 500, nowDate: now)).estimate,
                      "A stamp from the future is not trusted")
        reading.elapsed = nil
        XCTAssertNil(SystemNowPlayingFilter.sample(of: reading, now: 500, nowDate: now))
    }

    // MARK: Ranking

    func testASongPlayingAnywhereBeatsAPausedOne() {
        let song = NowPlayingMonitor.Track(title: "First Light", artist: "Artist", duration: 200, album: "Dawn")
        let heard = NowPlayingMonitor.Track(title: "Encore", artist: "YOASOBI", duration: 271, album: "THE BOOK")
        let pausedMusic = [PlayerKind.appleMusic: PlayerSnapshot(state: .paused, track: song)]
        let playingMusic = [PlayerKind.appleMusic: PlayerSnapshot(state: .playing, track: song)]
        let playingAirPlay = PlayerSnapshot(state: .playing, track: heard)
        let pausedAirPlay = PlayerSnapshot(state: .paused, track: heard)
        func choose(_ players: [PlayerKind: PlayerSnapshot], _ music: TimeInterval?, _ system: PlayerSnapshot?,
                    _ systemAt: TimeInterval?) -> NowPlayingMonitor.ShownSource? {
            NowPlayingMonitor.chooseSource(from: players, activity: music.map { [.appleMusic: $0] } ?? [:],
                                           among: [.appleMusic, .spotify], system: system, systemActivity: systemAt)
        }
        // The owner's case: Music paused on the Mac, the iPhone AirPlaying.
        XCTAssertEqual(choose(pausedMusic, 100, playingAirPlay, 50), .system, "However recently Music was paused")
        XCTAssertEqual(choose(playingMusic, 50, pausedAirPlay, 100), .player(.appleMusic))
        XCTAssertEqual(choose(playingMusic, 50, playingAirPlay, 100), .system, "The most recently started")
        XCTAssertEqual(choose(playingMusic, 100, playingAirPlay, 50), .player(.appleMusic))
        XCTAssertEqual(choose(pausedMusic, 100, pausedAirPlay, 50), .player(.appleMusic), "Both paused: the most recent")
        XCTAssertEqual(choose(pausedMusic, nil, pausedAirPlay, nil), .player(.appleMusic), "A tie goes to the player")
        XCTAssertEqual(choose([:], nil, pausedAirPlay, nil), .system)
        XCTAssertEqual(choose(pausedMusic, 100, nil, nil), .player(.appleMusic))
        XCTAssertNil(choose([:], nil, PlayerSnapshot(state: .stopped, track: heard), 10))
        XCTAssertEqual(NowPlayingMonitor.choosePlayer(from: pausedMusic, activity: [:], among: [.appleMusic]), .appleMusic)
    }

    // MARK: In the monitor

    @MainActor
    private func harness(follows: Bool = true) -> PlayerHarness {
        let music = FakeMusicApp()
        music.queue = [FakeMusicApp.Song(id: "00000000000000A1", name: "First Light", album: "Dawn")]
        music.state = .paused
        music.position = 42
        var services = NowPlayingServices.offline
        services.followsSystem = Just(follows).eraseToAnyPublisher()
        return PlayerHarness(music: music, services: services)
    }

    @MainActor
    func testAnAirPlaySongTakesOverFromAPausedMusicAndGivesItBack() async {
        let h = harness()
        h.start()
        h.scheduler.fireDelayed()
        h.scheduler.drain()
        XCTAssertEqual(h.monitor.current?.title, "First Light")
        XCTAssertEqual(h.monitor.activePlayer, .appleMusic)
        XCTAssertNil(h.monitor.systemSource)

        var reading = Self.airPlay(elapsed: 10, stampedAgo: 5)
        reading.artworkKey = "cover"
        h.monitor.receiveSystem(reading, artwork: FakeImages.png)
        h.scheduler.drain()
        XCTAssertEqual(h.monitor.current?.title, "Encore")
        XCTAssertNil(h.monitor.activePlayer)
        XCTAssertEqual(h.monitor.systemSource, "AirPlay")
        XCTAssertTrue(h.monitor.isPlaying)
        XCTAssertEqual(h.monitor.playbackPosition(), 15, accuracy: 0.2, "Elapsed 10 s, stamped 5 s ago")
        await h.settle { h.monitor.currentTrackArtwork != nil }
        XCTAssertNotNil(h.monitor.currentTrackArtwork, "The cover AirPlay sent")
        h.clock.now += 3
        XCTAssertEqual(h.monitor.playbackPosition(), 18, accuracy: 0.2)

        // Lunalyr's buttons must never start Music under an AirPlay song.
        XCTAssertNil(h.monitor.transportTarget)
        XCTAssertFalse(h.monitor.canControlPlayback)
        let sent = h.music.log.count
        h.monitor.playPause()
        h.monitor.nextTrack()
        h.monitor.seek(to: 100)
        h.scheduler.drain()
        XCTAssertEqual(h.music.log.count, sent, "Nothing was sent to Music")

        // Paused on the iPhone: it stays, held where it stopped.
        h.monitor.receiveSystem(Self.airPlay(playing: false, elapsed: 30, stampedAgo: 0), artwork: nil)
        h.scheduler.drain()
        XCTAssertEqual(h.monitor.current?.title, "Encore")
        XCTAssertFalse(h.monitor.isPlaying)
        h.clock.now += 10
        XCTAssertEqual(h.monitor.playbackPosition(), 30, accuracy: 0.2)

        // AirPlay ends: Music's paused song comes back.
        h.monitor.receiveSystem(nil, artwork: nil)
        h.scheduler.drain()
        XCTAssertEqual(h.monitor.current?.title, "First Light")
        XCTAssertEqual(h.monitor.activePlayer, .appleMusic)
        XCTAssertNil(h.monitor.systemSource)
        XCTAssertNotNil(h.monitor.transportTarget)
    }

    @MainActor
    func testANewSongOnTheIPhoneIsANewSong() {
        let h = harness()
        h.start()
        h.monitor.receiveSystem(Self.airPlay(title: "Encore", elapsed: 200, stampedAgo: 0), artwork: nil)
        XCTAssertEqual(h.monitor.playbackPosition(), 200, accuracy: 0.2)
        h.monitor.receiveSystem(Self.airPlay(title: "Harujion", elapsed: 0.04, stampedAgo: 0.3), artwork: nil)
        XCTAssertEqual(h.monitor.current?.title, "Harujion")
        XCTAssertEqual(h.monitor.playbackPosition(), 0.34, accuracy: 0.2, "Not eased from the last song's position")
    }

    @MainActor
    func testNothingIsFollowedWhileTheSettingIsOff() {
        let h = harness(follows: false)
        h.start()
        h.scheduler.fireDelayed()
        h.scheduler.drain()
        h.monitor.receiveSystem(Self.airPlay(), artwork: nil)
        XCTAssertEqual(h.monitor.current?.title, "First Light")
        XCTAssertNil(h.monitor.systemSource)
    }

    @MainActor
    func testMusicReportedByTheSystemIsLeftToMusic() {
        let h = harness()
        h.start()
        h.scheduler.fireDelayed()
        h.scheduler.drain()
        h.monitor.receiveSystem(Self.airPlay(client: "com.apple.Music"), artwork: nil)
        XCTAssertEqual(h.monitor.current?.title, "First Light")
        XCTAssertEqual(h.monitor.activePlayer, .appleMusic)
    }

    // MARK: Settings and labels

    func testTheSettingIsOnByDefaultAndOnlyUnderAutomatic() {
        let suite = "SystemNowPlayingTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let options = MainActor.assumeIsolated { PlayerOptions(defaults: defaults) }
        XCTAssertTrue(MainActor.assumeIsolated { options.followsSystemNowPlaying })
        XCTAssertTrue(PlayerOptions.followsSystem(choice: .automatic, enabled: true))
        XCTAssertFalse(PlayerOptions.followsSystem(choice: .appleMusic, enabled: true))
        XCTAssertFalse(PlayerOptions.followsSystem(choice: .automatic, enabled: false))
        MainActor.assumeIsolated { options.followsSystemNowPlaying = false }
        XCTAssertEqual(defaults.object(forKey: PlayerOptions.systemKey) as? Bool, false)
    }

    func testThePanelSaysWhereTheSongComesFrom() {
        XCTAssertEqual(MenuBarNowPlaying.withSource("YOASOBI", "AirPlay"), "YOASOBI · AirPlay")
        XCTAssertEqual(MenuBarNowPlaying.withSource("YOASOBI", nil), "YOASOBI")
        XCTAssertEqual(MenuBarNowPlaying.followingLine([.appleMusic, .spotify]), "Following Music and Spotify")
        XCTAssertEqual(TransportControls.systemHelp("AirPlay"), "Control AirPlay on the iPhone or iPad playing it")
    }

    // MARK: Videos in a browser

    func testAKaraokeVideoNamesItsSong() {
        func song(_ title: String, _ channel: String) -> String {
            let found = SystemNowPlayingFilter.videoSong(title: title, channel: channel)
            return "\(found.artist) | \(found.title)"
        }
        XCTAssertEqual(song("YOASOBI - Idol (Karaoke Version)", "Sing King"), "YOASOBI | Idol")
        XCTAssertEqual(song("Adele – Hello [Instrumental] | Lyrics on screen", "KaraFun"), "Adele | Hello")
        XCTAssertEqual(song("Idol (Official Music Video)", "YOASOBI"), "YOASOBI | Idol")
        XCTAssertEqual(song("Racing into the Night", "YOASOBI - Topic"), "YOASOBI | Racing into the Night")
        XCTAssertEqual(song("Shape of You Karaoke Version", "Ed SheeranVEVO"), "Ed Sheeran | Shape of You")
        XCTAssertEqual(song("Fly Me to the Moon (2008 Remastered)", "Frank Sinatra"), "Frank Sinatra | Fly Me to the Moon (2008 Remastered)",
                       "A note about the recording stays")
        XCTAssertEqual(song("Childhood (feat. Someone)", "Artist"), "Artist | Childhood (feat. Someone)",
                       "Words are matched whole, not inside other words")

        // What a dropped note leaves behind goes with it.
        XCTAssertEqual(song("Artist - Song - Karaoke Version", "Sing King"), "Artist | Song")
        XCTAssertEqual(song("Artist - Song - (Karaoke)", "Sing King"), "Artist | Song")
        XCTAssertEqual(song("Song / Off Vocal", "Artist"), "Artist | Song")
        XCTAssertEqual(song("Artist - Song Instrumental - Karaoke", "Channel"), "Artist | Song",
                       "Every bare note at the end goes, one after another")
        XCTAssertEqual(song("Artist - Song - Instrumental - Karaoke", "Channel"), "Artist | Song")
        XCTAssertEqual(song("Artist - Song -", "Channel"), "Artist | Song -", "Nothing dropped, nothing trimmed")
        XCTAssertEqual(song("Artist - Song ～English ver.～ (Official Video)", "Channel"),
                       "Artist | Song ～English ver.～", "Tildes stay")
        // Notes on the artist's side.
        XCTAssertEqual(song("[MV] YOASOBI - Idol", "Ayase / YOASOBI"), "YOASOBI | Idol")
        XCTAssertEqual(song("【MV】 YOASOBI - Idol", "Channel"), "YOASOBI | Idol")
        XCTAssertEqual(song("[MV] - Idol", "YOASOBI"), "YOASOBI | Idol")
        XCTAssertEqual(song("(G)I-DLE - Queencard (Official Music Video)", "Channel"), "(G)I-DLE | Queencard",
                       "A bracket that is part of the name stays")
        // The first dash, whichever kind, ends the artist.
        XCTAssertEqual(song("A — B - C", "Channel"), "A | B - C")
        XCTAssertEqual(song("A - B — C", "Channel"), "A | B — C")
        XCTAssertEqual(song("A – B — C", "Channel"), "A | B — C")
        // Fullwidth brackets, with or without a space before them.
        XCTAssertEqual(song("YOASOBI - Idol（Official Video）", "Channel"), "YOASOBI | Idol")
        XCTAssertEqual(song("YOASOBI - Idol （Official Video）", "Channel"), "YOASOBI | Idol")
        XCTAssertEqual(song("YOASOBI - Idol［MV］", "Channel"), "YOASOBI | Idol")
        XCTAssertEqual(song("Idol（2023 Remaster）", "YOASOBI"), "YOASOBI | Idol（2023 Remaster）")

        var chrome = Self.airPlay(client: "com.google.Chrome")
        chrome.title = "YOASOBI - Idol (Karaoke Version)"
        chrome.artist = "Sing King"
        let track = SystemNowPlayingFilter.song(from: chrome, followed: [])
        XCTAssertEqual(track?.artist, "YOASOBI")
        XCTAssertEqual(track?.title, "Idol")
        XCTAssertEqual(SystemNowPlayingFilter.song(from: Self.airPlay(title: "A - B (Karaoke)"), followed: [])?.title,
                       "A - B (Karaoke)", "AirPlay's own song details are used as they are")
    }

    // MARK: Karaoke follows AirPlay

    func testKaraokeSwitchesToAirPlayAndBack() {
        typealias Rule = KaraokePlayerSwapRule
        var step = Rule.karaoke(true, choice: .appleMusic, remembered: nil)
        XCTAssertEqual(step.set, .airPlay)
        XCTAssertEqual(step.remember, .appleMusic)
        step = Rule.karaoke(false, choice: .airPlay, remembered: .appleMusic)
        XCTAssertEqual(step.set, .appleMusic)
        XCTAssertNil(step.remember)
        // Already AirPlay: nothing to put back.
        step = Rule.karaoke(true, choice: .airPlay, remembered: nil)
        XCTAssertNil(step.set)
        XCTAssertNil(step.remember)
        XCTAssertNil(Rule.karaoke(false, choice: .airPlay, remembered: nil).set)
        // A player picked by hand while Karaoke is on stays.
        XCTAssertNil(Rule.choiceChanged(to: .spotify, karaokeOn: true, remembered: .appleMusic))
        XCTAssertNil(Rule.karaoke(false, choice: .spotify, remembered: nil).set)
        XCTAssertEqual(Rule.choiceChanged(to: .airPlay, karaokeOn: true, remembered: .automatic), .automatic)
        XCTAssertEqual(Rule.choiceChanged(to: .spotify, karaokeOn: false, remembered: .automatic), .automatic)
    }

    @MainActor
    func testTheSwapFollowsTheSwitchesAndShowsTheHowTo() {
        let suite = "SystemNowPlayingTests.swap.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let extras = LunalyrExtras(defaults: defaults)
        let players = PlayerOptions(defaults: defaults)
        var shown = 0
        let swap = KaraokePlayerSwap(extras: extras, players: players, defaults: defaults, showGuide: { shown += 1 })
        swap.start()
        XCTAssertEqual(players.choice, .automatic)

        extras.karaoke = true
        XCTAssertEqual(players.choice, .airPlay)
        XCTAssertEqual(swap.remembered, .automatic)
        XCTAssertEqual(shown, 1, "The how-to shows when Karaoke is turned on")
        extras.karaoke = false
        XCTAssertEqual(players.choice, .automatic)
        XCTAssertNil(swap.remembered)

        swap.guideHidden = true
        extras.karaoke = true
        XCTAssertEqual(shown, 1, "Don't show this again")
        players.choice = .spotify
        extras.karaoke = false
        XCTAssertEqual(players.choice, .spotify, "Picked by hand while Karaoke was on")

        // Karaoke left on from the last session changes nothing at launch.
        extras.karaoke = true
        players.choice = .appleMusic
        let relaunched = KaraokePlayerSwap(extras: extras, players: players, defaults: defaults, showGuide: { shown += 1 })
        relaunched.start()
        XCTAssertEqual(players.choice, .appleMusic)
    }

    func testTheAirPlayChoiceFollowsOnlyTheSystem() {
        XCTAssertEqual(PlayerOptions.Choice.airPlay.title, "AirPlay")
        XCTAssertNil(PlayerOptions.Choice.airPlay.kind)
        XCTAssertEqual(PlayerOptions.players(for: .airPlay, webPlayers: true, localPlayers: true), [])
        XCTAssertTrue(PlayerOptions.followsSystem(choice: .airPlay, enabled: false), "Whatever the Automatic switch says")
        XCTAssertTrue(PlayerOptions.Choice.offered(installed: [], current: .automatic, webPlayers: false, localPlayers: false)
            .contains(.airPlay))
    }

    @MainActor
    func testWithAirPlayChosenTheIdleLineSaysSo() {
        let music = FakeMusicApp()
        music.queue = []
        var services = NowPlayingServices.offline
        services.followedPlayers = Just([PlayerKind]()).eraseToAnyPublisher()
        services.followsSystem = Just(true).eraseToAnyPublisher()
        let h = PlayerHarness(music: music, running: [], services: services)
        h.start()
        XCTAssertEqual(h.monitor.idlePrompt, "AirPlay a song to this Mac")
        h.monitor.receiveSystem(Self.airPlay(), artwork: nil)
        XCTAssertEqual(h.monitor.current?.title, "Encore")
    }

    func testTheHowToSaysTheMacCantLowerVocals() {
        XCTAssertTrue(KaraokeGuideCopy.lead.contains("can’t lower a song’s vocals"))
        let text = KaraokeGuideCopy.steps.map { $0.title + " " + $0.detail }.joined(separator: " ")
        XCTAssertTrue(text.contains("Sing"))
        XCTAssertTrue(text.contains("AirPlay Receiver in System Settings › General › AirDrop & Handoff"))
        XCTAssertTrue(KaraokeGuideCopy.youTube.contains("karaoke or instrumental video"))
    }
}
