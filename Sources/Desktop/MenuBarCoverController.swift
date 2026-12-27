import AppKit
import Combine
import SwiftUI

/// What the wallpapers need to know of the strips over their menu bars.
@MainActor
final class MenuBarCoverState: ObservableObject {
    static let shared = MenuBarCoverState()
    /// Displays whose wallpaper hands its top strip over (`MenuBarStripFeed`),
    /// and how tall a strip.
    @Published var feeding: [CGDirectDisplayID: CGFloat] = [:]
    /// Displays whose menu bar is covered now.
    @Published var covered: Set<CGDirectDisplayID> = []
    /// Displays whose strip is black. The shade under the menu bar stays on
    /// beneath it: coming back as the black goes, it would let a bright
    /// picture flash.
    @Published var black: Set<CGDirectDisplayID> = []
    /// No shade where the wallpaper's own top covers the menu bar.
    func dropsShade(on display: CGDirectDisplayID) -> Bool { covered.contains(display) && !black.contains(display) }
    /// Takes the strips the wallpapers hand over: the controller, or a test.
    var receiver: (@MainActor (MenuBarStripFeed.Strip, CGDirectDisplayID) -> Void)?
    /// Takes the page's own top, over that (`MenuBarPageFeed`).
    var pageReceiver: (@MainActor (AnyView?, CGDirectDisplayID) -> Void)?
}

/// Hides the menu bar on every display with no app window over the desktop
/// (`MenuBarCover` has the rules). macOS's own bar is faded there
/// (`MenuBarFader`), which costs nothing to draw. Only on a macOS without
/// that call is a strip of the display's wallpaper laid over it instead
/// (`MenuBarStripFeed` has the picture).
///
/// The strip's window sits just above the menu bar and its status items and
/// below every open menu, and never takes a click, so the real menu bar is
/// there the moment the pointer is. It belongs to every Space but
/// full-screen ones, and leaves during Mission Control (`.transient`).
///
/// While the switch is off nothing here runs. While it is on, the window
/// list (which needs no permission) is read off the main thread: after the
/// events that change it, and every couple of seconds for those nothing
/// announces, oftener while a strip is up. Pointer moves are watched only
/// while one is.
@MainActor
final class MenuBarCoverController {
    static let shared = MenuBarCoverController()
    static let windowTitle = "Lunalyr menu bar cover"
    /// Above the menu bar (24) and status items (25), below menus (101).
    static let level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    /// How often the window list is read with nothing bare, with a strip up,
    /// and while a strip is about to come, go or come back.
    nonisolated static let idleInterval: TimeInterval = 2
    nonisolated static let coveredInterval: TimeInterval = 0.75
    nonisolated static let waitingInterval: TimeInterval = 0.15

    private final class Surface {
        let window: NSPanel
        let view: MenuBarCoverView
        /// Fading away for good.
        var retiring = false

        init(window: NSPanel, view: MenuBarCoverView) {
            self.window = window
            self.view = view
        }
    }

    private let state: MenuBarCoverState
    /// Fades macOS's own menu bars; nil where only the strip can hide them.
    private let fader = MenuBarStrength.system.map(MenuBarFader.init)
    private var surfaces: [CGDirectDisplayID: Surface] = [:]
    private var sessions: [CGDirectDisplayID: MenuBarCoverSession] = [:]
    private var readings: [CGDirectDisplayID: MenuBarCover.Reading] = [:]
    /// Displays whose wallpaper last handed over a whole strip.
    private var available: Set<CGDirectDisplayID> = []
    /// Displays whose last strip was black, or turning to or from it.
    private var black: Set<CGDirectDisplayID> = []
    private var cancellables: Set<AnyCancellable> = []
    private var runningCancellables: Set<AnyCancellable> = []
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var pointerMonitors: [Any] = []
    private var releaseMonitor: Any?
    private var timer: Timer?
    private var started = false
    private var running = false
    private var generation = 0
    private let queue = DispatchQueue(label: "local.verso.custom.menu-bar-cover", qos: .utility)

    init(state: MenuBarCoverState? = nil) { self.state = state ?? .shared }

