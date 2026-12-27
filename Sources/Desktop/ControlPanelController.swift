import AppKit
import Combine
import SwiftUI

/// A panel that can take typing without making Lunalyr the frontmost app,
/// so the player's search box works while another app keeps the focus.
private final class PlayerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    var displayID: CGDirectDisplayID?

    /// A click anywhere on the player gives it the keyboard (still without
    /// activating Lunalyr), so its keys work: Space, the arrows, Esc.
    /// Handed back when the player goes away (`releaseKeyboard`).
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !isKeyWindow { makeKey() }
        // Two fingers up or down: the next song, or the last one.
        if event.type == .scrollWheel, let displayID, PlayerSwipe.shared.take(event, on: displayID) { return }
        super.sendEvent(event)
    }
}

/// One non-activating controls panel per display. Panels are click-through
/// everywhere except over the controls actually drawn on the display being
/// hovered, so desktop icons, rubber-band selections, context menus and
/// drops in the middle of the screen still reach Finder.
@MainActor
final class ControlPanelController {
    static let shared = ControlPanelController()
    static let windowTitle = "Lunalyr controls"

    private var panels: [CGDirectDisplayID: NSPanel] = [:]
    private var masks: [CGDirectDisplayID: (mask: ControlHitMask?, renderedAt: TimeInterval)] = [:]
    private var masksStale = true
    /// How much of the panel's height the mask covers, about its middle.
    static let maskHeight: CGFloat = 780
    private var cancellables: Set<AnyCancellable> = []
    private var screenObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var keyMonitor: Any?
    var windowIDs: Set<CGWindowID> {
        Set(panels.values.compactMap(\.windowServerID))
    }

