import SwiftUI

// Echo's room (macOS 15 and later). The phrase being sung is heard again under
// the line and over it: row behind row, each smaller, fainter and further off,
// and its words land there a beat after the row before, so a word runs away
// into the distance as an echo does. The rows drift slowly on, and a phrase's
// last echoes fade as the next one begins. (The owner, 24 Dec 2026, from a
// film of it: "are spoken and echo not built yet?" Until then the repeats were
// five flat copies of the whole line, three over it and two mirrored under it,
// all at once; macOS 14 keeps those, `EchoBackdrop`.)

/// Where the rows stand, over and under the line's middle.
struct EchoRoom: Equatable {
    /// How far from the line's middle the rows vanish: just clear of the line.
    var clear: Double
    /// The type size.
    var size: Double
    /// How much is written over and under the line: the rows start beyond it.
    var over = 0.0, under = 0.0
    /// Rows a second they drift by, seconds from one row to the next, and rows drawn.
    static let drift = 0.09, beat = 0.17, rows = 5
    /// How far leaned back a row is: its height against its width.
    static let lean = 0.74

    /// How large a row is drawn.
    static func scale(_ row: Double) -> Double { 1 / (1 + max(-0.6, (row - 0.75) * 0.8)) }

    /// Where a point of row `row` goes: `x` from the middle, `up` from the
    /// row's own middle; `side` 1 under the line, -1 over it; `lands`: how far
    /// short of its place it still is, in type sizes.
    func project(_ x: Double, up: Double, row: Double, side: Double, lands: Double = 0) -> CGPoint {
        let scale = Self.scale(row)
        // Leaned back, the end further from the line is the nearer one.
        let near: Double = 1 - side * up / size * 0.16
        let first: Double = side > 0 ? under : over, off: Double = clear + first + (2.45 - lands) * size * scale
        return CGPoint(x: x * scale * near, y: side * off - up * Self.lean * scale)
    }

    /// How strongly a row is seen: in as it leaves the line, out by the last.
    static func seen(_ row: Double) -> Double {
        Easing.smoothstep((row - 0.45) / 0.75) * 0.62 * pow(0.72, max(0, row - 1)) * (1 - Easing.smoothstep((row - Double(rows) + 1.4) / 1.3))
    }

    /// How far a word sung at `start` has landed on a row, and how far its
    /// colour has come, at `time`.
    static func landed(_ start: Double, row: Double, at time: Double, reduceMotion: Bool) -> Double {
        let age = time - start - row * beat
        return reduceMotion ? Easing.smoothstep((time - start) / 0.3) : StageCurve.settle(age + 0.06, 12, damping: 0.72)
    }
}

/// When a word of a repeat is sung, on its text.
@available(macOS 15.0, *)
private struct EchoWord: TextAttribute { var start: Double? }

/// The repeats: one text a row, on the floor and on the ceiling.
@available(macOS 15.0, *)
struct EchoRoomView: View {
    let pieces: [MenuBarLineView.Piece]
    /// When the next phrase begins, and this one's echoes die away.
    let until: Double?
    let room: EchoRoom
    let time: Double
    let font: Font
    let rest: Color, sung: Color
    let reduceMotion: Bool
    /// How strongly the floor and the ceiling are drawn.
    let floor: Double, ceiling: Double
    /// How far down and up they may go from the line's middle, and across.
    let bounds: EchoBackdrop.Room

    var body: some View {
        let phase: Double = reduceMotion ? 0 : (time * EchoRoom.drift).truncatingRemainder(dividingBy: 1)
        ZStack {
            ForEach(0..<EchoRoom.rows, id: \.self) { index in
                let row = Double(EchoRoom.rows - 1 - index) + (phase < 0 ? phase + 1 : phase) + (reduceMotion ? 1 : 0)
                repeated(row, side: -1, strength: ceiling)
                repeated(row, side: 1, strength: floor)
            }
        }
    }

