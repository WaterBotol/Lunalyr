import AppKit
import SwiftUI

/// What an opening knows of the video under it: the view it plays in, and
/// whether it plays in time. The players hold one and tell it each look
/// their sync loop takes.
@MainActor
final class MusicVideoOpeningLink {
    /// The video's own view, which grows with the square. Nil where the
    /// picture has other pieces about it at their own size (a YouTube video
    /// shown whole), or there is no player.
    weak var video: NSView?
    /// The last song's video as it stood when it was held, on its way out.
    var outgoing: (@MainActor () -> CGImage?)?
    /// The opening is over the video: nothing done to it is seen.
    var covers = false
    private var steady = MusicVideoOpening.Steadiness()
    private var source: MusicVideoSource?
    private var pushes = 0
    private var pushedAt = -Double.infinity

    func reset() {
        steady = .init()
        pushes = 0
        pushedAt = -.infinity
    }

    /// One look. Returns whether to put the video right at once: a small
    /// error is otherwise eased away over many seconds, or left, so as not to
    /// show; under the opening nothing shows.
    func note(_ sample: MusicVideoDrift.Sample, drift: Double?, of source: MusicVideoSource, at now: TimeInterval) -> Bool {
        if source != self.source { self.source = source; reset() }
        steady.note(playing: sample.videoPlaying, buffering: sample.buffering, drift: drift, at: now)
        guard covers, let drift, sample.videoPlaying, !sample.buffering, abs(drift) > MusicVideoOpening.Steadiness.drift,
              pushes < 3, now - pushedAt > 1.2 else { return false }
        pushes += 1
        pushedAt = now
        return true
    }

    func inStep(_ source: MusicVideoSource, at now: TimeInterval) -> Bool { self.source == source && steady.holds(at: now) }
}

/// Follows one surface's song through its opening. The wallpaper tells it
/// what it shows (`follow`); it looks at the song ten times a second while an
/// opening is up, and not at all otherwise.
@MainActor
final class MusicVideoOpeningRun: ObservableObject {
    /// What the wallpaper shows just now.
    struct Scene: Equatable {
        /// Nothing else has the screen (Karaoke, a Book page, the chat
        /// screen, a paused wallpaper).
        var allowed: Bool
        var track: NowPlayingMonitor.Track?
        /// The song's video, once found.
        var video: MusicVideoSource?
        /// There is none.
        var missing = false
        /// Another wallpaper is, or is about to be, what the song plays over:
        /// it opens on to that.
        var wallpaper = false
        /// The song's own cover, once in.
        var cover: NSImage?

        static func == (a: Self, b: Self) -> Bool {
            a.allowed == b.allowed && a.track == b.track && a.video == b.video && a.missing == b.missing && a.wallpaper == b.wallpaper && a.cover === b.cover
        }
    }

    /// The song's clock and words; tests give their own.
    struct Song {
        var position: @MainActor () -> Double
        var playing: @MainActor () -> Bool
        /// Where singing starts, in the same time as `position`; and whether
        /// words are up from the start.
        var words: @MainActor () -> (first: Double?, showing: Bool)
        var uptime: @MainActor () -> TimeInterval

        @MainActor static let live = Song(position: { NowPlayingMonitor.shared.playbackPosition() },
                                          playing: { NowPlayingMonitor.shared.isPlaying },
                                          words: {
                                              let lyrics = LyricsViewModel.shared
                                              guard lyrics.lines.isEmpty else {
                                                  let ahead = Settings.shared.lyricOffset + SongOffsets.shared.offset(for: lyrics.currentQuery)
                                                  return (OpeningTitle.firstSung(lyrics.lines).map { $0 - ahead }, false)
                                              }
                                              return (nil, !lyrics.plainLines.isEmpty)
                                          },
                                          uptime: { ProcessInfo.processInfo.systemUptime })
    }

    /// The opening is up, over the wallpaper.
    @Published private(set) var covers = false
    /// It has the middle of the screen: no words there meanwhile.
    @Published private(set) var centred = false
    /// A song has just begun and its cover is on its way: the corner's card
    /// waits, rather than starting to come in only to be covered.
    @Published private(set) var expected = false
    /// The words and the corner's card keep out of sight.
    var hidesWords: Bool { centred || expected }
    private var expecting: Task<Void, Never>?
    /// What it opens on to is a video, whose own strip over the menu bar is
    /// black (`MenuBarStripSource`); and the opening has reached that strip.
    @Published private(set) var onVideo = false
    @Published private(set) var reachedTop = false

