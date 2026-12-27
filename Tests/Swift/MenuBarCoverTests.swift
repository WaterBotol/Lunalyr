import AppKit
import Metal
import SwiftUI
import XCTest
@testable import VersoCustom

/// Hiding the menu bar on a bare desktop: which displays are bare, when the
/// strip comes and goes, and where it sits.
final class MenuBarCoverTests: XCTestCase {
    private let levels = MenuBarCover.Levels()
    // Quartz coordinates: a 2560 x 1440 main display with a 30 pt menu bar,
    // and a notched 1728 x 1117 one to its left with a 33 pt bar.
    private let main = DesktopDisplayRecord(displayID: 1, frame: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                                            visibleFrame: CGRect(x: 0, y: 30, width: 2560, height: 1293), wallpaperWindow: 11)
    private let notched = DesktopDisplayRecord(displayID: 2, frame: CGRect(x: -1728, y: 771, width: 1728, height: 1117),
                                               visibleFrame: CGRect(x: -1728, y: 803, width: 1728, height: 1085),
                                               wallpaperWindow: 12)

    private func window(_ number: CGWindowID, _ layer: Int, _ bounds: CGRect, alpha: Double = 1) -> DesktopWindowRecord {
        DesktopWindowRecord(number: number, layer: layer, alpha: alpha, bounds: bounds)
    }

    /// What a bare desktop lists: the wallpapers, Finder's icons, desktop
    /// pictures, the Dock and the menu bars.
    private var desktop: [DesktopWindowRecord] {
        let icons = Int(CGWindowLevelForKey(.desktopIconWindow)), picture = Int(CGWindowLevelForKey(.desktopWindow))
        var list: [DesktopWindowRecord] = []
        for (offset, display) in [main, notched].enumerated() {
            let n = CGWindowID(offset)
            list.append(window(11 + n, icons - 1, display.frame))
            list.append(window(21 + n, icons, display.frame))
            list.append(window(31 + n, picture, display.frame))
            list.append(window(41 + n, levels.dock, display.frame))
            list.append(window(51 + n, levels.menuBar, CGRect(x: display.frame.minX, y: display.frame.minY,
                                                              width: display.frame.width, height: offset == 0 ? 30 : 33)))
        }
        return list
    }

    private func readings(_ extra: [DesktopWindowRecord] = [], own: Set<CGWindowID> = [11, 12],
                          stageManager: Bool = false) -> [CGDirectDisplayID: MenuBarCover.Reading] {
        MenuBarCover.readings([main, notched], windows: extra + desktop, ownWindows: own, stageManager: stageManager)
    }

    private func bare(_ extra: [DesktopWindowRecord] = [], own: Set<CGWindowID> = [11, 12],
                      stageManager: Bool = false) -> Set<CGDirectDisplayID> {
        Set(readings(extra, own: own, stageManager: stageManager).filter(\.value.bare).keys)
    }

    // MARK: Bare

    func testTheDesktopTheDockAndTheMenuBarLeaveADisplayBare() {
        XCTAssertEqual(bare(), [1, 2])
    }

    func testAnAppWindowCountsOnlyOnItsDisplay() {
        XCTAssertEqual(bare([window(90, levels.normal, CGRect(x: 300, y: 200, width: 900, height: 600))]), [2])
        XCTAssertEqual(bare([window(90, levels.normal, CGRect(x: -1500, y: 900, width: 900, height: 600))]), [1])
        // Across both.
        XCTAssertEqual(bare([window(90, levels.normal, CGRect(x: -400, y: 900, width: 900, height: 300))]), [])
        // Only its shadow's width over the edge.
        XCTAssertEqual(bare([window(90, levels.normal, CGRect(x: -900, y: 900, width: 910, height: 300))]), [1])
    }

    func testHelpersAndInvisibleWindowsDontCount() {
        XCTAssertEqual(bare([window(90, levels.normal, CGRect(x: 10, y: 10, width: 1, height: 1)),
                             window(91, levels.normal, CGRect(x: 0, y: 0, width: 2560, height: 1440), alpha: 0)]), [1, 2])
    }

    func testAFloatingPaletteCountsButAScreenWideOverlayDoesnt() {
        XCTAssertEqual(bare([window(90, levels.normal + 3, CGRect(x: 2000, y: 900, width: 480, height: 270))]), [2])
        XCTAssertEqual(bare([window(90, levels.normal + 3, main.frame)]), [1, 2])
        // Lunalyr's floating lyrics are its own.
        XCTAssertEqual(bare([window(90, levels.normal + 3, CGRect(x: 800, y: 1000, width: 900, height: 200))],
                            own: [11, 12, 90]), [1, 2])
    }

    func testAFullScreenSpaceIsNotBare() {
        let listed = desktop.filter { $0.number != 11 }
        let read = MenuBarCover.readings([main, notched], windows: listed, ownWindows: [11, 12])
        XCTAssertEqual(read[1]?.bare, false, "its wallpaper isn't on screen")
        XCTAssertEqual(read[2]?.bare, true)
        XCTAssertEqual(MenuBarCover.readings([main], windows: [], ownWindows: [])[1]?.bare, false, "a failed list")
        let noWallpaper = DesktopDisplayRecord(displayID: 1, frame: main.frame, visibleFrame: main.visibleFrame, wallpaperWindow: nil)
        XCTAssertEqual(MenuBarCover.readings([noWallpaper], windows: desktop, ownWindows: [])[1]?.bare, false)
    }

