import CoreGraphics
import Foundation

// MARK: - Hiding the menu bar on a bare desktop: the rules
//
// The owner (3 Dec): "is there a way we can always hide menu bar unless
// hovered for that screen?", "on any screen that has no apps showing over
// the desktop". macOS has no setting per display, so Lunalyr fades the bar
// there itself, or lays a strip of the wallpaper over it where it can't
// (`MenuBarCoverController`). What is
// decided here needs no window and no screen, so the tests can ask it
// anything: which displays are bare, how tall their menu bars are, whether a
// menu is open, when the strip comes and goes, and how it moves.

enum MenuBarCover {
    /// Windows smaller than this, or with less than this of them on a
    /// display, are helpers rather than something showing on it.
    static let smallestWindow: CGFloat = 40
    /// Windows fainter than this can't be seen.
    static let faintest = 0.1
    /// A menu or a status item's panel starts no further than this below
    /// the menu bar.
    static let menuGap: CGFloat = 16
    /// How far below the menu bar the pointer may stray without the menu
    /// bar going away again.
    static let keepZone: CGFloat = 8

    /// What one look at the window list says about a display.
    struct Reading: Equatable, Sendable {
        /// No app window shows on it, and Lunalyr's wallpaper does.
        var bare = false
        /// 0 when it has no menu bar to cover.
        var barHeight: CGFloat = 0
        /// How far down macOS shades the wallpaper behind the menu bar
        /// (`shade`); 0 where it doesn't, or the strip must not go so far.
        var shade: CGFloat = 0
        /// The desktop's icons are put away and no widget or anything else
        /// lies on it, so the wallpaper may go over them (`lifts`).
        var clear = false
        /// Open menus hanging from its menu bar.
        var menus: Set<CGWindowID> = []
        /// Other things there: a status item's panel, Control Center, but
        /// also a notification or another app's permanent overlay.
        var panels: Set<CGWindowID> = []
    }

    /// Window levels, as CoreGraphics numbers them.
    struct Levels: Equatable, Sendable {
        var icons = Int(CGWindowLevelForKey(.desktopIconWindow))
        var normal = Int(CGWindowLevelForKey(.normalWindow))
        var dock = Int(CGWindowLevelForKey(.dockWindow))
        var menuBar = Int(CGWindowLevelForKey(.mainMenuWindow))
        var menu = Int(CGWindowLevelForKey(.popUpMenuWindow))
        var screenSaver = Int(CGWindowLevelForKey(.screenSaverWindow))
    }

    /// Every display's reading. `ownWindows` are Lunalyr's desktop surfaces
    /// and floating lyrics (`floating`: those alone); its Settings window is a
    /// window like any other.
    /// Nothing is bare in an empty or failed list.
    static func readings(_ displays: [DesktopDisplayRecord], windows: [DesktopWindowRecord],
                         ownWindows: Set<CGWindowID>, stageManager: Bool = false,
                         floating: Set<CGWindowID> = [], coversShade: Bool = true, levels: Levels = Levels()) -> [CGDirectDisplayID: Reading] {
        let others = windows.filter { !ownWindows.contains($0.number) && $0.alpha >= faintest }
        // Stage Manager lists the windows in its strip somewhere other than
        // where they show, so there no display is bare until no display has one.
        let anyApp = displays.contains { showsApp($0, windows: others, levels: levels) }
        let aside = pushedAside(others, displays: displays, levels: levels)
        var result: [CGDirectDisplayID: Reading] = [:]
        for display in displays {
            var reading = Reading()
            // Not listed, and the wallpaper isn't on screen: a full-screen
            // Space, or it hasn't come up yet.
            let wallpaperShows = display.wallpaperWindow.map { id in windows.contains { $0.number == id } } ?? false
            let app = stageManager ? anyApp : showsApp(display, windows: others, levels: levels)
            reading.bare = wallpaperShows && !app
            reading.barHeight = barHeight(display, windows: others, levels: levels)
            if coversShade, reading.barHeight > 0 {
                reading.shade = shade(display, windows: windows.filter { !ownWindows.contains($0.number) || floating.contains($0.number) },
                                      barHeight: reading.barHeight, levels: levels)
            }
            reading.clear = coversShade && !aside && clear(display, windows: others, levels: levels)
            for window in others where hangs(window, from: display, barHeight: reading.barHeight, levels: levels) {
                if window.layer >= levels.menu { reading.menus.insert(window.number) } else { reading.panels.insert(window.number) }
            }
            result[display.displayID] = reading
        }
        return result
    }

