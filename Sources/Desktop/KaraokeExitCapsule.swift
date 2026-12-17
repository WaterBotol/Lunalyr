import AppKit
import Combine
import SwiftUI

// MARK: - The way out of the karaoke screen
//
// The owner (17 Dec 2026): "It is impossible to exit karaoke mode with only
// one monitor". With one display, Karaoke's screen covered it, menu bar and
// Dock too; the Karaoke Controls window was put away while it lasted; and Esc
// only reached the screen once it had been clicked, which nothing on it said.
//
// Now, as macOS's own full-screen video: moving the pointer on the raised
// screen fades in a small capsule at its top centre with Exit Full Screen,
// Karaoke Controls… and End Karaoke, gone again 3 s after the pointer rests
// (it stays while the pointer is at the top, over it). It is drawn in the
// raised wallpaper window beside the wallpaper's view, never in it, so no
// render or recording of the lyrics shows it. The window takes the first
// click (`WallpaperHostingView`), and while the karaoke screen covers every
// display Lunalyr takes the keyboard, so Esc works at once
// (`DesktopWallpaperController.applyRaisedScreens`).

/// The rules (pure).
enum KaraokeFullScreenExit {
    /// How long the capsule stays after the pointer last moved (and after
    /// the screen goes up, to show the way out).
    static let hideAfter: TimeInterval = 3
    /// The band along the top where a resting pointer keeps it shown: it and
    /// the room around it.
    static let topBand: CGFloat = 96

    /// Whether the capsule shows: the pointer moved on the raised screen
    /// within `hideAfter`, or rests in the band at its top.
    static func shows(now: TimeInterval, lastMove: TimeInterval?, pointerInTopBand: Bool) -> Bool {
        if pointerInTopBand { return true }
        guard let lastMove else { return false }
        return now - lastMove < hideAfter
    }

    /// When to look again, so it goes `hideAfter` after the last move; nil
    /// when nothing will change by itself.
    static func nextCheck(now: TimeInterval, lastMove: TimeInterval?) -> TimeInterval? {
        guard let lastMove, now - lastMove < hideAfter else { return nil }
        return lastMove + hideAfter - now
    }

    /// Whether `point` (global, bottom-left origin) is on `screen` and in the
    /// band at its top.
    static func inTopBand(_ point: CGPoint, screen: CGRect) -> Bool {
        screen.contains(point) && point.y >= screen.maxY - topBand
    }

    /// Lunalyr takes the keyboard when the karaoke screen goes up only when
    /// no display is left uncovered to work on: with a laptop beside the TV,
    /// focus stays where it was (a click on the TV still gives it).
    static func takesFocus(raised: CGDirectDisplayID?, connected: [CGDirectDisplayID]) -> Bool {
        guard let raised, !connected.isEmpty else { return false }
        return connected.allSatisfy { $0 == raised }
    }

    /// The keys that leave full screen on a raised screen: Esc, and ⌘. as
    /// in other Mac apps' full screen and slideshows.
    static func leavesFullScreen(keyCode: UInt16, command: Bool, characters: String?) -> Bool {
        if keyCode == 53 { return true }
        return command && characters == "."
    }
}

/// Follows the pointer while the karaoke screen is up and says where the
/// capsule shows. Global mouse monitors need no permission; the local one
/// sees the pointer while Lunalyr is the front app.
@MainActor
final class KaraokeExitModel: ObservableObject {
    static let shared = KaraokeExitModel()

    /// The display showing the capsule, or nil.
    @Published private(set) var shownOn: CGDirectDisplayID?

    private var lastMove: TimeInterval?
    private var monitors: [Any] = []
    private var check: DispatchWorkItem?
    private var cancellables: Set<AnyCancellable> = []

    /// Started by the app delegate, never in the test host.
    func start() {
        guard cancellables.isEmpty else { return }
        KaraokeScreen.shared.$raised.removeDuplicates()
            .sink { [weak self] raised in
                Task { @MainActor [weak self] in self?.raisedChanged(raised) }
            }
            .store(in: &cancellables)
    }

    private func raisedChanged(_ raised: CGDirectDisplayID?) {
        guard raised != nil else {
            stopMonitoring()
            lastMove = nil
            update()
            return
        }
        startMonitoring()
        // Shown as the screen goes up, so the way out is seen once.
        lastMove = ProcessInfo.processInfo.systemUptime
        update()
    }

