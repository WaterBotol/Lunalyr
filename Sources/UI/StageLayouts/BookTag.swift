import AppKit
import SwiftUI

// MARK: - The song's title on Book: a tag on a thread
//
// With the title kept for the whole song (Song title › Whole song), a thread
// lies down the page with a card tag at its end: the cover printed across it
// to its edges, a hole punched through, and the title and artist under it in
// the book's own ink. The tag is left behind as the camera sets off, thrown
// on as it stops, and swings on its thread until it settles.

enum BookTag {
    struct Held: Equatable {
        var title: String
        var artist: String
        /// What the card is printed in where there is no cover (`colour(from:)`).
        var colour: SIMD3<Double>
        var place = Place.lowerRight
    }

    /// Where the tag hangs: at the foot of the page on a long cord, or at
    /// its head on a short one.
    enum Place { case lowerRight, upperLeft, upperRight }

    /// The stage it is drawn for, and the tag's size there.
    static let stage: CGFloat = 1118
    static let size = CGSize(width: 200, height: 280)
    /// How far down the tag its hole is.
    static let eyelet: CGFloat = 20
    /// From the tag to the stage's side, foot (clear of the Dock) and head
    /// (clear of the menu bar).
    static let side: CGFloat = 104
    static let foot: CGFloat = 82
    static let head: CGFloat = 60

    static func scale(on stage: CGSize) -> CGFloat { min(stage.height, stage.width * 0.65) / Self.stage }

    /// Where the hole hangs at rest.
    static func rest(_ place: Place, on stage: CGSize) -> CGPoint {
        let scale = scale(on: stage), x = (side + size.width / 2) * scale
        return CGPoint(x: place == .upperLeft ? x : stage.width - x,
                       y: place == .lowerRight ? stage.height - (foot + size.height - eyelet) * scale : (head + eyelet) * scale)
    }

    /// A deep colour in the cover's strongest hue; a grey cover's is the
    /// bookbinder's red.
    static func colour(from wallpaper: [SIMD3<Float>]) -> SIMD3<Double> {
        let labs: [OKLab] = wallpaper.map { Perceptual.oklab(sRGB: SIMD3<Double>(Double($0.x), Double($0.y), Double($0.z))) }
        let strongest: OKLab? = labs.filter { $0.chroma > 0.045 }.max { $0.chroma < $1.chroma }
        let hue: Double = strongest?.hue ?? 0.36
        // (A deep yellow is a muddy olive: leather brown instead.)
        let yellow = hue > 1.15 && hue < 2.15
        let lab = Perceptual.clipped(OKLab(l: yellow ? 0.34 : 0.32, chroma: yellow ? 0.07 : 0.075, hue: yellow ? 0.95 : hue))
        let shown = NSColor(Perceptual.color(lab)).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.42, green: 0.09, blue: 0.12, alpha: 1)
        return SIMD3(Double(shown.redComponent), Double(shown.greenComponent), Double(shown.blueComponent))
    }
}

/// How the page has set the tag swinging, from the camera's own path: the
/// same at a time however it is reached, forwards, back or in a still.
///
/// It is a card hung on a cord and it answers to how the camera speeds up
/// and slows down, as a hung thing does, not to how fast it goes: left
/// behind as a move sets off, thrown on past where it hangs as the move
/// brakes, then back and forth, less each time. Carried along at a steady
/// pace it hangs straight. The card is a second, quicker pendulum on the
/// end of the first, and is flicked by it.
@MainActor
final class BookTagPath {
    struct Swing: Equatable {
        /// Points from where it hangs at rest, on a stage 1118 high; how far
        /// the middle of its cord is off the straight; and its turn, in
        /// degrees (clockwise: its foot to the left).
        var x = 0.0
        var y = 0.0
        var bow = 0.0
        var turn = 0.0
        /// How far to the side its foot goes, by its turn and with its hole.
        var foot: Double { x - sin(turn * .pi / 180) * Double(BookTag.size.height - BookTag.eyelet) }
        var isStill: Bool { abs(x) < 0.1 && abs(y) < 0.1 && abs(turn) < 0.03 && abs(bow) < 0.1 }
    }

