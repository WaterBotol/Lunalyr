import SwiftUI

// MARK: - Clock

/// Playback position as the lyrics see it.
///
/// Music only reports where it is every couple of seconds, and each report
/// carries tens of milliseconds of AppleScript round-trip error. Used raw,
/// every re-anchor jumped every word mid-entrance. This follows the reported
/// position by bending the rate a few per cent instead, and adopts a real
/// jump (a seek, a new song, a large offset change) at once -- reporting it,
/// so the lyric layer can cross-fade rather than cut.
@MainActor
final class LyricClock {
    static let shared = LyricClock()
    struct Jump: Equatable {
        let from: Double
        let to: Double
        let wall: Double
    }
    private var state = VCLyricClock()
    private(set) var lastJump: Jump?

    /// Every display and the settings preview evaluate this; a repeated or
    /// slightly older wall time returns the current value unchanged.
    func time(wall: Double, raw: Double, playing: Bool) -> Double {
        let before = state.valid != 0 ? state.time : raw
        if vc_lyric_clock_advance(&state, wall, raw, playing ? 1 : 0) != 0 {
            lastJump = Jump(from: before, to: state.time, wall: wall)
        }
        return state.time
    }
}

// MARK: - Scene memory

/// What the lyric layer is showing. Compared frame to frame, so a change of
/// song or lyric source, or a seek, cross-fades instead of cutting.
struct LyricSceneKey: Equatable {
    enum Kind: Equatable { case idle, loading, plain, missing, synced }
    var kind: Kind
    /// Hash of title and artist.
    var track: Int
    var fingerprint: Int

    static func fingerprint(_ lines: [LyricsFetcher.Line], plain: [String]) -> Int {
        var hasher = Hasher()
        hasher.combine(lines.count)
        hasher.combine(plain.count)
        if let first = lines.first { hasher.combine(first.start); hasher.combine(first.text) }
        if let last = lines.last { hasher.combine(last.end); hasher.combine(last.text) }
        hasher.combine(plain.first)
        return hasher.finalize()
    }
}

/// The data one lyric scene is drawn from, captured by value so an outgoing
/// scene can finish fading after the model has moved on.
struct LyricSceneContent {
    var lines: [LyricsFetcher.Line] = []
    /// Where they were before the song's breaks were put in as lines (`LyricRests.Song.rows`).
    var rows: [Int]? = nil
    var romanized: [Int: [LyricsFetcher.Word]] = [:]
    /// Lines translated on this Mac, for lines the source left untranslated.
    var machineTranslations: [Int: String] = [:]
    var plainLines: [String] = []
    var title = ""
    var artist = ""
    var album = ""
    /// The song's cover as the wallpaper has it, for the opening title.
    var artwork: NSImage?
    /// Its animated cover, for the opening title (`OpeningTitleCard.motionCover`).
    var motionCover: URL?
    /// The song's own cover is still being fetched (`NowPlayingMonitor.awaitsArtwork`).
    var coverPending = false
    /// The song time Lunalyr first saw this song at (0 from its start), for
    /// the opening title (`OpeningTitle`): an outgoing scene keeps its own.
    var joined = 0.0
    var notFoundAt: Date?
    var idleSince: Date?
    var duration: Double = 0
    /// The song's seed, for its credits: an outgoing scene keeps its own.
    var seed = 0
    /// Where the voice rests, for the interlude dots: an outgoing scene
    /// keeps its own, so a skip during an intro fades it out.
    var vocalWindows: [VCVocalWindow] = []
    /// Wall time the lyrics started loading, for the loading notice.
    var loadingSince: Double?
    /// No lyrics were found while the Mac was offline.
    var offline = false
    /// The layout the scene is drawn in, and the mood it was shown with:
    /// an outgoing scene keeps its own song's, and a change of layout
    /// cross-fades from the old one (`LyricSceneMemory.Fade.restyle`).
    var layout: LyricComposition?
    var mood: TrackMood?
    /// The mix the song is dealt out by, where one plays: a layout for each line.
    var mix: LyricMixPlan?
    /// How fast the layout's moves play (`LyricTempo`).
    var tempo = 1.0
    /// What the song's time is multiplied by for it. Book's page is set by the song's own: it has its speed told to its camera.
    var clock: Double { layout == .book ? 1 : tempo }
}

