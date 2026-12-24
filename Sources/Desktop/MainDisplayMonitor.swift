import AppKit
import Combine

/// The display with the menu bar (`CGMainDisplayID`), republished when the
/// screens change, so a music video moves with the main display.
@MainActor
final class MainDisplayMonitor: ObservableObject {
    static let shared = MainDisplayMonitor()

    @Published private(set) var id: CGDirectDisplayID
    /// The connected displays, for the music video's display choice.
    @Published private(set) var displays: [MusicVideoDisplay]
    private let current: () -> CGDirectDisplayID
    private let list: () -> [MusicVideoDisplay]
    private let observers = NotificationTokens()

    init(center: NotificationCenter = .default,
         list: (() -> [MusicVideoDisplay])? = nil,
         current: @escaping () -> CGDirectDisplayID = { CGMainDisplayID() }) {
        let list = list ?? { MusicVideoDisplays.connected() }
        self.current = current
        self.list = list
        id = current()
        displays = list()
        observers.observe(NSApplication.didChangeScreenParametersNotification, on: center) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let now = current()
        if id != now { id = now }
        let connected = list()
        if displays != connected { displays = connected }
    }
}
