import SwiftUI

// MARK: - Book's introduction: an open book
//
// The song opens (or, starting too soon, ends) on two facing pages, as a
// printed book does: the cover as its frontispiece, framed, on the left, and
// the title page on the right, each in a printer's border, with the fold of
// the book between them. It fills the stage whatever its shape. The
// ornaments are type: Hoefler Text's, which macOS has.

/// The two pages, `size` on a sheet drawn at `scale` points an em, as they
/// are at `time`.
struct BookTitleSpread: View {
    let colophon: BookPage.Colophon
    let time: Double
    let size: CGSize
    let scale: CGFloat
    let metrics: BookMetrics
    let cover: NSImage?
    /// How far a cover that came late has faded in.
    let coverLevel: Double

    private var ink: Color { BookSheet.ink }
    /// How wide a page is, its margins, and how far its border is in.
    private var page: CGSize { CGSize(width: size.width / 2, height: size.height) }
    private func em(_ ems: Double) -> CGFloat { CGFloat(ems) * scale }

    /// How far a part that starts at `start` has come in: a letter at a
    /// time, and before the prose comes back, out again.
    private func reveal(_ start: Double, over seconds: Double = BookInk.soak * 1.6) -> Double {
        min(colophon.leaving(at: time), min(1, max(0, (time - start) / seconds)))
    }

    var body: some View {
        let drawn = reveal(colophon.start - 0.35, over: 1.3)
        HStack(spacing: 0) {
            frontispiece.frame(width: page.width, height: page.height).background { border(drawn, mirrored: false) }
            title.frame(width: page.width, height: page.height).background { border(drawn, mirrored: true) }
        }
        .background { BookFold().opacity(Easing.smoothstep(drawn)) }
        .frame(width: size.width, height: size.height)
        .foregroundStyle(ink)
    }

    // MARK: The pages

    /// The left page: the cover as a picture, in a mount and a frame; for a
    /// song without one, a printer's flower.
    private var frontispiece: some View {
        let start = colophon.plate?.start ?? colophon.start
        let shown = Easing.smoothstep(reveal(start))
        let side = min(page.width * 0.52, page.height * 0.45)
        return VStack(spacing: em(0.9)) {
            if colophon.plate != nil {
                ZStack {
                    // The mount, and the frame round it: a heavy rule and a fine one.
                    Rectangle().stroke(lineWidth: em(0.10)).padding(-em(1.05))
                    Rectangle().stroke(lineWidth: em(0.035)).padding(-em(0.80))
                    if let cover {
                        Image(nsImage: cover)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fill)
                            .frame(width: side, height: side)
                            .clipped()
                            .saturation(0.88)
                            .contrast(0.93)
                            .opacity(0.95 * coverLevel)
                    }
                    Rectangle().stroke(lineWidth: em(0.045)).opacity(0.8)
                }
                .frame(width: side, height: side)
                .padding(em(1.05))
                .opacity(0.9 * shown)
                if let album = colophon.album {
                    line(album.text, size: 0.92, italic: true, strength: 0.78, album.start)
                }
            } else {
                BookOrnament(kind: .flower, size: em(7)).opacity(0.8 * shown)
                if let album = colophon.album { line(album.text, size: 0.92, italic: true, strength: 0.78, album.start) }
            }
        }
    }

    /// The right page: the title large, the artist under it, and the credits
    /// at the foot.
    private var title: some View {
        VStack(spacing: 0) {
            BookOrnament(kind: .leaf, size: em(1.7)).opacity(0.8 * reveal(colophon.start))
            Spacer(minLength: em(0.6)).frame(maxHeight: em(2.2))
            if let title = colophon.title {
                line(title.text, size: title.text.count > 34 ? 1.7 : title.text.count > 20 ? 2.15 : 2.7, italic: true, strength: 0.92, title.start, lines: 3)
            }
            if let reading = colophon.reading {
                line(reading.text, size: 0.72, italic: true, strength: 0.6, reading.start).padding(.top, em(0.35))
            }
            BookOrnament(kind: .rule, size: em(4.4)).opacity(0.7 * reveal(colophon.artist?.start ?? colophon.start)).padding(.vertical, em(0.85))
            if let artist = colophon.artist {
                line(artist.text, size: 0.9, small: true, strength: 0.8, artist.start)
            }
            Spacer(minLength: em(0.8))
            if !colophon.credits.isEmpty { credits }
        }
        .padding(.horizontal, em(2.6))
        .padding(.top, em(2.5))
        .padding(.bottom, em(3.1))
    }

    /// Up to four one under another; more side by side.
    private var credits: some View {
        let columns = colophon.credits.count > 3 ? 2 : 1
        let rows = stride(from: 0, to: colophon.credits.count, by: columns).map { Array(colophon.credits[$0..<min($0 + columns, colophon.credits.count)]) }
        return VStack(spacing: em(0.55)) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: em(0.8)) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, credit in
                        VStack(spacing: em(0.12)) {
                            if let role = credit.role { line(role, size: 0.46, small: true, strength: 0.6, credit.start) }
                            line(credit.names, size: 0.78, strength: 0.85, credit.start + (credit.role == nil ? 0 : 0.2), lines: 2)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    // MARK: Parts

    /// A line of type, centred, inked in a letter at a time.
    private func line(_ text: String, size: Double, italic: Bool = false, small: Bool = false, strength: Double, _ start: Double,
                      lines: Int = 1) -> some View {
        let shown = small && metrics.language.spaced ? text.uppercased() : text
        let progress = reveal(start), count = shown.count
        var run = Text("")
        if progress >= 1 {
            run = Text(shown).foregroundColor(ink.opacity(strength))
        } else {
            for (index, letter) in shown.enumerated() {
                run = run + Text(String(letter)).foregroundColor(ink.opacity(strength * BookInk.letter(index, of: count, progress: progress)))
            }
        }
        return run
            .font(metrics.swiftUIFont(size: em(size), italic: italic))
            .kerning(small ? em(size) * 0.18 : 0)
            .multilineTextAlignment(.center)
            .lineLimit(lines)
            .minimumScaleFactor(0.5)
    }

    /// The page's border: a heavy rule, a fine one inside it, and a flourish
    /// in each corner, drawn on from the fold.
    private func border(_ drawn: Double, mirrored: Bool) -> some View {
        let inset = em(0.95), corner = em(1.75)
        return ZStack {
            BookBorderLine(drawn: drawn, mirrored: mirrored).stroke(lineWidth: em(0.10)).padding(inset)
            BookBorderLine(drawn: drawn, mirrored: mirrored).stroke(lineWidth: em(0.03)).padding(inset + em(0.30))
            ForEach(0..<4, id: \.self) { index in
                let right = index % 2 == 1, low = index > 1
                BookOrnament(kind: .corner, size: corner)
                    .scaleEffect(x: right ? -1 : 1, y: low ? -1 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: low ? (right ? .bottomTrailing : .bottomLeading) : (right ? .topTrailing : .topLeading))
                    .padding(inset + em(0.62))
                    .opacity(0.8 * Easing.smoothstep((drawn - 0.35) / 0.65))
            }
        }
        .foregroundStyle(ink.opacity(0.72))
    }
}