/// Holds the scenes being replaced while they fade. Never publishes: it is
/// consulted while the frame is being built, like `RenderMemo`.
///
/// Every fade is interruptible: a scene that is replaced part-way through
/// its own entrance leaves from the presence it had reached, never from
/// full strength, and the incoming scene is never pushed back to nothing.
/// Up to two scenes can be leaving at once, so scrubbing through a song
/// cross-fades frame to frame instead of dropping what was on screen.
@MainActor
final class LyricSceneMemory: ObservableObject {
    /// How a scene leaves and the next arrives.
    enum Fade: Equatable {
        /// A new song or a new kind of scene: a soft dissolve with a little
        /// blur (`sceneOut` / `sceneIn`).
        case song
        /// A jump within the same lyrics. Both scenes draw mostly the same
        /// pixels, so the incoming one comes up first and the outgoing one
        /// goes after it: the line never dims or blurs (`seekIn` / `seekOut`).
        case seek
        /// A better lyric source for the same song showing a different line.
        case upgrade
        /// The layout changed (in Settings, or the song's remembered
        /// style): the old layout cross-fades into the new one over
        /// `WallpaperMotion.styleSwitch`, instead of cutting.
        case restyle

        /// From one song's Book page to the next's: the new page's paper
        /// comes in at once, over the old one's, while what is on the old
        /// page burns off over both (`BookPage.Cut`, `BookPageView.Layers`).
        case page

        /// How long the next page's paper takes to come in over the old
        /// one's; how long the old one is kept (until its ink has burnt
        /// off), and how long its bare paper takes to go where no page
        /// follows it.
        static let pageIn = 0.6, pageStays = BookPage.Cut.gone + 0.1, pageOut = 0.6
        /// The longest its ink can take once the next page is there: an
        /// introduction goes as the next song's comes in, part by part.
        static let inkStays = 7.5
        /// How long the bare paper waits for the next song's lyrics to be
        /// found, before the wallpaper comes back.
        static let pageWaits = 6.0

        /// A source upgrade's cross-fade, both ways.
        static let upgradeDuration = 0.25

        /// The outgoing scene's share, 0...1, at `age` seconds.
        func outgoing(_ age: Double) -> Double {
            switch self {
            case .song: return 1 - vc_settle(age, WallpaperMotion.sceneOut)
            case .seek:
                return 1 - Easing.smoothstep((age - WallpaperMotion.seekOutDelay) / WallpaperMotion.seekOut)
            case .upgrade: return 1 - Easing.smoothstep(age / Self.upgradeDuration)
            case .restyle: return 1 - Self.restyled(age)
            case .page: return 1 - Easing.smoothstep(age / Self.pageOut)
            }
        }

        /// 0...1: how far a change of layout has gone, `age` seconds in:
        /// `vc_motion_handoff`'s ease, which starts and ends at rest, over
        /// `WallpaperMotion.styleSwitch` (its duration is 0.82 of the cadence).
        static func restyled(_ age: Double) -> Double {
            vc_motion_handoff(age, WallpaperMotion.styleSwitch / 0.82)
        }

        /// The incoming scene's presence, 0...1, at `age` seconds.
        func incoming(_ age: Double) -> Double {
            switch self {
            case .song: return vc_settle(age, WallpaperMotion.sceneIn)
            case .seek: return Easing.smoothstep(age / WallpaperMotion.seekIn)
            case .upgrade: return Easing.smoothstep(age / Self.upgradeDuration)
            case .restyle: return Self.restyled(age)
            case .page: return Easing.smoothstep(age / Self.pageIn)
            }
        }
    }

    struct Outgoing {
        let key: LyricSceneKey
        let content: LyricSceneContent
        /// Playback time of the outgoing scene when it was replaced.
        let time: Double
        /// Wall time the cross-fade began.
        let wall: Double
        let fade: Fade
        /// How present the scene was when it was replaced: it leaves from there.
        let startPresence: Double
        /// Tells two leaving scenes apart.
        let id: Int
        /// When the scene its page waited for came (`Fade.page`), and
        /// whether that is a page too, which then covers it; nil while the
        /// next song's lyrics are still being looked for.
        var followed: (wall: Double, page: Bool)?
        private let nextLineStart: Double

        init(key: LyricSceneKey, content: LyricSceneContent, time: Double, wall: Double,
             fade: Fade = .song, startPresence: Double = 1, id: Int = 0) {
            self.key = key
            self.content = content
            self.time = time
            self.wall = wall
            self.fade = fade
            self.startPresence = min(1, max(0, startPresence))
            self.id = id
            let row = LyricLineIndex(lines: content.lines).line(at: time) ?? -1
            nextLineStart = content.lines.indices.contains(row + 1) ? content.lines[row + 1].start : .infinity
        }

