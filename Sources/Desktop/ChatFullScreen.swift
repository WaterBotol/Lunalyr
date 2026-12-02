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
// Where: every display showing the chat screen goes full screen by itself,
// the main one too (the owner, 3 Dec: "Full screen by itself"; before, the
// main display waited for the header's button). On the main display that
// covers the menu bar, Lunalyr's icon and every app window there until it
// is left.
// Leaving: the header's button, or Esc once the chat has been clicked (it
// must hold the keyboard). Left on purpose, a display stays out of full
// screen, across launches, until its button is pressed again.

@MainActor
final class ChatFullScreen: ObservableObject {
    static let shared = ChatFullScreen()
    /// The displays (by `FloatingFrame.cachedKey`) left on purpose, kept.
    /// Not the test builds' "fullScreenOff": leaving the main display then
    /// undid its button, and said nothing about it going up by itself.
    static let offKey = "custom.chatScreen.fullScreenLeft"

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

    /// What was chosen on purpose: the displays left (kept).
    struct Choices: Equatable {
        var off: Set<String> = []

        /// The displays raised: those showing the chat screen, not left on
        /// purpose.
        func raised(showing: Set<String>) -> Set<String> { showing.subtracting(off) }

        /// The header's button on `display`: out of full screen if it is
        /// in, else in.
        mutating func toggle(_ display: String, raised: Bool) {
            if raised { leave(display) } else { off.remove(display) }
        }

        mutating func leave(_ display: String) { off.insert(display) }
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
        let next = choices.raised(showing: showing)
        if next != raised { raised = next }
    }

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
