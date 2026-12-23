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
        /// How long the page then takes to burn off.
        static let gone = 1.0
    }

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

    /// The page of a song whose words burn off at `time`. An introduction
    /// at the song's end stays until then, rather than the page coming back
    /// for a moment; with no time to read it, it isn't shown.
    func closing(at time: Double?) -> BookPage {
        guard let time else { return self }
        var page = self
        page.closes = time
        if let intro = colophon, !intro.opens {
            if time < intro.last + Colophon.enters + 0.6 {
                page.colophon = nil
            } else if let back = intro.back, time < back + Colophon.pageGone + 3 {
                page.colophon?.back = nil
                page.rests.removeAll { $0.set == back }
            }
        }
        return page
    }

    /// The page's words, while they are not simply there: burning off for
    /// the introduction, gone, burning back, or going as the song ends.
    func fading(at time: Double) -> BookFading? {
        let time = cut?.at ?? time
        var fading: BookFading?
        // (A page gone already for an introduction at the end stays gone.)
        let left = closes.map { closes in colophon.map { closes > $0.hide && closes < $0.back ?? .infinity } ?? false } ?? false
        if let closes, time > closes, !left {
            fading = Self.farewell.cut(time - closes)
        } else if let colophon, colophon.veiled(at: time) {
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

    /// How much of the page shows (0...1), for what does not burn
    /// (highlighters, pencil notes, the tag).
    func level(at time: Double) -> Double { fading(at: time)?.level ?? 1 }

    /// How much the hand holding the camera moves it (0...1): not at all on
    /// the introduction, easing off and on again with the page.
    func sway(at time: Double) -> Double {
        let t = level(at: time)
        return t * t * (3 - 2 * t)
    }

    /// A part of the introduction that starts to come in at `start`.
    func introduction(from start: Double, at time: Double) -> BookFading {
        let time = cut?.at ?? time
        let goes = min(colophon?.back.map { $0 - Colophon.leaving } ?? .infinity, closes ?? .infinity)
        let coming = BookFading(since: min(time, goes) - start, spread: Colophon.catching, soak: Colophon.enters - Colophon.catching, coming: true)
        let going = BookFading(since: 0, spread: Colophon.catching, soak: Colophon.leaving - Colophon.catching, coming: false)
        var fading = coming
        if time > goes {
            fading = coming.isWhole ? going.cut(time - goes) : coming.cut(time - goes)
        }
        guard let cut else { return fading }
        if fading.coming, fading.isWhole { fading = going }
        return fading.cut(cut.age * fading.length / Cut.gone)
    }

    /// Whether any of the introduction is on the page.
    func introduces(at time: Double) -> Bool {
        guard let colophon else { return false }
        return !introduction(from: colophon.start - Colophon.borderFirst, at: time).isGone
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
