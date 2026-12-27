import AppKit
import Combine
import SwiftUI
import XCTest
@testable import VersoCustom

/// Two fingers up or down on the desktop player change the song.
@MainActor
final class PlayerSwipeTests: XCTestCase {
    /// A swipe of these moves, one every 120th of a second, let go after `held`.
    private func swipe(_ moves: [(up: CGFloat, across: CGFloat)], held: Double = 0.008) -> PlayerSwipeReader.Step {
        var reader = PlayerSwipeReader(), time = 10.0
        XCTAssertEqual(reader.read(up: 0, across: 0, at: time, began: true), .ignored)
        for move in moves {
            time += 1.0 / 120
            _ = reader.read(up: move.up, across: move.across, at: time)
        }
        let end = reader.read(up: 0, across: 0, at: time + held, ended: true)
        // What it rolls on with afterwards is nothing, nor what has no beginning.
        XCTAssertEqual(reader.read(up: 40, across: 0, at: time + 0.1, rolling: true), .ignored)
        XCTAssertEqual(reader.read(up: 90, across: 0, at: time + 0.2), .ignored)
        return end
    }
    private func way(_ step: PlayerSwipeReader.Step) -> Bool? {
        if case .thrown(let pace?) = step { return pace > 0 } else { return nil }
    }

    func testUpIsTheNextSongAndDownTheLast() {
        XCTAssertEqual(way(swipe(Array(repeating: (12, 1), count: 10))), true)
        XCTAssertEqual(way(swipe(Array(repeating: (-12, 1), count: 10))), false)
    }

    /// As in the app switcher: a short flick goes, a card carried far goes
    /// however slowly, one held a little way up goes back, and so does one
    /// brought back down before letting go.
    func testLettingGoSettlesIt() {
        XCTAssertEqual(way(swipe(Array(repeating: (9, 0), count: 5))), true, "a flick")
        XCTAssertEqual(way(swipe(Array(repeating: (2, 0), count: 60), held: 0.4)), true, "carried")
        XCTAssertEqual(swipe(Array(repeating: (9, 0), count: 5), held: 0.4), .thrown(nil), "held, then let go")
        XCTAssertEqual(swipe(Array(repeating: (10, 0), count: 14) + Array(repeating: (-9, 0), count: 8)), .thrown(nil), "brought back")
        XCTAssertEqual(swipe([(4, 0), (4, 0), (3, 0)]), .thrown(nil), "a brush")
        XCTAssertEqual(swipe(Array(repeating: (12, 40), count: 10)), .thrown(nil), "sideways")
        XCTAssertEqual(way(swipe([(5, 6)] + Array(repeating: (12, 1), count: 10))), true, "up, but for how the thumb set off")
    }

    func testTheCardGoesWithTheFingers() {
        XCTAssertEqual(PlayerSwipe.held(0), .init())
        XCTAssertEqual(PlayerSwipe.held(140), .init(y: -140, reach: 140 / PlayerSwipe.span), "up, a point for a point, the next one coming forward")
        let back = PlayerSwipe.held(-400)
        XCTAssertEqual(back.y, 0)
        XCTAssertGreaterThan(back.behind, 0.7, "down, it draws back among the songs to come"); XCTAssertLessThan(back.behind, 1)
    }

    // MARK: On a stage

    /// A player's stage and queue with made-up songs: nothing plays.
    @MainActor
    private final class Rig {
        static let songs = [("Half Past Nine", "The Harbour Lights"), ("Low Tide Radio", "Fen & Fable"), ("Paper Petals", "The Harbour Lights"),
                            ("Copper Lanterns", "Halcyon Bay"), ("Velvet Hour", "Northern Arcade"), ("Glass Orchard", "Saltwater Choir")]
            .map { PlayerFaces.Song(title: $0.0, artist: $0.1) }
        let display: CGDirectDisplayID, window: NSWindow, stage: PlayerSwipeStage, swipe = PlayerSwipe.shared
        var skipped: [Bool] = [], up = true
        /// Which songs have a card made, and which is on the player.
        var on: Int
        static func cover(_ k: Int) -> NSImage {
            NSImage(size: NSSize(width: 60, height: 60), flipped: false) { NSColor(hue: CGFloat(k) / 6, saturation: 0.8, brightness: 0.8, alpha: 1).setFill(); $0.fill(); return true }
        }