    func start() {
        guard screenObserver == nil else { return }
        HoverState.shared.$activeDisplayID.removeDuplicates().sink { [weak self] _ in
            // Published before the value changes; act once it has.
            Task { @MainActor [weak self] in
                self?.masksStale = true
                self?.updatePointer(buttonsHeld: NSEvent.pressedMouseButtons != 0)
            }
        }.store(in: &cancellables)
        // What the panel draws changes with the track, artwork, play state
        // and lyric provenance; redraw the hit mask lazily after any of them.
        // (Of the song, only whether there is one, and whether it is a radio
        // station or an advert, moves anything on the card. Drawn again for
        // every change of it, the mask held the main thread up some 40 ms a
        // time, several times over, just as the next card came in.)
        NowPlayingMonitor.shared.$current.map { $0.map { [$0.isStream, $0.isAdvert, $0.duration > 0] } }.removeDuplicates()
            .sink { [weak self] _ in self?.masksStale = true }
            .store(in: &cancellables)
        NowPlayingMonitor.shared.willSkip = { PlayerSwipe.shared.skips(forward: $0) }
        DesktopPlayerModel.shared.objectWillChange.sink { [weak self] _ in self?.masksStale = true }
            .store(in: &cancellables)
        LyricsViewModel.shared.$provenance.sink { [weak self] _ in self?.masksStale = true }
            .store(in: &cancellables)
        DesktopOptions.shared.$showsControlsOnHover.removeDuplicates().dropFirst().sink { [weak self] _ in
            Task { @MainActor [weak self] in self?.rebuild() }
        }.store(in: &cancellables)
        rebuild()
        // The player's keys, only while one of its panels has the keyboard.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                guard let window = event.window, window.isKeyWindow,
                      let displayID = ControlPanelController.shared.displayID(of: window),
                      PlayerKeyboard.shared.handle(event, on: displayID) else { return event }
                return nil
            }
        }
        // Another window taking the keyboard ends a keyboard opening: the
        // player then goes when the pointer is elsewhere, as after a hover.
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didResignKeyNotification, object: nil, queue: .main
        ) { note in
            MainActor.assumeIsolated {
                guard let window = note.object as? NSWindow,
                      ControlPanelController.shared.displayID(of: window) != nil else { return }
                DesktopPlayerModel.shared.endKeyboardOpen()
            }
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.rebuild() }
        }
    }

    /// The player opened from the keyboard: its panel on `displayID` takes
    /// the keyboard, still without activating Lunalyr. False when there is
    /// no panel there.
    @discardableResult
    func giveKeyboard(to displayID: CGDirectDisplayID) -> Bool {
        guard let panel = panels[displayID] else { return false }
        panel.orderFrontRegardless()
        panel.makeKey()
        return true
    }

    private func displayID(of window: NSWindow) -> CGDirectDisplayID? {
        panels.first { $0.value === window }?.key
    }

    private func rebuild() {
        HoverState.shared.reset()
        PlayerSwipe.shared.close()
        PlayerSwipe.shared.stages = [:]
        for panel in panels.values { panel.orderOut(nil); panel.contentView = nil; panel.close() }
        panels.removeAll()
        masks.removeAll()
        // With hover controls switched off there is nothing to show, so no
        // panel sits over the desktop at all.
        guard DesktopOptions.shared.showsControlsOnHover else { return }
        for screen in NSScreen.screens {
            guard let displayID = screen.versoDisplayID else { continue }
            let frame = vc_control_panel_frame(screen.versoFrame).rect
            let panel = PlayerPanel(
                contentRect: NSRect(origin: .zero, size: frame.size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false, screen: screen
            )
            panel.displayID = displayID
            panel.setFrame(frame, display: false)
            panel.level = DesktopWallpaperController.controlsLevel
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = false
            panel.isMovable = false
            // This is a background utility: Finder will normally be active
            // when the pointer is over desktop. NSPanel otherwise hides itself.
            panel.hidesOnDeactivate = false
            panel.canHide = false
            panel.isReleasedWhenClosed = false
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
            panel.title = Self.windowTitle
            panel.isExcludedFromWindowsMenu = true
            let hosting = NSHostingView(rootView: Self.content(displayID: displayID)), stage = PlayerSwipeStage(frame: CGRect(origin: .zero, size: frame.size))
            let both = NSView(frame: CGRect(origin: .zero, size: frame.size))
            // The cards that move, over the player.
            for view in [hosting, stage] {
                view.frame = both.bounds
                view.autoresizingMask = [.width, .height]
                both.addSubview(view)
            }
            PlayerSwipe.shared.stages[displayID] = stage
            panel.contentView = both
            panel.orderFrontRegardless()
            panels[displayID] = panel
        }
        masksStale = true
        updatePointer(buttonsHeld: NSEvent.pressedMouseButtons != 0)
    }

    /// Gives the keyboard back to the app in front. A click on the player
    /// (a cover, the search box) makes its panel key while Lunalyr stays in
    /// the background; left like that, typing on the desktop (Finder's
    /// type-to-select) would keep going to the panel. Ordering the panel out
    /// and straight back in hands key status back without activating
    /// anything. Never during a click, which would lose its mouse-up.
    /// Not verified against a live session.
    func releaseKeyboard(attempt: Int = 0) {
        guard panels.values.contains(where: \.isKeyWindow) else { return }
        guard NSEvent.pressedMouseButtons == 0 else {
            if attempt < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                    MainActor.assumeIsolated { self?.releaseKeyboard(attempt: attempt + 1) }
                }
            }
            return
        }
        for panel in panels.values where panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private static func content(displayID: CGDirectDisplayID, forMask: Bool = false) -> some View {
        DesktopPlayerView(model: DesktopPlayerModel.shared, displayID: displayID)
            .environment(\.playerMaskRender, forMask)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .environmentObject(NowPlayingMonitor.shared)
    }

    /// Called from the hover poll: only the hovered display's panel may take
    /// the pointer, and only over drawn controls. A held button never changes
    /// which window owns the pointer.
    func updatePointer(buttonsHeld: Bool) {
        let location = NSEvent.mouseLocation
        let active = HoverState.shared.activeDisplayID
        if let active, !PlayerSwipe.shared.isMoving, let track = NowPlayingMonitor.shared.current {
            PlayerSwipe.shared.elapsed[active] = (PlayerFace.key(title: track.title, artist: track.artist), NowPlayingMonitor.shared.playbackPosition())
        }
        for (displayID, panel) in panels {
            let isActive = displayID == active
            let accepts = ControlHitMask.acceptsMouse(
                active: isActive,
                overContent: isActive && !buttonsHeld && isOverControls(location, panel: panel, displayID: displayID),
                buttonsHeld: buttonsHeld, previously: !panel.ignoresMouseEvents)
            if panel.ignoresMouseEvents == accepts { panel.ignoresMouseEvents = !accepts }
            if isActive && !panel.isVisible { panel.orderFrontRegardless() }
        }
    }

    private func isOverControls(_ location: CGPoint, panel: NSPanel, displayID: CGDirectDisplayID) -> Bool {
        // The part of the panel the player is ever in: its middle. The rest is
        // for a card on its way.
        let size = CGSize(width: panel.frame.width, height: min(Self.maskHeight, panel.frame.height))
        let local = CGPoint(x: location.x - panel.frame.minX, y: location.y - panel.frame.midY + size.height / 2)
        guard CGRect(origin: .zero, size: size).contains(local) else { return false }
        let now = ProcessInfo.processInfo.systemUptime
        let entry = masks[displayID]
        // Not while cards move: it is the same player when they are home.
        let holds = PlayerSwipe.shared.isMoving && entry?.mask?.isEmpty == false
        if !holds, ControlHitMask.needsRender(usable: entry.map { $0.mask.map { !$0.isEmpty } ?? false }, stale: masksStale,
                                      age: now - (entry?.renderedAt ?? now)) {
            masksStale = false
            masks[displayID] = (ControlHitMask.render(Self.content(displayID: displayID, forMask: true), size: size), now)
        }
        // If the panel could not be rendered (or rendered before its content
        // appeared), keep the controls usable; the mask is retried shortly.
        guard let mask = masks[displayID]?.mask, !mask.isEmpty else { return true }
        return mask.contains(local)
    }
}
