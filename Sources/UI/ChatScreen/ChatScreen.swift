import AppKit
import Combine
import SwiftUI

/// The chat screen: the wallpaper laid out like a chat app's desktop
/// screen (owner, 29-30 Nov), shown on a display whose wallpaper lyrics use
/// the Text messages layout. Up next is the list of conversations down the
/// left, the song playing is the conversation open, with its cover and
/// seek bar at the top, and the wallpaper itself (the music video, when
/// that is the wallpaper) fills the chat, the lyrics' thread over it. The
/// sidebar and header take clicks and typing the way the desktop player
/// does (`ChatChromeController`). It takes the structure of a chat app
/// only: no app's name, logo or icons.
@MainActor
final class ChatScreenState: ObservableObject {
    static let shared = ChatScreenState()
    /// The displays (`FloatingFrame.cachedKey`) whose wallpaper is the chat
    /// screen. While any is, the animated cover is looked up and Music's Up
    /// Next is read.
    @Published private(set) var displays: Set<String> = []
    var isShowing: Bool { !displays.isEmpty }
    private var cancellables: Set<AnyCancellable> = []

    private init() {
        guard !AppRuntime.isUnitTesting else { return }
        LyricStyles.shared.changes.map { _ in () }
            .merge(with: LunalyrExtras.shared.$karaoke.map { _ in () },
                   FloatingLyricsOptions.shared.objectWillChange.map { _ in () })
            .debounce(for: .milliseconds(100), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
        DispatchQueue.main.async { [weak self] in self?.refresh() }
    }

    /// Works out again whether any display shows it.
    func refresh() {
        update(displays: Set(LyricStyles.connectedDisplays().filter { ChatScreen.shows(display: $0) }))
    }

    func update(displays: Set<String>) {
        guard displays != self.displays else { return }
        let was = isShowing
        self.displays = displays
        Self.syncQueueReading()
        if isShowing, !was { DesktopPlayerModel.shared.refreshQueue() }
    }

    /// Music's Up Next is read while the desktop player's queue or the
    /// chat screen wants it.
    static func syncQueueReading() {
        MusicQueueReader.shared.wantedByPlayer = DesktopPlayerModel.shared.pane == .queue || shared.isShowing
    }
}

/// The chat screen's song search: the desktop player's search, kept apart
/// from the player's own box so typing here doesn't open its search.
@MainActor
final class ChatSearch: ObservableObject {
    /// The chat screen's: one search for every display.
    static let shared = ChatSearch()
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

/// What the chat screen lists, worked out from the player's queue, and
/// where its parts sit on a display.
enum ChatScreen {
    /// Whether `display`'s wallpaper is the chat screen: its desktop lyrics
    /// are shown in the Text messages layout, outside Karaoke mode.
    @MainActor static func shows(display: String) -> Bool {
        guard !LunalyrExtras.shared.karaoke, FloatingLyricsOptions.shared.choice(for: display).onDesktop else { return false }
        return LyricStyles.shared.style(for: .desktop, display: display).settings.lyricComposition == .textMessages
    }

    /// Whether the sidebar is shown (the hide button), for every display.
    static let sidebarKey = "custom.chatScreen.sidebar"
    static let headerHeight: CGFloat = 96

    /// Where the parts sit on a display `size` big, below `top` (the menu
    /// bar): the sidebar down the left (when shown), the header across the
    /// rest of the top, and the chat (the wallpaper and its lyrics) under it.
    struct Layout: Equatable {
        var sidebar: CGRect?
        var header: CGRect
        var pane: CGRect
        /// The sidebar folded to covers.
        var compact: Bool
    }

    static func layout(in size: CGSize, top: CGFloat, sidebarShown: Bool) -> Layout {
        let compact = size.width < compactWidth
        let side = sidebarShown ? (compact ? compactSidebarWidth : sidebarWidth) : 0
        let top = max(0, min(top, size.height))
        let sidebar = sidebarShown ? CGRect(x: 0, y: top, width: side, height: max(0, size.height - top)) : nil
        let width = max(0, size.width - side)
        let header = CGRect(x: side, y: top, width: width, height: min(headerHeight, size.height - top))
        let pane = CGRect(x: side, y: header.maxY, width: width, height: max(0, size.height - header.maxY))
        return Layout(sidebar: sidebar, header: header, pane: pane, compact: compact)
    }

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