    let stage = MusicVideoOpeningStage(frame: .zero)
    let link = MusicVideoOpeningLink()
    private let song: Song
    private var scene = Scene(allowed: false)
    /// The song an opening was considered for already.
    private var considered: NowPlayingMonitor.Track?
    private(set) var state: MusicVideoOpening.State?
    /// The way out is under way.
    private(set) var leaving = false
    private var video: MusicVideoSource?
    private var preparing: Task<Void, Never>?
    private var ending: Task<Void, Never>?
    private var timer: Timer?
    private var lastLook = 0.0
    /// The video last seen to have a picture on this surface, and since when.
    private var shown: (video: MusicVideoSource, at: TimeInterval)?
    /// Makes the card; the wallpaper knows its type and its size.
    var makeCard: (@MainActor (NowPlayingMonitor.Track, MusicVideoOpening.Pictures) -> MusicVideoOpeningStage.Card)?
    var size: @MainActor () -> (size: CGSize, scale: CGFloat) = { (.zero, 2) }
    /// How dark the wallpaper's own shades make a video, 0...1.
    var shade = 0.0
    /// Whether opening with a still picture for a video (Reduce Motion).
    var still = false { didSet { stage.still = still } }
    /// This surface draws the lyrics: only then do they need its middle.
    var drawsWords = true
    /// Ticks by itself; tests call `look` instead.
    var ticks = true

    init(song: Song? = nil) { self.song = song ?? .live }