    func start() {
        guard !started else { return }
        started = true
        state.receiver = { MenuBarCoverController.shared.feed($0, for: $1) }
        state.pageReceiver = { MenuBarCoverController.shared.surfaces[$1]?.view.showPage($0) }
        fader?.returned = { MenuBarCoverController.shared.liftWallpapers() }
        DesktopOptions.shared.$hidesMenuBar.removeDuplicates()
            .combineLatest(DesktopCoverageMonitor.shared.$systemHidden.removeDuplicates())
            .sink { on, asleep in
                // Published before the values change; decide once they have.
                Task { @MainActor in MenuBarCoverController.shared.setRunning(on && !asleep) }
            }
            .store(in: &cancellables)
    }

    /// On, and with screens to be seen on: not locked, asleep or under the
    /// screen saver.
    private func setRunning(_ on: Bool) {
        guard on != running else { return }
        running = on
        guard on else { stop(); return }
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification] {
            observe(workspace, name)
        }
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        // A click can open, close or drag a window anywhere. Mouse events
        // need no Accessibility access; only the fact of the release is used.
        releaseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { _ in
            Task { @MainActor in MenuBarCoverController.shared.refreshSoon() }
        }
        // A display raised for Karaoke or the chat screen covers its own menu bar.
        KaraokeScreen.shared.$raised.removeDuplicates().map { _ in () }
            .merge(with: ChatFullScreen.shared.$raised.removeDuplicates().map { _ in () })
            .sink { Task { @MainActor in MenuBarCoverController.shared.step() } }
            .store(in: &runningCancellables)
        refresh()
    }

    private func stop() {
        generation += 1
        timer?.invalidate(); timer = nil
        observers.forEach { $0.0.removeObserver($0.1) }
        observers.removeAll()
        runningCancellables.removeAll()
        if let releaseMonitor { NSEvent.removeMonitor(releaseMonitor) }
        releaseMonitor = nil
        readings.removeAll()
        step()
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        observers.append((center, center.addObserver(forName: name, object: nil, queue: .main) { _ in
            Task { @MainActor in MenuBarCoverController.shared.refreshSoon() }
        }))
    }

    // MARK: Looking

    /// Now, and again shortly: a new window is listed a moment after its
    /// app comes forward.
    private func refreshSoon() {
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            MainActor.assumeIsolated { MenuBarCoverController.shared.refresh() }
        }
    }

    private func refresh() {
        guard running else { return }
        let screens = NSScreen.screens
        let displays = DesktopCoverage.displayRecords(
            screens.compactMap { screen in
                screen.versoDisplayID.map { (id: $0, frame: screen.frame, visibleFrame: screen.visibleFrame) }
            },
            primaryHeight: screens.first?.frame.height ?? 0,
            wallpapers: DesktopWallpaperController.shared.wallpaperWindows)
        let own = DesktopWallpaperController.shared.windowIDs.union(ControlPanelController.shared.windowIDs)
            .union(FloatingLyricsController.shared.windowIDs).union(ChatChromeController.shared.windowIDs)
            .union(surfaces.values.compactMap(\.window.windowServerID))
        let floating = FloatingLyricsController.shared.windowIDs
        generation += 1
        let token = generation
        queue.async {
            let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
            let readings = MenuBarCover.readings(displays, windows: DesktopCoverage.records(from: list), ownWindows: own,
                                                 stageManager: DesktopCoverage.stageManagerEnabled,
                                                 floating: floating,
                                                 // (The strip lies over the desktop's icons too.)
                                                 coversShade: DesktopCoverage.desktopIconsHidden)
            Task { @MainActor in
                let controller = MenuBarCoverController.shared
                guard controller.running, controller.generation == token else { return }
                controller.readings = readings
                controller.step()
            }
        }
    }

    /// Asks every display's session, and shows or takes away its strip.
    private func step() {
        let now = ProcessInfo.processInfo.systemUptime
        let pointer = NSEvent.mouseLocation
        let raised = RaisedScreens.displays
        var next: [CGDirectDisplayID: MenuBarCoverSession] = [:]
        var feeding: [CGDirectDisplayID: CGFloat] = [:], covered: Set<CGDirectDisplayID> = []
        for screen in NSScreen.screens {
            guard let id = screen.versoDisplayID else { continue }
            let reading = readings[id] ?? MenuBarCover.Reading()
            let bare = running && reading.bare && reading.barHeight > 0 && !raised.contains(id)
            var session = sessions[id] ?? MenuBarCoverSession()
            // The wallpaper hands its strip over before it is needed, and
            // says whether it can.
            if bare, fader == nil {
                feeding[id] = max(reading.barHeight, reading.shade) + MenuBarCoverMotion.longestTail
                prepare(id, on: screen, barHeight: reading.barHeight, shade: reading.shade)
            }
            session.step(now: now, eligible: bare && (fader != nil || available.contains(id)),
                         pointerInBar: MenuBarCover.pointerInBar(pointer, frame: screen.frame, barHeight: reading.barHeight,
                                                                 shown: !session.covered),
                         menus: reading.menus, panels: reading.panels)
            if session.covered { covered.insert(id) }
            next[id] = session
        }
        sessions = next
        if state.feeding != feeding { state.feeding = feeding }
        if state.black != black { state.black = black }
        if state.covered != covered { state.covered = covered }
        for (id, surface) in surfaces {
            surface.view.setCovering(covered.contains(id), reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            if feeding[id] == nil { retire(id) }
        }
        fader?.hide(covered, reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        liftWallpapers()
        watchPointer(!covered.isEmpty)
        schedule()
    }

    /// macOS shades a bright wallpaper behind its menu bar, and goes on when
    /// the bar is away. The wallpaper goes over that shade from the moment
    /// the bar starts to leave until it is all the way back, on displays
    /// where nothing of the user's lies on the desktop.
    private func liftWallpapers() {
        guard let fader else { return }
        let finder = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder"
        let lifted = fader.displays.filter { MenuBarCover.lifts(readings[$0] ?? MenuBarCover.Reading(), finderInFront: finder, iconsOff: DesktopCoverage.desktopIconsOff) }
        DesktopWallpaperController.shared.lift(Set(lifted))
    }

    private func schedule() {
        let waiting = sessions.contains { $0.value.isBare && !$0.value.covered }
        let wanted = Self.interval(running: running, covered: !state.covered.isEmpty, waiting: waiting)
        guard let wanted else { timer?.invalidate(); timer = nil; return }
        if let timer, timer.isValid, timer.timeInterval == wanted { return }
        timer?.invalidate()
        let made = Timer(timeInterval: wanted, repeats: true) { _ in
            Task { @MainActor in MenuBarCoverController.shared.refresh() }
        }
        made.tolerance = wanted / 4
        RunLoop.main.add(made, forMode: .common)
        timer = made
    }

    /// How often the window list is read: nil while there is nothing to do.
    nonisolated static func interval(running: Bool, covered: Bool, waiting: Bool) -> TimeInterval? {
        guard running else { return nil }
        return waiting ? waitingInterval : covered ? coveredInterval : idleInterval
    }

    /// Pointer moves, only while a strip is up. They carry no more than
    /// where the pointer is, and only its coming to the top edge matters.
    private func watchPointer(_ on: Bool) {
        guard on == pointerMonitors.isEmpty else { return }
        guard on else {
            pointerMonitors.forEach { NSEvent.removeMonitor($0) }
            pointerMonitors.removeAll()
            return
        }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in
            MainActor.assumeIsolated { MenuBarCoverController.shared.pointerMoved() }
        }) { pointerMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated { MenuBarCoverController.shared.pointerMoved() }
            return event
        }) { pointerMonitors.append(local) }
    }

    /// Only a pointer entering a covered menu bar can change anything; the
    /// timer sees it leave.
    private func pointerMoved() {
        guard !state.covered.isEmpty else { return }
        let pointer = NSEvent.mouseLocation
        let entered = NSScreen.screens.contains { screen in
            guard let id = screen.versoDisplayID, state.covered.contains(id) else { return false }
            return MenuBarCover.pointerInBar(pointer, frame: screen.frame, barHeight: readings[id]?.barHeight ?? 0, shown: false)
        }
        if entered { step() }
    }

    // MARK: The strips

    /// The wallpaper's strip, as it draws it.
    private func feed(_ strip: MenuBarStripFeed.Strip, for id: CGDirectDisplayID) {
        guard let surface = surfaces[id] else { return }
        surface.view.show(strip.content, tail: strip.tail, deep: strip.deep)
        let isBlack = strip.tail == MenuBarCoverMotion.blackTail
        guard strip.available != available.contains(id) || isBlack != black.contains(id) else { return }
        if strip.available { available.insert(id) } else { available.remove(id) }
        if isBlack { black.insert(id) } else { black.remove(id) }
        // Not from inside SwiftUI's update.
        DispatchQueue.main.async { MainActor.assumeIsolated { MenuBarCoverController.shared.step() } }
    }

    private func prepare(_ id: CGDirectDisplayID, on screen: NSScreen, barHeight: CGFloat, shade: CGFloat) {
        let frame = MenuBarCover.frame(on: screen.frame, barHeight: max(barHeight, shade), tail: MenuBarCoverMotion.longestTail)
        if let surface = surfaces[id] {
            surface.retiring = false
            surface.view.barHeight = barHeight
            surface.view.shade = shade
            if surface.window.frame != frame { surface.window.setFrame(frame, display: true) }
            return
        }
        let window = NSPanel(contentRect: NSRect(origin: .zero, size: frame.size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false, screen: screen)
        window.setFrame(frame, display: false)
        window.level = Self.level
        window.ignoresMouseEvents = true
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.canHide = false
        window.isMovable = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        // Every Space but full-screen ones, and out of Mission Control's way.
        window.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenNone]
        window.title = Self.windowTitle
        window.isExcludedFromWindowsMenu = true
        window.setAccessibilityElement(false)
        let view = MenuBarCoverView(frame: NSRect(origin: .zero, size: frame.size))
        view.barHeight = barHeight
        view.shade = shade
        view.autoresizingMask = [.width, .height]
        window.contentView = view
        window.orderFrontRegardless()
        surfaces[id] = Surface(window: window, view: view)
    }

    /// Takes a strip away once it has faded, unless it is wanted again by then.
    private func retire(_ id: CGDirectDisplayID) {
        guard let surface = surfaces[id], !surface.retiring else { return }
        surface.retiring = true
        DispatchQueue.main.asyncAfter(deadline: .now() + MenuBarCoverMotion.cover) { [weak self, weak surface] in
            MainActor.assumeIsolated {
                guard let self, let surface, surface.retiring, self.surfaces[id] === surface else { return }
                self.surfaces[id] = nil
                self.available.remove(id)
                self.black.remove(id)
                surface.window.orderOut(nil)
                surface.window.contentView = nil
                surface.window.close()
            }
        }
    }
}

