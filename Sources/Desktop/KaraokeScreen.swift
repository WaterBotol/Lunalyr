import AppKit
import Combine
import SwiftUI

// MARK: - The karaoke screen
//
// With Karaoke on, the wallpaper of one display (the TV) is raised above the
// menu bar and the Dock: the same window, lifted to screen-saver level and
// covering the whole display, so the video and the lyrics fill the TV while
// the laptop is used as usual. No system setting changes; turning Karaoke or
// Full screen off puts the window back under the desktop icons. Presentation
// options were ruled out: they only apply while Lunalyr is the front app
// (round2/research-fullscreen-footage.md, part A).
//
// While raised the window takes clicks, so a click on the TV and Esc leaves
// full screen, even on a TV that mirrors the laptop; moving the pointer on
// it shows a capsule with Exit Full Screen, Karaoke Controls… and End
// Karaoke (`KaraokeExitCapsule`). Covering the only display, Lunalyr takes
// the keyboard as it goes up, so Esc works without a click.

@MainActor
final class KaraokeScreen: ObservableObject {
    static let shared = KaraokeScreen()

    struct Display: Equatable {
        let uuid: String
        let id: CGDirectDisplayID
        let name: String
        let builtIn: Bool
    }

    /// The display whose wallpaper is raised now, or nil.
    @Published private(set) var raised: CGDirectDisplayID?

    private let extras: LunalyrExtras
    private let options: KaraokeOptions
    private var cancellables: Set<AnyCancellable> = []
    private var screenObserver: NSObjectProtocol?

    init(extras: LunalyrExtras = .shared, options: KaraokeOptions = .shared) {
        self.extras = extras
        self.options = options
    }

    // MARK: Rules (pure)

    /// The display to raise: Karaoke on and a connected display chosen.
    static func raised(karaoke: Bool, chosen: String?, displays: [Display]) -> CGDirectDisplayID? {
        guard karaoke, let chosen else { return nil }
        return displays.first { $0.uuid == chosen }?.id
    }

    /// The display covered when Karaoke turns on: the one it was turned on
    /// from (the menu bar clicked, under the pointer), and only that one,
    /// so the other displays keep their menu bar and Dock. None if Full
    /// screen was turned off on purpose, or that display isn't connected.
    static func automaticChoice(turnedOnFrom: String?, declined: Bool, displays: [Display]) -> String? {
        guard !declined, let turnedOnFrom, displays.contains(where: { $0.uuid == turnedOnFrom }) else { return nil }
        return turnedOnFrom
    }

    /// The display under the pointer: where the Karaoke switch was clicked.
    static func displayUnderPointer(_ screens: [NSScreen] = NSScreen.screens) -> String? {
        let point = NSEvent.mouseLocation
        guard let screen = screens.first(where: { NSMouseInRect(point, $0.frame, false) }),
              let id = screen.versoDisplayID else { return nil }
        return uuid(of: id)
    }

    // MARK: Displays

    static func uuid(of id: CGDirectDisplayID) -> String? {
        guard let made = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, made) as String?
    }

    static func displays(_ screens: [NSScreen] = NSScreen.screens) -> [Display] {
        screens.compactMap { screen in
            guard let id = screen.versoDisplayID, let uuid = uuid(of: id) else { return nil }
            return Display(uuid: uuid, id: id, name: screen.localizedName, builtIn: CGDisplayIsBuiltin(id) != 0)
        }
    }

    /// The chosen display's name, while it is connected.
    func chosenName(in displays: [Display]) -> String? {
        guard let chosen = options.screen else { return nil }
        return displays.first { $0.uuid == chosen }?.name
    }

    // MARK: Following

    /// Started by the app delegate, never in the test host.
    func start() {
        guard cancellables.isEmpty else { return }
        // Karaoke left on from the last session keeps its display; only
        // turning it on picks one.
        update()
        extras.$karaoke.removeDuplicates().dropFirst()
            .sink { [weak self] on in
                Task { @MainActor [weak self] in self?.karaokeChanged(on) }
            }
            .store(in: &cancellables)
        options.$screen.removeDuplicates()
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in self?.update() }
            }
            .store(in: &cancellables)
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.update() }
        }
    }

    private func karaokeChanged(_ on: Bool) {
        // Full screen › Off holds until Karaoke goes off; the next time it
        // is turned on, its display is covered again.
        if !on { options.screenDeclined = false }
        if on, let pick = Self.automaticChoice(turnedOnFrom: Self.displayUnderPointer(),
                                               declined: options.screenDeclined, displays: Self.displays()) {
            options.screen = pick
        }
        update()
    }

    func update() {
        let next = Self.raised(karaoke: extras.karaoke, chosen: options.screen, displays: Self.displays())
        if next != raised { raised = next }
    }

    /// Full screen on `display`, or off (nil) on purpose.
    func choose(_ display: Display?) {
        options.screenDeclined = display == nil
        options.screen = display?.uuid
        update()
    }

    /// Esc on the raised screen: Full screen off.
    func leave() { choose(nil) }
}

/// The wallpaper's window. Raised as the karaoke screen or a full-screen
/// chat screen it takes clicks, and Esc (or ⌘.) leaves full screen (that
/// mode's).
final class WallpaperWindow: NSWindow {
    override var canBecomeKey: Bool { !ignoresMouseEvents }

    override func cancelOperation(_ sender: Any?) {
        // Only while raised: a lowered window left key must not decline
        // full screen for the next Karaoke.
        guard !ignoresMouseEvents else { return }
        let display = screen?.versoDisplayID
        Task { @MainActor in RaisedScreens.leave(display) }
    }

    override func keyDown(with event: NSEvent) {
        if leaves(event) { cancelOperation(nil) } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Offered to every window: only the raised, key one takes it.
        guard isKeyWindow, !ignoresMouseEvents, leaves(event) else { return super.performKeyEquivalent(with: event) }
        cancelOperation(nil)
        return true
    }

    /// A click on a raised screen gives it the keyboard, so Esc follows it,
    /// even if macOS held back the activation when it went up.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !ignoresMouseEvents, !isKeyWindow {
            NSApp.activate(ignoringOtherApps: true)
            makeKey()
        }
        super.sendEvent(event)
    }

    private func leaves(_ event: NSEvent) -> Bool {
        KaraokeFullScreenExit.leavesFullScreen(keyCode: event.keyCode, command: event.modifierFlags.contains(.command),
                                     characters: event.charactersIgnoringModifiers)
    }
}

/// The menu bar's shade and the room kept for it at the top (the karaoke
/// title's, the chat screen's): none on a raised display, where there is
/// no menu bar.
struct KaraokeAwareTop<Content: View>: View {
    let displayID: CGDirectDisplayID
    let menuBarHeight: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content
    @ObservedObject private var screen = KaraokeScreen.shared
    @ObservedObject private var chat = ChatFullScreen.shared

    var body: some View {
        let raised = screen.raised == displayID || chat.raised.contains(FloatingFrame.cachedKey(displayID))
        content(raised ? 0 : menuBarHeight)
    }
}