    private func startMonitoring() {
        guard monitors.isEmpty else { return }
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { _ in
            Task { @MainActor in KaraokeExitModel.shared.pointerMoved() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: kinds, handler: { event in
            Task { @MainActor in KaraokeExitModel.shared.pointerMoved() }
            return event
        }) { monitors.append(local) }
    }

    private func stopMonitoring() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        check?.cancel()
        check = nil
    }

    private func pointerMoved() {
        guard let frame = raisedFrame, frame.contains(NSEvent.mouseLocation) else {
            update()
            return
        }
        lastMove = ProcessInfo.processInfo.systemUptime
        update()
    }

    private var raisedFrame: CGRect? {
        guard let raised = KaraokeScreen.shared.raised else { return nil }
        return NSScreen.screens.first { $0.versoDisplayID == raised }?.frame
    }

    private func update() {
        let now = ProcessInfo.processInfo.systemUptime
        let raised = KaraokeScreen.shared.raised
        let inBand = raisedFrame.map { KaraokeFullScreenExit.inTopBand(NSEvent.mouseLocation, screen: $0) } ?? false
        let shows: Bool = KaraokeFullScreenExit.shows(now: now, lastMove: lastMove, pointerInTopBand: inBand)
        let next: CGDirectDisplayID? = shows ? raised : nil
        if next != shownOn { shownOn = next }
        check?.cancel()
        check = nil
        guard raised != nil, let delay = KaraokeFullScreenExit.nextCheck(now: now, lastMove: lastMove) else { return }
        let work = DispatchWorkItem { Task { @MainActor in KaraokeExitModel.shared.update() } }
        check = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.05, execute: work)
    }

    // MARK: Actions

    /// Out of full screen; Karaoke stays on.
    func exitFullScreen() { KaraokeScreen.shared.leave() }

    /// Out of full screen, to the Karaoke Controls window (put away while
    /// the screen covered the only display).
    func showControls() {
        KaraokeScreen.shared.leave()
        KaraokeControlsWindowController.shared.show()
    }

    /// Karaoke off altogether.
    func endKaraoke() { LunalyrExtras.shared.karaoke = false }
}

/// The capsule itself, at the top centre of the raised karaoke screen.
@MainActor
struct KaraokeExitCapsule: View {
    let displayID: CGDirectDisplayID
    @ObservedObject private var model = KaraokeExitModel.shared
    @ObservedObject private var screen = KaraokeScreen.shared

    var body: some View {
        // Built only on the raised karaoke screen: nothing in the other
        // wallpaper windows.
        if screen.raised == displayID { capsule }
    }

    private var capsule: some View {
        let shown = model.shownOn == displayID
        return KaraokeExitCapsuleContent(exit: { model.exitFullScreen() }, controls: { model.showControls() },
                                  end: { model.endKaraoke() })
            .padding(.top, 18)
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            .accessibilityHidden(!shown)
            .animation(.easeInOut(duration: shown ? 0.2 : 0.45), value: shown)
    }
}

/// The capsule's look, on its own for the snapshot renders: three buttons
/// on the system's dark material, as the controls over full-screen video.
struct KaraokeExitCapsuleContent: View {
    let exit: () -> Void
    let controls: () -> Void
    let end: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            KaraokeExitButton(title: "Exit Full Screen", symbol: "arrow.down.right.and.arrow.up.left", action: exit)
                .help("Leave full screen; Karaoke stays on (Esc)")
            KaraokeExitButton(title: "Karaoke Controls…", symbol: "slider.horizontal.3", action: controls)
                .help("Leave full screen and open the Karaoke Controls window")
            Divider().frame(height: 18).opacity(0.5)
            KaraokeExitButton(title: "End Karaoke", symbol: "xmark", action: end)
                .help("Turn Karaoke off")
        }
        .padding(5)
        .background(.ultraThinMaterial, in: Capsule())
        .background(Color.black.opacity(0.28), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
        .environment(\.colorScheme, .dark)
        .fixedSize()
    }
}

private struct KaraokeExitButton: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .labelStyle(.titleAndIcon)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.92))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.white.opacity(hovered ? 0.14 : 0), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
    }
}

/// The wallpaper window's view: a raised screen takes the first click, so a
/// button on it works while Lunalyr is not the front app.
final class WallpaperHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
