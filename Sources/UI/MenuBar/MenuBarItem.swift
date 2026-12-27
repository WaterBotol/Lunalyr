import AppKit
import Combine
import SwiftUI

// MARK: - Lunalyr's place in the menu bar
//
// The moon, and the panel under it. SwiftUI's own MenuBarExtra did both until
// 25 Dec 2026, when the owner found that with two monitors "clicking on my
// secondary monitor's menu bar icon for the app lags and sometimes opens it on
// the primary monitor": it chooses the screen itself, and the panel could only
// say it had opened from inside its first drawing, which is when every setting
// was read again for the other monitor's look. Here the panel is made before
// it is first wanted, stands under the moon that was clicked, and the monitor
// it is about is changed once it is on screen.

/// Where the panel goes, apart from AppKit so tests can ask.
enum MenuBarPanelPlace {
    static let gap: CGFloat = 5, margin: CGFloat = 8

    /// The screen a click was on: the one the pointer is on, for a click;
    /// the moon's own (pressed from the keyboard or by VoiceOver) otherwise.
    static func screen(pointer: CGPoint?, icon: CGRect?, screens: [CGRect]) -> Int? {
        if let pointer, let hit = screens.firstIndex(where: { NSMouseInRect(pointer, $0, false) }) { return hit }
        guard let icon else { return screens.isEmpty ? nil : 0 }
        return screens.firstIndex { $0.contains(CGPoint(x: icon.midX, y: icon.midY)) } ?? (screens.isEmpty ? nil : 0)
    }

    /// The panel's frame on that screen: its left edge under the moon's, its
    /// top just under the menu bar, all of it on the screen. `icon` may be
    /// the moon on another screen (AppKit knows of one): then the pointer
    /// says where this one is.
    static func frame(size: CGSize, icon: CGRect?, pointer: CGPoint?, screen: CGRect, visible: CGRect) -> CGRect {
        let own = icon.flatMap { screen.contains(CGPoint(x: $0.midX, y: $0.midY)) ? $0 : nil }
        let left = own?.minX ?? pointer.map { $0.x - 14 } ?? screen.maxX - size.width - margin
        // (A menu bar that hides itself leaves no room of its own: the moon's foot, then.)
        let top = min(visible.maxY, own?.minY ?? visible.maxY) - gap
        let x = min(max(left, screen.minX + margin), max(screen.minX + margin, screen.maxX - size.width - margin))
        return CGRect(x: x.rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height)
    }
}

/// The panel's window: takes the keyboard without bringing Lunalyr forward.
final class MenuBarPanelWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class MenuBarItem: NSObject {
    static let shared = MenuBarItem()
    static let radius: CGFloat = 12

    private var item: NSStatusItem?
    private var panel: MenuBarPanelWindow?
    private var host: NSHostingView<AnyView>?
    private var monitors: [Any] = []
    private var changes: Set<AnyCancellable> = []
    private(set) var isOpen = false
    /// The screen it is open on.
    private var openOn: CGRect?
    /// Told which display the panel is about, once it shows.
    var opened: @MainActor (NSScreen) -> Void = { MenuBarMonitor.panelOpened(on: $0) }

    /// The moon, drawn for the moment.
    var icon: @MainActor (_ paused: Bool, _ update: Bool) -> NSImage = { VersoApp.icon(paused: $0, updateAvailable: $1) }

    /// Before anything else makes a status item, so macOS gives this one the
    /// place the moon has always had.
    func start() {
        guard item == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.item = item
        if let button = item.button {
            button.target = self
            button.action = #selector(pressed)
            // On the way down, as menus open.
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        LunalyrExtras.shared.$wallpaperPaused.removeDuplicates().combineLatest(AppUpdates.shared.$badge.map(\.showsBadge).removeDuplicates())
            .sink { [weak self] paused, update in self?.draw(paused: paused, update: update) }
            .store(in: &changes)
        // Made once the launch is over, so the first click has nothing to wait for.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.prepare() }
    }

    private func draw(paused: Bool, update: Bool) {
        guard let button = item?.button else { return }
        button.image = icon(paused, update)
        button.setAccessibilityLabel(MenuBarView.accessibilityLabel(paused: paused, updateAvailable: update))
    }

    // MARK: The panel

    private func prepare() {
        guard panel == nil else { return }
        let root = MenuBarView().environmentObject(NowPlayingMonitor.shared)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in self?.fit($0) }
        let (panel, host) = Self.makePanel(AnyView(root))
        self.panel = panel
        self.host = host
        host.layoutSubtreeIfNeeded()
        rest()
    }

    /// Closed, the panel is out of its window: made and ready, but nothing it
    /// follows has it drawn. Left in there it was, up to 87 times a second
    /// (26 Dec 2026), for as long as Lunalyr ran.
    private func rest() { host?.removeFromSuperview() }