        /// Let the line that was on screen keep moving while it fades, up
        /// to the next cue. The incoming scene owns all new lyric entries.
        func renderTime(at wall: Double) -> Double {
            min(time + max(0, wall - self.wall), nextLineStart.nextDown)
        }

        /// 0...1 presence at `wall`.
        func presence(at wall: Double) -> Double {
            guard fade == .page else { return startPresence * min(1, max(0, fade.outgoing(wall - self.wall))) }
            // Its words burn off first; then the bare paper waits.
            let bare = self.wall + Fade.pageStays
            let goes: Double
            if let followed {
                if followed.page { return burns(at: wall) ? startPresence : 0 }
                goes = max(bare, followed.wall, min(followed.wall, self.wall + BookPage.Cut.holds) + Fade.pageStays)
            } else {
                goes = self.wall + Fade.pageWaits
            }
            return startPresence * min(1, max(0, fade.outgoing(wall - goes)))
        }

        /// Whether its ink is still burning off.
        func burns(at wall: Double) -> Bool {
            guard fade == .page else { return false }
            guard let followed else { return wall < self.wall + BookPage.Cut.holds + Fade.pageStays }
            return wall < (followed.page ? followed.wall + Fade.inkStays : self.wall + held(at: wall) + Fade.pageStays)
        }

        /// How long an introduction on its page waited for the next song's.
        func held(at wall: Double) -> Double { min(BookPage.Cut.holds, max(0, (followed?.wall ?? wall) - self.wall)) }

        /// A song change dissolves softly; a seek or a source upgrade, which
        /// redraw much the same lines in place, must not blur them.
        var blurs: Bool { fade == .song }
    }

    /// A scene below this presence is faint: it does not count towards
    /// `maxLeaving`, and is let go first when there are too many.
    static let dropBelow = 0.05
    /// A scene below this has gone. Dropped at `dropBelow`, a scene still
    /// 5% visible vanished in one frame.
    static let gone = 0.001
    /// At most this many scenes leave at once, besides one faint one
    /// finishing its fade.
    static let maxLeaving = 2
    /// A source upgrade that changes the line on screen.
    static let upgradeFade = Fade.upgradeDuration

    private(set) var leaving: [Outgoing] = []
    private var last: (key: LyricSceneKey, content: LyricSceneContent, time: Double)?
    private var lastJumpWall = -Double.infinity
    /// When the incoming scene began to arrive, and how; nil once it is
    /// fully present (or never faded).
    private var arriving: (wall: Double, fade: Fade)?
    private var nextID = 0

    /// Tells lyric layers apart in `SongStartLog`: one memory per layer.
    private static var instances = 0
    let instance: Int

    init() {
        Self.instances &+= 1
        instance = Self.instances
        SongStartLog.note("layer #\(instance) created")
    }

    deinit {
        SongStartLog.note("layer #\(instance) let go")
    }

    /// A key as `SongStartLog` names it.
    private static func trace(_ key: LyricSceneKey) -> String {
        "\(key.kind) \(String(UInt16(truncatingIfNeeded: key.track), radix: 16))/\(String(UInt16(truncatingIfNeeded: key.fingerprint), radix: 16))"
    }

    struct Transition {
        struct Leaving {
            let scene: Outgoing
            /// 0...1 presence of this leaving scene.
            let presence: Double
        }
        /// The scenes on their way out, oldest first.
        var leaving: [Leaving] = []
        /// 0...1 presence of the incoming scene.
        var incomingPresence: Double

        /// The most visible leaving scene.
        var outgoing: Outgoing? { leaving.max { $0.presence < $1.presence }?.scene }
        /// 0...1 presence of `outgoing`.
        var outgoingPresence: Double { leaving.map(\.presence).max() ?? 0 }
    }

    private func incomingPresence(at wall: Double) -> Double {
        guard let arriving else { return 1 }
        return min(1, max(0, arriving.fade.incoming(wall - arriving.wall)))
    }