    func testStageManagerNeedsEveryDisplayBare() {
        XCTAssertEqual(bare(stageManager: true), [1, 2])
        XCTAssertEqual(bare([window(90, levels.normal, CGRect(x: 300, y: 200, width: 900, height: 600))], stageManager: true), [])
    }

    // MARK: The menu bar

    func testTheBarsHeightOnEachKindOfDisplay() {
        let read = readings()
        XCTAssertEqual(read[1]?.barHeight, 30)
        XCTAssertEqual(read[2]?.barHeight, 33, "the notched bar is listed a point taller than it is left out")
        // A utility's taller strip at the menu bar's level changes nothing.
        XCTAssertEqual(readings([window(90, levels.menuBar, CGRect(x: 0, y: 0, width: 2560, height: 58))])[1]?.barHeight, 30)
        // A second display whose visible frame still includes its bar.
        let second = DesktopDisplayRecord(displayID: 1, frame: main.frame, visibleFrame: main.frame, wallpaperWindow: 11)
        XCTAssertEqual(MenuBarCover.readings([second], windows: desktop, ownWindows: [11])[1]?.barHeight, 30)
        // No bar there at all.
        let none = desktop.filter { $0.layer != levels.menuBar }
        XCTAssertEqual(MenuBarCover.readings([second], windows: none, ownWindows: [11])[1]?.barHeight, 0)
    }

    /// macOS 27's own shade behind the menu bar reaches below it: the strip
    /// covers all of it, unless something of the user's is up there.
    func testTheStripGoesAsDeepAsTheSystemsShade() {
        let over = levels.icons + 1
        func shade(_ more: [DesktopWindowRecord] = [], own: Set<CGWindowID> = [], floating: Set<CGWindowID> = [], covers: Bool = true) -> [CGFloat?] {
            let deep = [window(70, over, CGRect(x: main.frame.minX, y: main.frame.minY, width: main.frame.width, height: 122)),
                        window(71, over, CGRect(x: notched.frame.minX, y: notched.frame.minY, width: notched.frame.width, height: 94))]
            let read = MenuBarCover.readings([main, notched], windows: desktop + deep + more, ownWindows: own.union([11, 12]), floating: floating, coversShade: covers)
            return [read[1]?.shade, read[2]?.shade]
        }
        XCTAssertEqual(shade(), [122, 94])
        XCTAssertEqual(readings()[1]?.shade, 0, "an older macOS has none")
        XCTAssertEqual(shade(covers: false), [0, 0], "the desktop's icons are showing")
        let corner = window(72, over, CGRect(x: 0, y: 0, width: 28, height: 28))
        XCTAssertEqual(shade([corner]), [122, 94], "the screen's rounded corners are nobody's")
        let widget = window(73, over, CGRect(x: 40, y: 60, width: 170, height: 170))
        XCTAssertEqual(shade([widget]), [0, 94])
        XCTAssertEqual(shade([window(73, over, CGRect(x: 40, y: 130, width: 170, height: 170))]), [122, 94], "clear of it")
        let lyrics = window(74, levels.normal + 3, CGRect(x: 900, y: 40, width: 700, height: 120))
        XCTAssertEqual(shade([lyrics], own: [74], floating: [74]), [0, 94], "the floating lyrics")
        XCTAssertEqual(shade([lyrics], own: [74]), [122, 94], "the player's panel, mostly empty")
    }

    /// The wallpaper may go over macOS's shade only where nothing of the
    /// user's lies on the desktop.
    func testTheWallpaperIsLiftedOnlyOverAnEmptyDesktop() throws {
        let over = levels.icons + 1
        func clear(_ more: [DesktopWindowRecord], covers: Bool = true) throws -> [Bool] {
            let read = MenuBarCover.readings([main, notched], windows: desktop + more, ownWindows: [11, 12], coversShade: covers)
            return [try XCTUnwrap(read[1]).clear, try XCTUnwrap(read[2]).clear]
        }
        let shade = window(70, over, CGRect(x: main.frame.minX, y: main.frame.minY, width: main.frame.width, height: 122))
        XCTAssertEqual(try clear([shade]), [true, true], "the shade itself doesn't stand in the way")
        XCTAssertEqual(try clear([shade], covers: false), [false, false], "the desktop's icons are showing")
        XCTAssertEqual(try clear([window(72, over, CGRect(x: 0, y: 0, width: 28, height: 28))]), [true, true], "a rounded corner")
        XCTAssertEqual(try clear([window(73, over, CGRect(x: 40, y: 900, width: 170, height: 170))]), [false, true], "a widget, wherever it is")
        XCTAssertEqual(try clear([window(74, over, main.frame)]), [false, true], "a sheet that may hold widgets")
        XCTAssertEqual(try clear([window(75, levels.normal, CGRect(x: 2550, y: 200, width: 900, height: 700))]), [false, false], "Show Desktop has pushed it to the edge")
        XCTAssertEqual(try clear([window(75, levels.normal, CGRect(x: 9000, y: 200, width: 900, height: 700))]), [true, true], "kept far away by its app")
        let empty = MenuBarCover.Reading(bare: true, barHeight: 30, clear: true), icons = MenuBarCover.Reading(bare: true, barHeight: 30)
        XCTAssertTrue(MenuBarCover.lifts(empty, finderInFront: false, iconsOff: false))
        XCTAssertFalse(MenuBarCover.lifts(empty, finderInFront: true, iconsOff: false), "a click on the desktop has brought the icons back")
        XCTAssertTrue(MenuBarCover.lifts(empty, finderInFront: true, iconsOff: true), "there are none to bring back")
        XCTAssertFalse(MenuBarCover.lifts(icons, finderInFront: false, iconsOff: false))
        XCTAssertGreaterThan(DesktopWallpaperController.liftedLevel.rawValue, over)
        XCTAssertGreaterThan(DesktopWallpaperController.controlsLevel.rawValue, DesktopWallpaperController.liftedLevel.rawValue)
        XCTAssertLessThan(DesktopWallpaperController.controlsLevel.rawValue, levels.normal)
        XCTAssertLessThan(DesktopWallpaperController.wallpaperLevel.rawValue, levels.icons)
    }