        init(_ display: CGDirectDisplayID, on: Int, height: CGFloat = 1440) async {
            self.display = display; self.on = on
            window = NSWindow(contentRect: CGRect(x: -6000, y: -6000, width: 780, height: height), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            stage = PlayerSwipeStage(frame: CGRect(x: 0, y: 0, width: 780, height: height))
            window.contentView = stage
            window.orderFrontRegardless()
            swipe.close(); swipe.stages = [display: stage]; swipe.players = [:]
            PlayerFaces.shared.forget()
            await PlayerFaces.shared.prepare(Array(Self.songs[max(0, on - 1)...min(5, on + 2)]), scale: 1, look: PlayerLook()) { song in Self.cover(Self.songs.firstIndex(of: song)!) }
            plays(on)
            swipe.shows(Self.songs[on].key, whole: true, on: display, was: { nil }, made: { nil })
            PlayerKeyboard.shared.register(.init(
                scrub: ScrubController(displayID: display), playPause: {}, track: { [weak self] in self?.skipped.append($0) }, focusSearch: {}, clearSearch: { false },
                hasResults: { false }, moveSelection: { _ in }, playSelection: {}, takesSwipes: { [weak self] in self?.up ?? false }), for: display)
        }
        /// Nothing is known of what comes next, or came before.
        var alone = false
        /// The player's queue read again, with this song on it.
        func plays(_ k: Int) {
            on = k
            swipe.players[display] = .init(current: Self.songs[k].key, ahead: alone ? [] : Array(Self.songs[(k + 1)...]), before: k > 0 && !alone ? Self.songs[k - 1] : nil,
                takes: { [weak self] in self?.up ?? false }, face: { PlayerFaces.shared.now($0, scale: 1, look: PlayerLook(), style: .standard) },
                picture: { PlayerFaces.shared.now(Self.songs[k], scale: 1, look: PlayerLook(), style: .standard) })
        }
        /// The player says another song is on, with its cover or not yet.
        func answers(_ k: Int, whole: Bool = true) {
            let was = on
            swipe.shows(Self.songs[k].key, whole: whole, on: display,
                was: { PlayerFaces.shared.now(Self.songs[was], scale: 1, look: PlayerLook(), style: .standard) },
                made: { PlayerFaces.shared.now(Self.songs[k], scale: 1, look: PlayerLook(), style: .standard, cover: whole ? Self.cover(k) : nil) })
            plays(k)
        }
        func event(_ y: Int32, phase: Int64) {
            let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: y, wheel2: 0, wheel3: 0)!
            scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
            scroll.timestamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
            _ = swipe.take(NSEvent(cgEvent: scroll)!, on: display)
        }
        /// (Which way is up depends on the Mac's own scrolling.)
        lazy var way: Int32 = NSEvent(cgEvent: CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 1, wheel2: 0, wheel3: 0)!)!.isDirectionInvertedFromDevice ? -1 : 1
        func fingers(up: Bool, moves: Int = 12, letGo: Bool = true) {
            event(0, phase: 1)
            for _ in 0..<moves { event(up ? 12 * way : -12 * way, phase: 2) }
            if letGo { event(0, phase: 4) }
        }
        /// A gesture as a trackpad sends it, 8 ms between events: fingers laid
        /// down, its beginning, its moves, let go, and what rolls on after.
        func trackpad(up: Bool, moves: Int = 12, by points: Int32 = 12, began: Bool = true, letGo: Bool = true) {
            var time = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - UInt64(moves + 9) * 8_000_000
            func send(_ y: Int32, _ phase: Int64, rolling: Int64 = 0, is kind: NSEvent.Phase) {
                let scroll = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: up ? y * way : -y * way, wheel2: 0, wheel3: 0)!
                scroll.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1); scroll.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                scroll.setIntegerValueField(.scrollWheelEventMomentumPhase, value: rolling)
                time += 8_000_000; scroll.timestamp = time
                let event = NSEvent(cgEvent: scroll)!
                XCTAssertEqual(rolling == 0 ? event.phase : event.momentumPhase, kind)
                _ = swipe.take(event, on: display)
            }
            send(0, 128, is: .mayBegin)
            if began { send(2, 1, is: .began) }
            for _ in 0..<moves { send(points, 2, is: .changed) }
            guard letGo else { return }
            send(0, 4, is: .ended)
            for k in 0..<5 { send(30, 0, rolling: k == 0 ? 1 : 2, is: k == 0 ? .began : .changed) }
            send(0, 0, rolling: 3, is: .ended)
        }
        func wait(_ seconds: Double) async { try? await Task.sleep(nanoseconds: UInt64(seconds * 1e9)) }
        var front: String? { swipe.front.flatMap { face in Self.songs.first { $0.key == face.song }?.title } }
        func finish() {
            PlayerKeyboard.shared.unregister(display); swipe.close(); swipe.stages = [:]; swipe.players = [:]; PlayerFaces.shared.forget(); window.close()
        }
    }

    /// The owner, 25 Dec 2026: "while swiping up, the player gets cut off".
    /// The panel was 780 points high, and cut the card 330 points down a
    /// 1440-point screen.
    func testTheWindowIsTheWholeHeightOfTheScreen() {
        for size in [CGSize(width: 2560, height: 1440), CGSize(width: 1512, height: 982), CGSize(width: 1080, height: 1920)] {
            let screen = VCBox(x: 100, y: -50, width: size.width, height: size.height), panel = vc_control_panel_frame(screen)
            XCTAssertEqual(panel.y, screen.y); XCTAssertEqual(panel.height, screen.height)
            let stage = PlayerSwipeStage(frame: CGRect(x: 0, y: 0, width: panel.width, height: panel.height))
            XCTAssertGreaterThan(stage.above, DesktopPlayerView.cardTop(panelHeight: size.height) + DesktopPlayerView.height, "gone, foot and all, only past the top of the screen")
        }
    }

    /// The card a swipe brings is ready before it is asked for, and stays
    /// until the player's own has caught up: its place is never empty while
    /// the player answers.
    func testTheNextCardComesWithTheFingersAndStaysUntilTheSongIsThere() async throws {
        let rig = await Rig(987_655, on: 2), swipe = rig.swipe
        defer { rig.finish() }
        let picture = NSBitmapImageRep(cgImage: try XCTUnwrap(PlayerFaces.shared.face(Rig.songs[3].key)).picture)
        XCTAssertEqual(picture.pixelsWide, Int(DesktopPlayerView.width)); XCTAssertEqual(picture.pixelsHigh, Int(DesktopPlayerView.height))
        // No stop signs where the buttons are (their yellow is nowhere else).
        var loud = 0
        for x in stride(from: 24, to: 388, by: 3) { for y in stride(from: 490, to: 540, by: 3) {
            if let c = picture.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), c.redComponent > 0.9, c.greenComponent > 0.6, c.blueComponent < 0.4 { loud += 1 }
        } }
        XCTAssertEqual(loud, 0)
        for (up, to) in [(true, 3), (false, 2)] {
            rig.fingers(up: up, letGo: false)
            XCTAssertEqual(swipe.coming?.face.song, Rig.songs[to].key); XCTAssertEqual(swipe.coming?.forward, up)
            XCTAssertGreaterThan(swipe.pose.reach, 0.2, "with the fingers, before they let go")
            XCTAssertEqual(swipe.covered, rig.display)
            rig.event(0, phase: 4)
            XCTAssertEqual(rig.skipped.last, up)
            // The player has not answered, and the new card is home.
            await rig.wait(PlayerSwipe.lands + 0.15)
            XCTAssertEqual(rig.front, Rig.songs[to].title); XCTAssertNil(swipe.coming)
            XCTAssertEqual(rig.stage.items.last { $0.song == Rig.songs[to].key }?.place, .init())
            // It answers, without the cover yet: nothing is uncovered.
            rig.answers(to, whole: false)
            await rig.wait(PlayerSwipe.settles + 0.25)
            XCTAssertEqual(swipe.covered, rig.display, "not before its cover is in")
            rig.answers(to)
            await rig.wait(PlayerSwipe.settles + 0.35)
            XCTAssertNil(swipe.covered); XCTAssertFalse(swipe.isMoving); XCTAssertFalse(rig.stage.isOpen)
        }
        XCTAssertEqual(rig.skipped, [true, false])
        // Let go early, everything goes back.
        rig.event(0, phase: 1); rig.event(9, phase: 2); rig.event(9, phase: 2); rig.event(0, phase: 8)
        await rig.wait(1.1)
        XCTAssertEqual(swipe.pose, .init()); XCTAssertNil(swipe.covered)
        // A list open in the card scrolls as ever.
        rig.up = false
        rig.fingers(up: true)
        XCTAssertEqual(rig.skipped.count, 2); XCTAssertNil(swipe.covered)
    }

    /// "sometimes only showing the nexts songs album cover before it aligns
    /// into place": with its card not made yet, only the cover standing behind
    /// was there. A whole card is made on the spot now.
    func testTheNextCardIsWholeEvenBeforeItWasMade() async throws {
        let rig = await Rig(987_656, on: 1), swipe = rig.swipe
        defer { rig.finish() }
        PlayerFaces.shared.forget()
        rig.fingers(up: true, letGo: false)
        let face = try XCTUnwrap(swipe.coming?.face)
        XCTAssertEqual(face.song, Rig.songs[2].key); XCTAssertEqual(face.picture.height, Int(DesktopPlayerView.height), "the card, not its cover")
        rig.event(0, phase: 8)
    }

    /// Wherever a skip comes from: the media keys and the music app are only
    /// known by the song changing, and which way by the songs either side.
    func testAnySongChangeMovesTheCards() async throws {
        let rig = await Rig(987_657, on: 2), swipe = rig.swipe
        defer { rig.finish() }
        // Asked for in Lunalyr (a button, the menu bar): at once, and once.
        swipe.skips(forward: true)
        XCTAssertEqual(rig.front, "Copper Lanterns"); XCTAssertEqual(swipe.covered, rig.display)
        XCTAssertTrue(rig.skipped.isEmpty, "it was sent already")
        await rig.wait(0.3)
        let items = rig.stage.items.count
        rig.answers(3)
        XCTAssertEqual(rig.stage.items.count, items, "the song it brought: nothing moves again")
        await rig.wait(1)
        XCTAssertNil(swipe.covered)
        await rig.wait(3.2)          // (Longer than an asked-for skip is waited for.)
        // From outside: the next one, up.
        rig.answers(4)
        XCTAssertEqual(rig.front, "Velvet Hour")
        XCTAssertLessThan(try XCTUnwrap(rig.stage.items.first { $0.song == Rig.songs[4].key }).layer.zPosition, 0, "from behind")
        await rig.wait(1)
        XCTAssertNil(swipe.covered)
        // And the one before, down.
        rig.answers(3)
        XCTAssertEqual(rig.front, "Copper Lanterns")
        XCTAssertGreaterThan(try XCTUnwrap(rig.stage.items.first { $0.song == Rig.songs[3].key }).layer.zPosition, 0, "from above, over the last")
        await rig.wait(1)
        XCTAssertNil(swipe.covered)
        // Its cover not in yet, and no card made of it: the last card stays till it is.
        PlayerFaces.shared.forget()
        rig.answers(5, whole: false)
        XCTAssertEqual(rig.front, "Copper Lanterns")
        rig.answers(5)
        XCTAssertEqual(rig.front, "Glass Orchard")
        await rig.wait(1)
        // The same song again, or only its cover, is no skip.
        rig.answers(5)
        XCTAssertNil(swipe.covered)
        // Nothing moves for a player that is not up.
        rig.up = false
        rig.answers(2); swipe.skips(forward: true)
        XCTAssertNil(swipe.covered)
    }

    /// Several quick skips: each takes the card that is there from where it
    /// is, the last is the one that stays, and the player going through the
    /// others on its way moves nothing.
    func testQuickSkipsNeitherQueueNorJump() async throws {
        let rig = await Rig(987_658, on: 1), swipe = rig.swipe
        defer { rig.finish() }
        for (k, wait) in [0.09, 0.09, 0].enumerated() {
            let before = rig.stage.items.first { $0.song == swipe.front?.song }.map { rig.stage.seen($0) }
            swipe.skips(forward: true)
            if let before, k > 0, let same = rig.stage.items.first(where: { $0.song == Rig.songs[k + 1].key }) {
                // (Gone from the list as it leaves.)
                XCTAssertLessThan(abs(rig.stage.seen(same).y - before.y), 40)
            }
            XCTAssertEqual(rig.front, Rig.songs[k + 2].title)
            await rig.wait(wait)
        }
        rig.answers(2); XCTAssertEqual(rig.front, Rig.songs[4].title, "gone by already")
        rig.answers(3); XCTAssertEqual(rig.front, Rig.songs[4].title)
        rig.answers(4); XCTAssertEqual(rig.front, Rig.songs[4].title)
        await rig.wait(1.2)
        XCTAssertNil(swipe.covered); XCTAssertTrue(rig.stage.items.isEmpty)
    }

    /// Out of sight under the cards that move, the player still takes the
    /// clicks: Next again, before the last one is home.
    func testThePlayerTakesClicksUnderTheMovingCards() async throws {
        let rig = await Rig(987_660, on: 1, height: 400)
        defer { rig.finish() }
        final class Count { var n = 0 }
        let count = Count(), both = NSView(frame: CGRect(x: 0, y: 0, width: 780, height: 400))
        let hosting = NSHostingView(rootView: Button { count.n += 1 } label: { Color.red.frame(width: 300, height: 200) }.buttonStyle(.plain)
            .modifier(PlayerSwipeCover(displayID: rig.display)).frame(maxWidth: .infinity, maxHeight: .infinity))
        for view in [hosting, rig.stage] { view.frame = both.bounds; both.addSubview(view) }
        rig.window.contentView = both
        await rig.wait(0.2)
        func click() async throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                rig.window.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: 390, y: 200), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: rig.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
                await rig.wait(0.06)
            }
        }
        try await click()
        XCTAssertEqual(count.n, 1, "at rest")
        rig.swipe.skips(forward: true)
        XCTAssertEqual(rig.swipe.covered, rig.display)
        await rig.wait(0.05)
        try await click()
        XCTAssertEqual(rig.swipe.covered, rig.display); XCTAssertEqual(count.n, 2, "under the cards")
    }

    // MARK: The first swipe

    /// The owner, 26 Dec 2026: "swiping up with two fingers doesnt animate
    /// properly until you swipe up then down then up". The hit mask is the
    /// player's view drawn again every two seconds under the pointer, and each
    /// time it took away the songs a swipe brings: nothing moved until the
    /// song or the queue changed, and then for two seconds.
    func testDrawingTheHitMaskLeavesThePlayerItsSongs() async throws {
        let swipe = PlayerSwipe.shared
        swipe.close(); swipe.players = [:]; PlayerFaces.shared.forget()
        var fixture = SleeveFixture(state: .rest)
        fixture.preview.swipes = true
        func view(mask: Bool) -> some View {
            DesktopPlayerView(model: fixture.model, displayID: 1, scrub: fixture.scrub).environment(\.playerMaskRender, mask).frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.playerPreview, fixture.preview).environment(\.playerLookOverride, PlayerLook()).environmentObject(NowPlayingMonitor.shared)
        }
        let window = NSWindow(contentRect: CGRect(x: -6000, y: -6000, width: 780, height: 780), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.contentView = NSHostingView(rootView: view(mask: false)); window.orderFrontRegardless()
        defer { window.close(); swipe.close(); swipe.players = [:]; PlayerFaces.shared.forget() }
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertNotNil(swipe.players[1])
        for _ in 0..<2 {
            let mask = try XCTUnwrap(ControlHitMask.render(view(mask: true), size: CGSize(width: 780, height: 780)))
            XCTAssertFalse(mask.isEmpty)
            try await Task.sleep(nanoseconds: 150_000_000)
            XCTAssertEqual(swipe.players[1]?.ahead.first?.title, "Low Tide Radio")
        }
    }

    /// Every swipe the first time, either way and one after another, with the
    /// events a trackpad sends.
    func testEverySwipeMovesTheCards() async throws {
        let rig = await Rig(987_661, on: 2), swipe = rig.swipe
        defer { rig.finish() }
        for (n, (up, to)) in [(true, 3), (true, 4), (false, 3), (false, 2), (true, 3), (false, 2)].enumerated() {
            rig.trackpad(up: up, letGo: false)
            XCTAssertEqual(swipe.coming?.forward, up); XCTAssertEqual(swipe.coming?.face.song, Rig.songs[to].key, "swipe \(n)")
            XCTAssertGreaterThan(swipe.pose.reach, 0.2)
            rig.trackpad(up: up)
            XCTAssertEqual(rig.front, Rig.songs[to].title, "swipe \(n)"); XCTAssertEqual(rig.skipped.count, n + 1, "what rolls on after is no swipe")
            await rig.wait(0.12)
            rig.answers(to, whole: false)
            await rig.wait(0.1)
            rig.answers(to)
            // The next one catches it before it is home, or finds it at rest.
            await rig.wait(n % 2 == 0 ? 0.05 : 1)
        }
        XCTAssertEqual(rig.skipped, [true, true, false, false, true, false])
        await rig.wait(1)
        XCTAssertNil(swipe.covered)
    }

    /// The window takes the pointer a moment after the player is up: the
    /// swipe's beginning may have gone to the desktop.
    func testASwipeWhoseBeginningWasLostIsStillOne() async throws {
        let rig = await Rig(987_662, on: 2), swipe = rig.swipe
        defer { rig.finish() }
        rig.trackpad(up: true, began: false)
        XCTAssertEqual(rig.front, "Copper Lanterns"); XCTAssertEqual(rig.skipped, [true])
        rig.answers(3)
        await rig.wait(1)
        XCTAssertNil(swipe.covered)
        // One a list has is the list's to its end, though it closes on the way.
        rig.up = false
        rig.trackpad(up: true, letGo: false)
        rig.up = true
        rig.event(12 * rig.way, phase: 2); rig.event(90 * rig.way, phase: 2); rig.event(0, phase: 4)
        XCTAssertNil(swipe.covered); XCTAssertEqual(rig.skipped, [true])
        // Fingers laid down and lifted again are nothing.
        rig.event(0, phase: 128); rig.event(0, phase: 8)
        XCTAssertNil(swipe.covered); XCTAssertFalse(swipe.isHeld)
    }

    /// Nothing known on either side: the card goes with the fingers all the
    /// same, and the new one comes in once the player says what it is, from
    /// the side it was asked for on, its cover after it if need be.
    func testTheFirstSwipeWithNothingKnown() async throws {
        let rig = await Rig(987_663, on: 2), swipe = rig.swipe
        defer { rig.finish() }
        rig.alone = true
        for (up, to) in [(true, 5), (false, 0)] {
            PlayerFaces.shared.forget()
            rig.plays(2)
            swipe.shows(Rig.songs[2].key, whole: true, on: rig.display, was: { nil }, made: { nil })
            await rig.wait(1)
            XCTAssertNil(swipe.covered)
            rig.trackpad(up: up, letGo: false)
            XCTAssertEqual(rig.front, "Paper Petals"); XCTAssertNil(swipe.coming)
            XCTAssertEqual(rig.stage.items.first?.place, up ? .init(y: -146) : .init(back: 146.0 / 236))
            rig.trackpad(up: up)
            XCTAssertNil(rig.front, "gone, or gone back")
            await rig.wait(0.2)
            // Music, on its way back, says the song that is leaving once more.
            PlayerFaces.shared.keep(Rig.cover(2), of: Rig.songs[2])
            rig.answers(2, whole: false)
            XCTAssertNil(rig.front, "not the one that left")
            rig.answers(to, whole: false)
            await rig.wait(PlayerSwipe.forCoverAlone + 0.08)
            XCTAssertEqual(rig.front, Rig.songs[to].title, "without waiting on for its cover")
            let card = try XCTUnwrap(rig.stage.items.first { $0.song == Rig.songs[to].key }), bare = swipe.front?.picture
            XCTAssertNil(swipe.front?.sleeve)
            if !up { XCTAssertGreaterThan(card.layer.zPosition, 0, "from above, over the last") }
            PlayerFaces.shared.keep(Rig.cover(to), of: Rig.songs[to])
            XCTAssertNotNil(swipe.front?.sleeve); XCTAssertFalse(swipe.front?.picture === bare); XCTAssertTrue(rig.stage.items.contains { $0 === card }, "the same card, in its cover now")
            rig.answers(to)
            await rig.wait(1)
            XCTAssertNil(swipe.covered)
        }
        XCTAssertEqual(rig.skipped, [true, false])
    }

    /// The song a swipe brought comes on while the next swipe is under way:
    /// it comes under the fingers, and the card that left does not come back.
    func testASecondSwipeBeforeTheFirstIsAnswered() async throws {
        let rig = await Rig(987_664, on: 1), swipe = rig.swipe
        defer { rig.finish() }
        rig.alone = true; rig.plays(1)
        rig.trackpad(up: true)
        XCTAssertNil(rig.front)
        await rig.wait(0.1)
        rig.trackpad(up: true, letGo: false)
        XCTAssertNil(rig.front, "its place is empty: not the last card again")
        rig.answers(2)
        XCTAssertEqual(rig.front, "Paper Petals")
        await rig.wait(0.05)
        rig.event(12 * rig.way, phase: 2)
        await rig.wait(0.4)
        XCTAssertEqual(swipe.covered, rig.display, "it stays as long as the fingers have it")
        rig.event(1 * rig.way, phase: 2)
        XCTAssertEqual(try XCTUnwrap(rig.stage.items.first { $0.song == Rig.songs[2].key }).place.y, swipe.pose.y, accuracy: 1, "with the fingers")
        rig.trackpad(up: true)
        XCTAssertEqual(rig.skipped, [true, true])
        await rig.wait(0.1)
        rig.answers(3)
        XCTAssertEqual(rig.front, "Copper Lanterns")
        await rig.wait(1.1)
        XCTAssertNil(swipe.covered)
        // Fingers only laid down again: what was awaited still comes.
        rig.trackpad(up: true)
        rig.event(0, phase: 1); rig.event(0, phase: 4)
        await rig.wait(PlayerSwipe.patience + 0.1)
        XCTAssertEqual(rig.front, "Copper Lanterns", "or the last one again, if nothing does")
        await rig.wait(1.1)
        XCTAssertNil(swipe.covered)
    }

    /// The song ends by itself while the fingers hold its card, and they let
    /// it go back: the new one comes then, not a stale card for seconds.
    func testASongThatComesOnUnderTheFingersIsNotMissed() async throws {
        let rig = await Rig(987_665, on: 2), swipe = rig.swipe
        defer { rig.finish() }
        rig.trackpad(up: true, moves: 3, by: 6, letGo: false)
        rig.answers(3)
        XCTAssertEqual(rig.front, "Paper Petals")
        rig.event(0, phase: 8)
        XCTAssertEqual(rig.front, "Copper Lanterns")
        await rig.wait(1.1)
        XCTAssertNil(swipe.covered); XCTAssertTrue(rig.skipped.isEmpty)
    }

    /// The songs either side, from song to song: known as soon as a song is
    /// on, the player showing or not, and right after going back.
    func testTheSongsEitherSideFollowTheSong() async throws {
        // (Which is told of the song first, the model or what reads Up Next, is anyone's guess.)
        for (shuffle, readerFirst) in [(true, true), (true, false), (false, true), (false, false)] {
            PlayerFaces.shared.forget()
            defer { PlayerFaces.shared.forget() }
            let suite = "PlayerSwipeTests-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
            defer { defaults.removePersistentDomain(forName: suite) }
            let songs = Rig.songs.enumerated().map { FakeMusicApp.Song(id: "00000000000000A\($0.offset)", name: $0.element.title, artist: $0.element.artist, duration: 200) }
            func queued(_ k: Int) -> QueuedTrack { QueuedTrack(title: songs[k].name, artist: songs[k].artist, album: songs[k].album, duration: 200, genre: nil, identifier: nil, isCurrent: false) }
            let rig = PlayerHarness(), upNext = PassthroughSubject<[QueuedTrack], Never>(), items = shuffle ? [0, 5, 1, 3, 4, 2] : Array(0..<6)
            // The playlist's own order; shuffled, it says nothing of what comes.
            let model = DesktopPlayerModel(defaults: defaults, monitor: rig.monitor, upNext: upNext.eraseToAnyPublisher()) { _ in
                let on = rig.monitor.current?.title
                return PlayerQueueSnapshot(items: items.enumerated().map { PlayerQueueItem(id: "q\($0.offset)", title: songs[$0.element].name, artist: songs[$0.element].artist, index: $0.offset + 1,
                                                                                          isCurrent: songs[$0.element].name == on, persistentID: songs[$0.element].id) }, shuffle: shuffle)
            }
            func sides() -> [String?] {
                let key = rig.monitor.current.map { PlayerFace.key(title: $0.title, artist: $0.artist) } ?? "", row = PlayerSleeves.row(of: key, in: model.queue)
                let known = model.showsUpNext || !model.shuffleOn
                return [model.listed(before: key)?.title ?? PlayerFaces.shared.last?.title, known ? row.flatMap { $0 + 1 < model.queue.count ? model.queue[$0 + 1].title : nil } : nil]
            }
            // (As `MusicQueueReader` does: nothing, until it has read again.)
            func on(_ k: Int, read: Bool) {
                if readerFirst { upNext.send([]) }
                rig.music.index = k; rig.postMusic(songs[k], "Playing"); rig.scheduler.drain()
                upNext.send(read ? ((k + 1)..<6).map(queued) : [])
            }
            rig.music.queue = songs; rig.music.index = 1; rig.start()
            model.refreshQueue()
            try await Task.sleep(nanoseconds: 100_000_000)
            on(1, read: true)
            XCTAssertEqual(rig.monitor.current?.title, songs[1].name)
            for (k, before) in [(2, 1), (3, 2), (2, 1), (1, 0), (2, 1)] {
                on(k, read: false)
                // (Shuffled, nothing is known before the first song seen.)
                XCTAssertEqual(sides(), [shuffle && k == 1 ? nil : songs[before].name, songs[k + 1].name], "song \(k), \(shuffle ? "shuffled" : "in order")")
                upNext.send(((k + 1)..<6).map(queued))
                XCTAssertEqual(sides()[1], songs[k + 1].name)
            }
        }
    }

    /// Where Up Next is never read, going back makes none up: the list stays
    /// the playlist's.
    func testGoingBackMakesUpNoUpNext() async throws {
        PlayerFaces.shared.forget()
        defer { PlayerFaces.shared.forget() }
        let suite = "PlayerSwipeTests-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let songs = Rig.songs.enumerated().map { FakeMusicApp.Song(id: "00000000000000A\($0.offset)", name: $0.element.title, artist: $0.element.artist, duration: 200) }, rig = PlayerHarness()
        let model = DesktopPlayerModel(defaults: defaults, monitor: rig.monitor, upNext: Empty().eraseToAnyPublisher()) { _ in
            PlayerQueueSnapshot(items: songs.enumerated().map { PlayerQueueItem(id: "q\($0.offset)", title: $0.element.name, artist: $0.element.artist, index: $0.offset + 1, isCurrent: $0.offset == 1, persistentID: $0.element.id) }, shuffle: false)
        }
        rig.music.queue = songs; rig.music.index = 1; rig.start()
        model.refreshQueue()
        try await Task.sleep(nanoseconds: 100_000_000)
        for k in [2, 1, 2, 1] {
            rig.music.index = k; rig.postMusic(songs[k], "Playing"); rig.scheduler.drain()
            XCTAssertFalse(model.showsUpNext)
            let on = try XCTUnwrap(model.queue.firstIndex(where: \.isCurrent))
            XCTAssertEqual(model.queue[on...].map(\.title), songs[k...].map(\.name))
        }
    }

    /// Covers are looked for at once and to the end, however often the cards
    /// are asked for again meanwhile.
    func testACoverIsLookedForOnce() async throws {
        let faces = PlayerFaces.shared
        faces.forget()
        defer { faces.forget() }
        var asked: [String] = []
        let look: @MainActor (PlayerFaces.Song) async -> NSImage? = { song in
            asked.append(song.title)
            try? await Task.sleep(nanoseconds: 80_000_000)
            return Rig.cover(1)
        }
        for _ in 0..<4 {
            let ask = Task { await faces.prepare(Array(Rig.songs[1...3]), scale: 1, look: PlayerLook(), cover: look) }
            try await Task.sleep(nanoseconds: 15_000_000)
            ask.cancel()
        }
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertEqual(asked, Rig.songs[1...3].map(\.title))
        XCTAssertTrue(Rig.songs[1...3].allSatisfy { faces.holds($0.key) })
        XCTAssertNotNil(faces.now(Rig.songs[2], scale: 1, look: PlayerLook(), style: .standard)?.sleeve, "in its cover, though it was not made yet")
        // Skipped past, a song's is let go.
        faces.find([Rig.songs[4]], cover: look); faces.find([Rig.songs[5]], cover: look)
        try await Task.sleep(nanoseconds: 120_000_000)
        XCTAssertFalse(faces.holds(Rig.songs[4].key)); XCTAssertTrue(faces.holds(Rig.songs[5].key))
    }

    /// The player has another cover for the song than its card came in: the
    /// card takes it where it is, not as it goes.
    func testTheCardTakesThePlayersCover() async throws {
        let rig = await Rig(987_666, on: 2), swipe = rig.swipe
        defer { rig.finish() }
        rig.fingers(up: true)
        let card = try XCTUnwrap(rig.stage.items.first { $0.song == Rig.songs[3].key }), first = try XCTUnwrap(swipe.front?.picture)
        PlayerFaces.shared.keep(Rig.cover(0), of: Rig.songs[3])
        let second = try XCTUnwrap(swipe.front?.picture)
        XCTAssertFalse(first === second); XCTAssertTrue(rig.stage.items.contains { $0 === card }, "the same card, on its way still")
        func top(_ picture: CGImage) -> NSColor? { NSBitmapImageRep(cgImage: picture).colorAt(x: 120, y: 60)?.usingColorSpace(.sRGB) }
        XCTAssertGreaterThan(try XCTUnwrap(top(second)).redComponent, 0.6); XCTAssertLessThan(try XCTUnwrap(top(first)).redComponent, 0.5)
    }

    /// Nothing comes of a skip (the last song in the queue): the card is not
    /// left with another song on it.
    func testASkipThatDoesNothingGoesBack() async throws {
        let rig = await Rig(987_659, on: 5), swipe = rig.swipe
        defer { rig.finish() }
        rig.fingers(up: true)
        XCTAssertNil(swipe.front, "nothing known to bring")
        await rig.wait(PlayerSwipe.patience + 0.1)
        XCTAssertEqual(rig.front, "Glass Orchard", "it comes back as it was")
        await rig.wait(1.1)
        XCTAssertNil(swipe.covered)
    }

    /// The queue's mark is on the last song until it is read again.
    func testTheRowOfTheSongOnTheCard() {
        let queue = Rig.songs.enumerated().map { PlayerQueueItem(id: "\($0.offset)", title: $0.element.title, artist: $0.element.artist, index: $0.offset, isCurrent: $0.offset == 2) }
        XCTAssertEqual(PlayerSleeves.row(of: Rig.songs[3].key, in: queue), 3); XCTAssertEqual(PlayerSleeves.row(of: Rig.songs[1].key, in: queue), 1)
        XCTAssertEqual(PlayerSleeves.row(of: "something else|by someone", in: queue), 2); XCTAssertNil(PlayerSleeves.row(of: "x|y", in: []))
    }
}