    private func push(_ key: LyricSceneKey, _ content: LyricSceneContent, time: Double, wall: Double,
                      fade: Fade, presence: Double, now: Double) {
        leaving.removeAll { $0.presence(at: now) <= Self.gone }
        leaving.append(Outgoing(key: key, content: content, time: time, wall: wall, fade: fade,
                                startPresence: presence, id: nextID))
        nextID &+= 1
        func faintest() -> Int? {
            leaving.indices.min { leaving[$0].presence(at: now) < leaving[$1].presence(at: now) }
        }
        // Too many visible scenes: the faintest goes, as before. One faint
        // scene more may finish its fade; past that the faintest goes.
        while leaving.filter({ $0.presence(at: now) > Self.dropBelow }).count > Self.maxLeaving
                || leaving.count > Self.maxLeaving + 1,
              let faintest = faintest() {
            leaving.remove(at: faintest)
        }
        SongStartLog.note("layer #\(instance) push \(fade) \(Self.trace(key)) at \(String(format: "%.2f", time)) s, "
            + "presence \(String(format: "%.2f", presence)), lines \(Self.drawn(content.lines, at: time).count), "
            + "leaving \(leaving.count)")
    }

    /// Whether two sheets of the same song show different lines at `time`,
    /// so that changing from one to the other cross-fades
    /// (`showsOtherLines(_:at:_:at:)`).
    static func activeLineDiffers(_ old: LyricSceneContent, _ new: LyricSceneContent, at time: Double) -> Bool {
        showsOtherLines(old, at: time, new, at: time)
    }

    /// Whether `new` at `newTime` would replace lines `old` shows at
    /// `oldTime` with others. Each stage draws the line under way with the
    /// one before it leaving and the one after it entering (`drawn`). Two
    /// stages that share a line must never be cross-faded: two copies of a
    /// line, each at its own point of its motion, read as the lyrics
    /// doubled, so a time jump or a re-timed sheet that keeps a line takes
    /// over in place. So does one from a stage showing no line yet (only
    /// the opening title or the dots, which a cross-fade would double too).
    static func showsOtherLines(_ old: LyricSceneContent, at oldTime: Double,
                                _ new: LyricSceneContent, at newTime: Double) -> Bool {
        let before = drawn(old.lines, at: oldTime)
        return !before.isEmpty && before.isDisjoint(with: drawn(new.lines, at: newTime))
    }

    /// The lines a stage has on screen at `time`, as text: the line under
    /// way, the one after it and the three before it (as many as a stage
    /// keeps leaving after very short lines), while each is entering (from
    /// 1.5 s before it, the longest lead a layout shows a word with) until
    /// its exit has run (`drawnAfterEnd` past its last word or its end).
    static func drawn(_ lines: [LyricsFetcher.Line], at time: Double) -> Set<String> {
        guard !lines.isEmpty else { return [] }
        let row = LyricLineIndex(lines: lines).line(at: time) ?? 0
        var texts = Set<String>()
        for index in row - 3...row + 1 where lines.indices.contains(index) {
            let line = lines[index]
            let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                .folding(options: [.caseInsensitive], locale: nil)
            let end = max(line.end, line.words.map(\.end).max() ?? line.end)
            if !text.isEmpty, time >= line.start - 1.5, time <= end + drawnAfterEnd { texts.insert(text) }
        }
        return texts
    }

    /// How long after its end a line can still be drawn: its exit starts up
    /// to 0.12 s after it (`LyricPhraseTiming.exitStart`) and runs for up to
    /// 1 s (Hinge, `exitSpan(for:)`), and a rolling stage's
    /// word fades until 1.45 s after it (`LyricLayer.wordActiveTail`). A
    /// second, as this was, missed the last of Hinge's exit: a jump landing
    /// then cross-faded a copy of the line still entering over it closing.
    static let drawnAfterEnd = 1.5

    /// How long `fade` takes to bring an arriving scene to `presence`.
    private static func age(reaching presence: Double, with fade: Fade) -> Double {
        var low = 0.0, high = 2.0
        for _ in 0..<30 {
            let middle = (low + high) / 2
            if fade.incoming(middle) < presence { low = middle } else { high = middle }
        }
        return low
    }

    /// What can be on screen and so must fade rather than vanish. A
    /// loading or idle stage draws its own notice, which fades too.
    static func isVisible(_ kind: LyricSceneKey.Kind) -> Bool {
        switch kind {
        case .synced, .plain, .missing, .loading, .idle: return true
        }
    }