    func testTheStripsFrame() {
        let screen = CGRect(x: -1728, y: -448, width: 1728, height: 1117)
        let strip = MenuBarCover.frame(on: screen, barHeight: 33, tail: 28)
        XCTAssertEqual(strip, CGRect(x: -1728, y: 669 - 61, width: 1728, height: 61))
        XCTAssertEqual(strip.maxY, screen.maxY)
    }

    func testMenusAndPanelsThatHangFromTheBar() {
        let menu = window(90, levels.menu, CGRect(x: 200, y: 30, width: 240, height: 400))
        let panel = window(91, levels.menuBar + 1, CGRect(x: 2100, y: 36, width: 340, height: 500))
        let context = window(92, levels.menu, CGRect(x: 900, y: 700, width: 240, height: 300))
        let item = window(93, levels.menuBar + 1, CGRect(x: 2300, y: 0, width: 30, height: 30))
        let read = readings([menu, panel, context, item])
        XCTAssertEqual(read[1]?.menus, [90])
        XCTAssertEqual(read[1]?.panels, [91])
        XCTAssertEqual(read[2]?.menus, [])
        XCTAssertEqual(read[2]?.panels, [])
    }

    func testThePointersZone() {
        let screen = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        func inBar(_ x: CGFloat, _ y: CGFloat, shown: Bool = false) -> Bool {
            MenuBarCover.pointerInBar(CGPoint(x: x, y: y), frame: screen, barHeight: 30, shown: shown)
        }
        XCTAssertTrue(inBar(100, 1440), "the very top edge")
        XCTAssertTrue(inBar(100, 1411))
        XCTAssertFalse(inBar(100, 1405))
        XCTAssertTrue(inBar(100, 1405, shown: true), "kept while near")
        XCTAssertFalse(inBar(100, 1395, shown: true))
        XCTAssertFalse(inBar(-5, 1440), "another display's")
        XCTAssertFalse(MenuBarCover.pointerInBar(CGPoint(x: 5, y: 1440), frame: screen, barHeight: 0, shown: false))
    }

    // MARK: Coming and going

    func testCoveringWaitsAndUncoveringDoesnt() {
        var s = MenuBarCoverSession()
        XCTAssertFalse(s.step(now: 10, eligible: true, pointerInBar: false))
        XCTAssertFalse(s.step(now: 10.5, eligible: true, pointerInBar: false))
        XCTAssertTrue(s.step(now: 10.8, eligible: true, pointerInBar: false))
        XCTAssertFalse(s.step(now: 11, eligible: false, pointerInBar: false), "a window opened")
        XCTAssertFalse(s.step(now: 11.1, eligible: true, pointerInBar: false))
        XCTAssertFalse(s.step(now: 11.8, eligible: true, pointerInBar: false), "the hold starts again")
        XCTAssertTrue(s.step(now: 12, eligible: true, pointerInBar: false))
    }

    func testAWindowPassingByNeverLetsTheHoldFinish() {
        var s = MenuBarCoverSession()
        for tick in 0..<40 {
            let now = Double(tick) * 0.15
            XCTAssertFalse(s.step(now: now, eligible: tick % 4 != 0, pointerInBar: false))
        }
    }

    private func coveredSession(panels: Set<CGWindowID> = []) -> MenuBarCoverSession {
        var s = MenuBarCoverSession()
        s.step(now: 0, eligible: true, pointerInBar: false, panels: panels)
        s.step(now: 1, eligible: true, pointerInBar: false, panels: panels)
        XCTAssertTrue(s.covered)
        return s
    }

    func testThePointerUncoversAtOnceAndItComesBackAfterALinger() {
        var s = coveredSession()
        XCTAssertFalse(s.step(now: 2, eligible: true, pointerInBar: true))
        XCTAssertFalse(s.step(now: 60, eligible: true, pointerInBar: true), "as long as it stays")
        XCTAssertFalse(s.step(now: 60.3, eligible: true, pointerInBar: false))
        XCTAssertTrue(s.step(now: 60.5, eligible: true, pointerInBar: false))
    }

    func testAnOpenMenuOrPanelKeepsTheMenuBar() {
        var s = coveredSession()
        s.step(now: 2, eligible: true, pointerInBar: true)
        XCTAssertFalse(s.step(now: 5, eligible: true, pointerInBar: false, menus: [90]))
        XCTAssertFalse(s.step(now: 9, eligible: true, pointerInBar: false, panels: [91]))
        XCTAssertFalse(s.step(now: 9.4, eligible: true, pointerInBar: false))
        XCTAssertTrue(s.step(now: 9.6, eligible: true, pointerInBar: false))
    }

    func testAMenuOpenedFromTheKeyboardUncoversButANotificationDoesnt() {
        var s = coveredSession()
        XCTAssertTrue(s.step(now: 2, eligible: true, pointerInBar: false, panels: [91]), "a notification")
        XCTAssertFalse(s.step(now: 3, eligible: true, pointerInBar: false, menus: [90], panels: [91]))
        XCTAssertTrue(s.step(now: 4, eligible: true, pointerInBar: false, panels: [91]), "still up, but known")
    }

