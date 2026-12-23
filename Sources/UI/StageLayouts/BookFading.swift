import SwiftUI

// MARK: - What burns on and off the page, and when
//
// The page's words go for the introduction and come back after it; as the
// song ends they go for good, so that the next one opens on a bare page; and
// each part of the introduction comes and goes the same way.

/// Something part of the way onto the page, or off it: every place in it
/// catches within `spread` seconds and has burnt `soak` seconds after.
struct BookFading: Equatable {
    var since: Double
    var spread: Double
    var soak: Double
    var coming: Bool

    var length: Double { spread + soak }
    /// Nothing of it shows; all of it does.
    var isGone: Bool { coming ? since <= 0 : since >= length }
    var isWhole: Bool { coming ? since >= length : since <= 0 }
    /// How much of it shows, all told (0...1).
    var level: Double {
        let gone = min(1, max(0, since / length))
        return coming ? gone : 1 - gone
    }

    /// The same, `seconds` after the song was cut off there: off the page
    /// from however far it had come.
    func cut(_ seconds: Double) -> BookFading {
        var fading = self
        fading.since = coming ? min(since, length) - seconds : max(0, since) + seconds
        return fading
    }
}

extension BookPage {
    /// The song given up for another before its end: when, and how many
    /// seconds ago.
    struct Cut: Equatable {
        var at: Double
        var age: Double
        /// How long the page then takes to burn off, as the next song's
        /// introduction burns on.
        static let gone = 1.2
        /// How long its introduction was left up, waiting for the next
        /// song's page, and the longest it is.
        var held = 0.0
        static let holds = 2.5
        /// Seconds since the next song's introduction started to come in,
        /// where it opens on one: this one goes as that comes, each part
        /// under the other's, one fire going through both (the owner, 23 Dec
        /// 2026: "fade them into eachother rather than fade one out then one in").
        var next: Double? = nil
        /// When that one's credits start, from its own start: they can come
        /// further apart than this one's did, which wait for them.
        var credits: [Double] = []
    }

    /// A bare page, for a song whose own is still being set.
    static let unwritten: BookPage = {
        var page = compose([], seed: 0)
        page.closes = -100
        return page
    }()

    /// The page is bare this long before the song is over.
    static let bareBefore = 0.35
    /// How long the last word is left before the page goes.
    static let lastRead = 0.6
    /// The words going as the song ends: nothing waits for them, so slower
    /// than for the introduction.
    static let farewell = BookFading(since: 0, spread: 1.3, soak: 1.4, coming: false)

    /// When the page's words start burning off at the end of a song
    /// `duration` long, to be gone as it is over; later when it sings to the
    /// end. Nil when its length isn't known.
    func closing(duration: Double) -> Double? {
        guard duration > 1, let sung = places.map(\.end).max() else { return nil }
        return max(duration - Self.bareBefore - Self.farewell.length, sung + Self.lastRead)
    }

    /// The page of a song whose words burn off at `time`.
    func closing(at time: Double?) -> BookPage {
        guard let time else { return self }
        var page = self
        page.closes = time
        return page
    }

    /// The page of a song `duration` long, as it ends: on a bare page, or
    /// with the introduction, where the song did not open on it, at the very
    /// end. The camera drifts on over the prose until the last moment the
    /// introduction can still be read; it then stays up, to burn off as the
    /// next song's comes in (`cut`). With no time to read it, it isn't
    /// shown. (`roams` false: the camera does not drift, `BookCamera.at`.)
    func ending(duration: Double, roams: Bool = true) -> BookPage {
        guard let closes = closing(duration: duration) else { return self }
        guard let intro = colophon, !intro.opens, let last = places.last,
              let back = intro.back, let index = rests.lastIndex(where: { $0.set == back }), index > 0 else { return closing(at: closes) }
        var page = self
        // The drift off the last line, as in any break.
        let away = rests[index - 1].set
        page.rests[index - 1].roam = rests[index].roam
        page.rests[index - 1].zoom = nil
        let whole = intro.last - intro.hide + Colophon.enters
        let from = max(intro.hide, duration - whole - Colophon.stays)
        guard from + whole + 0.6 <= duration else {
            page.rests.remove(at: index)
            page.colophon = nil
            return page.closing(at: closes)
        }
        var moved = intro.later(by: from - intro.hide)
        moved.back = nil
        if roams, let roam = rests[index].roam {
            let run = roam.offset(from - away + BookCamera.move * BookCamera.Roam.landing)
            moved.centre = Double(last.frame.midX + run.x)
            moved.middle = Double(last.frame.midY + run.y)
        }
        page.colophon = moved
        page.rests[index] = Rest(set: from, centre: CGPoint(x: moved.centre, y: moved.middle), zoom: Colophon.zoom)
        return page
    }

    /// The page of a song whose lyrics were found only `late` seconds into
    /// it, the last one's introduction still up: its own starts to come in
    /// as the page does, in step with that one going, as far as there is
    /// time to read it.
    func arriving(late: Double) -> BookPage {
        guard late > 0, late <= Cut.holds, let intro = colophon, intro.opens, let back = intro.back else { return self }
        let spare = back + Colophon.after - 0.6 - Colophon.enters - Colophon.nameAfter - intro.last
        var page = self
        page.colophon = intro.later(by: min(late, max(0, spare)))
        page.colophon?.hide = intro.hide
        return page
    }

    /// The introduction the page has around `time`: the one the song opens
    /// or ends on, or the one in its longest instrumental.
    func intro(at time: Double) -> Colophon? {
        let time = cut?.at ?? time
        if let interlude, let back = interlude.back, time > interlude.hide, time < back + Colophon.pageGone { return interlude }
        return colophon
    }