    func observe(key: LyricSceneKey, content: @autoclosure () -> LyricSceneContent, time: Double,
                 wall: Double, jump: LyricClock.Jump?, turnsPages: Bool = false) -> Transition {
        // The system clock stepped back during a cross-fade: it is finished
        // rather than held for as long as the clock went back.
        if let arriving, arriving.wall > wall + 1 { self.arriving = nil }
        leaving.removeAll { $0.wall > wall + 1 }
        // How present the scene being replaced is: it leaves from there. A
        // song change often arrives in two steps (new title, then cleared
        // lines); the barely-arrived middle step leaves as a faint scene,
        // which never displaces the old lyrics still visibly leaving (`push`).
        let shown = incomingPresence(at: wall)
        if let last, last.key != key {
            SongStartLog.note("layer #\(instance) scene \(Self.trace(last.key)) → \(Self.trace(key)) at "
                + "\(String(format: "%.2f", time)) s, incoming was \(String(format: "%.2f", shown)), leaving \(leaving.count)")
            // A page that waited for this song's lyrics (`Fade.page`).
            let waits = leaving.contains { $0.fade == .page && $0.followed == nil && $0.presence(at: wall) > Self.gone }
            let paged = turnsPages && key.kind == .synced && content().layout == .book
            if key.kind != .loading {
                for index in leaving.indices where leaving[index].fade == .page && leaving[index].followed == nil {
                    leaving[index].followed = (wall, paged)
                }
            }
            if last.key.track == key.track && last.key.kind == .synced && key.kind == .synced {
                // A better timing source for the current recording takes
                // over the stage in place: both sheets usually show this
                // line, and two copies would double it. Anything still
                // leaving from the song before, and the new song's own
                // entrance, carry on. Only when the new sheet shows another
                // line does it cross-fade, briefly and without blur.
                let next = content()
                if shown >= 0.999, Self.activeLineDiffers(last.content, next, at: time) {
                    push(last.key, last.content, time: last.time, wall: wall, fade: .upgrade, presence: 1, now: wall)
                    arriving = (wall, .upgrade)
                }
            } else {
                // From Book to Book (or to its lyrics being looked up, which
                // shows nothing yet), page to page.
                let page = turnsPages && last.key.kind == .synced && last.content.layout == .book && (key.kind == .loading || paged)
                let fade = page || waits && paged ? Fade.page : .song
                if Self.isVisible(last.key.kind), shown > Self.gone, !(waits && last.key.kind == .loading) {
                    push(last.key, last.content, time: last.time, wall: wall, fade: page ? .page : .song, presence: shown, now: wall)
                    if page, paged { leaving[leaving.count - 1].followed = (wall, true) }
                }
                arriving = (wall, fade)
                // The same lyrics coming back while they are still leaving
                // (the song's lookup ran again and found them): that scene
                // returns from where it had got to rather than a second copy
                // fading in over it.
                if key.kind == .synced || key.kind == .plain,
                   let back = leaving.lastIndex(where: { $0.key == key }) {
                    let presence = leaving[back].presence(at: wall)
                    leaving.remove(at: back)
                    arriving = (wall - Self.age(reaching: presence, with: .song), .song)
                    SongStartLog.note("layer #\(instance) took back leaving \(Self.trace(key)) at "
                        + "presence \(String(format: "%.2f", presence))")
                }
            }
        } else if let last, key.kind == .synced, let before = last.content.layout, let now = content().layout,
                  before != now || last.content.mix?.mix != content().mix?.mix {
            // The layout changed under the same lyrics: the scene on screen
            // leaves in its old layout while the new one comes in, as one
            // short cross-fade rather than a cut.
            SongStartLog.note("layer #\(instance) layout \(before.rawValue) → \(now.rawValue) at "
                + "\(String(format: "%.2f", time)) s, leaving \(leaving.count)")
            if shown > Self.gone {
                push(last.key, last.content, time: last.time, wall: wall, fade: .restyle, presence: shown, now: wall)
            }
            arriving = (wall, .restyle)
        } else if let jump, jump.wall > lastJumpWall, key.kind == .synced, let last {
            // A seek, or the clock adopting a correction: the scene on
            // screen leaves from the presence it reached. Jumps that come
            // while that cross-fade is still in flight (scrubbing) join it:
            // the arriving scene shows the new place and keeps arriving,
            // rather than piling up scenes or restarting from nothing.
            // A jump that keeps the same lines on screen (Music's report of
            // where a new song really is, a song offset, a nudge) re-times
            // them in place: overlaid at the old time, they read as doubled.
            let inFlight = arriving != nil && !leaving.isEmpty
            let crossFades = !inFlight && Self.showsOtherLines(last.content, at: jump.from, content(), at: jump.to)
            SongStartLog.note("layer #\(instance) jump \(String(format: "%.2f", jump.from)) → "
                + "\(String(format: "%.2f", jump.to)) s: " + (crossFades ? "cross-fades" : inFlight ? "joins the fade in flight"
                    : "re-timed in place") + ", leaving \(leaving.count)")
            if crossFades {
                if shown > Self.gone {
                    push(key, last.content, time: jump.from, wall: jump.wall, fade: .seek, presence: shown, now: wall)
                }
                arriving = (jump.wall, .seek)
            }
        }
        if let jump { lastJumpWall = max(lastJumpWall, jump.wall) }
        if last?.key != key || last == nil {
            last = (key, content(), time)
        } else {
            last?.time = time
            // Keep the newest copy, of every kind: readings arrive after
            // the lines, and the mood and layout (with the artwork's
            // palette) after the scene first shows. A plain, missing or
            // loading scene kept its first frame's, so it left in a mood,
            // and perhaps a typeface, it no longer had.
            last?.content = content()
        }
        leaving.removeAll { $0.presence(at: wall) <= 0.001 }
        let incoming = incomingPresence(at: wall)
        if incoming >= 1 { arriving = nil }
        return Transition(leaving: leaving.map { .init(scene: $0, presence: $0.presence(at: wall)) },
                          incomingPresence: incoming)
    }
}

