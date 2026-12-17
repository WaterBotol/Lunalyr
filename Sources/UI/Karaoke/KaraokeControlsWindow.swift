import AppKit
import Combine
import SwiftUI

// MARK: - The Karaoke Controls window
//
// An ordinary titled window, one per app, opened from "Karaoke Controls…"
// in the karaoke panel and from the Window menu. It never sits on the
// raised karaoke screen (the TV): when full screen starts, or the window is
// moved there, it goes to the middle of another display; with no other
// display it is put away while full screen lasts and comes back after; the
// full screen's own capsule (`KaraokeExitCapsule`) has Karaoke Controls…,
// which leaves full screen and shows it.
// Design: work/karaoke-mode-renders/round2/score-notes/round2c/
// (controls-effects-*.png, README "Karaoke Controls with mic effects").

/// Where the window goes while a display is raised (pure).
enum KaraokeControlsPlacement {
    struct Screen: Equatable {
        /// The display's whole frame, and the part clear of menu bar and Dock.
        var frame: NSRect
        var visible: NSRect
    }

    enum Action: Equatable {
        /// Off the raised display (or none is raised): left where it is.
        case stay
        /// On the raised display: to this frame, in the middle of another.
        case move(NSRect)
        /// On the raised display, and no other display: put away until
        /// full screen ends.
        case hide
    }

    /// Kept this far inside the other display's visible frame.
    static let margin: CGFloat = 20

    /// The rule. Any overlap with the raised display counts as on it (the
    /// raised screen covers its whole display, menu bar and all, so even a
    /// sliver would be lost under it). The other display is the first in
    /// `screens` order (the menu bar's display first) that doesn't overlap
    /// the raised one; the window keeps its size, made smaller only to fit
    /// that display's visible frame less `margin`, and is centred there.
    static func place(_ window: NSRect, raised: NSRect?, screens: [Screen]) -> Action {
        guard let raised, overlaps(window, raised) else { return .stay }
        guard let target = screens.first(where: { !overlaps($0.frame, raised) }) else { return .hide }
        let room = target.visible.insetBy(dx: margin, dy: margin)
        let size = NSSize(width: max(1, min(window.width, room.width)), height: max(1, min(window.height, room.height)))
        let origin = NSPoint(x: (target.visible.midX - size.width / 2).rounded(),
                             y: (target.visible.midY - size.height / 2).rounded())
        return .move(NSRect(origin: origin, size: size))
    }

    /// A positive area in common.
    static func overlaps(_ a: NSRect, _ b: NSRect) -> Bool {
        let common = a.intersection(b)
        return !common.isNull && common.width > 0 && common.height > 0
    }
}

@MainActor
final class KaraokeControlsWindowController: NSObject, NSWindowDelegate {
    static let shared = KaraokeControlsWindowController()

    static let title = "Karaoke Controls"
    /// 960 × 720 pt (round 2c), and no smaller than its two columns need.
    static let contentSize = NSSize(width: 960, height: 720)
    static let minimumSize = NSSize(width: 900, height: 560)
    /// Where AppKit keeps the frame between openings.
    static let frameName = "custom.karaokeControlsWindow"
    static let styleMask: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]

    private var window: NSWindow?
    /// Put away because full screen covers the only display.
    private var hiddenWhileRaised = false
    private var cancellables: Set<AnyCancellable> = []

    /// Everything about the window but its content and frame. The snapshot
    /// harness draws the window configured by this too.
    static func configure(_ window: NSWindow) {
        window.title = title
        window.styleMask = styleMask
        window.contentMinSize = minimumSize
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
    }

    var isOpen: Bool { window != nil }

    func show() {
        guard !AppRuntime.isUnitTesting else { return }
        LunalyrNavigation.dismissMenuBarPanel()
        // A regular app while it is up, like Settings: key, and in the Dock.
        NSApp.setActivationPolicy(.regular)
        if window == nil { make() }
        guard let window else { return }
        hiddenWhileRaised = false
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        follow()
    }

    private func make() {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.contentSize), styleMask: Self.styleMask,
                              backing: .buffered, defer: false)
        Self.configure(window)
        window.contentView = NSHostingView(rootView: KaraokeControlsView(sources: .live))
        // Where it was last left; otherwise in the middle of the screen
        // that was clicked. Naming the frame also saves every move.
        let restored = window.setFrameUsingName(Self.frameName)
        _ = window.setFrameAutosaveName(Self.frameName)
        if !restored || !NSScreen.screens.contains(where: { KaraokeControlsPlacement.overlaps($0.visibleFrame, window.frame) }) {
            let pointer = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
            if let visible = screen?.visibleFrame {
                window.setFrame(NSRect(x: (visible.midX - window.frame.width / 2).rounded(),
                                       y: (visible.midY - window.frame.height / 2).rounded(),
                                       width: window.frame.width, height: window.frame.height), display: false)
            }
        }
        window.delegate = self
        self.window = window
        guard cancellables.isEmpty else { return }
        KaraokeScreen.shared.$raised.removeDuplicates().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.follow() }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.follow() }.store(in: &cancellables)
    }

    /// Applies the placement rule: full screen started or ended, the window
    /// moved, or a display came or went.
    func follow() {
        guard let window else { return }
        let screens = NSScreen.screens
        let raised = KaraokeScreen.shared.raised.flatMap { id in screens.first { $0.versoDisplayID == id }?.frame }
        let action = KaraokeControlsPlacement.place(window.frame, raised: raised,
                                                    screens: screens.map { .init(frame: $0.frame, visible: $0.visibleFrame) })
        switch action {
        case .stay:
            bringBack(window)
        case .move(let frame):
            window.setFrame(frame, display: true, animate: false)
            bringBack(window)
        case .hide:
            guard window.isVisible else { return }
            hiddenWhileRaised = true
            window.orderOut(nil)
        }
    }

    private func bringBack(_ window: NSWindow) {
        guard hiddenWhileRaised else { return }
        hiddenWhileRaised = false
        NSApp.setActivationPolicy(.regular)
        window.orderFront(nil)
    }

    // MARK: NSWindowDelegate

    func windowDidMove(_ notification: Notification) { follow() }
    func windowDidChangeScreen(_ notification: Notification) { follow() }

    func windowWillClose(_ notification: Notification) {
        guard let closing = notification.object as? NSWindow else { return }
        closing.saveFrame(usingName: Self.frameName)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window === closing, !closing.isVisible else { return }
            closing.contentView = nil
            // Free the autosave name for the next window; the frame is kept.
            _ = closing.setFrameAutosaveName("")
            self.window = nil
            self.hiddenWhileRaised = false
            // Back to an accessory app unless Settings or the welcome is up.
            if !OnboardingWindowController.anotherWindowIsOpen(besides: closing) {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}