    /// The wallpaper changed.
    func follow(_ next: Scene) {
        let was = scene
        scene = next
        guard next.allowed else { stop(); return }
        if next.track != was.track || !was.allowed {
            preparing?.cancel()
            preparing = nil
            if next.track != was.track {
                considered = nil
                link.reset()
                // Another song: the last one's cover goes at once, and its
                // colours stay until this one's are in.
                if covers, !leaving {
                    stage.clear()
                    state?.centred = false
                    state?.up = 0
                    video = nil
                    if centred { centred = false }
                }
                expect(next)
            }
        }
        guard let track = next.track else { leave(over: MusicVideoOpening.fadeOut); return }
        if next.missing, !next.wallpaper { unexpect(); leave(over: MusicVideoOpening.fadeOut); considered = track; return }
        guard considered != track, next.video != nil || next.wallpaper, let cover = next.cover else { return }
        let video = next.wallpaper ? nil : next.video
        considered = track
        // (A song joined in the middle, or found too late, has no opening.)
        guard (0...MusicVideoOpening.latestStart).contains(song.position()), let picture = cover.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            unexpect()
            leave(over: MusicVideoOpening.fadeOut)
            return
        }
        let screen = size(), last = still || covers ? nil : link.outgoing?(), shade = shade
        preparing = Task { [weak self] in
            let made = await Task.detached(priority: .userInitiated) { MusicVideoOpening.pictures(picture, for: screen.size, scale: screen.scale, last: last, shade: shade) }.value
            guard !Task.isCancelled, let self, let made, self.scene.allowed, self.scene.track == track else { return }
            self.begin(track, video: video, pictures: made)
        }
    }

    /// Holds the corner's card back for a moment where an opening is due.
    private func expect(_ next: Scene) {
        expecting?.cancel()
        expecting = nil
        let words = drawsWords ? song.words() : (first: nil, showing: false), at = song.position()
        let due = next.track != nil && considered == nil && (0...MusicVideoOpening.latestStart).contains(at)
            && MusicVideoOpening.takesMiddle(song: at, words: words.first, wordsShowing: words.showing)
        if expected != due { expected = due }
        guard due else { return }
        expecting = Task { [weak self] in
            // (Lyrics that come in meanwhile and start at once show at once.)
            for _ in 0..<12 {
                try? await Task.sleep(for: .seconds(MusicVideoOpening.expects / 12))
                guard !Task.isCancelled, let self, self.expected else { return }
                let words = self.drawsWords ? self.song.words() : (first: nil, showing: false)
                if !MusicVideoOpening.takesMiddle(song: self.song.position(), words: words.first, wordsShowing: words.showing) { break }
            }
            self?.expected = false
        }
    }
    private func unexpect() {
        expecting?.cancel()
        expecting = nil
        if expected { expected = false }
    }

    /// The video's layer has a picture.
    func videoShows(_ source: MusicVideoSource) { if shown?.video != source { shown = (source, song.uptime()) } }

    func begin(_ track: NowPlayingMonitor.Track, video: MusicVideoSource?, pictures: MusicVideoOpening.Pictures) {
        guard let card = makeCard?(track, pictures) else { return }
        let at = song.position(), words = drawsWords ? song.words() : (first: nil, showing: false)
        guard at <= MusicVideoOpening.latestStart + 0.5 else { leave(over: MusicVideoOpening.fadeOut); return }
        ending?.cancel()
        ending = nil
        leaving = false
        self.video = video
        let middle = MusicVideoOpening.takesMiddle(song: at, words: words.first, wordsShowing: words.showing)
        state = .init(centred: middle, lastSong: at, onVideo: video != nil)
        lastLook = song.uptime()
        link.covers = video != nil
        stage.begin(card, centred: middle)
        if !covers { covers = true }
        if centred != middle { centred = middle }
        unexpect()
        if onVideo != (video != nil) { onVideo = video != nil }
        if reachedTop { reachedTop = false }
        SongStartLog.note("opening: \(middle ? "cover" : "words first") at \(String(format: "%.1f", at)) s")
        guard ticks, timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// One look at the song and the video.
    func look() {
        guard var state, !leaving else { return }
        let now = song.uptime(), at = song.position(), playing = song.playing(), words = drawsWords ? song.words() : (first: nil, showing: false)
        if playing { state.up += min(0.5, max(0, now - lastLook)) }
        lastLook = now
        let moment = MusicVideoOpening.Moment(song: at, playing: playing, ready: ready(at: now), words: words.first, wordsShowing: words.showing)
        let step = MusicVideoOpening.step(state, moment)
        state.lastSong = at
        self.state = state
        switch step {
        case .none: break
        case .turn, .fade:
            // With nothing in the corner to open from, the soft cover fades.
            let beside = step == .fade
            guard !still, !beside || stage.opensBeside else { leave(over: MusicVideoOpening.fadeOut); return }
            SongStartLog.note("opening: \(beside ? "opens beside the words" : "turns") at \(String(format: "%.1f", at)) s")
            leaving = true
            stage.turn(video: video == nil ? nil : link.video)
            let first = beside ? MusicVideoOpening.Turn.opensAt : 0
            finish(after: MusicVideoOpening.Turn.length - first, words: beside ? 0 : MusicVideoOpening.Turn.wordsBack)
            // The window reaches the top of the screen about here.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(MusicVideoOpening.Turn.opensAt + 0.25 - first))
                if self?.leaving == true, self?.reachedTop == false { self?.reachedTop = true }
            }
        case .tuck:
            stage.tuck()
            self.state?.centred = false
            self.state?.tucked = state.up + MusicVideoOpening.tuckTime
            // (A word that is due already is not kept waiting.)
            let due = words.showing || words.first.map { at >= $0 - 0.3 } ?? false
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(due ? MusicVideoOpening.tuckedWordsDue : MusicVideoOpening.tuckedWordsBack))
                if self?.state?.centred == false, self?.centred == true { self?.centred = false }
            }
        case .giveUp:
            SongStartLog.note("opening: the video is not in step, going on without it")
            leave(over: MusicVideoOpening.fadeOut)
        }
    }

    private func ready(at now: TimeInterval) -> Bool {
        // (Another wallpaper has only to be up, its colours the new song's.)
        guard let video else { return (state?.up ?? 0) >= WallpaperMotion.surfaceFade }
        guard let shown, shown.video == video, now - shown.at >= WallpaperMotion.surfaceFade else { return false }
        return still || link.inStep(video, at: now)
    }

    /// Off the screen, softly.
    private func leave(over duration: Double) {
        guard covers, !leaving else { return }
        leaving = true
        if !reachedTop { reachedTop = true }
        stage.dissolve(over: duration)
        finish(after: duration, words: 0)
    }

    private func finish(after duration: Double, words: Double) {
        ending?.cancel()
        ending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(words))
            guard !Task.isCancelled else { return }
            if self?.centred == true { self?.centred = false }
            try? await Task.sleep(for: .seconds(max(0, duration - words) + 0.05))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }

    /// At once: the wallpaper is hidden or paused, or something else has the screen.
    func stop() {
        unexpect()
        preparing?.cancel()
        preparing = nil
        ending?.cancel()
        ending = nil
        timer?.invalidate()
        timer = nil
        state = nil
        leaving = false
        video = nil
        link.covers = false
        if reachedTop { reachedTop = false }
        guard covers || centred else { return }
        stage.end()
        if covers { covers = false }
        if centred { centred = false }
    }

    deinit { timer?.invalidate() }
}