// MARK: - Script direction

/// Right-to-left and cursive scripts must be shaped as whole words: drawing
/// one `Text` per character both reverses their order and breaks joining.
/// Rendering rules for scripts; the parser rules live in Sources/Lyrics/LyricScript.swift.
extension LyricScript {
    static func isRightToLeft(_ text: String) -> Bool {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            return rightToLeft(scalar.value)
        }
        return false
    }

    /// True when glyphs may be transformed one at a time without breaking
    /// the word: no cursive joining, no combining marks, no complex shaping.
    static func allowsGlyphMotion(_ text: String) -> Bool {
        for scalar in text.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: return false
            default: break
            }
            let value = scalar.value
            if value < 0x0250 { continue }                       // Latin and IPA
            if (0x0370...0x052F).contains(value) { continue }   // Greek, Cyrillic
            if (0x0530...0x058F).contains(value) { continue }   // Armenian
            if (0x0590...0x05FF).contains(value) { continue }   // Hebrew (not joined)
            if (0x10A0...0x10FF).contains(value) { continue }   // Georgian
            if (0x1E00...0x1FFF).contains(value) { continue }   // Latin/Greek extended
            if (0x2000...0x2BFF).contains(value) { continue }   // punctuation, symbols
            if (0x3000...0x30FF).contains(value) { continue }   // CJK punctuation, kana
            if (0x3400...0x9FFF).contains(value) { continue }   // CJK ideographs
            if (0xAC00...0xD7AF).contains(value) { continue }   // Hangul syllables
            if (0xF900...0xFAFF).contains(value) { continue }   // CJK compatibility
            if (0xFF00...0xFFEF).contains(value) { continue }   // full width forms
            return false
        }
        return true
    }

    /// A line reads right to left when most of its letters do.
    static func lineIsRightToLeft(_ texts: [String]) -> Bool {
        var rtl = 0, ltr = 0
        for text in texts {
            for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
                if rightToLeft(scalar.value) { rtl += 1 } else { ltr += 1 }
            }
        }
        return rtl > ltr
    }

    private static func rightToLeft(_ value: UInt32) -> Bool {
        (0x0590...0x08FF).contains(value) || (0xFB1D...0xFDFF).contains(value)
            || (0xFE70...0xFEFF).contains(value) || (0x10800...0x10FFF).contains(value)
            || (0x1E800...0x1EFFF).contains(value)
    }
}

// MARK: - Word motion

enum OrganicMotion {
    /// Time from one onset to the next, which sets how briskly a word moves.
    static func cadence(of words: [LyricsFetcher.Word], at index: Int) -> Double {
        let word = words[index]
        if index + 1 < words.count, words[index + 1].start > word.start {
            return words[index + 1].start - word.start
        }
        return max(word.end - word.start, 0.12)
    }

