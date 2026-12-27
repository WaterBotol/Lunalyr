import Combine
import SwiftUI
import XCTest
@testable import VersoCustom
/// Lines, breaks and layouts come and go in one surface (`LastingStage`). Where each had its own, macOS's drawing (RenderBox)
/// set 10 to 27 timers a second that never end: 11,000 after forty minutes, and in December 52,000 and two processor cores.
/// The real layer runs here for a few seconds in a window under the desktop.
@MainActor final class LastingStageTests: XCTestCase {
    final class Clock: ObservableObject { @Published var t = 4.0 }
    struct Whole: View { @ObservedObject var clock: Clock; let size: CGSize, monitor: NowPlayingMonitor
        var body: some View { let m = LyricViewportMetrics(size: size)
            LyricLayer(time: clock.t, baseSize: m.baseSize, maxWidth: m.stageSize.width, maxHeight: m.stageSize.height, mood: .neutral, accent: .orange, trackSeed: 1, wall: 800_000_000 + clock.t, palette: [SIMD3(0.95, 0.45, 0.30), SIMD3(0.98, 0.78, 0.38), SIMD3(0.35, 0.16, 0.40), SIMD3(0.12, 0.45, 0.50), SIMD3(0.10, 0.12, 0.30)], measuredBackdrop: 0.03)
                .environment(\.lyricReduceMotion, false).environment(\.lyricStageReach, CGSize(width: (size.width - m.stageSize.width) / 2, height: (size.height - m.stageSize.height) / 2)).environmentObject(monitor).environment(\.lyricInk, LyricInk()).frame(width: size.width, height: size.height) } }
    func testNoTimersPileUp() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty || !FileManager.default.isExecutableFile(atPath: "/usr/bin/heap"), "needs a display and Xcode's heap")
        let music = FakeMusicApp(); music.queue = [FakeMusicApp.Song(id: "00000000000000D1", name: "Paper Harbour", artist: "Made Up", album: "Two Voices")]; music.position = 12
        let harness = PlayerHarness(music: music); harness.start()
        let model = LyricsViewModel.shared, settings = VersoCustom.Settings.shared, extras = LunalyrExtras.shared
        let saved = (model.lines, settings.lyricComposition, settings.lyricMix, extras.lyricsHidden, settings.showInterludes); let card = UserDefaults.standard.object(forKey: OpeningTitle.settingKey)
        defer { (model.lines, settings.lyricComposition, settings.lyricMix, extras.lyricsHidden, settings.showInterludes) = saved; UserDefaults.standard.set(card, forKey: OpeningTitle.settingKey) }
        model.plainLines = []; model.notFound = false; model.isLoading = false; extras.lyricsHidden = false; settings.showInterludes = true; UserDefaults.standard.set(false, forKey: OpeningTitle.settingKey)
        model.lines = LyricMixTests.song([LyricMixTests.verseOne, LyricMixTests.chorus, LyricMixTests.verseTwo].joined(separator: "/|/"), pause: 4)
        func tool(_ path: String, _ args: [String]) -> String { let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: path); p.arguments = args; p.standardOutput = pipe; p.standardError = Pipe(); try? p.run(); let d = pipe.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); return String(decoding: d, as: UTF8.self) }
        func timers() -> Int { tool("/usr/bin/heap", ["\(getpid())", "-s"]).split(separator: "\n").first { $0.contains("dispatch_source_t") }.flatMap { Int($0.split(separator: " ")[0]) } ?? -1 }
        for what in ["register", "carousel", "mix:headliner"] {
            settings.lyricMix = what.hasPrefix("mix:") ? String(what.dropFirst(4)) : nil; settings.lyricComposition = what.hasPrefix("mix:") ? nil : LyricComposition(rawValue: what)
            let clock = Clock(), screen = try XCTUnwrap(NSScreen.screens.first), window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false; window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)) - 5); window.ignoresMouseEvents = true; window.isOpaque = false; window.backgroundColor = .clear
            window.setFrame(screen.frame, display: false); window.contentView = NSHostingView(rootView: Whole(clock: clock, size: screen.frame.size, monitor: harness.monitor)); window.orderBack(nil)
            // (The song at its own pace however slowly a test build draws it: two lines and the change between them.)
            let began = Date(); let timer = Timer(timeInterval: 1 / 30, repeats: true) { _ in MainActor.assumeIsolated { clock.t = 4 + Date().timeIntervalSince(began) } }; RunLoop.main.add(timer, forMode: .common)
            RunLoop.main.run(until: Date() + 2); let before = timers(); try XCTSkipIf(before < 0, "heap cannot read this process"); RunLoop.main.run(until: Date() + 6); let after = timers()
            XCTAssertLessThan(after - before, 20, what)
            timer.invalidate(); window.contentView = nil; window.orderOut(nil); RunLoop.main.run(until: Date() + 0.5)
        }
    }

    /// The picture that is always under way runs from the first thing drawn until half a minute after the last.
    func testTheKeeperRunsWhileThingsAreDrawn() {
        let keeper = SurfaceKeeper(); XCTAssertFalse(keeper.isRunning)
        keeper.drew(at: 100); XCTAssertTrue(keeper.isRunning)
        keeper.step(at: 129); XCTAssertTrue(keeper.isRunning)
        keeper.drew(at: 129.5); keeper.step(at: 159); XCTAssertTrue(keeper.isRunning)
        keeper.step(at: 160); XCTAssertFalse(keeper.isRunning)
        keeper.drew(at: 300); XCTAssertTrue(keeper.isRunning); keeper.step(at: 331); XCTAssertFalse(keeper.isRunning)
        XCTAssertLessThan(SurfaceKeeper.interval, 0.09); XCTAssertGreaterThan(SurfaceKeeper.pixels, 256)
    }

    /// A slow frame that would show the same again is left out: two after the last change, and then none.
    func testASlowClockLooksBeforeItDraws() {
        let beat = FrameBeat(), window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 20, height: 20), styleMask: .borderless, backing: .buffered, defer: false), view = NSView(); window.isReleasedWhenClosed = false
        window.contentView = view; var value = 12.0, frames = 0
        let watch = beat.$date.dropFirst().sink { _ in frames += 1 }; defer { watch.cancel(); beat.stop() }
        beat.run(for: view, interval: 0.5, paused: false, sees: { value })
        for _ in 0..<9 { beat.look() }; XCTAssertEqual(frames, 3)
        value = 12.01; beat.look(); XCTAssertEqual(frames, 3)
        value = 40; for _ in 0..<5 { beat.look() }; XCTAssertEqual(frames, 6)
        beat.run(for: view, interval: 0.5, paused: false); for _ in 0..<4 { beat.look() }; XCTAssertEqual(frames, 10)
    }
}
