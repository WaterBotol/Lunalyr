import SwiftUI

// MARK: - Book's introduction: its title page
//
// The song opens (or, starting too soon, ends) on a title page: its cover,
// title, artist, album and credits down the middle of one page, in a fine
// printer's border that keeps the page from looking bare. The cover is
// printed on the paper, not laid on it. The ornaments are type: Hoefler
// Text's, which macOS has.

/// The page, `size` on a sheet drawn at `scale` points an em, as it is at
/// `time`.
struct BookTitlePage: View {
    let colophon: BookPage.Colophon
    let time: Double
    let size: CGSize
    let scale: CGFloat
    let metrics: BookMetrics
    let cover: NSImage?
    /// How far a cover that came late has faded in.
    let coverLevel: Double

    private var ink: Color { BookSheet.ink }
    private func em(_ ems: Double) -> CGFloat { CGFloat(ems * fit) * scale }

    private func sheet(_ ems: Double) -> CGFloat { CGFloat(ems) * scale }

    private var long: Bool { (colophon.title?.text.count ?? 0) > 30 }
    private var columns: Int { colophon.credits.count > 3 ? 2 : 1 }

    /// How much smaller it all is set where the page is too low for it (a
    /// wide screen, or a song with many credits).
    private var fit: Double {
        var tall = colophon.plate == nil ? 2.0 : 5.0
        if colophon.title != nil { tall += long ? 3.4 : 2.0 }
        if colophon.reading != nil { tall += 0.8 }
        if colophon.artist != nil { tall += 1.3 }
        if colophon.album != nil { tall += 1.1 }
        if !colophon.credits.isEmpty { tall += 1.6 + 2.8 * Double((colophon.credits.count + columns - 1) / columns) }
        // (Clear of the border, above and below.)
        return min(1, max(0.4, (Double(size.height / max(scale, 1)) - 3.0) / tall))
    }

    /// How far a part that starts at `start` has come in: a letter at a
    /// time, and before the prose comes back, out again.
    private func reveal(_ start: Double, over seconds: Double = BookInk.soak * 1.6) -> Double {
        min(colophon.leaving(at: time), min(1, max(0, (time - start) / seconds)))
    }

    var body: some View {
        VStack(spacing: 0) {
            if colophon.plate != nil {
                plate.padding(.bottom, em(0.95))
            } else {
                BookOrnament(kind: .leaf, size: em(1.9)).opacity(0.7 * reveal(colophon.start)).padding(.bottom, em(0.9))
            }
            if let title = colophon.title {
                line(title.text, size: long ? 1.2 : 1.45, italic: true, strength: 0.92, title.start, lines: 2)
            }
            if let reading = colophon.reading {
                line(reading.text, size: 0.5, italic: true, strength: 0.6, reading.start).padding(.top, em(0.2))
            }
            if let artist = colophon.artist {
                line(artist.text, size: 0.74, small: true, strength: 0.75, artist.start).padding(.top, em(0.25))
            }
            if let album = colophon.album {
                line(album.text, size: 0.72, italic: true, strength: 0.66, album.start).padding(.top, em(0.12))
            }
            if !colophon.credits.isEmpty {
                Rectangle().frame(width: em(1.7), height: max(1, em(0.03))).opacity(0.45 * reveal(colophon.credits[0].start)).padding(.vertical, em(0.75))
                credits
            }
        }
        .frame(maxWidth: em(19))
        .frame(width: size.width, height: size.height)
        .background { border(reveal(colophon.start - 0.35, over: 1.3)) }
        .foregroundStyle(ink)
    }

    /// The cover as a printed picture: its own colours, the paper's tooth
    /// showing through the ink, and a fine rule round it.
    private var plate: some View {
        let side = em(3.8), shown = Easing.smoothstep(reveal(colophon.plate?.start ?? colophon.start))
        return ZStack {
            if let cover {
                Image(nsImage: cover)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: side, height: side)
                    .clipped()
                    .overlay { BookGrain(ems: side / max(scale, 1)) }
                    .opacity(coverLevel)
            }
            Rectangle().stroke(ink.opacity(0.5), lineWidth: em(0.03)).padding(-em(0.2))
        }
        .frame(width: side, height: side)
        .opacity(shown)
    }

    /// One under another; more than three in two columns.
    private var credits: some View {
        let rows = stride(from: 0, to: colophon.credits.count, by: columns).map { Array(colophon.credits[$0..<min($0 + columns, colophon.credits.count)]) }
        return VStack(spacing: em(0.8)) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .top, spacing: em(0.8)) {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, credit in
                        VStack(spacing: 0) {
                            if let role = credit.role { line(role, size: 0.62, small: true, strength: 0.58, credit.start) }
                            line(credit.names, size: 1.0, strength: 0.86, credit.start + (credit.role == nil ? 0 : 0.2), lines: 2)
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

    /// A fine rule round the page with a flourish in each corner, faint,
    /// drawn on from the middle of the top and the foot.
    private func border(_ drawn: Double) -> some View {
        let corner = sheet(1.9)
        return ZStack {
            BookBorderLine(drawn: drawn).stroke(lineWidth: sheet(0.045))
            BookBorderLine(drawn: drawn).stroke(lineWidth: sheet(0.022)).padding(sheet(0.26))
            ForEach(0..<4, id: \.self) { index in
                let right = index % 2 == 1, low = index > 1
                BookOrnament(kind: .corner, size: corner)
                    .scaleEffect(x: right ? -1 : 1, y: low ? -1 : 1)
                    .frame(maxWidth: .infinity, maxHeight: .infinity,
                           alignment: low ? (right ? .bottomTrailing : .bottomLeading) : (right ? .topTrailing : .topLeading))
                    .padding(sheet(0.62))
                    .opacity(Easing.smoothstep((drawn - 0.45) / 0.55))
            }
        }
        .foregroundStyle(ink.opacity(0.42))
    }
}

/// A rule round the page, drawn both ways at once from the middle of the top
/// and of the foot.
private struct BookBorderLine: Shape {
    let drawn: Double

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for from in [rect.minY, rect.maxY] {
            for side in [rect.minX, rect.maxX] {
                var part = Path()
                part.addLines([CGPoint(x: rect.midX, y: from), CGPoint(x: side, y: from), CGPoint(x: side, y: rect.midY)])
                path.addPath(drawn >= 1 ? part : part.trimmedPath(from: 0, to: CGFloat(Easing.smoothstep(drawn))))
            }
        }
        return path
    }
}

/// A printer's ornament from Hoefler Text Ornaments; nothing where the font
/// is missing.
struct BookOrnament: View {
    enum Kind {
        case corner, leaf

        var letter: String {
            switch self {
            case .corner: return "\u{F063}"
            case .leaf: return "\u{F073}"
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

/// The tooth of the paper through solid ink. (The sheet multiplies with the
/// paper, which alone all but hides its grain under strong colour.)
private struct BookGrain: View {
    /// How wide what it is on is, in ems.
    let ems: CGFloat

    var body: some View {
        if let scan = BookPaper.scan {
            GeometryReader { space in
                let tile = space.size.width / max(ems, 0.1) * CGFloat(BookPaper.tile)
                scan.resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: tile)
                    .frame(width: space.size.width, height: space.size.height)
                    .clipped()
            }
            .blendMode(.softLight)
            .opacity(0.7)
        }
    }
}