    /// How much the voice is carrying right now, from the timing alone:
    /// dense, quick delivery and long held notes both read as intensity.
    /// A pure function of time, so a seek lands on the same value.
    ///
    /// Continuous in time: it springs every word's swell and gesture and
    /// paces the rolling stages, so a step in it jolted the words on stage.
    /// A held note used to count in full from 0.1 s before its onset to
    /// 0.3 s after its end and not at all outside that, which snapped the
    /// word being sung (up to 3% in scale, its place with it) just as it
    /// handed over to a held note, and again as that note stepped back.
    /// Each held note now eases in over the 0.2 s before that window and
    /// out over 0.3 s from 0.15 s after its end; the onsets' sum is taken
    /// relative to its value at the 2.5 s cut-off, so it reaches 0 there
    /// instead of dropping by a sliver.
    ///
    /// `horizon`: how far ahead `words` is sure to hold every word. A
    /// rolling stage's window takes a word in only `LyricLayerCache`'s lead
    /// (at least 1.2 s) before it is sung, so the window's intensity rose by
    /// a step as each one joined; given the horizon, a word yet to come
    /// counts in full up to 0.4 s short of it and eases out to nothing at it.
    static func vocalIntensity(_ words: [LyricsFetcher.Word], at time: Double,
                               horizon: Double = .infinity) -> Double {
        var onsets = 0.0, held = 0.0
        let cutoff = exp(-2.5 * 2.5 / 1.2)
        for word in words {
            let distance = abs(word.start - time)
            if distance < 2.5 {
                let ahead = word.start > time && horizon.isFinite
                    ? 1 - Easing.smoothstep((distance - (horizon - 0.4)) / 0.4) : 1
                onsets += (exp(-distance * distance / 1.2) - cutoff) * ahead
            }
            let gathers = Easing.smoothstep((time - (word.start - 0.3)) / 0.2)
            let releases = 1 - Easing.smoothstep((time - (word.end + 0.15)) / 0.3)
            let presence = gathers * releases
            if presence > 0 {
                held = max(held, presence * Easing.smoothstep((word.end - word.start - 0.4) / 1.2))
            }
        }
        return min(1, max(0, (onsets - 0.8) / 3.2) * 0.7 + held * 0.45)
    }

    /// The float settled words used to keep: none, they hold still while they
    /// are read (the owner, 25 Dec 2026).
    static func idleAmplitude(composition: LyricComposition, mood: TrackMood, reduceMotion: Bool) -> Double { 0 }
}

/// The parts of a word's motion that change every frame -- the idle float
/// and its exit -- applied outside the glyph tree so SwiftUI can keep the
/// rendered ink and move it as a layer.
struct WordFloat: ViewModifier, Equatable {
    var drift: VCWordPose
    var leave: Double
    var size: CGFloat
    var seed: UInt64
    /// Reduce Motion: the exit is a plain fade, with no drift or blur.
    var reduceMotion = false
    /// Word presence (`WordPresence.exit`): the exit's rise, shrink, tilt
    /// and blur grow by its factor. 1 is the exit as it was.
    var presence = 1.0
    /// Where it is thrown as it leaves, in sizes, and how far it turns on the way, in degrees.
    var thrown = CGSize.zero, turned = 0.0

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.thrown == rhs.thrown && lhs.turned == rhs.turned && lhs.drift.x == rhs.drift.x && lhs.drift.y == rhs.drift.y && lhs.drift.angle == rhs.drift.angle
            && lhs.drift.scale == rhs.drift.scale && lhs.leave == rhs.leave && lhs.size == rhs.size
            && lhs.reduceMotion == rhs.reduceMotion && lhs.presence == rhs.presence
    }

    func body(content: Content) -> some View {
        // Each word leaves along its own slight diagonal, not as a block.
        let lateral = vc_jitter(seed, 12) * 0.10
        let travel = reduceMotion ? 0 : leave
        let k = reduceMotion ? 1 : WordPresence.exit(presence)
        content
            .scaleEffect(drift.scale * (1 - 0.04 * k * travel))
            .rotationEffect(.degrees(drift.angle + (vc_jitter(seed, 13) * 3 * k + turned) * travel))
            .offset(x: (CGFloat(drift.x) + CGFloat(lateral * travel) + thrown.width * CGFloat(travel)) * size,
                    y: (CGFloat(drift.y) + (thrown.height - 0.26 * CGFloat(k)) * CGFloat(travel)) * size)
            .blur(radius: 2.4 * k * travel)
            .opacity(1 - leave)
    }
}
