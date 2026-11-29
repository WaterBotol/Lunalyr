import AppKit
import Combine
import SwiftUI

/// The chat screen: a window of its own laid out like a chat app's desktop
/// screen (owner, 29 Nov). Up next is the list of conversations, the song
/// playing is the conversation open, with its cover and seek bar at the
/// top, and the music video fills the chat, the lyrics' Text messages
/// thread over it. It takes the structure of a chat app only: no app's
/// name, logo or icons.
@MainActor
final class ChatScreenState: ObservableObject {
    static let shared = ChatScreenState()
    /// The window is open: the video and the animated cover are looked up,
    /// and Music's Up Next is read, while it is.
    @Published private(set) var isOpen = false

    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        Self.syncQueueReading()
    }

    /// Music's Up Next is read while the desktop player's queue or this
    /// window wants it.
    static func syncQueueReading() {
        MusicQueueReader.shared.wantedByPlayer = DesktopPlayerModel.shared.pane == .queue || shared.isOpen
    }
}

/// Opens and keeps the chat screen's window.
@MainActor
final class ChatScreenWindowController: NSObject, NSWindowDelegate {
    static let shared = ChatScreenWindowController()
    static let title = "Chat screen"
    static let size = NSSize(width: 1280, height: 800)
    static let minimumSize = NSSize(width: 640, height: 420)

    private var window: NSWindow?
    private lazy var search = ChatSearch()

    /// Opens the window (closing the menu-bar panel first, so it doesn't sit
    /// over it) and brings it to the front.
    func show() {
        LunalyrNavigation.dismissMenuBarPanel()
        if window == nil {
            let root = ChatScreenView(search: search)
                .environmentObject(NowPlayingMonitor.shared)
            let window = NSWindow(contentViewController: NSHostingController(rootView: root))
            window.title = Self.title
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = .black
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.setContentSize(Self.size)
            window.contentMinSize = Self.minimumSize
            window.isReleasedWhenClosed = false
            window.setFrameAutosaveName("LunalyrChatScreen")
            window.delegate = self
            if !window.setFrameUsingName("LunalyrChatScreen") { window.center() }
            self.window = window
        }
        ChatScreenState.shared.setOpen(true)
        DesktopPlayerModel.shared.refreshQueue()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Closing lets the window go, video player and all: a window kept
    /// closed would keep its video streaming while a wallpaper still wants
    /// one. Its frame is remembered for the next `show()`.
    func windowWillClose(_ notification: Notification) {
        search.query = ""
        ChatScreenState.shared.setOpen(false)
        let closing = window
        window = nil
        DispatchQueue.main.async { closing?.contentViewController = nil }
    }
}

/// The chat screen's song search: the desktop player's search, kept apart
/// from the player's own box so typing here doesn't open its search.
@MainActor
final class ChatSearch: ObservableObject {
    @Published var query = ""
    @Published private(set) var results: [PlayerSearchResult] = []
    @Published private(set) var status: DesktopPlayerModel.Status = .idle
    /// What Play next did with the last song: added, or why not.
    @Published private(set) var note: String?
    private let searcher: () -> any PlayerSearching
    private let playing: (PlayerSearchResult) -> Void
    private let queuing: (PlayerSearchResult) async -> Bool
    private let queueable: (PlayerSearchResult) -> Bool
    private let queued: () -> Void
    private var task: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    /// `searcher` and `play` default to the desktop player's; `queueNext`
    /// (and `canQueueNext`) to Music's Play Next (`MusicPlayNext`), which
    /// puts a song after the playing one without skipping to it.
    init(searcher: (() -> any PlayerSearching)? = nil, play: ((PlayerSearchResult) -> Void)? = nil,
         queueNext: ((PlayerSearchResult) async -> Bool)? = nil, canQueueNext: ((PlayerSearchResult) -> Bool)? = nil,
         afterQueueing: (() -> Void)? = nil, debounce: Int = 300) {
        self.searcher = searcher ?? { DesktopPlayerModel.shared.searcher }
        playing = play ?? { DesktopPlayerModel.shared.play($0) }
        queuing = queueNext ?? { result in
            guard let song = MusicPlayNext.song(for: result) else { return false }
            return await MusicPlayNext.insert(song) == .next
        }
        queueable = canQueueNext ?? { result in
            DesktopPlayerModel.shared.player == .appleMusic && MusicPlayNext.song(for: result) != nil
        }
        queued = afterQueueing ?? {
            // Up next shows it once Music's queue is read again.
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 700_000_000)
                DesktopPlayerModel.shared.refreshQueue()
            }
        }
        $query.removeDuplicates().debounce(for: .milliseconds(debounce), scheduler: DispatchQueue.main)
            .sink { [weak self] text in self?.run(text) }.store(in: &cancellables)
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    func run(_ raw: String) {
        task?.cancel()
        note = nil
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else {
            results = []
            status = .idle
            return
        }
        status = .searching
        let searcher = self.searcher()
        task = Task { [weak self] in
            do {
                let found = try await searcher.search(text)
                guard !Task.isCancelled else { return }
                self?.results = found
                self?.status = found.isEmpty ? .message("Nothing found for \u{201C}\(text)\u{201D}") : .idle
            } catch {
                guard !Task.isCancelled else { return }
                self?.results = []
                self?.status = .message(DesktopPlayerModel.words(for: error, player: searcher.kind))
            }
        }
    }