    /// Whether an app's window shows on `display`: an ordinary window, or a
    /// floating one (a palette, a video in a corner) unless it spans the
    /// display, as the see-through overlays some utilities keep up do. The
    /// desktop, its icons, the Dock and the menu bar sit at other levels.
    static func showsApp(_ display: DesktopDisplayRecord, windows: [DesktopWindowRecord], levels: Levels) -> Bool {
        windows.contains { window in
            guard window.layer >= levels.normal, window.layer < levels.dock else { return false }
            let shown = window.bounds.intersection(display.frame)
            guard !shown.isNull, shown.width >= smallestWindow, shown.height >= smallestWindow else { return false }
            return window.layer == levels.normal
                || shown.width < display.frame.width * 0.95 || shown.height < display.frame.height * 0.8
        }
    }

    /// The menu bar's height on `display`: what AppKit's visible frame
    /// leaves out at the top, or a point more where the bar itself is listed
    /// taller (a notched display's). A second display's visible frame can
    /// include its menu bar: then the bar's own window says. 0 with no menu
    /// bar (macOS hides it by itself, or it is on another display).
    static func barHeight(_ display: DesktopDisplayRecord, windows: [DesktopWindowRecord], levels: Levels) -> CGFloat {
        let left = max(0, display.visibleFrame.minY - display.frame.minY)
        // The shortest: some utilities draw taller strips at the same level.
        let listed = windows.filter { window in
            window.layer == levels.menuBar && abs(window.bounds.minY - display.frame.minY) <= 1
                && window.bounds.intersection(display.frame).width >= display.frame.width * 0.9
                && window.bounds.height >= 16 && window.bounds.height <= DesktopCoverage.menuBarMaximumHeight
        }.map(\.bounds.height).min() ?? 0
        if left <= 0 { return listed }
        return abs(listed - left) <= 4 ? max(listed, left) : left
    }

    /// How far down `display` macOS 27 shades the wallpaper for its menu bar
    /// to be read on: a window of its own just over the desktop icons, some
    /// three or four times as deep as the bar. A strip only as deep as the
    /// bar left the foot of that shade showing, a dark line under a brighter
    /// band (the owner, 23 Dec 2026). 0 where a widget or the floating
    /// lyrics are up there, which the strip would lie over.
    static func shade(_ display: DesktopDisplayRecord, windows: [DesktopWindowRecord], barHeight: CGFloat, levels: Levels) -> CGFloat {
        let deep = windows.filter { window in
            window.layer > levels.icons && window.layer < levels.normal && abs(window.bounds.minY - display.frame.minY) <= 1
                && abs(window.bounds.minX - display.frame.minX) <= 1 && abs(window.bounds.width - display.frame.width) <= 2
                && window.bounds.height > barHeight && window.bounds.height <= deepestShade
        }.map(\.bounds.height).max() ?? 0
        let top = CGRect(x: display.frame.minX, y: display.frame.minY, width: display.frame.width, height: deep)
        let taken = windows.contains { window in
            guard window.layer >= levels.icons, window.layer < levels.dock, window.alpha >= faintest,
                  window.bounds.width < display.frame.width * 0.9 else { return false }
            let there = window.bounds.intersection(top)
            return !there.isNull && there.width >= smallestWindow && there.height > 0 && window.bounds.height >= smallestWindow
        }
        return taken ? 0 : deep
    }
    static let deepestShade: CGFloat = 200