    /// The most its foot goes to the side, and the tag up or down.
    static let most = (foot: 100.0, y: 16.0)
    private static let step = 1.0 / 40
    /// How far back its swing is followed from, in steps: gone by then.
    private static let count = 220
    /// Its paces (radians a second) and how soon each dies away: on its
    /// cord, the card about its hole, and the cord itself.
    private static let cord = (pace: 5.2, dying: 0.9), card = (pace: 10.6, dying: 1.9), string = (pace: 15.0, dying: 4.0)
    /// How much of the camera's push it takes, and the push past which it
    /// takes less and less (points a second a second): a leap across the
    /// page is some thirty times a step along a line.
    private static let share = 0.6, hard = 2200.0
    /// The card's turn against its cord's: drawn larger than life, as a cord
    /// this long would turn it by four degrees.
    private static let flick = 2.1
    /// The cord's length, and the card's as a pendulum.
    private static let length = 836.0
    private static var short: Double { cord.pace * cord.pace * length / (card.pace * card.pace) }
    /// How much of a push up or down sets it swinging too: no hand draws a
    /// page quite straight.
    private static let aside = 0.35

    private struct Key: Equatable {
        var places: Int
        var first: CGRect?
        var last: CGRect?
        var end: Double?
        var rests: [BookPage.Rest]
        var view: CGSize
        var tempo: Double
    }
    private var key: Key?
    private var stops: [BookCamera.Stop] = []
    private var path: [Int: CGPoint] = [:]

    /// `em`: points an em, on a stage 1118 high.
    func swing(at time: Double, page: BookPage, view: CGSize, em: Double) -> Swing {
        let now = Key(places: page.places.count, first: page.places.first?.frame, last: page.places.last?.frame,
                      end: page.places.last?.end, rests: page.rests, view: view, tempo: page.tempo)
        if key != now {
            key = now
            stops = BookCamera.stops(page, view: view, framing: .closeUp)
            path = [:]
        }
        let tick = Int((time / Self.step).rounded(.down))
        if path.count > 900 { path = path.filter { abs($0.key - tick) < Self.count + 80 } }
        func camera(_ tick: Int) -> CGPoint {
            if let known = path[tick] { return known }
            let point = BookCamera.at(Double(tick) * Self.step, page: page, view: view, drift: false, stops: stops).centre
            path[tick] = point
            return point
        }
        // The hole across and up and down, the card's turn from hanging
        // (to the right), the cord's bow: each where it is and its pace.
        var x = (0.0, 0.0), y = (0.0, 0.0), turn = (0.0, 0.0), bow = (0.0, 0.0)
        var before = camera(tick - Self.count - 1), here = camera(tick - Self.count)
        for k in (tick - Self.count)...tick {
            let next = camera(k + 1)
            var push = CGPoint(x: Double(next.x - 2 * here.x + before.x), y: Double(next.y - 2 * here.y + before.y))
            (before, here) = (here, next)
            // (On screen the page goes the other way to the camera.)
            let gain = -em / (Self.step * Self.step)
            push = CGPoint(x: gain * (push.x + push.y * Self.aside), y: gain * push.y)
            let force = Self.share / (1 + hypot(push.x, push.y) / Self.hard), across = push.x * force, down = push.y * force
            let long = k < tick ? Self.step : time - Double(tick) * Self.step
            let parts = 4, dt = long / Double(parts)
            guard dt > 0 else { continue }
            for _ in 0..<parts {
                // The cord's own pull on the hole is what turns the card.
                let pull = Self.cord.pace * Self.cord.pace * x.0 + 2 * Self.cord.dying * x.1
                x.1 += (across - pull) * dt
                turn.1 += (pull / Self.short - Self.card.pace * Self.card.pace * turn.0 - 2 * Self.card.dying * turn.1) * dt
                bow.1 += (across - Self.string.pace * Self.string.pace * bow.0 - 2 * Self.string.dying * bow.1) * dt
                // Thrown up, the cord goes slack; dropped, it is brought up short.
                let taut = y.0 > 0 ? 17.0 : 8.5
                y.1 += (down * 0.6 - taut * taut * y.0 - 6.4 * y.1) * dt
                x.0 += x.1 * dt; turn.0 += turn.1 * dt; bow.0 += bow.1 * dt; y.0 += y.1 * dt
            }
        }
        var swing = Swing(x: x.0, y: Self.held(y.0, Self.most.y), bow: Self.held(bow.0 * 2.2, 26), turn: -turn.0 * Self.flick * 180 / .pi)
        // It stays on the page however hard it is thrown.
        let foot = abs(swing.foot)
        if foot > 1 {
            let kept = Self.held(foot, Self.most.foot) / foot
            swing.x *= kept
            swing.turn *= kept
        }
        return swing
    }