/// A rule round a page, drawn from the middle of the side by the fold both
/// ways at once.
private struct BookBorderLine: Shape {
    let drawn: Double
    let mirrored: Bool

    func path(in rect: CGRect) -> Path {
        let near = mirrored ? rect.minX : rect.maxX, far = mirrored ? rect.maxX : rect.minX
        let start = CGPoint(x: near, y: rect.midY), end = CGPoint(x: far, y: rect.midY)
        var path = Path()
        for edge in [rect.minY, rect.maxY] {
            var half = Path()
            half.addLines([start, CGPoint(x: near, y: edge), CGPoint(x: far, y: edge), end])
            path.addPath(drawn >= 1 ? half : half.trimmedPath(from: 0, to: CGFloat(Easing.smoothstep(drawn))))
        }
        return path
    }
}

/// The fold between the pages: both curve down into it, darkest at the
/// stitching.
private struct BookFold: View {
    var body: some View {
        let shade = Color(red: 0.24, green: 0.17, blue: 0.11)
        LinearGradient(stops: [
            .init(color: shade.opacity(0), location: 0.40), .init(color: shade.opacity(0.06), location: 0.455),
            .init(color: shade.opacity(0.20), location: 0.486), .init(color: shade.opacity(0.46), location: 0.4995),
            .init(color: shade.opacity(0.46), location: 0.5005), .init(color: shade.opacity(0.17), location: 0.512),
            .init(color: shade.opacity(0.05), location: 0.54), .init(color: shade.opacity(0), location: 0.585),
        ], startPoint: .leading, endPoint: .trailing)
            .padding(.vertical, -4000)
    }
}

/// A printer's ornament from Hoefler Text Ornaments; nothing where the font
/// is missing.
struct BookOrnament: View {
    enum Kind {
        case corner, leaf, flower, rule

        var letter: String {
            switch self {
            case .corner: return "\u{F063}"
            case .leaf: return "\u{F073}"
            case .flower: return "\u{F031}"
            case .rule: return "\u{F039}"
            }
        }
    }

    let kind: Kind
    /// How wide it is.
    let size: CGFloat
    static let face = "HoeflerText-Ornaments"
    static let isThere = NSFont(name: face, size: 12) != nil

    var body: some View {
        if Self.isThere, let shape = Self.outline(kind) {
            let box = shape.boundingRect, scale = size / max(box.width, 0.001)
            shape.applying(CGAffineTransform(translationX: -box.minX, y: -box.minY).concatenating(CGAffineTransform(scaleX: scale, y: scale)))
                .fill()
                .frame(width: size, height: box.height * scale)
        }
    }

    /// Its outline, right way up.
    private static func outline(_ kind: Kind) -> Path? {
        let font = CTFontCreateWithName(face as CFString, 100, nil)
        var letters = Array(kind.letter.utf16), glyphs = [CGGlyph](repeating: 0, count: letters.count)
        guard CTFontGetGlyphsForCharacters(font, &letters, &glyphs, letters.count) else { return nil }
        var flip = CGAffineTransform(scaleX: 1, y: -1)
        return CTFontCreatePathForGlyph(font, glyphs[0], &flip).map { Path($0) }
    }
}