    func testAnOverlayThatIsAlwaysThereDoesntKeepTheMenuBar() {
        var s = coveredSession(panels: [77])
        s.step(now: 2, eligible: true, pointerInBar: true, panels: [77])
        XCTAssertTrue(s.step(now: 3, eligible: true, pointerInBar: false, panels: [77]))
    }

    func testHowOftenTheWindowListIsRead() {
        XCTAssertNil(MenuBarCoverController.interval(running: false, covered: false, waiting: false), "off: nothing runs")
        XCTAssertEqual(MenuBarCoverController.interval(running: true, covered: false, waiting: false), 2)
        XCTAssertEqual(MenuBarCoverController.interval(running: true, covered: true, waiting: false), 0.75)
        XCTAssertEqual(MenuBarCoverController.interval(running: true, covered: true, waiting: true), 0.15)
    }

    // MARK: Motion

    func testTheStripRisesAndFadesAndOnlyFadesUnderReduceMotion() {
        let height: CGFloat = 58
        XCTAssertEqual(MenuBarCoverMotion.appearance(revealed: 0, height: height, reduceMotion: false), .init(lift: 0, opacity: 1))
        XCTAssertEqual(MenuBarCoverMotion.appearance(revealed: 1, height: height, reduceMotion: false), .init(lift: 58, opacity: 0))
        XCTAssertEqual(MenuBarCoverMotion.appearance(revealed: 0.5, height: height, reduceMotion: true), .init(lift: 0, opacity: 0.5))
        XCTAssertLessThan(MenuBarCoverMotion.duration(covering: false, reduceMotion: false),
                          MenuBarCoverMotion.duration(covering: true, reduceMotion: false), "away quickly, back gently")
    }

    func testTheEdgeIsSolidOverTheMenuBarAndThenEasesOut() throws {
        let stops = MenuBarCoverMotion.edgeStops(barHeight: 30, tail: 28)
        XCTAssertEqual(stops.map(\.location), stops.map(\.location).sorted())
        XCTAssertEqual(stops.map(\.opacity), stops.map(\.opacity).sorted(by: >))
        let solid = try XCTUnwrap(stops.last { $0.opacity == 1 })
        XCTAssertEqual(solid.location * 58, 30, accuracy: 0.001)
        XCTAssertEqual(stops.last?.opacity, 0)
        XCTAssertEqual(MenuBarCoverMotion.edgeStops(barHeight: 30, tail: 0).map(\.opacity), [1, 1])
    }

    // MARK: The picture

    func testWhichWallpapersReachTheStrip() {
        typealias Layer = NowPlayingView.BackgroundLayer
        let file = URL(fileURLWithPath: "/tmp/none.mp4")
        XCTAssertEqual(Layer.shader(.waves, epoch: 0).menuBarStrip, .mirrored)
        XCTAssertEqual(Layer.visualizer(.aurora).menuBarStrip, .mirrored)
        for layer in [Layer.albumGradient, .generated(pattern: nil, seed: 0), .custom(file), .motion(file, still: false)] {
            XCTAssertEqual(layer.menuBarStrip, .redrawn)
        }
        // A player or a page can be in one place only: black there.
        for layer in [Layer.musicVideo(.youTube("x")), .musicVideoPending, .karaokeDramas, .karaokeVideos(file)] {
            XCTAssertEqual(layer.menuBarStrip, .black, "\(layer.traceName)")
            XCTAssertTrue(layer.isOpaque, "its own black fills the strip")
        }
        XCTAssertEqual(Layer.desktop.menuBarStrip, .none, "the user's own desktop keeps its menu bar")
    }

    /// Black fades out over a longer way, also while it crossfades with a
    /// wallpaper the strip can show; the chat screen's strip ends sharply.
    @MainActor
    func testTheBlackStripFadesOutLonger() {
        typealias Strip = MenuBarStripFeed.Strip
        XCTAssertEqual(Strip.tail(for: [.redrawn]), MenuBarCoverMotion.tail)
        XCTAssertEqual(Strip.tail(for: [.mirrored, .redrawn]), MenuBarCoverMotion.tail)
        XCTAssertEqual(Strip.tail(for: [.black]), MenuBarCoverMotion.blackTail)
        XCTAssertEqual(Strip.tail(for: [.redrawn, .black]), MenuBarCoverMotion.blackTail)
        XCTAssertGreaterThan(MenuBarCoverMotion.blackTail, MenuBarCoverMotion.tail)
        XCTAssertEqual(MenuBarCoverMotion.longestTail, MenuBarCoverMotion.blackTail)
        XCTAssertEqual(Strip.chat.tail, 0)
    }

    /// The shade under the menu bar goes under the wallpaper's own strip and
    /// stays under a black one.
    @MainActor
    func testTheShadeStaysUnderABlackStrip() {
        let state = MenuBarCoverState()
        XCTAssertFalse(state.dropsShade(on: 1))
        state.covered = [1, 2]
        state.black = [2]
        XCTAssertTrue(state.dropsShade(on: 1))
        XCTAssertFalse(state.dropsShade(on: 2))
    }

