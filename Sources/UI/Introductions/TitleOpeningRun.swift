import AppKit
import SwiftUI

/// Follows one surface's songs through their titles (`TitleOpening`). The wallpaper tells it what it shows (`follow`); it looks
/// at the song ten times a second while a title is due or up, and not at all otherwise.
@MainActor
final class TitleOpeningRun: ObservableObject {
    /// What the wallpaper shows just now.
    struct Scene: Equatable {
        /// Songs open on their title, and nothing else has the screen.
        var allowed: Bool
        var track: NowPlayingMonitor.Track?
        /// The song's own colour, once its cover is in, sRGB.
        var colour: SIMD3<Double>?
        /// How bright the wallpaper is.
        var behind = 0.0
    }

    /// A title is due or up: no words meanwhile, nor the corner's card.
    @Published private(set) var holds = false
    let stage = TitleOpeningStage(frame: .zero)
    private let song: MusicVideoOpeningRun.Song
    private var scene = Scene(allowed: false)
    /// When the song changed, while its title is still to come.
    private(set) var waiting: TimeInterval?
    private(set) var state: TitleOpening.State?
    /// The title has gone or is going: when the lyrics show again, in the song's time, and where the song was at the last look.
    private var returns: Double?, lastSong = 0.0
    /// Where in the song its title went: the dots of the break before the first line are not brought on for the moment that is left of it.
    private(set) var left: Double?
    private var timer: Timer?, lastLook = 0.0
    /// How strong the music is, 0 to 1; nil: nobody is listening to it.
    var energy: @MainActor () -> Double? = { nil }
    var still = false { didSet { stage.still = still } }
    var scale: CGFloat = 2 { didSet { stage.scale = scale } }
    /// This surface draws the lyrics: only then does it make room for them.
    var drawsWords = true
    /// Ticks by itself; tests call `look` instead.
    var ticks = true

    init(song: MusicVideoOpeningRun.Song? = nil) { self.song = song ?? .live }

    private var words: (first: Double?, showing: Bool) { drawsWords ? song.words() : (nil, false) }

    func follow(_ next: Scene) {
        let was = scene
        scene = next
        guard next.allowed else { stop(); return }
        if next.track != was.track || !was.allowed {
            // (The wallpaper coming back in the middle of a song is no new song.)
            if state != nil { go(over: TitleOpening.goesAtOnce) }
            waiting = nil; returns = nil; left = nil
            let at = song.position()
            guard next.track != nil, (0...MusicVideoOpening.latestStart).contains(at), TitleOpening.fits(song: at, words: words.first, wordsShowing: words.showing) else { show(); rest(); return }
            waiting = song.uptime(); lastLook = song.uptime()
            if !holds { holds = true }
            tick()
        } else if let colour = next.colour, colour != was.colour, state != nil { stage.recolour(colour) }
    }

    /// One look at the song.
    func look() {
        let now = song.uptime(), at = song.position(), words = words, playing = song.playing()
        defer { lastLook = now; lastSong = at }
        if let due = returns {
            // (Also where the song is somewhere else now.)
            if at >= due || abs(at - lastSong) > 1 || !playing || words.showing { show(); rest() }
            return
        }
        if let since = waiting, let track = scene.track {
            guard TitleOpening.fits(song: at, words: words.first, wordsShowing: words.showing) else { waiting = nil; show(); rest(); return }
            guard TitleOpening.starts(waited: now - since, wordsKnown: words.first != nil, colourKnown: scene.colour != nil) else { return }
            waiting = nil
            let look = TitleOpening.Look(track.title, track.artist)
            guard TitleOpeningStage.draws(track.title, look) else { show(); rest(); return }
            state = .init(lastSong: at)
            stage.begin(.init(title: track.title, artist: track.artist, look: look, colour: scene.colour, behind: scene.behind))
            SongStartLog.note("opening: title at \(String(format: "%.1f", at)) s")
            return
        }
        guard var state else { rest(); return }
        if playing { state.up += min(0.5, max(0, now - lastLook)) }
        let over = TitleOpening.isOver(state, .init(song: at, playing: playing, words: words.first, wordsShowing: words.showing))
        state.lastSong = at; self.state = state
        if over {
            // (A word that is due already is not kept waiting.)
            go(over: words.showing || words.first.map { at >= $0 - TitleOpening.wordsLead } ?? false ? TitleOpening.goesAtOnce : TitleOpening.goes)
            left = at
            returns = TitleOpening.returns(for: words.first.flatMap { $0 > at ? $0 : nil }, from: at); return
        }
        // (With nobody listening it breathes by itself.)
        if !still { stage.light(energy() ?? 0.35 + 0.25 * sin(now * 1.3)) }
    }

    private func go(over time: Double) {
        state = nil
        stage.leave(over: time)
    }
    private func show() { returns = nil; if holds { holds = false } }

    private func tick() {
        guard ticks, timer == nil else { return }
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }
        timer.tolerance = 0.02
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
    private func rest() { timer?.invalidate(); timer = nil }

    /// At once: the wallpaper is hidden or paused, or something else has the screen.
    func stop() {
        rest(); waiting = nil
        if state != nil || holds { stage.end() }
        state = nil; left = nil; show()
    }

    deinit { timer?.invalidate() }
}
