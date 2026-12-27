import AppKit
import Combine
import SwiftUI

/// State behind the desktop player: which player searches and plays, what
/// was typed, and what came back.
@MainActor
final class DesktopPlayerModel: ObservableObject {
    static let shared = DesktopPlayerModel()
    static let playerKey = "custom.desktopPlayer.player"
    /// "remaining" or "total": what the seek bar's right-hand label shows.
    static let timeModeKey = "custom.desktopPlayer.timeMode"
    /// Players installed on this Mac, looked up once.
    static let installed: Set<PlayerKind> = PlayerOptions.installedPlayers

    enum Status: Equatable {
        case idle, searching
        case message(String)
    }

    /// What the card's right-hand column shows: the song, the search, or the queue.
    enum Pane: Equatable {
        case song, search, queue
    }

    /// The player the search box and the queue talk to.
    @Published var player: PlayerKind {
        didSet {
            guard player != oldValue else { return }
            defaults.set(player.rawValue, forKey: Self.playerKey)
            results = []
            status = .idle
            runSearch()
        }
    }
    @Published var query = ""
    /// The search or the queue opened over the song's column. Shared by the
    /// panel and its hit mask (a separate render), so both see the same card.
    @Published var pane: Pane = .song {
        didSet {
            guard !isPreview, pane != oldValue else { return }
            ChatScreenState.syncQueueReading()
        }
    }
    @Published private(set) var results: [PlayerSearchResult] = [] {
        didSet { if results != oldValue { selection = 0 } }
    }
    /// The result Return plays; ↑ and ↓ move it.
    @Published private(set) var selection = 0
    /// The seek bar's right-hand label: time left (true) or the song's length.
    @Published var showsRemaining: Bool {
        didSet { if showsRemaining != oldValue { defaults.set(showsRemaining ? "remaining" : "total", forKey: Self.timeModeKey) } }
    }
    /// Moves on each time shuffle is switched or the playlist changes, so the
    /// shuffle note shows on the next reveal only, not on every one.
    @Published private(set) var shuffleNoteToken = 0
    private var shuffleNoteShown = 0
    /// What the strip shows: songs that played, the one playing, what is next.
    @Published private(set) var queue: [PlayerQueueItem] = []
    /// Shuffle is on, so the order of what comes next is not known.
    @Published private(set) var shuffleOn = false
    /// What comes next is Music's own Up Next, in the order it will play
    /// (shuffle included), not the playlist's order.
    @Published private(set) var showsUpNext = false
    private var history: [PlayerQueueItem] = []
    private var fetched: [PlayerQueueItem] = []
    /// Music's Up Next after the playing song (`MusicQueueReader`).
    private var upNext: [QueuedTrack] = []
    /// The last Up Next read: while a new song's is being read, the one
    /// before it, less the song that started, stands in.
    private var lastUpNext: [QueuedTrack] = []
    /// The song it was read for (its key).
    private var lastUpNextOf: String?
    private var lastTrack: NowPlayingMonitor.Track?
    /// The song playing. The monitor says so just before its own `current`
    /// changes: read there, the queue was put together for the last song.
    private var playing: NowPlayingMonitor.Track?
    private var historyCount = 0
    @Published private(set) var status: Status = .idle {
        didSet { statusRevision &+= 1 }
    }
    /// Moves on with every change of `status`, so each is read out once.
    private(set) var statusRevision = 0
    /// A short note over the strip about the song just picked: that it
    /// plays alone and why, or that it could not be played. Shown once per
    /// `playNoteToken`; the status line under a search is not on screen
    /// once a song is picked.
    @Published private(set) var playNote: String?
    @Published private(set) var playNoteToken = 0
    /// Speaks to VoiceOver; tests listen in.
    var announce: (String) -> Void = LunalyrExtras.announceToVoiceOver
    /// Something the player reads out: a note (by `playNoteToken`) or a
    /// search's outcome (by `statusRevision`).
    enum Spoken: Equatable {
        case note(Int)
        case status(Int)
    }
    private var lastNoteSpoken: Int?
    private var lastStatusSpoken: Int?
    private var lastWords: (text: String, at: Double)?
    /// The same words again within this many seconds are not read twice.
    static let repeatWindow = 2.0
    private let defaults: UserDefaults
    private var searchTask: Task<Void, Never>?
    private var queueTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []
    /// A preview's model: holds made-up songs, never searches, reads the
    /// queue or plays anything.
    let isPreview: Bool
    private let monitor: NowPlayingMonitor
    private let readQueue: @MainActor (PlayerKind) async throws -> PlayerQueueSnapshot