    /// `value` as it is up to about half of `most`, then ever more held back.
    private static func held(_ value: Double, _ most: Double) -> Double {
        let free = most * 0.55, over = abs(value) - free
        return over <= 0 ? value : (value < 0 ? -1 : 1) * (free + (most - free) * tanh(over / (most - free)))
    }
}

/// The thread and its tag over a page that fills `stage`.
struct BookTagView: View {
    let held: BookTag.Held
    let cover: NSImage?
    let coverLevel: Double
    let swing: BookTagPath.Swing
    let level: Double
    let stage: CGSize
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let scale = BookTag.scale(on: stage), rest = BookTag.rest(held.place, on: stage)
        let hole = CGPoint(x: rest.x + CGFloat(swing.x) * scale, y: rest.y + CGFloat(swing.y) * scale)
        let turn = CGFloat(swing.turn * .pi / 180)
        // Where the thread goes over the card's top edge, and behind it.
        let up = CGPoint(x: hole.x + sin(turn) * BookTag.eyelet * scale, y: hole.y - cos(turn) * BookTag.eyelet * scale)
        let top = CGPoint(x: rest.x, y: -60 * scale), bow = CGFloat(swing.bow) * scale
        ZStack(alignment: .topLeading) {
            BookTagShadow(turn: swing.turn)
                .frame(width: BookTag.size.width, height: BookTag.size.height)
                .scaleEffect(scale)
                .rotationEffect(.degrees(swing.turn), anchor: UnitPoint(x: 0.5, y: 0.5 + (BookTag.eyelet / BookTag.size.height - 0.5) * scale))
                .position(x: hole.x, y: hole.y + (BookTag.size.height / 2 - BookTag.eyelet) * scale)
            // The half of the loop behind the card.
            thread(from: CGPoint(x: top.x + 3 * scale, y: top.y), to: CGPoint(x: up.x + 4.5 * scale, y: up.y + 6 * scale), bow: bow, scale: scale)
            card(scale: scale * displayScale)
                .frame(width: BookTag.size.width, height: BookTag.size.height)
                .scaleEffect(scale)
                .rotationEffect(.degrees(swing.turn), anchor: UnitPoint(x: 0.5, y: 0.5 + (BookTag.eyelet / BookTag.size.height - 0.5) * scale))
                .position(x: hole.x, y: hole.y + (BookTag.size.height / 2 - BookTag.eyelet) * scale)
            // The half in front, down into the hole.
            thread(from: CGPoint(x: top.x - 1 * scale, y: top.y), to: CGPoint(x: hole.x - 0.5 * scale, y: hole.y + 1 * scale), bow: bow, scale: scale)
        }
        .frame(width: stage.width, height: stage.height)
        // (Drawn up out of the page for the introduction, not faded.)
        .offset(y: -(1 - Easing.smoothstep(level)) * (rest.y + BookTag.size.height * scale))
        .allowsHitTesting(false)
    }

    /// Its picture, and until there is one, or while its cover comes in, the
    /// card itself.
    @ViewBuilder
    private func card(scale: CGFloat) -> some View {
        if let picture = BookTagPictures.shared.picture(held, cover: cover, coverLevel: coverLevel, scale: scale) {
            Image(decorative: picture, scale: 1).resizable().interpolation(.low)
        } else {
            BookTagCard(held: held, cover: cover, coverLevel: coverLevel).equatable()
        }
    }

    /// Plain linen thread, its thin shadow on the page beside it
    /// (`wlBookThread`): five strokes of it as paths, twice over, were as much
    /// work in every frame as the lines of the page.
    private func thread(from top: CGPoint, to end: CGPoint, bow: CGFloat, scale: CGFloat) -> some View {
        let box = Self.box(from: top, to: end, bow: bow, scale: scale)
        return Rectangle()
            .fill(ShaderLibrary.wlBookThread(.float4(top.x - box.minX, top.y - box.minY, end.x - box.minX, end.y - box.minY),
                                             .float3(bow, scale, 1 / max(displayScale, 1))))
            .frame(width: box.width, height: box.height)
            .offset(x: box.minX, y: box.minY)
    }

    /// Where a thread and its shadow are: half as far out as `bow` pulls it
    /// at the most, and its shadow down and to the right.
    static func box(from top: CGPoint, to end: CGPoint, bow: CGFloat, scale: CGFloat) -> CGRect {
        let middle = (top.x + end.x) / 2 + bow, room = 4 * scale + 1
        let left = min(top.x, end.x, middle) - room, right = max(top.x, end.x, middle) + 5 * scale + room
        let high = min(top.y, end.y) - room, low = max(top.y, end.y) + 7 * scale + room
        return CGRect(x: left.rounded(.down), y: high.rounded(.down), width: (right - left).rounded(.up) + 1, height: (low - high).rounded(.up) + 1)
    }
}