    private func wake() {
        guard let host, let ground = panel?.contentView, host.superview == nil else { return }
        Self.put(host, in: ground)
    }

    private static func put(_ host: NSView, in ground: NSView) {
        ground.addSubview(host)
        NSLayoutConstraint.activate([host.topAnchor.constraint(equalTo: ground.topAnchor), host.leadingAnchor.constraint(equalTo: ground.leadingAnchor)])
    }

    /// A borderless window with a menu's corners, material and shadow round `content`.
    static func makePanel(_ content: AnyView) -> (MenuBarPanelWindow, NSHostingView<AnyView>) {
        let panel = MenuBarPanelWindow(contentRect: CGRect(x: 0, y: 0, width: LunalyrDesign.Layout.menuPanelWidth, height: 480),
                                       styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.isExcludedFromWindowsMenu = true
        panel.animationBehavior = .none
        panel.title = "Lunalyr"
        let ground = NSVisualEffectView()
        ground.material = .menu
        ground.blendingMode = .behindWindow
        ground.state = .active
        ground.wantsLayer = true
        ground.layer?.cornerRadius = radius
        ground.layer?.cornerCurve = .continuous
        ground.layer?.masksToBounds = true
        ground.maskImage = corners(radius)
        let host = NSHostingView(rootView: content)
        host.sizingOptions = [.intrinsicContentSize]
        host.translatesAutoresizingMaskIntoConstraints = false
        put(host, in: ground)
        panel.contentView = ground
        return (panel, host)
    }

    /// What the window's shadow and material keep to.
    private static func corners(_ radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: CGSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    /// The content grew or shrank: the panel with it, its top where it was.
    private func fit(_ size: CGSize) {
        guard let panel, size.width > 0, size.height > 0, panel.frame.size != size else { return }
        let top = panel.frame.maxY
        panel.setFrame(CGRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: isOpen)
        panel.invalidateShadow()
    }

    @objc private func pressed() {
        let event = NSApp.currentEvent
        let clicked = event.map { [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp].contains($0.type) } ?? false
        let pointer = clicked ? NSEvent.mouseLocation : nil
        // A click reaches the moon on whichever menu bar it was: that one's window, when it says so.
        let own = [event?.window?.frame, item?.button?.window?.frame].compactMap { $0 }
        let icon = own.first { frame in pointer.map { frame.insetBy(dx: -4, dy: -4).contains($0) } ?? true } ?? own.first
        toggle(icon: icon, pointer: pointer)
    }

    private func toggle(icon: CGRect?, pointer: CGPoint?) {
        let screens = NSScreen.screens
        guard let index = MenuBarPanelPlace.screen(pointer: pointer, icon: icon, screens: screens.map(\.frame)) else { return }
        let screen = screens[index]
        // Pressed again where it is open: closed. On another screen: opened there.
        if isOpen {
            let same = openOn == screen.frame
            close()
            if same { return }
        }
        open(on: screen, icon: icon, pointer: pointer)
    }

    private func open(on screen: NSScreen, icon: CGRect?, pointer: CGPoint?) {
        prepare()
        wake()
        guard let panel, let host else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        panel.setFrame(MenuBarPanelPlace.frame(size: size, icon: icon, pointer: pointer, screen: screen.frame, visible: screen.visibleFrame), display: true)
        panel.alphaValue = 1
        panel.makeKeyAndOrderFront(nil)
        panel.invalidateShadow()
        isOpen = true
        openOn = screen.frame
        watch()
        // (The button lets go of its highlight as the mouse comes up.)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isOpen else { return }
            self.item?.button?.highlight(true)
            // On screen now: only then the reading of that monitor's look.
            self.opened(screen)
        }
    }

    /// Closes the panel, as a menu does.
    func close() {
        guard isOpen else { return }
        isOpen = false
        openOn = nil
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        item?.button?.highlight(false)
        panel?.orderOut(nil)
        rest()
    }

    /// A click anywhere else closes it. Clicks on the moon are its own to
    /// answer, and what the panel itself opened (a menu, a popover) is part of it.
    private func watch() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let away = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in MainActor.assumeIsolated { self?.close() } }) { monitors.append(away) }
        if let here = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            MainActor.assumeIsolated { if let self, !self.keepsOpen(event.window) { self.close() } }
            return event
        }) { monitors.append(here) }
    }

    private func keepsOpen(_ window: NSWindow?) -> Bool {
        guard let window, let panel else { return false }
        if window === item?.button?.window || String(describing: type(of: window)).contains("StatusBar") { return true }
        var one: NSWindow? = window
        while let each = one { if each === panel { return true }; one = each.parent }
        return window.level.rawValue > panel.level.rawValue
    }
}
