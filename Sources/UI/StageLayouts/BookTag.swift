import AppKit
import SwiftUI

// MARK: - The song's title on Book: a tag on a thread
//
// With the title kept for the whole song (Song title › Whole song), a thread
// lies down the page with a card tag at its end: the cover printed across it
// to its edges, a hole punched through, and the title and artist under it in
// the book's own ink. The page drags the tag along as the camera moves, and
// it swings back on its thread and settles.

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
        let hue = wallpaper.map { Perceptual.oklab(sRGB: SIMD3(Double($0.x), Double($0.y), Double($0.z))) }
            .filter { $0.chroma > 0.045 }.max { $0.chroma < $1.chroma }?.hue ?? 0.36
        // (A deep yellow is a muddy olive: leather brown instead.)
        let yellow = hue > 1.15 && hue < 2.15
        let lab = Perceptual.clipped(OKLab(l: yellow ? 0.34 : 0.32, chroma: yellow ? 0.07 : 0.075, hue: yellow ? 0.95 : hue))
        let shown = NSColor(Perceptual.color(lab)).usingColorSpace(.sRGB) ?? NSColor(srgbRed: 0.42, green: 0.09, blue: 0.12, alpha: 1)
        return SIMD3(Double(shown.redComponent), Double(shown.greenComponent), Double(shown.blueComponent))
    }
}

/// How the page has set the tag swinging, from the camera's own path: the
/// same at a time however it is reached, forwards, back or in a still.
@MainActor
final class BookTagPath {
    struct Swing: Equatable {
        /// Points from where it hangs at rest, on a stage 1118 high; how far
        /// across it was a moment before (the cord bows after it); and its
        /// turn, in degrees.
        var x = 0.0
        var y = 0.0
        var late = 0.0
        var turn = 0.0
        var isStill: Bool { abs(x) < 0.1 && abs(y) < 0.1 && abs(turn) < 0.03 }
    }

    /// The most it goes, across and down, and turns.
    static let most = (x: 62.0, y: 14.0, turn: 8.0)
    private static let step = 1.0 / 40
    private static let count = 150
    /// The swing: its pace (radians a second) and how soon it dies away, and
    /// how much of the page's travel the tag takes up.
    private static let pace = 4.7, dying = 1.0, share = 0.36
    /// How much of the page's travel up and down sets it swinging too: drawn
    /// up, it drops back a little to one side.
    private static let aside = 0.38

    private struct Key: Equatable {
        var places: Int
        var first: CGRect?
        var last: CGRect?
        var end: Double?
        var view: CGSize
    }
    private var key: Key?
    private var stops: [BookCamera.Stop] = []
    private var path: [Int: CGPoint] = [:]

    /// `em`: points an em, on a stage 1118 high.
    func swing(at time: Double, page: BookPage, view: CGSize, em: Double) -> Swing {
        let now = Key(places: page.places.count, first: page.places.first?.frame, last: page.places.last?.frame,
                      end: page.places.last?.end, view: view)
        if key != now {
            key = now
            stops = BookCamera.stops(page, view: view, framing: .closeUp)
            path = [:]
        }
        let tick = Int((time / Self.step).rounded(.down))
        if path.count > 900 { path = path.filter { abs($0.key - tick) < 220 } }
        func camera(_ tick: Int) -> CGPoint {
            if let known = path[tick] { return known }
            let point = BookCamera.at(Double(tick) * Self.step, page: page, view: view, drift: false, stops: stops).centre
            path[tick] = point
            return point
        }
        // On a cord it swings; up and down it is only drawn along and drops back.
        func swung(_ ago: Double) -> Double { ago > 0 ? exp(-Self.dying * ago) * sin(Self.pace * ago) : 0 }
        func drawn(_ ago: Double) -> Double { exp(-3.4 * ago) - exp(-15 * ago) }
        var x = 0.0, late = 0.0, later = 0.0, y = 0.0
        for back in 0..<Self.count {
            let to = camera(tick - back), from = camera(tick - back - 1)
            let down = Double(to.y - from.y), across = Double(to.x - from.x) + down * Self.aside
            guard abs(across) + abs(down) > 1e-6 else { continue }
            let ago = time - Double(tick - back) * Self.step
            // (On screen the page goes the other way to the camera.)
            x -= across * swung(ago)
            late -= across * swung(ago - 0.07)
            later -= across * swung(ago - 0.13)
            y -= down * drawn(ago)
        }
        func held(_ value: Double, _ most: Double) -> Double { most * tanh(value * em * Self.share / most) }
        // The tag turns with its cord, a little after it.
        return Swing(x: held(x, Self.most.x), y: held(y * 0.6, Self.most.y), late: held(late, Self.most.x),
                     turn: -Self.most.turn * tanh(later * em * Self.share / Self.most.x))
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

    /// The card: cotton paper, a little whiter than the book's.
    private static let paper = Color(red: 0.962, green: 0.950, blue: 0.922)

    var body: some View {
        let scale = BookTag.scale(on: stage), rest = BookTag.rest(held.place, on: stage)
        let hole = CGPoint(x: rest.x + CGFloat(swing.x) * scale, y: rest.y + CGFloat(swing.y) * scale)
        let turn = CGFloat(swing.turn * .pi / 180)
        // Where the thread goes over the card's top edge, and behind it.
        let up = CGPoint(x: hole.x + sin(turn) * BookTag.eyelet * scale, y: hole.y - cos(turn) * BookTag.eyelet * scale)
        let top = CGPoint(x: rest.x, y: -60 * scale), bow = CGFloat(swing.late - swing.x) * scale
        ZStack(alignment: .topLeading) {
            // The half of the loop behind the card.
            thread(from: CGPoint(x: top.x + 3 * scale, y: top.y), to: CGPoint(x: up.x + 4.5 * scale, y: up.y + 6 * scale), bow: bow, scale: scale)
            tag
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

    /// Plain linen thread, its thin shadow on the page beside it.
    private func thread(from top: CGPoint, to end: CGPoint, bow: CGFloat, scale: CGFloat) -> some View {
        Canvas { context, _ in
            var path = Path()
            path.move(to: top)
            path.addQuadCurve(to: end, control: CGPoint(x: (top.x + end.x) / 2 + bow, y: (top.y + end.y) / 2))
            for (width, strength) in [(5.5, 0.05), (3.6, 0.08), (2.0, 0.12)] {
                context.stroke(path.offsetBy(dx: 2.6 * scale, dy: 3.6 * scale), with: .color(.black.opacity(strength)),
                               style: StrokeStyle(lineWidth: width * scale, lineCap: .round))
            }
            context.stroke(path, with: .color(Color(red: 0.42, green: 0.36, blue: 0.29)), style: StrokeStyle(lineWidth: 2.3 * scale, lineCap: .round))
            context.stroke(path.offsetBy(dx: -0.35 * scale, dy: 0), with: .color(Color(red: 0.74, green: 0.67, blue: 0.56)),
                           style: StrokeStyle(lineWidth: 1.1 * scale, lineCap: .round))
        }
        .frame(width: stage.width, height: stage.height)
    }

    private static let shape = RoundedRectangle(cornerRadius: 3.5)

    /// The tag, as on a stage 1118 high.
    private var tag: some View {
        let size = BookTag.size
        return ZStack(alignment: .top) {
            Rectangle()
                .fill(ShaderLibrary.wlBookTagShadow(.float2(size.width + 160, size.height + 160), .float2(size.width / 2, size.height / 2), .float2(3.5, 3.5)))
                .frame(width: size.width + 160, height: size.height + 160)
                .frame(width: size.width, height: size.height)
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