/// Pictures of the last few cards. A card is the same in every frame, wherever
/// it swings, but was set, printed and cut afresh for each: a fifth of what
/// Book asked of the processor.
@MainActor
final class BookTagPictures {
    static let shared = BookTagPictures()
    private struct Key: Equatable {
        let held: BookTag.Held
        let cover: NSImage?
        let scale: CGFloat
        static func == (a: Self, b: Self) -> Bool { a.held == b.held && a.cover === b.cover && a.scale == b.scale }
    }
    private var made: [(key: Key, picture: CGImage)] = []
    /// Being waited for: one for each screen, where there are two.
    private var wanted: [Key] = []
    static let kept = 3
    /// Drawn this much larger than it is shown, and read plainly
    /// (`Image.Interpolation.low`): turned on its thread, its small print is as
    /// sharp as set. Smoothed down from twice its size it was a little soft,
    /// which shows on a display that is not Retina.
    static let over: CGFloat = 3
    /// How long a card has hung before its picture is made, and the longest
    /// that waits for nothing to be moving (s): it takes a few milliseconds.
    static let settled = 0.8, patience = 12.0

    /// The card's picture, once there is one; `scale`, its pixels to a point.
    func picture(_ held: BookTag.Held, cover: NSImage?, coverLevel: Double, scale: CGFloat) -> CGImage? {
        guard cover == nil || coverLevel >= 1 else { return nil }
        let key = Key(held: held, cover: cover, scale: scale)
        if let known = made.first(where: { $0.key == key }) { return known.picture }
        guard !wanted.contains(key) else { return nil }
        wanted = (wanted + [key]).suffix(Self.kept)
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.settled * 1e9))
            let until = ProcessInfo.processInfo.systemUptime + Self.patience
            while self?.wanted.contains(key) == true, !QuietMoment.shared.isQuiet(), ProcessInfo.processInfo.systemUptime < until { try? await Task.sleep(nanoseconds: 100_000_000) }
            guard let self, self.wanted.contains(key) else { return }
            self.wanted.removeAll { $0 == key }
            if let picture = Self.draw(held, cover: cover, scale: scale) { self.made = [(key, picture)] + self.made.prefix(Self.kept - 1) }
        }
        return nil
    }

    static func draw(_ held: BookTag.Held, cover: NSImage?, scale: CGFloat) -> CGImage? {
        let renderer = ImageRenderer(content: BookTagCard(held: held, cover: cover, coverLevel: 1))
        renderer.scale = min(8, scale * over)
        return renderer.cgImage
    }
}

/// The card's shadow on the page. It hangs a little off the paper, its foot
/// furthest, so its shadow falls down and to the right of it, away from the
/// lamp, whichever way the card is turned; and further, and softer, as it is
/// flung out and swings clear of the page.
struct BookTagShadow: View {
    /// The card's turn, in degrees.
    let turn: Double
    static let room: CGFloat = 130
    /// How far its shadow falls hanging still, on a stage 1118 high.
    static let cast = CGSize(width: 17, height: 24)