    /// Whether nothing lies on `display`'s desktop but the Finder's own
    /// empty one: no widget, and no window over the icons that could hold
    /// some. macOS's shade and the screen's rounded corners may.
    static func clear(_ display: DesktopDisplayRecord, windows: [DesktopWindowRecord], levels: Levels) -> Bool {
        !windows.contains { window in
            guard window.layer >= levels.icons, window.layer < levels.normal else { return false }
            let shown = window.bounds.intersection(display.frame)
            guard !shown.isNull, shown.width >= smallestWindow, shown.height >= smallestWindow else { return false }
            guard shown.width >= display.frame.width * 0.9 else { return true }
            return window.layer > levels.icons && shown.height > deepestShade
        }
    }

    /// Whether app windows stand at the edges with no more than a sliver
    /// showing, as Show Desktop puts them, so that the icons may be out.
    static func pushedAside(_ windows: [DesktopWindowRecord], displays: [DesktopDisplayRecord], levels: Levels) -> Bool {
        windows.contains { window in
            guard window.layer == levels.normal, window.bounds.width >= 100, window.bounds.height >= 100,
                  displays.contains(where: { $0.frame.insetBy(dx: -smallestWindow, dy: -smallestWindow).intersects(window.bounds) }) else { return false }
            return !displays.contains { display in
                let shown = window.bounds.intersection(display.frame)
                return !shown.isNull && shown.width >= smallestWindow && shown.height >= smallestWindow
            }
        }
    }

    /// Whether a display's wallpaper goes over macOS's shade while its menu
    /// bar is away. It covers the desktop's icons there too, and a click on
    /// the desktop brings icons that are put away back until another app
    /// comes forward: that click also brings the Finder forward, so not then,
    /// unless the Finder draws none at all (`iconsOff`).
    static func lifts(_ reading: Reading, finderInFront: Bool, iconsOff: Bool) -> Bool {
        reading.clear && (iconsOff || !finderInFront)
    }

    /// Whether `window` hangs from the menu bar, as a menu or a status
    /// item's panel does. The menu bar and other full-width strips don't,
    /// nor does what merely sits in the bar.
    static func hangs(_ window: DesktopWindowRecord, from display: DesktopDisplayRecord, barHeight: CGFloat,
                      levels: Levels) -> Bool {
        guard barHeight > 0, window.layer >= levels.dock, window.layer < levels.screenSaver else { return false }
        let frame = display.frame
        let bounds = window.bounds
        guard bounds.midX >= frame.minX, bounds.midX <= frame.maxX, bounds.width < frame.width * 0.9 else { return false }
        let top = bounds.minY - frame.minY
        return top >= -2 && top <= barHeight + menuGap && bounds.maxY - frame.minY >= barHeight + smallestWindow
    }

    /// Whether the pointer is in a display's menu bar, in AppKit's
    /// coordinates (the very top edge reads as `maxY`). `shown`: the menu
    /// bar is already uncovered, and kept while the pointer stays near it.
    static func pointerInBar(_ point: CGPoint, frame: CGRect, barHeight: CGFloat, shown: Bool) -> Bool {
        guard barHeight > 0, point.x >= frame.minX, point.x <= frame.maxX, point.y <= frame.maxY + 1 else { return false }
        return point.y >= frame.maxY - barHeight - (shown ? keepZone : 0)
    }

    /// The strip's frame: the menu bar, and `tail` below it, where it fades
    /// into the wallpaper. AppKit's coordinates.
    static func frame(on screen: CGRect, barHeight: CGFloat, tail: CGFloat) -> CGRect {
        let height = min(screen.height, barHeight + tail)
        return CGRect(x: screen.minX, y: screen.maxY - height, width: screen.width, height: height)
    }
}