/// The strip itself: the wallpaper's picture, held still, behind a mask with
/// a soft lower edge that rises and falls (`MenuBarCoverMotion`). The mask
/// carries the fade too: the view's own layer is AppKit's to change.
final class MenuBarCoverView: NSView {
    private let hosting = NSHostingView(rootView: AnyView(EmptyView()))
    /// The Book page's top, over the wallpaper's.
    private let page = NSHostingView(rootView: AnyView(EmptyView()))
    private let edge = CAGradientLayer()
    private var covering = false
    private var tail = MenuBarCoverMotion.tail
    var barHeight: CGFloat = 0 { didSet { if barHeight != oldValue { needsLayout = true; shapeEdge() } } }
    /// How far down macOS's own shade reaches (`MenuBarCover.shade`).
    var shade: CGFloat = 0 { didSet { if shade != oldValue { needsLayout = true; shapeEdge() } } }
    /// The wallpaper has nothing else up there (`MenuBarStripFeed.Strip.deep`).
    private var deep = false
    /// How far down it is solid: past the menu bar and over all of that
    /// shade, which left a pale band under the menu bar on a dark wallpaper
    /// (the owner, 26 Dec 2026), unless the strip would hide lyrics. A page
    /// is all there is up there.
    private var solid: CGFloat { (deep || !page.isHidden) && tail == MenuBarCoverMotion.tail ? max(barHeight, shade) : barHeight }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        edge.opacity = 0
        // The notch's safe area must not push the picture down.
        for host in [hosting, page] {
            host.safeAreaRegions = []
            host.sizingOptions = []
            host.frame = bounds
            host.autoresizingMask = [.width, .height]
            addSubview(host)
        }
        page.isHidden = true
        edge.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        // Layers run bottom to top here; the stops run top to bottom.
        edge.startPoint = CGPoint(x: 0.5, y: 1)
        edge.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.mask = edge
        shapeEdge()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not from a nib") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func show(_ content: AnyView, tail: CGFloat, deep: Bool = false) {
        hosting.rootView = content
        guard tail != self.tail || deep != self.deep else { return }
        // (Not to or from the chat's sharp edge, which has fewer stops.)
        reshape(moving: tail > 0 && self.tail > 0 && (tail == self.tail || deep != self.deep)) { self.tail = tail; self.deep = deep }
    }

    /// Nil: no page is up.
    func showPage(_ content: AnyView?) {
        guard content != nil || !page.isHidden else { return }
        page.rootView = content ?? AnyView(EmptyView())
        guard page.isHidden != (content == nil) else { return }
        reshape(moving: true) { page.isHidden = content == nil }
    }

    /// The edge goes down over the shade and up again, with what is up there.
    private func reshape(moving: Bool, _ change: () -> Void) {
        let from = edge.presentation() ?? edge, deepest = solid
        let before = (from.bounds, from.position, from.locations, from.colors)
        change()
        shapeEdge()
        guard moving, deepest != solid, covering, !still else { return }
        for (key, value) in [("bounds", NSValue(rect: before.0) as Any), ("position", NSValue(point: before.1)), ("locations", before.2 as Any), ("colors", before.3 as Any)] {
            let move = CABasicAnimation(keyPath: key)
            move.fromValue = value
            move.duration = LyricSceneMemory.Fade.pageIn
            move.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            edge.add(move, forKey: "shape-" + key)
        }
    }

    override func layout() {
        super.layout()
        shapeEdge()
    }

    private func shapeEdge() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.bounds = CGRect(origin: .zero, size: CGSize(width: bounds.width, height: solid + tail))
        let stops = MenuBarCoverMotion.edgeStops(barHeight: solid, tail: tail)
        edge.colors = stops.map { CGColor(gray: 0, alpha: $0.opacity) }
        edge.locations = stops.map { NSNumber(value: $0.location) }
        edge.position = position(lift: MenuBarCoverMotion.appearance(revealed: covering ? 0 : 1, height: edge.bounds.height,
                                                                     reduceMotion: still).lift)
        CATransaction.commit()
    }

    /// The mask's place: its top at the strip's, `lift` higher.
    private func position(lift: CGFloat) -> CGPoint {
        CGPoint(x: bounds.midX, y: bounds.maxY - edge.bounds.height / 2 + lift)
    }

    /// Reduce Motion, as of the last change.
    private var still = false

    /// Covers the menu bar or makes way for it, from wherever it is now.
    func setCovering(_ on: Bool, reduceMotion: Bool) {
        guard on != covering else { return }
        covering = on
        still = reduceMotion
        let end = MenuBarCoverMotion.appearance(revealed: on ? 0 : 1, height: edge.bounds.height, reduceMotion: reduceMotion)
        let duration = MenuBarCoverMotion.duration(covering: on, reduceMotion: reduceMotion)
        let curve = CAMediaTimingFunction(name: on ? .easeInEaseOut : .easeOut)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = edge.presentation()?.opacity ?? edge.opacity
        fade.toValue = Float(end.opacity)
        let move = CABasicAnimation(keyPath: "position")
        // A fade alone starts with the edge where it ends.
        let from = reduceMotion ? position(lift: 0) : edge.presentation()?.position ?? edge.position
        move.fromValue = NSValue(point: from)
        move.toValue = NSValue(point: position(lift: end.lift))
        for animation in [fade, move] {
            animation.duration = duration
            animation.timingFunction = curve
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        edge.opacity = Float(end.opacity)
        edge.position = position(lift: end.lift)
        CATransaction.commit()
        edge.add(fade, forKey: "coverFade")
        edge.add(move, forKey: "coverMove")
    }
}