    /// 0...1: how far off the page the swing has it.
    static func lift(turn: Double) -> Double { 1 - exp(-abs(turn) / 7) }

    /// Where its shadow falls, in the card's own turned space.
    static func cast(turn: Double) -> CGSize {
        let a = turn * .pi / 180, far = 1 + 0.55 * lift(turn: turn)
        let x = Double(cast.width) * far, y = Double(cast.height) * far
        return CGSize(width: x * cos(a) + y * sin(a), height: -x * sin(a) + y * cos(a))
    }

    var body: some View {
        let size = BookTag.size, cast = Self.cast(turn: turn)
        Rectangle()
            .fill(ShaderLibrary.wlBookTagShadow(.float2(size.width + 2 * Self.room, size.height + 2 * Self.room), .float2(size.width / 2, size.height / 2),
                                                .float2(3.5, 3.5), .float3(cast.width, cast.height, 1 + 0.45 * Self.lift(turn: turn))))
            .frame(width: size.width + 2 * Self.room, height: size.height + 2 * Self.room)
            .frame(width: size.width, height: size.height)
    }
}

/// The card on the thread: the same in every frame, wherever it swings.
private struct BookTagCard: View, Equatable {
    let held: BookTag.Held
    let cover: NSImage?
    let coverLevel: Double

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.held == b.held && a.cover === b.cover && a.coverLevel == b.coverLevel
    }

    /// The card: cotton paper, a little whiter than the book's.
    private static let paper = Color(red: 0.962, green: 0.950, blue: 0.922)

    private static let shape = RoundedRectangle(cornerRadius: 3.5)

    /// The tag, as on a stage 1118 high.
    var body: some View {
        let size = BookTag.size
        return ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                Self.paper
                printed
                // The card's tooth, through the ink as beside it.
                if let scan = BookPaper.scan {
                    scan.resizable().aspectRatio(contentMode: .fill).frame(width: size.width, height: size.height).clipped()
                        .blendMode(.softLight).opacity(0.62)
                }
                // It is not quite flat.
                LinearGradient(stops: [.init(color: .black.opacity(0.07), location: 0), .init(color: .white.opacity(0.05), location: 0.32),
                                       .init(color: .clear, location: 0.6), .init(color: .black.opacity(0.09), location: 1)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // The hole, and the page in shade through it.
                Circle()
                    .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.33, blue: 0.29), Color(red: 0.66, green: 0.62, blue: 0.55)], startPoint: .top, endPoint: .bottom))
                    .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.6))
                    .frame(width: 10.5, height: 10.5)
                    .offset(y: BookTag.eyelet - 5.25)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(Self.shape)
            // The card's cut edge.
            .overlay(Self.shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.10), .black.opacity(0.16)],
                                                            startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.7))
            .compositingGroup()
        }
        .frame(width: size.width, height: size.height)
    }

    /// The cover, off the card's edges on three sides, and the names.
    private var printed: some View {
        let wide = BookTag.size.width
        return VStack(spacing: 0) {
            ZStack {
                Color(red: held.colour.x, green: held.colour.y, blue: held.colour.z)
                if let cover {
                    Image(nsImage: cover).resizable().interpolation(.high).aspectRatio(contentMode: .fill).opacity(coverLevel)
                }
            }
            .frame(width: wide, height: wide)
            .clipped()
            // (As one: else the cover is printed over the colour under it.)
            .compositingGroup()
            .opacity(0.97)
            .blendMode(.multiply)
            VStack(alignment: .leading, spacing: 2) {
                Text(held.title)
                    .font(BookMetrics.book.swiftUIFont(size: 23, italic: true))
                    .lineLimit(2)
                    .minimumScaleFactor(0.62)
                if !held.artist.isEmpty {
                    Text(held.artist)
                        .font(BookMetrics.book.swiftUIFont(size: 14.5))
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .opacity(0.72)
                }
            }
            .foregroundStyle(BookSheet.ink.opacity(0.92))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
        }
    }
}