    /// The page's words, while they are not simply there: burning off for
    /// the introduction, gone, burning back, or going as the song ends.
    func fading(at time: Double) -> BookFading? {
        let time = cut?.at ?? time
        var fading: BookFading?
        if let closes, time > closes {
            fading = Self.farewell.cut(time - closes)
        } else if let colophon = intro(at: time), colophon.veiled(at: time) {
            let coming = colophon.back.map { time >= $0 } ?? false
            fading = BookFading(since: time - (coming ? colophon.back ?? 0 : colophon.hide),
                                spread: Colophon.spread, soak: BookInk.soak, coming: coming)
        }
        guard let cut else { return fading }
        let whole = BookFading(since: 0, spread: Colophon.spread, soak: BookInk.soak, coming: false)
        let from = fading ?? whole
        return from.cut(cut.age * from.length / Cut.gone)
    }

    /// Whether the page is bare but for the introduction.
    func bare(at time: Double) -> Bool { fading(at: time)?.isGone == true }

    /// 0...1: how much of a bare page is set again, unseen, for it to come
    /// back at once: over the last seconds of the introduction.
    func wakes(at time: Double) -> Double {
        guard cut == nil, let back = intro(at: time)?.back, time < back else { return 0 }
        return min(1, max(0, 1 - (back - 0.2 - time) / 1.6))
    }

    /// How much of the page shows (0...1), for what does not burn
    /// (highlighters, pencil notes, the tag).
    func level(at time: Double) -> Double { fading(at: time)?.level ?? 1 }

    /// How much of a page in a book it is (0...1), leaning back from the
    /// camera: the introduction is seen straight on, the page easing up to
    /// it and back again.
    func leans(at time: Double) -> Double {
        let t = level(at: time)
        return t * t * (3 - 2 * t)
    }

    /// How much the hand holding the camera moves it (0...1): on the
    /// introduction only a little (the owner, 23 Dec 2026).
    static let introductionSway = 0.4
    func sway(at time: Double) -> Double { Self.introductionSway + (1 - Self.introductionSway) * leans(at: time) }

    /// A part of the introduction that starts to come in at `start`.
    func introduction(from start: Double, at time: Double) -> BookFading {
        let time = cut?.at ?? time, colophon = intro(at: time)
        let goes = min(colophon?.back.map { $0 + Colophon.after } ?? .infinity, closes ?? .infinity)
        let coming = BookFading(since: min(time, goes) - start, spread: Colophon.catching, soak: Colophon.enters - Colophon.catching, coming: true)
        let going = BookFading(since: 0, spread: Colophon.catching, soak: Colophon.leaving - Colophon.catching, coming: false)
        var fading = coming
        if time > goes {
            fading = coming.isWhole ? going.cut(time - goes) : coming.cut(time - goes)
        }
        guard let cut else { return fading }
        guard fading.coming, fading.isWhole else { return fading.cut(cut.age * fading.length / Cut.gone) }
        if let next = cut.next, let colophon {
            var part = start - colophon.start
            if let own = colophon.credits.lastIndex(where: { $0.start <= start + 1e-6 }), !cut.credits.isEmpty {
                part = cut.credits[min(own, cut.credits.count - 1)] + start - colophon.credits[own].start
            }
            return BookFading(since: next - part, spread: coming.spread, soak: coming.soak, coming: false)
        }
        return going.cut(max(0, cut.age - cut.held) * going.length / Cut.gone)
    }

    /// Whether any of the introduction is on the page.
    func introduces(at time: Double) -> Bool {
        guard let colophon = intro(at: time) else { return false }
        // The first part of it to come, and the last to go.
        return [colophon.start - Colophon.borderFirst, colophon.last + Colophon.nameAfter].contains { !introduction(from: $0, at: time).isGone }
    }
}

/// A part of the introduction burning onto the page or off it.
struct BookPartBurn: ViewModifier {
    let fading: BookFading
    /// Points an em.
    let scale: CGFloat
    let seed: Int

    func body(content: Content) -> some View {
        // (Room for letters that lean out of their own measure.)
        let room = scale * 0.4
        content
            .padding(room)
            .colorEffect(ShaderLibrary.wlBookLeaf(.float(scale), .float4(fading.since, fading.spread, fading.soak, fading.coming ? 1 : 0),
                                                  .float(Double(seed) * 13.7), BookBurn.current.shape, BookBurn.current.colour),
                         isEnabled: !fading.isWhole && !fading.isGone)
            .padding(-room)
            .opacity(fading.isGone ? 0 : 1)
    }
}

/// Book's shaders, made ready as its first page comes up: each was otherwise
/// put together in the frame that first wanted it, which then took several
/// times as long, in the middle of a page burning.
@MainActor
enum BookShaders {
    private static var warmed = false

    static func warm() {
        guard !warmed else { return }
        warmed = true
        guard #available(macOS 15.0, *) else { return }
        let nothing = Shader.Argument.float(1), two = Shader.Argument.float2(1, 1), four = Shader.Argument.float4(1, 1, 1, 1)
        let colours = [ShaderLibrary.wlBookVeil(two, nothing, nothing, nothing, nothing, nothing, nothing, four, four),
                       ShaderLibrary.wlBookLeaf(nothing, four, nothing, four, four),
                       ShaderLibrary.wlBookBurn(nothing, four, four, four)]
        let layers = [ShaderLibrary.wlBookLens(nothing, nothing, nothing, nothing, nothing, two, four, .float3(1, 1, 1), four, two, two),
                      ShaderLibrary.wlBookSettle(nothing, nothing, nothing, nothing, nothing, nothing, nothing)]
        Task(priority: .utility) {
            for shader in colours { try? await shader.compile(as: .colorEffect) }
            for shader in layers { try? await shader.compile(as: .layerEffect) }
        }
    }
}
