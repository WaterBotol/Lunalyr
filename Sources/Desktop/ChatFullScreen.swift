import AppKit
import Combine

// MARK: - The chat screen, full screen
//
// The owner (1 Dec): the Text messages chat screen "should hide the menubar
// on that screen and be fullscreen". As Karaoke's screen does
// (`KaraokeScreen`), the display's wallpaper window is lifted above the menu
// bar and the Dock, covering the whole display, and the chat's sidebar and
// header panels go above it, laid out with no menu bar's room at the top.
// No system setting changes.
//
// Where:
// - Every display showing the chat screen except the main one (the display
//   with the menu bar's own copy, where Lunalyr's menu-bar icon is) goes
//   full screen by itself.
// - The main display, and a Mac with one display, only when asked, with the
//   header's full-screen button: covering it hides the menu bar, Lunalyr's
//   icon and every app window there. That is never remembered, so a launch
//   never comes up covered.
// Leaving: the header's button, or Esc once the chat has been clicked (it
// must hold the keyboard). Left on purpose, a display stays out of full
// screen, across launches, until its button is pressed again.

@MainActor
final class ChatFullScreen: ObservableObject {
    static let shared = ChatFullScreen()
    /// The displays (by `FloatingFrame.cachedKey`) left on purpose, kept.
    static let offKey = "custom.chatScreen.fullScreenOff"

    /// The displays raised now, by key.
    @Published private(set) var raised: Set<String> = []

    private var choices: Choices
    private var cancellables: Set<AnyCancellable> = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        choices = Choices(off: Set(defaults.stringArray(forKey: Self.offKey) ?? []))
    }

    // MARK: Rules (pure)

    /// What was chosen on purpose: displays left (kept), and the main
    /// display entered (for as long as it shows the chat screen).
    struct Choices: Equatable {
        var off: Set<String> = []
        var on: Set<String> = []

        /// The displays raised: those showing the chat screen, not left on
        /// purpose, and (the main one) only when entered on purpose.
        func raised(showing: Set<String>, main: String?) -> Set<String> {
            showing.filter { !off.contains($0) && ($0 != main || on.contains($0)) }
        }

        /// The header's button on `display`: out of full screen if it is
        /// in, else in.
        mutating func toggle(_ display: String, raised: Bool) {
            if raised { leave(display) } else { off.remove(display); on.insert(display) }
        }

        mutating func leave(_ display: String) {
            off.insert(display)
            on.remove(display)
        }

        /// A display no longer showing the chat screen forgets being entered
        /// (not being left).
        mutating func forget(notShowing showing: Set<String>) {
            on.formIntersection(showing)
        }
    }

    // MARK: Following

    /// Started by the app delegate, never in the test host.
    func start() {
        guard cancellables.isEmpty else { return }
        ChatScreenState.shared.$displays.removeDuplicates()
            .sink { _ in Task { @MainActor in ChatFullScreen.shared.update() } }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { _ in Task { @MainActor in ChatFullScreen.shared.update() } }
            .store(in: &cancellables)
        update()
    }

    func update() {
        let showing = ChatScreenState.shared.displays
        choices.forget(notShowing: showing)
        let next = choices.raised(showing: showing, main: FloatingFrame.connectedKeys().first)
        if next != raised { raised = next }
    }

    /// Whether `display` (a key) is the main display: its button enters
    /// full screen only on purpose.
    func isMain(_ display: String) -> Bool { FloatingFrame.connectedKeys().first == display }

    /// The header's button.
    func toggle(_ display: String) {
        choices.toggle(display, raised: raised.contains(display))
        save()
        update()
    }

    /// Esc on a raised chat screen.
    func leave(_ display: String) {
        choices.leave(display)
        save()
        update()
    }

    private func save() { defaults.set(choices.off.sorted(), forKey: Self.offKey) }

    /// The raised displays' numbers, worked out from the screens connected now.
    var raisedIDs: Set<CGDirectDisplayID> {
        Set(NSScreen.screens.compactMap(\.versoDisplayID).filter { raised.contains(FloatingFrame.cachedKey($0)) })
    }
}

/// Every display whose wallpaper is lifted above the menu bar and Dock:
/// Karaoke's screen and the full-screen chat screens.
@MainActor
enum RaisedScreens {
    static var displays: Set<CGDirectDisplayID> {
        ChatFullScreen.shared.raisedIDs.union(KaraokeScreen.shared.raised.map { [$0] } ?? [])
    }

    /// Esc on a raised wallpaper: out of the mode that raised it.
    static func leave(_ display: CGDirectDisplayID?) {
        if let display, ChatFullScreen.shared.raisedIDs.contains(display) {
            ChatFullScreen.shared.leave(FloatingFrame.cachedKey(display))
        } else {
            KaraokeScreen.shared.leave()
        }
    }
}