    /// (Tests bring a monitor, an Up Next and a queue of their own.)
    init(defaults: UserDefaults = .standard, preview: Bool = false, monitor: NowPlayingMonitor = .shared,
         upNext: AnyPublisher<[QueuedTrack], Never>? = nil,
         readQueue: @escaping @MainActor (PlayerKind) async throws -> PlayerQueueSnapshot = { try await $0.searcher.queue() }) {
        self.defaults = defaults
        self.monitor = monitor
        self.readQueue = readQueue
        isPreview = preview
        player = PlayerKind(rawValue: defaults.string(forKey: Self.playerKey) ?? "") ?? .appleMusic
        showsRemaining = defaults.string(forKey: Self.timeModeKey) != "total"
        guard !preview else { return }
        $query.removeDuplicates().debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.runSearch() }.store(in: &cancellables)
        // Songs that finish are remembered, in the order they played.
        monitor.$current.sink { [weak self] track in self?.noteTrack(track) }
            .store(in: &cancellables)
        // The strip follows the song.
        monitor.$current.map { $0?.persistentID ?? $0.map { "\($0.title)|\($0.artist)" } }
            .removeDuplicates().dropFirst()
            .debounce(for: .milliseconds(500), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshQueue()
            }.store(in: &cancellables)
        // What Music says plays next, when it is read.
        (upNext ?? MusicQueueReader.shared.$upNext.eraseToAnyPublisher()).removeDuplicates()
            .sink { [weak self] tracks in
                guard let self else { return }
                self.upNext = tracks
                if !tracks.isEmpty { self.lastUpNext = tracks; self.lastUpNextOf = self.playing.map { PlayerFaces.Song($0).key } }
                self.recompose()
            }.store(in: &cancellables)
    }

    var searcher: any PlayerSearching { player.searcher }

    /// The player that is actually playing: the strip shows its songs, whatever
    /// the search is pointed at. Falls back to the search's player when none is.
    var playingKind: PlayerKind { monitor.activePlayer ?? player }
    private var queueKind: PlayerKind?

    /// Whether the player should stay on screen without the pointer: a search
    /// is typed, or it was opened from the keyboard.
    var isPinned: Bool { isSearching || openedFromKeyboard }

    /// Opened from the keyboard (the shortcut or the menu bar's Search and
    /// Queue…), not by hovering: it stays up with the keyboard until Esc, a
    /// song is picked, another window takes the keyboard, or the shortcut
    /// again.
    @Published private(set) var openedFromKeyboard = false
    /// Moves on each time the search should take the keyboard.
    @Published private(set) var searchFocusRequest = 0

    /// The shortcut and the menu bar: shows the player on the display with
    /// the pointer, with the search ready to type in; a second press closes it.
    func openFromKeyboard() {
        guard !isPreview else { return }
        if openedFromKeyboard {
            endKeyboardOpen()
            ControlPanelController.shared.releaseKeyboard()
            return
        }
        // With the hover player off there is no player to open: say how to
        // get one, in the HUD and to VoiceOver, rather than doing nothing (N6).
        if let refusal = Self.keyboardRefusal(showsOnHover: DesktopOptions.shared.showsControlsOnHover) {
            LunalyrExtras.shared.post(refusal, symbol: "magnifyingglass")
            return
        }
        openedFromKeyboard = true
        guard let display = HoverState.shared.pinForKeyboard(),
              ControlPanelController.shared.giveKeyboard(to: display) else {
            openedFromKeyboard = false
            return
        }
        pane = .search
        searchFocusRequest += 1
    }

    /// Why the shortcut can't open the player, or nil when it can.
    nonisolated static func keyboardRefusal(showsOnHover: Bool) -> String? {
        showsOnHover ? nil : "Turn on Player on the desktop in Settings › App to use this shortcut"
    }

    func endKeyboardOpen() {
        if openedFromKeyboard { openedFromKeyboard = false }
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    /// The column shows the search: opened, or something is typed.
    var showsSearch: Bool { pane == .search || isSearching }
    var showsQueue: Bool { pane == .queue && !isSearching }

    /// Search or queue, from the transport's buttons: a second press closes it.
    func toggle(_ wanted: Pane) {
        if wanted == .search, isSearching { pane = .search; return }
        pane = pane == wanted ? .song : wanted
    }

    /// Esc, and the player going away with nothing typed: back to the song.
    func closePane() {
        guard !isSearching else { return }
        pane = .song
        endKeyboardOpen()
    }

    /// Previews only: made-up songs and results, set straight in.
    func loadPreview(queue: [PlayerQueueItem], shuffle: Bool, results: [PlayerSearchResult] = [], selection: Int = 0,
                     status: Status = .idle, query: String = "", pane: Pane = .song, playNote: String? = nil) {
        guard isPreview else { return }
        fetched = queue
        self.queue = queue
        shuffleOn = shuffle
        self.query = query
        self.results = results
        self.selection = selection
        self.status = status
        self.pane = pane
        self.playNote = playNote
    }

    func runSearch() {
        guard !isPreview else { return }
        searchTask?.cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else {
            results = []
            status = .idle
            return
        }
        status = .searching
        let searcher = self.searcher
        searchTask = Task { [weak self] in
            do {
                let found = try await searcher.search(text)
                guard !Task.isCancelled else { return }
                self?.results = found
                self?.status = found.isEmpty ? .message("Nothing found for \u{201C}\(text)\u{201D}") : .idle
            } catch {
                guard !Task.isCancelled else { return }
                self?.results = []
                self?.status = .message(Self.words(for: error, player: searcher.kind))
            }
        }
    }

    private func noteTrack(_ track: NowPlayingMonitor.Track?) {
        let kind = monitor.activePlayer
        defer { lastTrack = track; lastKind = kind }
        playing = track
        turned(from: lastTrack, to: track)
        guard let previous = lastTrack, let track,
              Self.belongsInHistory(previous: previous, from: lastKind, next: track, in: kind) else { return }
        if let skip = skipping {
            if Date() > skip.until {
                skipping = nil
            } else {
                if track.title == skip.to.title && track.artist == skip.to.artist { skipping = nil }
                // Songs passed on the way to an Up Next song never played.
                if !(previous.title == skip.from.title && previous.artist == skip.from.artist) { return }
            }
        }
        historyCount += 1
        history.append(PlayerQueueItem(id: "h-\(historyCount)", title: previous.title, artist: previous.artist,
                                       album: previous.album, duration: previous.duration, index: 0, persistentID: previous.persistentID))
        if history.count > 24 { history.removeFirst(history.count - 24) }
        recompose()
    }

    /// The songs either side of the one playing, for the cards a swipe
    /// brings: kept from song to song, whether or not the player shows.
    private func turned(from previous: NowPlayingMonitor.Track?, to track: NowPlayingMonitor.Track?) {
        guard let track, !track.isStream, !track.isAdvert else { return }
        let faces = PlayerFaces.shared, song = PlayerFaces.Song(track)
        // (Another release of the same name moves no card, but has its own cover.)
        guard faces.playing?.key != song.key else { faces.plays(song); return }
        // (Another player's songs are not before this one's.)
        faces.plays(song, afresh: lastKind != nil && monitor.activePlayer != nil && lastKind != monitor.activePlayer)
        // Gone back to, a song is followed by the one it was gone back from,
        // until Up Next is read again. (Where it was read: the list is not to
        // show an Up Next of one song that nobody read.)
        if faces.wentBack, let previous {
            let then = lastUpNextOf == PlayerFaces.Song(previous).key ? lastUpNext : lastUpNext.firstIndex { $0.matches(previous) }.map { Array(lastUpNext[($0 + 1)...]) }
            if let then {
                lastUpNext = [track, previous].map { QueuedTrack(title: $0.title, artist: $0.artist, album: $0.album ?? "", duration: $0.duration, genre: $0.genre, identifier: nil, isCurrent: false) } + then
                lastUpNextOf = nil
            }
        }
        // The list's mark goes with it now, not when the list is next read.
        if let row = row(of: song.key) { fetched = fetched.enumerated().map { var copy = $1; copy.isCurrent = $0 == row; return copy } }
        recompose()
    }

    private func row(of song: String) -> Int? {
        PlayerSleeves.row(of: song, in: fetched).flatMap { PlayerFace.key(title: fetched[$0].title, artist: fetched[$0].artist) == song ? $0 : nil }
    }

    /// The song before `song` where a list is played in its own order; nil
    /// where that order is not the list's. (Not the row above it in `queue`:
    /// after going back, that is the song gone back from.)
    func listed(before song: String) -> PlayerQueueItem? {
        guard !shuffleOn, let row = row(of: song), row > 0 else { return nil }
        return fetched[row - 1]
    }

    /// A click on an Up Next song skips through the songs before it: from
    /// the song that was playing to the one clicked, until `until`.
    private var skipping: (from: (title: String, artist: String), to: (title: String, artist: String), until: Date)?

    /// The player `lastTrack` came from.
    private var lastKind: PlayerKind?

    /// Only Music's own songs go into the strip's history, and only when the
    /// next song is Music's too: a Spotify or web song's id means nothing to
    /// Music, and clicking it would only fail.
    nonisolated static func belongsInHistory(previous: NowPlayingMonitor.Track, from previousKind: PlayerKind?,
                                             next: NowPlayingMonitor.Track, in kind: PlayerKind?) -> Bool {
        guard !previous.title.isEmpty, !(previous.title == next.title && previous.artist == next.artist),
              previousKind == .appleMusic, kind == .appleMusic || kind == nil else { return false }
        return true
    }

    /// History first (what really played, in order), then the song playing,
    /// then what comes next: Music's Up Next when it is read, else what the
    /// playlist says.
    private func recompose() {
        let music = playingKind == .appleMusic
        let upNextItems = music
            ? Self.upNextItems(Self.upNextNow(read: upNext, last: lastUpNext, playing: playing),
                               playlist: fetched)
            : []
        showsUpNext = !upNextItems.isEmpty
        let nowIndex = fetched.firstIndex(where: \.isCurrent)
        let now: PlayerQueueItem
        if let nowIndex {
            now = fetched[nowIndex]
        } else if !upNextItems.isEmpty, let track = playing {
            // Playing something outside the library (no playlist to read):
            // Up Next still says what follows it.
            now = PlayerQueueItem(id: "now", title: track.title, artist: track.artist, album: track.album, duration: track.duration, index: 0, isCurrent: true,
                                  persistentID: track.persistentID)
        } else {
            queue = fetched
            return
        }
        let after = upNextItems.isEmpty ? nowIndex.map { Array(fetched[($0 + 1)...]) } ?? [] : upNextItems
        var before = Array(history.suffix(24)).filter { $0.persistentID == nil || $0.persistentID != now.persistentID }
        // As many before as after: where less has played than is queued, the
        // playlist's own earlier songs fill in the older end.
        let missing = after.count - before.count
        if missing > 0, let nowIndex {
            let known = Set(before.compactMap(\.persistentID))
            let earlier = fetched[..<nowIndex].filter { $0.persistentID.map { !known.contains($0) } ?? true }
            before = Array(earlier.suffix(missing)) + before
        }
        queue = before + [now] + after
    }

    /// Up Next for the song playing: the latest read, or while that is
    /// empty (the song just changed, the read is on its way), the read
    /// before it from after the song now playing, when that song is in it
    /// (the next one, or one skipped to further on).
    nonisolated static func upNextNow(read: [QueuedTrack], last: [QueuedTrack],
                                      playing: NowPlayingMonitor.Track?) -> [QueuedTrack] {
        guard read.isEmpty else { return read }
        guard let playing, let index = last.firstIndex(where: { $0.matches(playing) }) else { return [] }
        return Array(last[(index + 1)...])
    }

    /// Up Next as queue rows: each knows how far ahead it is, and carries
    /// the library ID of the same song in the playlist read, when there is
    /// one (title, artist and album match: with the first two alone it was
    /// some other release's, and so was the cover read by it).
    nonisolated static func upNextItems(_ tracks: [QueuedTrack], playlist: [PlayerQueueItem]) -> [PlayerQueueItem] {
        let n = LyricQuery.normalize
        func song(_ title: String, _ artist: String, _ album: String?) -> String { "\(n(title))|\(n(artist))|\(ArtworkProvider.release(album))" }
        let ids = Dictionary(playlist.filter { $0.album != nil }.compactMap { item in item.persistentID.map { (song(item.title, item.artist, item.album), $0) } },
                             uniquingKeysWith: { first, _ in first })
        // A row keeps its id as songs move up, so the list slides rather
        // than redrawing: Music's item id, or the song, counted when repeated.
        var seen: [String: Int] = [:]
        return tracks.enumerated().map { offset, track in
            let key = track.identifier ?? "\(track.title)|\(track.artist)"
            let repeats = seen[key, default: 0]
            seen[key] = repeats + 1
            return PlayerQueueItem(id: "u-\(key)" + (repeats > 0 ? "-\(repeats)" : ""),
                            title: track.title, artist: track.artist, album: track.album, duration: track.duration, index: 0,
                            persistentID: ids[song(track.title, track.artist, track.album)], upNextStep: offset + 1)
        }
    }

    /// Reloads the strip: the songs before this one, this one, the songs after.
    func refreshQueue() {
        guard !isPreview else { return }
        queueTask?.cancel()
        let searcher = playingKind.searcher, readQueue = readQueue
        if queueKind != searcher.kind { queue = []; fetched = []; queueKind = searcher.kind }
        queueTask = Task { [weak self] in
            do {
                let snapshot = try await readQueue(searcher.kind)
                let items = snapshot.items
                guard !Task.isCancelled, let self else { return }
                // A player between two songs answers with nothing; keep what
                // the strip already shows rather than emptying it.
                if items.isEmpty, !self.fetched.isEmpty { return }
                if snapshot.shuffle != self.shuffleOn || Self.playlistChanged(from: self.fetched, to: items) {
                    self.shuffleNoteToken += 1
                }
                self.shuffleOn = snapshot.shuffle
                self.fetched = items
                self.recompose()
                self.status = self.queue.isEmpty && !self.isSearching
                    ? .message(Self.emptyQueueMessage(for: searcher.kind))
                    : .idle
            } catch {
                guard !Task.isCancelled, let self else { return }
                if self.queue.isEmpty { self.status = .message(Self.words(for: error, player: searcher.kind)) }
            }
        }
    }

    /// ↑ / ↓ in the results.
    func moveSelection(by step: Int) {
        guard !results.isEmpty else { return }
        selection = min(max(selection + step, 0), results.count - 1)
    }

    /// Return in the search: the selected result.
    func playSelection() {
        guard results.indices.contains(selection) else { return }
        play(results[selection])
    }

    /// Whether the shuffle note should show on this reveal: once per change.
    func takeShuffleNote() -> Bool {
        guard shuffleOn, !showsUpNext, shuffleNoteToken != shuffleNoteShown else { return false }
        shuffleNoteShown = shuffleNoteToken
        return true
    }

    /// Whether a fresh read of the playlist window is a different playlist:
    /// a position both reads cover holds a different song, or the two
    /// windows share no song at all.
    nonisolated static func playlistChanged(from old: [PlayerQueueItem], to new: [PlayerQueueItem]) -> Bool {
        guard !old.isEmpty, !new.isEmpty else { return old.isEmpty != new.isEmpty }
        let before = Dictionary(old.map { ($0.index, $0.persistentID ?? "\($0.title)|\($0.artist)") },
                                uniquingKeysWith: { first, _ in first })
        var overlap = false
        for item in new {
            guard let was = before[item.index] else { continue }
            overlap = true
            if was != (item.persistentID ?? "\(item.title)|\(item.artist)") { return true }
        }
        return !overlap
    }

    /// The strip item a press on Next can slide to before the player
    /// answers: only for Music with shuffle off, where what comes next is
    /// known; never a guess.
    nonisolated static func optimisticNext(queue: [PlayerQueueItem], shuffleOn: Bool, kind: PlayerKind?) -> String? {
        guard kind == .appleMusic, !shuffleOn, let now = queue.firstIndex(where: \.isCurrent),
              now + 1 < queue.count, queue[now + 1].isPlayable else { return nil }
        return queue[now + 1].id
    }

    func play(_ result: PlayerSearchResult) {
        guard !isPreview else { return }
        let searcher = self.searcher
        perform(searcher) { try await searcher.playNoting(result) }
        if case .spotifySearch = result.target { return }
        collapseAfterPlaying()
    }

    func play(_ item: PlayerQueueItem) {
        guard item.isPlayable, !isPreview else { return }
        let searcher = playingKind.searcher
        // The strip moves to the song at once; the player catches up after.
        // It plays inside the playlist that is playing, which carries on after it.
        if let steps = item.upNextStep, steps > 1, let playing = monitor.current {
            skipping = ((playing.title, playing.artist), (item.title, item.artist), Date().addingTimeInterval(8))
        }
        if item.upNextStep != nil {
            // Up Next moves on as Music skips; until then only the mark moves.
            queue = queue.map { var copy = $0; copy.isCurrent = $0.id == item.id; return copy }
        } else if fetched.contains(where: { $0.id == item.id }) {
            fetched = fetched.map { var copy = $0; copy.isCurrent = $0.id == item.id; return copy }
            recompose()
        }
        perform(searcher) { try await searcher.playQueueItemNoting(item) }
        Task { [weak self] in
            for delay in [900, 2500, 5000] as [UInt64] {
                try? await Task.sleep(nanoseconds: delay * 1_000_000)
                self?.refreshQueue()
            }
        }
    }

    private func collapseAfterPlaying() {
        query = ""
        results = []
        endKeyboardOpen()
        pane = .song
    }

    private func perform(_ searcher: any PlayerSearching, _ work: @escaping @Sendable () async throws -> String?) {
        Task { [weak self] in
            do {
                self?.showPlayNote(try await work())
            } catch {
                let words = Self.words(for: error, player: searcher.kind)
                self?.status = .message(words)
                self?.showPlayNote(words)
            }
        }
    }

    /// Reads `text` to VoiceOver once for `event`. Every display draws its
    /// own player on this one model, and each used to read the note and the
    /// search's outcome out, so VoiceOver said them once per display
    /// (review 2, #3). The same words within `repeatWindow` are read once
    /// too: a song that can't be played puts them in both the status line
    /// and the note.
    func speak(_ text: String, for event: Spoken, at now: Double = CACurrentMediaTime()) {
        switch event {
        case .note(let token):
            guard lastNoteSpoken != token else { return }
            lastNoteSpoken = token
        case .status(let revision):
            guard lastStatusSpoken != revision else { return }
            lastStatusSpoken = revision
        }
        if let last = lastWords, last.text == text, now - last.at >= 0, now - last.at < Self.repeatWindow { return }
        lastWords = (text, now)
        announce(text)
    }

    /// Seconds a play note stays on record: longer than the strip shows it.
    static let playNoteLife: UInt64 = 9

    private func showPlayNote(_ text: String?) {
        guard let text else { return }
        playNote = text
        playNoteToken += 1
        let token = playNoteToken
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.playNoteLife * 1_000_000_000)
            if self?.playNoteToken == token { self?.playNote = nil }
        }
    }

    /// Under an empty strip. Only Music shares what plays next.
    nonisolated static func emptyQueueMessage(for kind: PlayerKind) -> String {
        kind == .appleMusic ? "Nothing is playing." : "\(kind.shortName) doesn\u{2019}t share what plays next."
    }

    /// The players the switch offers: Music and Spotify where installed, a
    /// local-file player while it runs, a browser once a web player was seen
    /// in it -- and always the one playing and the one selected. Only
    /// followed players, which are the only ones Lunalyr may talk to.
    nonisolated static func switchKinds(installed: Set<PlayerKind>, running: Set<PlayerKind>, followed: [PlayerKind],
                                        webSeen: Set<PlayerKind>, active: PlayerKind?, selected: PlayerKind) -> [PlayerKind] {
        PlayerKind.allCases.filter { kind in
            if kind == active || kind == selected { return true }
            guard followed.contains(kind) else { return false }
            switch kind.family {
            case .musicApp: return installed.contains(kind)
            case .localFiles: return installed.contains(kind) && running.contains(kind)
            case .browser: return running.contains(kind) && webSeen.contains(kind)
            }
        }
    }

    nonisolated static func words(for error: Error, player: PlayerKind) -> String {
        switch error as? PlayerSearchError {
        case .unsupported: return "\(player.shortName) has no search Lunalyr can use."
        case .notRunning: return "Open \(player.displayName) first, then try again."
        case .blocked: return "Allow Lunalyr to control \(player.displayName) in System Settings \u{203A} Privacy & Security \u{203A} Automation."
        default: return "\(player.displayName) did not answer. Try again."
        }
    }
}
