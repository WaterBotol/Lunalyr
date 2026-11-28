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
// full screen, even on a TV that mirrors the laptop.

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

    /// The display picked by itself when Karaoke turns on: none if one is
    /// chosen already or Full screen was turned off on purpose; otherwise
    /// the first display that isn't the Mac's own (the TV). A Mac with one
    /// screen is never covered by itself.
    static func automaticChoice(chosen: String?, declined: Bool, displays: [Display]) -> String? {
        guard chosen == nil, !declined, displays.count > 1 else { return nil }
        return displays.first { !$0.builtIn }?.uuid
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
    func chosenName(in displays: [Display] = KaraokeScreen.displays()) -> String? {
        guard let chosen = options.screen else { return nil }
        return displays.first { $0.uuid == chosen }?.name
    }

    // MARK: Following

    /// Started by the app delegate, never in the test host.
    func start() {
        guard cancellables.isEmpty else { return }
        extras.$karaoke.removeDuplicates()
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
        if on, let pick = Self.automaticChoice(chosen: options.screen, declined: options.screenDeclined,
                                               displays: Self.displays()) {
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

/// The wallpaper's window. Raised as the karaoke screen it takes clicks, and
/// Esc leaves full screen.
final class WallpaperWindow: NSWindow {
    override var canBecomeKey: Bool { !ignoresMouseEvents }

    override func cancelOperation(_ sender: Any?) {
        Task { @MainActor in KaraokeScreen.shared.leave() }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { cancelOperation(nil) } else { super.keyDown(with: event) }
    }
}

/// The menu bar's shade and the karaoke title's room at the top: none on
/// the raised karaoke screen, where there is no menu bar.
struct KaraokeAwareTop<Content: View>: View {
    let displayID: CGDirectDisplayID
    let menuBarHeight: CGFloat
    @ViewBuilder let content: (CGFloat) -> Content
    @ObservedObject private var screen = KaraokeScreen.shared

    var body: some View {
        content(screen.raised == displayID ? 0 : menuBarHeight)
    }
}