    /// Whether a result can be put next in Up next (Apple Music songs).
    func canQueueNext(_ result: PlayerSearchResult) -> Bool { queueable(result) }

    /// Puts a result after the song playing, without skipping to it; the
    /// search stays open for more.
    func queueNext(_ result: PlayerSearchResult) async {
        guard queueable(result) else { return }
        note = "Adding \u{201C}\(result.title)\u{201D}…"
        if await queuing(result) {
            note = "\u{201C}\(result.title)\u{201D} plays next"
            queued()
        } else {
            note = "Couldn\u{2019}t add \u{201C}\(result.title)\u{201D} to Up next"
        }
    }

    /// Plays a result and closes the search.
    func play(_ result: PlayerSearchResult) {
        playing(result)
        query = ""
        results = []
        status = .idle
    }
}

/// What the chat screen lists, worked out from the player's queue.
enum ChatScreen {
    /// The songs after the one playing, in order.
    static func upNext(_ queue: [PlayerQueueItem]) -> [PlayerQueueItem] {
        guard let now = queue.firstIndex(where: \.isCurrent) else { return [] }
        return Array(queue[(now + 1)...])
    }

    /// The songs that played before it, newest first.
    static func played(_ queue: [PlayerQueueItem]) -> [PlayerQueueItem] {
        guard let now = queue.firstIndex(where: \.isCurrent) else { return [] }
        return Array(queue[..<now].reversed())
    }

    /// A conversation's last line for a song in Up next: its artist, and
    /// how far off it is.
    static func detail(_ item: PlayerQueueItem, position: Int) -> String {
        let when = position == 0 ? "next" : position == 1 ? "after 1 song" : "after \(position) songs"
        return item.artist.isEmpty ? when : "\(item.artist) · \(when)"
    }

    /// The seek bar's label: m:ss.
    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        return "\(s / 60):" + String(format: "%02d", s % 60)
    }

    /// The sidebar folds to covers below this window width.
    static let compactWidth: CGFloat = 900
    static let sidebarWidth: CGFloat = 320
    static let compactSidebarWidth: CGFloat = 76

    /// A stand-in cover for a song with no artwork: a gradient picked from
    /// its title, so the same song keeps the same colours.
    static func hue(for text: String) -> Double {
        var hash: UInt64 = 1469598103934665603
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return Double(hash % 360) / 360
    }
}