    @ViewBuilder
    private func repeated(_ row: Double, side: Double, strength: Double) -> some View {
        let anchor = room.project(0, up: 0, row: row, side: side)
        let space: CGFloat = side > 0 ? bounds.below : bounds.above
        // Gone as it nears the edge it may not pass.
        let clear: Double = Easing.smoothstep(Double(space - abs(anchor.y)) / max(1, room.size * 0.35))
        // (Off each row just before the next phrase lands on it.)
        let dying: Double = until.map { 1 - Easing.smoothstep((time - $0 + 0.24 - (reduceMotion ? 0 : row * EchoRoom.beat)) / 0.24) } ?? 1
        let seen: Double = EchoRoom.seen(row) * strength * clear * dying
        if seen > 0.004 {
            let half = bounds.halfWidth
            text(row).font(font).lineLimit(1).fixedSize()
                .textRenderer(EchoRowRenderer(room: room, row: row, side: side, time: time, reduceMotion: reduceMotion))
                .visualEffect { content, geometry in
                    content.scaleEffect(min(1, 2 * half / max(1, geometry.size.width)))
                }
                .offset(x: anchor.x, y: anchor.y)
                .opacity(min(1, seen))
        }
    }

    /// The phrase, each word in the colour it has come to on this row.
    private func text(_ row: Double) -> Text {
        pieces.reduce(Text("")) { whole, piece in
            let come: Double = piece.start.map { min(1, max(0, EchoRoom.landed($0, row: row, at: time, reduceMotion: reduceMotion))) } ?? 1
            return whole + Text(piece.text).foregroundStyle(rest.mix(with: sung, by: come)).customAttribute(EchoWord(start: piece.start))
        }
    }
}

@available(macOS 15.0, *)
private struct EchoRowRenderer: TextRenderer {
    let room: EchoRoom
    let row: Double, side: Double, time: Double
    let reduceMotion: Bool

    var displayPadding: EdgeInsets {
        let more = room.size * 0.8
        return EdgeInsets(top: more, leading: more, bottom: more, trailing: more)
    }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        let runs = layout.flatMap { Array($0) }
        let bounds = runs.map(\.typographicBounds.rect)
        guard let left = bounds.map(\.minX).min(), let right = bounds.map(\.maxX).max() else { return }
        let middle = (left + right) / 2, anchor = room.project(0, up: 0, row: row, side: side), d = 4.0, tall = CGFloat(room.size * 0.35)
        for run in runs {
            let landed: Double = run[EchoWord.self]?.start.map { EchoRoom.landed($0, row: row, at: time, reduceMotion: reduceMotion) } ?? 1
            guard landed > 0.004 else { continue }
            let lands: Double = reduceMotion ? 0 : 0.5 * (1 - landed)
            for slice in run {
                let box = slice.typographicBounds, x = Double(box.rect.midX - middle), foot = box.origin.y
                let at = room.project(x, up: 0, row: row, side: side, lands: lands)
                let across = room.project(x + d, up: 0, row: row, side: side, lands: lands), over = room.project(x, up: d, row: row, side: side, lands: lands)
                var c = context
                c.opacity *= min(1, max(0, landed * 1.5))
                c.translateBy(x: at.x - anchor.x + middle, y: at.y - anchor.y + box.rect.midY)
                c.concatenate(CGAffineTransform(a: (across.x - at.x) / d, b: (across.y - at.y) / d, c: (at.x - over.x) / d, d: (at.y - over.y) / d, tx: 0, ty: 0))
                c.translateBy(x: -box.rect.midX, y: -(foot - tall))
                c.draw(slice, options: .disablesSubpixelQuantization)
            }
        }
    }
}

extension EchoRoom {
    /// The line's phrases (`StagePhrases`), each with when the next begins:
    /// `pieces`, in the order they are sung, parted at `starts`.
    static func phrases(_ pieces: [MenuBarLineView.Piece], starts: [Double]) -> [(pieces: [MenuBarLineView.Piece], until: Double?)] {
        guard starts.count > 1, pieces.allSatisfy({ $0.start != nil }) else { return [(pieces, nil)] }
        return starts.indices.compactMap { k in
            let from = k == 0 ? -Double.infinity : starts[k], to = k + 1 < starts.count ? starts[k + 1] : .infinity
            var mine = pieces.filter { $0.start! >= from - 0.001 && $0.start! < to - 0.001 }
            guard let last = mine.last else { return nil }
            mine[mine.count - 1].text = last.text.trimmingCharacters(in: .whitespaces)
            return (mine, to.isFinite ? to : nil)
        }
    }
}