/// One display's strip over time: when it covers the menu bar and when it
/// makes way. Times are any steady clock's seconds.
struct MenuBarCoverSession: Equatable {
    /// How long a desktop must stay bare before its menu bar is covered, so
    /// windows closing, moving or passing by don't make it flicker.
    static let hold: TimeInterval = 0.8
    /// How long after the pointer (or a menu) leaves the bar it is covered again.
    static let linger: TimeInterval = 0.5

    private(set) var covered = false
    private var bareSince: TimeInterval?
    private var lastHeld: TimeInterval?
    /// What already hung from the menu bar while it was covered: an overlay
    /// that is always there must not keep the menu bar up.
    private var known: Set<CGWindowID> = []

    /// The desktop is bare, whether or not the strip is up.
    var isBare: Bool { bareSince != nil }

    /// Takes the latest facts and says whether the strip covers the menu
    /// bar. `eligible`: the desktop is bare and this display may be covered.
    /// Anything that ends that uncovers at once; only covering waits.
    @discardableResult
    mutating func step(now: TimeInterval, eligible: Bool, pointerInBar: Bool,
                       menus: Set<CGWindowID> = [], panels: Set<CGWindowID> = []) -> Bool {
        guard eligible else {
            self = MenuBarCoverSession()
            return false
        }
        if bareSince == nil {
            bareSince = now
            known = panels
        }
        let up = menus.union(panels)
        known.formIntersection(up)
        // A menu opened from the keyboard brings the menu bar back. A
        // notification doesn't, but a panel opened while the bar shows
        // keeps it up.
        let opened = (covered ? menus : up).subtracting(known)
        if pointerInBar || !opened.isEmpty { lastHeld = now }
        let steady = now - (bareSince ?? now) >= Self.hold
        let quiet = lastHeld.map { now - $0 >= Self.linger } ?? true
        covered = steady && quiet
        if covered { known.formUnion(up) }
        return covered
    }
}

/// How the strip comes and goes. Its picture never moves, so it stays lined
/// up with the wallpaper: its soft lower edge rises past the top of the
/// screen, fading, as the menu bar appears, and comes back down the same
/// way. Under Reduce Motion it only fades.
enum MenuBarCoverMotion {
    /// The length of the fade into the wallpaper below the menu bar.
    static let tail: CGFloat = 28
    /// The same where the strip is black, over a video or a web page.
    static let blackTail: CGFloat = 110
    /// What the strip's window has room for.
    static let longestTail = max(tail, blackTail)
    static let reveal: TimeInterval = 0.22
    static let cover: TimeInterval = 0.42
    static let reduced: TimeInterval = 0.18

    static func duration(covering: Bool, reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? reduced : covering ? cover : reveal
    }

    struct Appearance: Equatable {
        /// How far the lower edge has risen.
        var lift: CGFloat
        var opacity: Double
    }

    /// `revealed`: 0 covering, 1 with the menu bar in full view.
    static func appearance(revealed: Double, height: CGFloat, reduceMotion: Bool) -> Appearance {
        let r = min(1, max(0, revealed.isFinite ? revealed : 1))
        return Appearance(lift: reduceMotion ? 0 : height * CGFloat(r), opacity: 1 - r)
    }

    /// The strip's own opacity down its height (0 at its top, 1 at its
    /// foot): solid over the menu bar, then easing out, with a long faint
    /// foot so black doesn't end in a band. `tail` 0 ends it sharply.
    static func edgeStops(barHeight: CGFloat, tail: CGFloat) -> [(location: Double, opacity: Double)] {
        let height = barHeight + tail
        guard tail > 0, height > 0 else { return [(0, 1), (1, 1)] }
        let start = Double(barHeight / height)
        var stops: [(location: Double, opacity: Double)] = [(0, 1)]
        for step in 0...16 {
            let t = Double(step) / 16
            let eased: Double = t * t * (3 - 2 * t)
            let left: Double = 1 - eased
            stops.append((start + (1 - start) * t, left * left.squareRoot()))
        }
        return stops
    }
}