    /// What lies over that shade hides whatever is drawn so high: no layout
    /// but those that say so draws there, at its largest, on either screen.
    @MainActor
    func testOnlyLayoutsThatSaySoDrawBesideTheMenuBar() throws {
        let line = "and every little window on the river road is burning slowly like a paper lantern".split(separator: " ")
        let step = 4.4 / Double(line.count)
        let words = line.enumerated().map { LyricsFetcher.Word(text: String($1), start: 1 + Double($0) * step, end: 1 + Double($0) * step + step * 0.9) }
        for (screen, shade) in [(CGSize(width: 1728, height: 1117), 94), (CGSize(width: 2560, height: 1440), 122)] {
            // (Spill's words fall in from above the picture, and so from behind the strip.)
            for layout in LyricComposition.allCases + LyricComposition.welded.sorted(by: { $0.rawValue < $1.rawValue }) where !layout.reachesTop && ![.book, .spill].contains(layout) {
                for time in [1.1, 2.4, 5.2] {
                    // (The stage and the sizes `LyricLayer` gives them, the size slider at its top.)
                    let metrics = LyricViewportMetrics(size: screen)
                    let view = LyricLineView(words: words, time: time, stageSize: metrics.stageSize, baseSize: metrics.baseSize * (layout.fillsStage ? 1.2 : 1),
                                             mood: .neutral, composition: layout, seed: 8, lineEnd: 5.6, exitStart: 5.8,
                                             glue: [Bool](repeating: false, count: words.count))
                        .modifier(FittedLyricStage(available: metrics.stageSize, userScale: layout.fillsStage ? 1 : 1.5, neutral: layout.fillsStage ? 1 : 0.75))
                        .frame(width: screen.width, height: screen.height).clipped()
                        .environment(\.colorScheme, .dark).environment(\.lyricInk, LyricInk())
                        // (How far the picture goes on past the stage, as `LyricLayer` tells it. A painted ground is meant to be up there.)
                        .environment(\.lyricStageReach, layout.paintsGround ? .zero : CGSize(width: (screen.width - metrics.stageSize.width) / 2, height: (screen.height - metrics.stageSize.height) / 2))
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = 0.25
                    let image = try XCTUnwrap(renderer.cgImage), rows = shade / 4
                    let top = try XCTUnwrap(CGContext(data: nil, width: image.width, height: rows, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                    top.draw(image, in: CGRect(x: 0, y: rows - image.height, width: image.width, height: image.height))
                    let bytes = try XCTUnwrap(top.data).bindMemory(to: UInt8.self, capacity: image.width * 4 * rows)
                    let strongest = (0..<(image.width * rows)).map { bytes[$0 * 4 + 3] }.max() ?? 0
                    XCTAssertLessThan(strongest, 26, "\(layout) at \(time) on \(Int(screen.width))")
                }
            }
        }
        XCTAssertEqual(LyricComposition.allCases.filter(\.reachesTop), [.textMessages])
    }

    /// Whatever the tail, the strip's window is the same: solid over the
    /// menu bar, gone by the tail's end, and with no step a screen shows.
    @MainActor
    func testTheStripsEdgeInItsWindow() throws {
        let bar: CGFloat = 30, height = bar + MenuBarCoverMotion.longestTail
        for tail in [0, MenuBarCoverMotion.tail, MenuBarCoverMotion.blackTail] {
            let view = MenuBarCoverView(frame: CGRect(x: 0, y: 0, width: 40, height: height))
            view.barHeight = bar
            view.show(AnyView(Color.black), tail: tail)
            view.setCovering(true, reduceMotion: false)
            view.layoutSubtreeIfNeeded()
            let mask = try XCTUnwrap(view.layer?.mask as? CAGradientLayer)
            XCTAssertEqual(mask.frame.maxY, height, accuracy: 0.001, "at the top of the screen")
            XCTAssertEqual(mask.frame.height, bar + tail, accuracy: 0.001)
            // As deep as the system's shade with a Book page on it, not
            // where lyrics can be up there, and black is no picture.
            view.shade = 94
            view.layoutSubtreeIfNeeded()
            XCTAssertEqual(mask.frame.height, bar + tail, accuracy: 0.001)
            view.showPage(AnyView(Color.white))
            XCTAssertEqual(mask.frame.height, tail == MenuBarCoverMotion.tail ? 94 + tail : bar + tail, accuracy: 0.001)
            view.showPage(nil)
            XCTAssertEqual(mask.frame.height, bar + tail, accuracy: 0.001)
            // And with nothing else drawn so high; never the black.
            view.show(AnyView(Color.black), tail: tail, deep: true)
            XCTAssertEqual(mask.frame.height, tail == MenuBarCoverMotion.tail ? 94 + tail : bar + tail, accuracy: 0.001)
            view.show(AnyView(Color.black), tail: tail, deep: false)
            XCTAssertEqual(mask.frame.height, bar + tail, accuracy: 0.001)
            view.shade = 0
            view.layoutSubtreeIfNeeded()
            let picture = try XCTUnwrap(CGContext(data: nil, width: 1, height: Int(height), bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            mask.removeAllAnimations()
            picture.translateBy(x: 0, y: mask.frame.minY)
            mask.render(in: picture)
            let rep = NSBitmapImageRep(cgImage: try XCTUnwrap(picture.makeImage()))
            let alpha = try (0..<Int(height)).map { try XCTUnwrap(rep.colorAt(x: 0, y: $0)).alphaComponent }
            XCTAssertGreaterThan(try XCTUnwrap(alpha.prefix(Int(bar) - 1).min()), 0.99, "tail \(tail)")
            XCTAssertLessThan(alpha.dropFirst(Int(bar + tail)).max() ?? 0, 0.01, "tail \(tail)")
            let steps = zip(alpha, alpha.dropFirst()).map { $0 - $1 }
            // The render rounds: a step of one or two in 255 either way.
            XCTAssertGreaterThan(try XCTUnwrap(steps.min()), -0.009, "tail \(tail)")
            if tail == MenuBarCoverMotion.blackTail {
                XCTAssertLessThan(try XCTUnwrap(steps.max()), 0.03)
            }
        }
    }

    func testTheMirroredRowsReachTheStripsFoot() {
        XCTAssertEqual(WallpaperStripMirror.rows(frameHeight: 1440, viewHeight: 1440, visible: 58), 59)
        // A frame drawn at fewer pixels than the screen: the same part of it, and one row more.
        XCTAssertEqual(WallpaperStripMirror.rows(frameHeight: 1000, viewHeight: 1440, visible: 58), 42)
        XCTAssertEqual(WallpaperStripMirror.rows(frameHeight: 40, viewHeight: 1440, visible: 1440), 40)
        XCTAssertEqual(WallpaperStripMirror.rows(frameHeight: 0, viewHeight: 1440, visible: 58), 0)
    }

    func testTheMirrorCopiesTheFramesTopRowsExactly() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        func texture(_ height: Int) throws -> MTLTexture {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 8, height: height, mipmapped: false)
            d.storageMode = .shared
            return try XCTUnwrap(device.makeTexture(descriptor: d))
        }
        let frame = try texture(10), strip = try texture(3)
        let pixels = (0..<320).map { UInt8($0 % 251) }
        frame.replace(region: MTLRegionMake2D(0, 0, 8, 10), mipmapLevel: 0, withBytes: pixels, bytesPerRow: 32)
        let command = try XCTUnwrap(device.makeCommandQueue()?.makeCommandBuffer())
        let blit = try XCTUnwrap(command.makeBlitCommandEncoder())
        WallpaperStripMirror.encode(frame, to: strip, rows: 3, on: blit)
        blit.endEncoding()
        command.commit()
        command.waitUntilCompleted()
        var copied = [UInt8](repeating: 0, count: 96)
        strip.getBytes(&copied, bytesPerRow: 32, from: MTLRegionMake2D(0, 0, 8, 3), mipmapLevel: 0)
        XCTAssertEqual(copied, Array(pixels[0..<96]))
    }

    /// The strip the wallpaper hands over is the wallpaper's own top, pixel
    /// for pixel: hosted as the app hosts it, in a window that is never shown.
    @MainActor
    func testTheStripIsTheWallpapersOwnTop() throws {
        try assertTheStripMatches {
            $0.backgroundMode = .colourOnly
            $0.albumGradientWallpaper = true
        }
    }

    /// A picture fills the display, not the strip, whatever its shape.
    @MainActor
    func testThePicturesStripIsItsOwnTop() throws {
        for (width, height) in [(300, 900), (1200, 300)] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
            defer { try? FileManager.default.removeItem(at: url) }
            let rep = try XCTUnwrap(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            // Red runs across the picture, green down it: any other crop or
            // scale shows.
            for y in 0..<height {
                for x in 0..<width {
                    rep.setColor(NSColor(deviceRed: CGFloat(x) / CGFloat(width), green: CGFloat(y) / CGFloat(height),
                                         blue: 0.5, alpha: 1), atX: x, y: y)
                }
            }
            try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
            for placement in VersoCustom.Settings.MotionPlacement.allCases {
                try assertTheStripMatches("\(width) x \(height), \(placement)") {
                    $0.backgroundMode = .custom
                    $0.customWallpaperPath = url.path
                    $0.customWallpaperPlacement = placement
                }
            }
        }
    }

    @MainActor
    private func assertTheStripMatches(_ what: String = "", _ look: (VersoCustom.Settings) -> Void) throws {
        let name = "LunalyrTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = Settings(defaults: defaults, notifications: NotificationCenter())
        look(settings)
        let display: CGDirectDisplayID = 4343
        let size = CGSize(width: 640, height: 400)
        let state = MenuBarCoverState.shared
        var strip: MenuBarStripFeed.Strip?
        state.receiver = { if $1 == display { strip = $0 } }
        state.feeding = [display: 58]
        defer { state.receiver = nil; state.feeding = [:] }
        func window(_ view: some View, _ size: CGSize) -> NSWindow {
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless,
                                  backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let hosting = NSHostingView(rootView: view)
            hosting.frame = CGRect(origin: .zero, size: size)
            window.contentView = hosting
            hosting.layoutSubtreeIfNeeded()
            return window
        }
        func picture(_ window: NSWindow) throws -> NSBitmapImageRep {
            let view = try XCTUnwrap(window.contentView)
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep
        }
        let activity = WindowRenderActivity(surfaces: RenderSurfaces())
        let wallpaper = window(NowPlayingView(displayID: display, renderActivity: activity, settings: settings)
            .environmentObject(NowPlayingMonitor.shared), size)
        // As the app lets a wallpaper go: closing the window alone leaves
        // the view drawing, and feeding the next one's strip.
        defer {
            activity.stop()
            wallpaper.contentView = nil
            wallpaper.close()
        }
        let end = Date().addingTimeInterval(1.5)
        while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        let handed = try XCTUnwrap(strip, "the wallpaper feeds the strip")
        XCTAssertTrue(handed.available)
        let cover = window(handed.content, CGSize(width: 640, height: 58))
        defer { cover.close() }
        // A picture is handed to the strip in a task.
        let settled = Date().addingTimeInterval(0.3)
        while Date() < settled { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        // As it is now: the wallpaper has moved on meanwhile.
        let hosting = try XCTUnwrap(cover.contentView as? NSHostingView<AnyView>)
        hosting.rootView = try XCTUnwrap(strip).content
        hosting.layoutSubtreeIfNeeded()
        let whole = try picture(wallpaper), top = try picture(cover)
        XCTAssertEqual(whole.pixelsWide, top.pixelsWide)
        let scale = whole.pixelsHigh / 400
        var brightest: CGFloat = 0
        for x in stride(from: 4, to: 636, by: 40) {
            for y in [1, 20, 40, 56] {
                let a = try XCTUnwrap(whole.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB))
                let b = try XCTUnwrap(top.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB))
                XCTAssertEqual(a.redComponent, b.redComponent, accuracy: 0.012, "\(what) \(x), \(y)")
                XCTAssertEqual(a.greenComponent, b.greenComponent, accuracy: 0.012, "\(what) \(x), \(y)")
                XCTAssertEqual(a.blueComponent, b.blueComponent, accuracy: 0.012, "\(what) \(x), \(y)")
                brightest = max(brightest, a.brightnessComponent)
            }
        }
        // A fitted wide picture leaves the top black: nothing to see there.
        if settings.backgroundMode != .custom || settings.customWallpaperPlacement != .fit {
            XCTAssertGreaterThan(brightest, 0.05, "something was drawn \(what)")
        }
    }

    /// Over Book the strip is the page's own top, not the album's colours
    /// (the owner: "better hide the menu bar"): drawn for the strip alone,
    /// and the same to the eye wherever the camera is.
    @MainActor
    func testAPagesStripIsItsOwnTop() throws {
        func line(_ text: String, _ start: Double) -> LyricsFetcher.Line {
            let words = text.split(separator: " ").enumerated().map { index, part in
                LyricsFetcher.Word(text: String(part), start: start + Double(index) * 0.4, end: start + Double(index) * 0.4 + 0.36)
            }
            return .init(start: start, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
        }
        let page = BookPage.compose([line("the kettle hums at a quarter to", 12), line("I kept your jacket by the door", 16), line("leave the window open wide", 34)],
                                    seed: 5, title: "Half Past Nine", artist: "The Harbour Lights")
        let stage = CGSize(width: 1280, height: 800), height: CGFloat = 65
        let tag = BookTag.Held(title: "Half Past Nine", artist: "The Harbour Lights", colour: SIMD3(0.2, 0.4, 0.5))
        // The introduction, a line, on the way to the next, in a break.
        for time in [4.0, 13, 15.3, 24] {
            func pixels(_ strip: CGFloat?) throws -> NSBitmapImageRep {
                let view = BookPageView(page: page, time: time, stageSize: stage, tag: tag, strip: strip)
                let renderer = ImageRenderer(content: view.frame(width: stage.width, height: height, alignment: .top).clipped())
                return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
            }
            let whole = try pixels(nil), top = try pixels(height)
            XCTAssertEqual(whole.pixelsHigh, top.pixelsHigh); XCTAssertEqual(whole.pixelsHigh, 65)
            var worst = 0.0, darkest = 1.0
            for y in stride(from: 0, to: 65, by: 2) { for x in stride(from: 0, to: 1280, by: 3) {
                let a = try XCTUnwrap(whole.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)), b = try XCTUnwrap(top.colorAt(x: x, y: y)?.usingColorSpace(.sRGB))
                worst = max(worst, abs(a.greenComponent - b.greenComponent)); darkest = min(darkest, a.greenComponent)
            } }
            XCTAssertLessThan(worst, 0.03, "at \(time)")
            if time > 5 { XCTAssertLessThan(darkest, 0.6, "with its type") }
        }
    }

    /// The whole way there: a wallpaper in Book hands its page to a window of
    /// its own, which has none of the wallpaper's environment, and that
    /// window shows what the wallpaper does.
    @MainActor
    func testTheWallpapersPageReachesTheStripsWindow() throws {
        let music = FakeMusicApp()
        music.queue = [FakeMusicApp.Song(id: "00000000000000D7", name: "Half Past Nine", artist: "The Harbour Lights", album: "Lanterns")]
        music.position = 13
        let harness = PlayerHarness(music: music)
        harness.start()
        let model = LyricsViewModel.shared, settings = Settings.shared, extras = LunalyrExtras.shared, state = MenuBarCoverState.shared
        let saved = (lines: model.lines, plain: model.plainLines, notFound: model.notFound, loading: model.isLoading,
                     composition: settings.lyricComposition, hidden: extras.lyricsHidden)
        let display: CGDirectDisplayID = 4344, size = CGSize(width: 1280, height: 800), height: CGFloat = 58
        var page: AnyView?, handed = 0
        state.receiver = { _, _ in }
        state.pageReceiver = { if $1 == display { page = $0; handed += 1 } }
        state.feeding = [display: height + MenuBarCoverMotion.longestTail]
        let activity = WindowRenderActivity(surfaces: RenderSurfaces())
        let wallpaper = NSWindow(contentRect: CGRect(origin: CGPoint(x: -6000, y: -6000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        let tall = height + MenuBarCoverMotion.longestTail
        let cover = NSWindow(contentRect: CGRect(x: -6000, y: -5000, width: size.width, height: tall), styleMask: .borderless, backing: .buffered, defer: false)
        defer {
            activity.stop()
            for window in [wallpaper, cover] { window.contentView = nil; window.close() }
            state.receiver = nil; state.pageReceiver = nil; state.feeding = [:]
            model.lines = saved.lines; model.plainLines = saved.plain; model.notFound = saved.notFound; model.isLoading = saved.loading
            settings.lyricComposition = saved.composition; extras.lyricsHidden = saved.hidden
        }
        func line(_ text: String, _ start: Double) -> LyricsFetcher.Line {
            let words = text.split(separator: " ").enumerated().map { index, part in
                LyricsFetcher.Word(text: String(part), start: start + Double(index) * 0.4, end: start + Double(index) * 0.4 + 0.36)
            }
            return .init(start: start, end: words.last!.end, text: text, words: words, isInstrumental: false, wordTimed: true)
        }
        model.plainLines = []; model.notFound = false; model.isLoading = false; extras.lyricsHidden = false
        model.lines = [line("the kettle hums at a quarter to", 12), line("I kept your jacket by the door", 16), line("leave the window open wide", 34)]
        settings.lyricComposition = .book
        wallpaper.isReleasedWhenClosed = false; cover.isReleasedWhenClosed = false
        let whole = NSHostingView(rootView: NowPlayingView(displayID: display, renderActivity: activity, settings: settings).environmentObject(harness.monitor))
        whole.frame = CGRect(origin: .zero, size: size); wallpaper.contentView = whole
        func settle(_ seconds: Double) { let end = Date().addingTimeInterval(seconds); while Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
        func picture(_ view: NSView) throws -> NSBitmapImageRep {
            let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            return rep
        }
        settle(2)
        XCTAssertGreaterThan(handed, 0, "the wallpaper hands its page over")
        // The controller's own view, as the page reaches it.
        let strip = MenuBarCoverView(frame: CGRect(x: 0, y: 0, width: size.width, height: tall))
        cover.contentView = strip
        strip.showPage(try XCTUnwrap(page, "a page is up"))
        strip.layoutSubtreeIfNeeded()
        settle(0.4)
        strip.showPage(page)
        let host = try XCTUnwrap(strip.subviews.last)
        let a = try picture(whole), b = try picture(host), scale = a.pixelsWide / Int(size.width)
        if let dir = ProcessInfo.processInfo.environment["LUNALYR_PLAYER_PREVIEW_DIR"] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for (name, rep) in [("wallpaper", a), ("strip", b)] { try rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: dir + "/bar-\(name).png")) }
        }
        var off = 0, seen = 0, darkest = 1.0
        for y in stride(from: 1, to: Int(height), by: 3) { for x in stride(from: 2, to: Int(size.width), by: 5) {
            let one = try XCTUnwrap(a.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB)), two = try XCTUnwrap(b.colorAt(x: x * scale, y: y * scale)?.usingColorSpace(.sRGB))
            seen += 1; darkest = min(darkest, two.greenComponent)
            if abs(one.greenComponent - two.greenComponent) > 0.06 { off += 1 }
        } }
        XCTAssertLessThan(Double(off) / Double(seen), 0.03, "\(off) of \(seen) points differ")
        XCTAssertLessThan(darkest, 0.6, "with its type")
        // Another layout: the page goes, and the strip with it.
        settings.lyricComposition = .scattered
        settle(1.5)
        XCTAssertNil(page)
    }

    /// A page taller than the strip still has its top there.
    @MainActor
    func testAPageTallerThanTheStripKeepsItsTop() throws {
        let page = VStack(spacing: 0) { Color.red.frame(height: 100); Color.blue.frame(height: 700) }.frame(width: 300)
        let strip = MenuBarCoverView(frame: CGRect(x: 0, y: 0, width: 300, height: 168))
        strip.showPage(AnyView(MenuBarPage(displayID: 4345, page: AnyView(page))))
        strip.layoutSubtreeIfNeeded()
        let host = try XCTUnwrap(strip.subviews.last), rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let scale = rep.pixelsHigh / 168
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: 150 * scale, y: 90 * scale)?.usingColorSpace(.sRGB)).redComponent, 0.8)
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: 150 * scale, y: 110 * scale)?.usingColorSpace(.sRGB)).blueComponent, 0.8)
    }

    // MARK: The window and the switch

    @MainActor
    func testTheStripSitsAboveTheMenuBarAndBelowMenus() {
        XCTAssertGreaterThan(MenuBarCoverController.level.rawValue, levels.menuBar)
        XCTAssertGreaterThan(MenuBarCoverController.level.rawValue, Int(CGWindowLevelForKey(.statusWindow)))
        XCTAssertLessThan(MenuBarCoverController.level.rawValue, levels.menu)
    }

    @MainActor
    func testTheSwitchIsOnByDefaultAndTheAppsOwn() throws {
        let name = "LunalyrTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let options = DesktopOptions(defaults: defaults)
        XCTAssertTrue(options.hidesMenuBar)
        options.hidesMenuBar = false
        XCTAssertFalse(DesktopOptions(defaults: defaults).hidesMenuBar)
        XCTAssertFalse(DesktopOptions.lookKeys.contains(DesktopOptions.Keys.hidesMenuBar), "no monitor keeps it for itself")
        let otherName = name + ".other"
        let other = DesktopOptions(defaults: try XCTUnwrap(UserDefaults(suiteName: otherName)))
        defer { UserDefaults().removePersistentDomain(forName: otherName) }
        other.follow(appOptionsOf: options)
        XCTAssertFalse(other.hidesMenuBar)
    }
}
