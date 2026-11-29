import SwiftUI

// MARK: - Karaoke scoring on screen: the D3 end card and the night stats
//
// D3 Editorial (work/karaoke-mode-renders/round2/score-notes/round2d, set
// as in round2e/D3-card-F1): the song's one score, who sang, and "Top
// scores · last thirty days". The night stats are N1 · Columns (round2e
// §4), in the card's language. Neither has a panel or outlined type: a
// vignette scrim (drawn under the lyrics, which are never darkened), a soft
// type shadow, SF Pro Thin numbers against Black, New York italic for the
// human words, tracked capitals and leader dots. Laid out in 1080p px,
// scaled by the layer's height and anchored to its sides.

/// The faces, in one place: D3's SF Pro (Thin, Light and Black numbers);
/// set `numbers` to `.rounded` for round 2e's F1.
enum KaraokeCardFaces {
    static let numbers: Font.Design = .default
    static func thin(_ size: CGFloat) -> Font { .system(size: size, weight: .thin, design: numbers).monospacedDigit() }
    static func light(_ size: CGFloat) -> Font { .system(size: size, weight: .light, design: numbers).monospacedDigit() }
    static func black(_ size: CGFloat) -> Font { .system(size: size, weight: .black, design: numbers).monospacedDigit() }
    static func caps(_ size: CGFloat, _ weight: Font.Weight) -> Font { .system(size: size, weight: weight, design: numbers) }
    /// New York.
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }
    static func italic(_ size: CGFloat) -> Font { serif(size).italic() }
}

/// D3's colours and surface.
enum KaraokeCardStyle {
    /// The one accent: D3's light blue (lighter than karaoke blue).
    static let accent = Color(red: 0.45, green: 0.66, blue: 1.0)
    /// The scrim: black over everything, then a vignette from clear at
    /// `vignetteFrom` px to black `vignetteOpacity` at `vignetteTo` px.
    static let scrimOpacity = 0.42
    static let vignetteFrom: CGFloat = 300
    static let vignetteTo: CGFloat = 1150
    static let vignetteOpacity = 0.6
    /// The type's shadow.
    static let shadowOpacity = 0.5
    static let shadowRadius: CGFloat = 18
    /// Leader dots: `dot` px every `pitch` px, white at `dotOpacity`.
    static let dot: CGFloat = 4
    static let pitch: CGFloat = 14
    static let dotOpacity = 0.45
    /// The side margin (px at 1080p).
    static let margin: CGFloat = 150

    static func drawScrim(_ context: GraphicsContext, size: CGSize, opacity: Double) {
        guard opacity > 0.002 else { return }
        let s = size.height / 1080
        var c = context
        c.opacity *= opacity
        let all = Path(CGRect(origin: .zero, size: size))
        c.fill(all, with: .color(.black.opacity(scrimOpacity)))
        let centre = CGPoint(x: size.width / 2, y: size.height / 2)
        c.fill(all, with: .radialGradient(Gradient(colors: [.clear, .black.opacity(vignetteOpacity)]), center: centre,
                                          startRadius: vignetteFrom * s, endRadius: vignetteTo * s))
    }
}

/// Draws type on a baseline, in 1080p px scaled by `s`.
struct KaraokeCardInk {
    var context: GraphicsContext
    let s: CGFloat

    enum Anchor { case leading, centre, trailing }

    /// Tracked capitals.
    func caps(_ string: String, _ size: CGFloat, _ weight: Font.Weight = .semibold, tracking: CGFloat = 0.12,
              opacity: Double = 1) -> Text {
        Text(string.uppercased()).font(KaraokeCardFaces.caps(size * s, weight)).tracking(size * s * tracking)
            .foregroundColor(.white.opacity(opacity))
    }

    func width(_ text: Text) -> CGFloat { context.resolve(text).measure(in: CGSize(width: 1e5, height: 1e5)).width }

    /// Draws `text` with its first baseline at `baseline` (px at 1080p);
    /// `x` is in points. Returns its width in points.
    @discardableResult
    func draw(_ text: Text, x: CGFloat, baseline: CGFloat, anchor: Anchor = .leading, opacity: Double = 1,
              dy: CGFloat = 0) -> CGFloat {
        let resolved = context.resolve(text)
        let size = resolved.measure(in: CGSize(width: 1e5, height: 1e5))
        let ascent = resolved.firstBaseline(in: size)
        let left: CGFloat
        switch anchor {
        case .leading: left = x
        case .centre: left = x - size.width / 2
        case .trailing: left = x - size.width
        }
        guard opacity > 0.002 else { return size.width }
        var c = context
        c.opacity *= opacity
        c.draw(resolved, at: CGPoint(x: left, y: baseline * s + dy * s - ascent), anchor: .topLeading)
        return size.width
    }

    /// Leader dots from `from` to `to` (points), drawn out to `progress`.
    func leader(from: CGFloat, to: CGFloat, baseline: CGFloat, progress: Double, opacity: Double = 1) {
        let dot = KaraokeCardStyle.dot * s, step = KaraokeCardStyle.pitch * s
        guard to - from > dot, progress > 0 else { return }
        let end = from + (to - from) * CGFloat(min(1, progress))
        var x = from + dot
        var c = context
        c.opacity *= opacity
        while x + dot <= end {
            c.fill(Path(ellipseIn: CGRect(x: x, y: baseline * s - dot, width: dot, height: dot)),
                   with: .color(.white.opacity(KaraokeCardStyle.dotOpacity)))
            x += step
        }
    }

    /// A figure counting, rolling up inside its own box: `value` between
    /// whole numbers rolls the next one in from below.
    func rolling(_ value: Double, font: Font, size: CGFloat, x: CGFloat, baseline: CGFloat, colour: Color = .white,
                 opacity: Double = 1) {
        let whole = value.rounded(.down), frac = value - whole
        let n = Int(whole)
        var c = context
        c.opacity *= opacity
        // The figures' own box: cap height (about 0.72 em) with a little
        // room, so a figure rolling in or out never reaches the lines around.
        let top = (baseline - size * 0.80) * s, bottom = (baseline + size * 0.06) * s
        c.clip(to: Path(CGRect(x: x - size * s, y: top, width: size * s * 6, height: bottom - top)))
        let ink = KaraokeCardInk(context: c, s: s)
        let roll = size * 1.2
        ink.draw(Text("\(n)").font(font).foregroundColor(colour), x: x, baseline: baseline - CGFloat(frac) * roll)
        if frac > 0.001 {
            ink.draw(Text("\(n + 1)").font(font).foregroundColor(colour), x: x, baseline: baseline + CGFloat(1 - frac) * roll)
        }
    }

    /// `string` cut with "…" to fit `maxWidth` points in `font`.
    func fitted(_ string: String, font: Font, maxWidth: CGFloat) -> String {
        if width(Text(string).font(font)) <= maxWidth { return string }
        let characters = Array(string)
        var low = 0, high = characters.count
        while low < high {
            let mid = (low + high + 1) / 2
            let candidate = String(characters.prefix(mid)).trimmingCharacters(in: .whitespaces) + "…"
            if width(Text(candidate).font(font)) <= maxWidth { low = mid } else { high = mid - 1 }
        }
        return String(characters.prefix(low)).trimmingCharacters(in: .whitespaces) + "…"
    }
}

// MARK: - The end card (D3)

/// What the end card shows.
struct KaraokeEndCard: Equatable {
    struct Singer: Equatable {
        var name: String
        var colourIndex: Int
    }

    struct Row: Equatable {
        var rank: Int
        var score: Int
        var title: String
        /// "Alto · Sat 22 Nov"; tonight's: who sang.
        var detail: String
        var tonight: Bool
        var isNew: Bool
    }

    /// The song's one score (0…100).
    var total: Int
    var singers: [Singer]
    var song: String
    /// This song's place in the 30 days (nil: not ranked).
    var rank: Int?
    /// The top 5 of the last 30 days.
    var rows: [Row]
    /// Some of Pitch came from the song's own melody.
    var melody: Bool

    /// The card for a song's result and the ranking entry it made.
    static func make(result: KaraokeSongResult, entry: KaraokeRankingEntry?, entries: [KaraokeRankingEntry], now: Date,
                     tonightSince: Date?, locale: Locale = .current, timeZone: TimeZone = .current) -> KaraokeEndCard {
        let rows = KaraokeRankingRow.rows(entries, now: now, tonightSince: tonightSince, newest: entry?.id,
                                          locale: locale, timeZone: timeZone)
        let title = entry?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return KaraokeEndCard(total: result.total,
                              singers: result.singers.map { Singer(name: $0.name, colourIndex: $0.index) },
                              song: title.isEmpty ? "Unknown Song" : title,
                              rank: entry.flatMap { KaraokeRanking.rank(of: $0.id, in: entries, now: now) },
                              rows: rows.map { Row(rank: $0.rank, score: $0.score, title: $0.title, detail: $0.detail,
                                                   tonight: $0.tonight, isNew: $0.isNew) },
                              melody: result.singers.contains { $0.score.shownLabel == KaraokeScore.melodyLabel })
    }

    /// The small line under the score, in D3's words.
    var footnote: String {
        melody ? "Performance score · melody estimated from the song" : "Performance score · no melody data"
    }

    /// "No. 3 of the last thirty days".
    var placeLine: String? { rank.map { "No. \($0) of the last thirty days" } }
}

struct KaraokeEndCardDrawing {
    let card: KaraokeEndCard
    var motion = KaraokeMotion.settled
    var exit = KaraokeExit()

    typealias T = KaraokeCardTimeline

    enum Layout {
        static let namesBaseline: CGFloat = 215
        static let nameSize: CGFloat = 34
        static let nameRule = CGSize(width: 40, height: 3)
        static let nameRuleDrop: CGFloat = 16
        static let songBaseline: CGFloat = 298
        static let songSize: CGFloat = 56
        static let scoreBaseline: CGFloat = 655
        static let scoreSize: CGFloat = 400
        static let slashShare: CGFloat = 0.23
        static let newBaseline: CGFloat = 766
        static let newRule: CGFloat = 56
        static let footBaseline: CGFloat = 818
        /// The ranking's left edge from the right side (px at 1080p), and its width.
        static let rankingFromRight: CGFloat = 880
        static let rankingWidth: CGFloat = 738
        static let headerBaseline: CGFloat = 222
        static let firstRow: CGFloat = 310
        static let rowPitch: CGFloat = 110
        static let detailDrop: CGFloat = 36
        static let titleIndent: CGFloat = 44
    }

    /// The content (the scrim is drawn apart, under the lyrics).
    func draw(_ context: GraphicsContext, size: CGSize) {
        let s = size.height / 1080
        var c = context
        c.opacity *= exit.content
        c.translateBy(x: 0, y: -CGFloat(exit.lift) * s)
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(KaraokeCardStyle.shadowOpacity),
                                    radius: KaraokeCardStyle.shadowRadius * s))
            drawLeft(layer, s: s, width: size.width)
            drawRanking(layer, s: s, width: size.width)
        }
    }

    var scrim: Double { motion.progress(T.scrim.start, T.scrim.duration) * exit.scrim }

    private func drawLeft(_ context: GraphicsContext, s: CGFloat, width: CGFloat) {
        let ink = KaraokeCardInk(context: context, s: s)
        let left = KaraokeCardStyle.margin * s
        let room = width * 0.47 - left
        // Who sang: tracked capitals, each over a rule in their mic's colour.
        let names = motion.progress(T.names.start, T.names.duration, settle: true)
        let namesRise = CGFloat(motion.rise(names, T.nameRise))
        var parts: [(Text, Color?)] = []
        for (index, singer) in card.singers.enumerated() {
            if index > 0 { parts.append((Text("  &  ").font(KaraokeCardFaces.italic(36 * s)).foregroundColor(.white.opacity(0.7)), nil)) }
            parts.append((ink.caps(singer.name, Layout.nameSize, tracking: 0.16), KaraokeMicSwatch.colour(index: singer.colourIndex)))
        }
        let total = parts.reduce(0) { $0 + ink.width($1.0) }
        var namesInk = ink
        if total > room, total > 0 { namesInk.context.scaleBy(x: room / total, y: room / total) }
        let fit = total > room && total > 0 ? room / total : 1
        var x = left / fit
        for (text, colour) in parts {
            let w = namesInk.draw(text, x: x, baseline: Layout.namesBaseline / fit, opacity: names, dy: namesRise / fit)
            if let colour {
                var rule = namesInk.context
                rule.opacity *= names
                rule.fill(Path(CGRect(x: x, y: (Layout.namesBaseline + Layout.nameRuleDrop + namesRise) * s / fit,
                                      width: Layout.nameRule.width * s, height: Layout.nameRule.height * s)), with: .color(colour))
            }
            x += w
        }
        // The song, in italics.
        let song = motion.progress(T.song.start, T.song.duration, settle: true)
        let songFont = KaraokeCardFaces.italic(Layout.songSize * s)
        ink.draw(Text(ink.fitted(card.song, font: songFont, maxWidth: room)).font(songFont).foregroundColor(.white.opacity(0.9)),
                 x: left, baseline: Layout.songBaseline, opacity: song, dy: CGFloat(motion.rise(song, T.nameRise)))
        // The score counting up, then "/100" landing.
        let scoreFont = KaraokeCardFaces.thin(Layout.scoreSize * s)
        let finalWidth = ink.width(Text("\(card.total)").font(scoreFont))
        let counting = motion.age == nil || motion.reduced ? 1 : motion.progress(T.countUp.start, T.countUp.duration)
        let scoreIn: Double
        if let age = motion.age, !motion.reduced {
            scoreIn = min(1, max(0, (age - T.countUp.start) / T.scoreFade))
        } else {
            scoreIn = motion.progress(0, 0)
        }
        let shown = Double(card.total) * counting
        ink.rolling(shown, font: scoreFont, size: Layout.scoreSize, x: left + finalWidth - ink.width(Text("\(Int(shown.rounded(.down)))").font(scoreFont)),
                    baseline: Layout.scoreBaseline, opacity: scoreIn)
        let slash = motion.progress(T.slash.start, T.slash.duration, settle: true)
        var slashContext = context
        let slashX = left + finalWidth + 6 * s
        let scale = motion.reduced ? 1 : 1 + T.slashScale * (1 - slash)
        slashContext.translateBy(x: slashX, y: Layout.scoreBaseline * s)
        slashContext.scaleBy(x: scale, y: scale)
        slashContext.translateBy(x: -slashX, y: -Layout.scoreBaseline * s)
        KaraokeCardInk(context: slashContext, s: s)
            .draw(Text("/100").font(KaraokeCardFaces.black(Layout.scoreSize * Layout.slashShare * s)).foregroundColor(.white),
                  x: slashX, baseline: Layout.scoreBaseline, opacity: slash, dy: -CGFloat(motion.rise(slash, T.slashDrop)))
        // "— New  No. 3 of the last thirty days".
        if let place = card.placeLine {
            let rule = motion.progress(T.newRule.start, T.newRule.duration)
            var ruleContext = context
            ruleContext.fill(Path(CGRect(x: left, y: (Layout.newBaseline - 11) * s, width: Layout.newRule * s * CGFloat(rule),
                                         height: 2 * s)), with: .color(KaraokeCardStyle.accent))
            let new = motion.progress(T.newText.start, T.newText.duration)
            let slide = -CGFloat(motion.rise(new, T.newSlide)) * s
            ruleContext.translateBy(x: slide, y: 0)
            let textInk = KaraokeCardInk(context: ruleContext, s: s)
            let x0 = left + (Layout.newRule + 16) * s
            let w = textInk.draw(Text("New").font(KaraokeCardFaces.italic(36 * s)).foregroundColor(KaraokeCardStyle.accent),
                                 x: x0, baseline: Layout.newBaseline, opacity: new)
            textInk.draw(ink.caps(place, 26, .medium, tracking: 0.1), x: x0 + w + 16 * s, baseline: Layout.newBaseline - 1,
                         opacity: new)
        }
        let foot = motion.progress(T.footnote.start, T.footnote.duration)
        ink.draw(ink.caps(card.footnote, 22, .regular, tracking: 0.1, opacity: 0.6), x: left, baseline: Layout.footBaseline,
                 opacity: foot)
    }

    private func drawRanking(_ context: GraphicsContext, s: CGFloat, width: CGFloat) {
        let ink = KaraokeCardInk(context: context, s: s)
        let left = width - Layout.rankingFromRight * s
        let right = left + Layout.rankingWidth * s
        let header = motion.progress(T.header.start, T.header.duration)
        ink.draw(ink.caps("Top scores · last thirty days", 26, tracking: 0.18), x: left, baseline: Layout.headerBaseline,
                 opacity: header)
        let light = motion.progress(T.light.start, T.light.duration)
        for (index, row) in card.rows.enumerated() {
            let start = T.rowsStart + Double(index) * T.rowStagger
            let k = motion.progress(start, T.row, settle: true)
            let dots = motion.progress(start + T.leaderDelay, T.leader)
            let baseline = Layout.firstRow + CGFloat(index) * Layout.rowPitch
            let dy = CGFloat(motion.rise(k, T.rowRise))
            // This song's row lights last: a soft accent wash blooms once.
            if row.isNew, motion.age != nil, !motion.reduced {
                let bloom = max(0, sin(.pi * min(1, light)))
                if bloom > 0.002 {
                    let wash = CGRect(x: left - 20 * s, y: (baseline - 62 + dy) * s, width: 760 * s, height: 110 * s)
                    context.fill(Path(wash), with: .linearGradient(
                        Gradient(colors: [KaraokeCardStyle.accent.opacity(T.washPeak * bloom), .clear]),
                        startPoint: CGPoint(x: wash.minX, y: 0), endPoint: CGPoint(x: wash.maxX, y: 0)))
                }
            }
            ink.draw(Text("\(row.rank)").font(KaraokeCardFaces.thin(30 * s)).foregroundColor(.white.opacity(0.7)),
                     x: left, baseline: baseline, opacity: k, dy: dy)
            // The score on the right: Light, or this song's in the accent's Black.
            let scoreWidth = ink.width(Text("\(row.score)").font(KaraokeCardFaces.light(44 * s)))
            let lit = row.isNew ? light : 0
            ink.draw(Text("\(row.score)").font(KaraokeCardFaces.light(44 * s)).foregroundColor(.white), x: right,
                     baseline: baseline, anchor: .trailing, opacity: k * (1 - lit), dy: dy)
            var newWidth: CGFloat = 0
            if row.isNew {
                newWidth = ink.draw(Text("\(row.score)").font(KaraokeCardFaces.black(44 * s)).foregroundColor(KaraokeCardStyle.accent),
                                    x: right, baseline: baseline, anchor: .trailing, opacity: k * lit, dy: dy)
            }
            let titleX = left + Layout.titleIndent * s
            let tonightWidth = row.tonight ? ink.width(Text("tonight").font(KaraokeCardFaces.italic(28 * s))) + 14 * s : 0
            let titleFont = KaraokeCardFaces.serif(42 * s, row.isNew ? .semibold : .regular)
            let titleRoom = right - max(scoreWidth, newWidth) - 60 * s - tonightWidth - titleX
            let title = ink.fitted(row.title, font: titleFont, maxWidth: titleRoom)
            var x = titleX + ink.draw(Text(title).font(titleFont).foregroundColor(.white), x: titleX, baseline: baseline,
                                      opacity: k, dy: dy)
            if row.tonight {
                x += 14 * s
                x += ink.draw(Text("tonight").font(KaraokeCardFaces.italic(28 * s)).foregroundColor(KaraokeCardStyle.accent),
                              x: x, baseline: baseline, opacity: k, dy: dy)
            }
            var dotsInk = ink
            dotsInk.context.translateBy(x: 0, y: dy * s)
            dotsInk.leader(from: x + 14 * s, to: right - max(scoreWidth, newWidth) - 14 * s, baseline: baseline - 6,
                           progress: dots, opacity: k)
            ink.draw(ink.caps(row.detail, 22, .regular, tracking: 0.08, opacity: 0.65), x: titleX,
                     baseline: baseline + Layout.detailDrop, opacity: k, dy: dy)
        }
    }
}

// MARK: - The night stats (N1 · Columns)

struct KaraokeNightStatsDrawing {
    let stats: KaraokeNightStats
    var motion = KaraokeMotion.settled
    var exit = KaraokeExit()
    /// A change while up: the stats shown before, and seconds since.
    var previous: KaraokeNightStats?
    var changeAge: Double?
    var locale: Locale = .current
    var timeZone: TimeZone = .current

    typealias T = KaraokeStatsTimeline

    enum Layout {
        static let headerBaseline: CGFloat = 155
        static let subBaseline: CGFloat = 205
        static let width: CGFloat = 1620
        static let gap: CGFloat = 96
        /// The widest a column gets (two singers), and the width its type is
        /// set for (three); narrower columns scale their type down.
        static let widest: CGFloat = 762
        static let designWidth: CGFloat = 476
        static let leaderWidth: CGFloat = 500
        static let nameBaseline: CGFloat = 305
        static let tonightBaseline: CGFloat = 368
        static let bestBaseline: CGFloat = 520
        static let bestSize: CGFloat = 160
        static let accentBaseline: CGFloat = 580
        static let rows: [CGFloat] = [655, 718, 780]
        static let rangeY: CGFloat = 818
        static let rangeLabels: CGFloat = 852
        static let footerBaseline: CGFloat = 982
    }

    /// The columns' x (px at 1080p, from the left margin) and width, for
    /// `count` singers across `width` px: equal columns `gap` apart, none
    /// wider than `widest`.
    static func columns(count: Int, width: CGFloat = Layout.width) -> [(x: CGFloat, width: CGFloat)] {
        guard count > 0 else { return [] }
        let each = min(Layout.widest, (width - Layout.gap * CGFloat(count - 1)) / CGFloat(count))
        return (0..<count).map { (CGFloat($0) * (each + Layout.gap), each) }
    }

    /// Type scale for a column `width` px wide.
    static func typeScale(width: CGFloat) -> CGFloat { min(1, width / Layout.designWidth) }

    var scrim: Double { motion.progress(T.scrim.start, T.scrim.duration) * exit.scrim }

    func draw(_ context: GraphicsContext, size: CGSize) {
        let s = size.height / 1080
        var c = context
        c.opacity *= exit.content
        c.translateBy(x: 0, y: -CGFloat(exit.lift) * s)
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: .black.opacity(KaraokeCardStyle.shadowOpacity),
                                    radius: KaraokeCardStyle.shadowRadius * s))
            drawContent(layer, s: s, width: size.width)
        }
    }

    private func drawContent(_ context: GraphicsContext, s: CGFloat, width: CGFloat) {
        let ink = KaraokeCardInk(context: context, s: s)
        let left = KaraokeCardStyle.margin * s
        let across = width / s - 2 * KaraokeCardStyle.margin
        let header = motion.progress(T.header.start, T.header.duration)
        let w = ink.draw(Text("Night stats").font(KaraokeCardFaces.italic(60 * s)).foregroundColor(.white), x: left,
                         baseline: Layout.headerBaseline, opacity: header)
        let line = "\(KaraokeNightStats.day(stats.date, locale: locale, timeZone: timeZone)) · \(KaraokeNightStats.soFar(stats.songsTonight))"
        ink.draw(ink.caps(line, 24, .medium, tracking: 0.14, opacity: 0.7), x: left + w + 28 * s,
                 baseline: Layout.headerBaseline, opacity: header)
        ink.draw(ink.caps("Each singer · last thirty days", 22, .regular, tracking: 0.14, opacity: 0.55), x: left,
                 baseline: Layout.subBaseline, opacity: header)
        for (index, column) in Self.columns(count: stats.singers.count, width: across).enumerated() {
            let singer = stats.singers[index]
            let was = previous?.singers.first { $0.name == singer.name }
            drawColumn(context, singer: singer, was: was, x: left + column.x * s, width: column.width, s: s,
                       delay: Double(index) * T.columnStagger)
        }
        let footer = motion.progress(T.footer.start, T.footer.duration)
        if let next = stats.upNext {
            let w = ink.draw(ink.caps("Up next", 22, .semibold, tracking: 0.16, opacity: 0.75), x: left,
                             baseline: Layout.footerBaseline, opacity: footer)
            let font = KaraokeCardFaces.italic(34 * s)
            ink.draw(Text(ink.fitted(next, font: font, maxWidth: across * s * 0.5)).font(font).foregroundColor(.white),
                     x: left + w + 14 * s, baseline: Layout.footerBaseline, opacity: footer)
        }
        ink.draw(ink.caps("Saved on this Mac for \(KaraokeRanking.keptDays) days", 22, .regular, tracking: 0.12, opacity: 0.55),
                 x: width - left, baseline: Layout.footerBaseline, anchor: .trailing, opacity: footer)
    }

    private func drawColumn(_ context: GraphicsContext, singer: KaraokeSingerNight, was: KaraokeSingerNight?, x: CGFloat,
                            width: CGFloat, s: CGFloat, delay: Double) {
        let k = Self.typeScale(width: width)
        var c = context
        // The column's type scales about its own top-left corner.
        c.translateBy(x: x, y: Layout.nameBaseline * s)
        c.scaleBy(x: k, y: k)
        c.translateBy(x: -x, y: -Layout.nameBaseline * s)
        func yy(_ baseline: CGFloat) -> CGFloat { Layout.nameBaseline + (baseline - Layout.nameBaseline) }
        let ink = KaraokeCardInk(context: c, s: s)
        let changing = changeAge != nil && was != nil && !motion.reduced
        let change = changeAge ?? 0
        // Name and its colour rule; "3 songs tonight".
        let name = motion.progress(T.name.start + delay, T.name.duration, settle: true)
        let rise = CGFloat(motion.rise(name, T.nameRise))
        let colour = KaraokeMicSwatch.colour(index: singer.colourIndex)
        let nameFont = KaraokeCardFaces.caps(36 * s, .semibold)
        let nameText = Text(ink.fitted(singer.name.uppercased(), font: nameFont, maxWidth: width * s / k))
            .font(nameFont).tracking(36 * s * 0.16).foregroundColor(.white)
        ink.draw(nameText, x: x, baseline: yy(Layout.nameBaseline), opacity: name, dy: rise)
        var rule = c
        rule.opacity *= name
        rule.fill(Path(CGRect(x: x, y: (Layout.nameBaseline + 17 + rise) * s, width: 48 * s, height: 4 * s)), with: .color(colour))
        ink.draw(Text(KaraokeNightStats.tonightLine(singer.tonight)).font(KaraokeCardFaces.italic(30 * s))
                    .foregroundColor(.white.opacity(0.75)), x: x, baseline: Layout.tonightBaseline, opacity: name, dy: rise)
        // The best, counting up (or rolling on from the last figure), then "BEST".
        let bestFont = KaraokeCardFaces.thin(Layout.bestSize * s)
        var value = Double(singer.best)
        if motion.age != nil, !motion.reduced {
            if changing, let was {
                value = Double(was.best) + Double(singer.best - was.best) * Easing.easeOut(change / T.recount)
            } else {
                value *= motion.progress(T.countUp.start, T.countUp.duration)
            }
        }
        let bestWidth = ink.width(Text("\(singer.best)").font(bestFont))
        let figure = motion.age == nil || motion.reduced ? motion.progress(0, 0)
            : min(1, max(0, (motion.age! - T.countUp.start) / 0.2))
        ink.rolling(value, font: bestFont, size: Layout.bestSize, x: x + bestWidth
                        - ink.width(Text("\(Int(value.rounded(.down)))").font(bestFont)),
                    baseline: Layout.bestBaseline, opacity: figure)
        let best = motion.progress(T.best.start, T.best.duration, settle: true)
        ink.draw(ink.caps("Best", 30, .black, tracking: 0.06), x: x + bestWidth + 14 * s, baseline: Layout.bestBaseline,
                 opacity: best, dy: -CGFloat(motion.rise(best, T.bestDrop)))
        // "— New  UP FROM 97", or when the best was set.
        var newRule = motion.progress(T.newRule.start, T.newRule.duration)
        var newText = motion.progress(T.newText.start, T.newText.duration)
        if changing, singer.upFrom != was?.upFrom {
            newRule = Easing.easeOut((change - T.newAgain) / T.newAgainDuration)
            newText = newRule
        }
        if let from = singer.upFrom {
            let accent = c
            accent.fill(Path(CGRect(x: x, y: (Layout.accentBaseline - 10) * s, width: 40 * s * CGFloat(newRule), height: 2 * s)),
                        with: .color(KaraokeCardStyle.accent))
            let w = ink.draw(Text("New").font(KaraokeCardFaces.italic(32 * s)).foregroundColor(KaraokeCardStyle.accent),
                             x: x + 52 * s, baseline: Layout.accentBaseline, opacity: newText)
            ink.draw(ink.caps("Up from \(from)", 22, .medium), x: x + 52 * s + w + 12 * s, baseline: Layout.accentBaseline - 1,
                     opacity: newText)
        } else {
            let set = singer.bestTonight ? "Set tonight"
                : "Set \(KaraokeNightStats.shortDay(singer.bestDate, locale: locale, timeZone: timeZone))"
            ink.draw(ink.caps(set, 22, .regular, opacity: 0.6), x: x, baseline: Layout.accentBaseline - 1, opacity: newText)
        }
        // Average, Songs, Range tonight, with leader dots.
        let rowWidth = min(Layout.leaderWidth, width / k) * s
        let values: [(String, String, CGFloat)] = [("Average", "\(singer.average)", 42), ("Songs", "\(singer.songs)", 42),
                                                   ("Range tonight", singer.range?.text ?? "—", 38)]
        for (index, row) in values.enumerated() {
            let start = T.rowsStart + delay + Double(index) * T.rowStagger
            let p = motion.progress(start, T.row, settle: true)
            let dy = CGFloat(motion.rise(p, T.rowRise))
            let baseline = Layout.rows[index]
            let labelWidth = ink.draw(ink.caps(row.0, 22, .medium, tracking: 0.12, opacity: 0.75), x: x, baseline: baseline,
                                      opacity: p, dy: dy)
            let valueWidth = ink.draw(Text(row.1).font(KaraokeCardFaces.light(row.2 * s)).foregroundColor(.white),
                                      x: x + rowWidth, baseline: baseline + 4, anchor: .trailing, opacity: p, dy: dy)
            var dotsInk = ink
            dotsInk.context.translateBy(x: 0, y: dy * s)
            dotsInk.leader(from: x + labelWidth + 12 * s, to: x + rowWidth - valueWidth - 12 * s, baseline: baseline - 4,
                           progress: motion.progress(start + T.leaderDelay, T.leader), opacity: p)
        }
        // The range on the shared scale.
        let rulePresence = motion.progress(T.rowsStart + delay + 2 * T.rowStagger, T.row, settle: true)
        var grow = motion.progress(T.span.start + delay, T.span.duration, settle: true)
        var from = singer.range
        if changing, let was, let old = was.range, let new = singer.range {
            let p = Easing.settle(change, T.spanMove)
            from = KaraokeNoteRange(low: Int((Double(old.low) + Double(new.low - old.low) * p).rounded()),
                                    high: Int((Double(old.high) + Double(new.high - old.high) * p).rounded()))
            grow = 1
        }
        drawRange(c, range: from, scale: stats.scale, colour: colour, x: x, width: rowWidth, s: s, grow: grow,
                  opacity: rulePresence)
    }

    /// The shared scale: a hairline with octave ticks and their names, and
    /// the singer's span in their colour with white-ringed ends.
    private func drawRange(_ context: GraphicsContext, range: KaraokeNoteRange?, scale: KaraokeNoteRange, colour: Color,
                           x: CGFloat, width: CGFloat, s: CGFloat, grow: Double, opacity: Double) {
        guard opacity > 0.002 else { return }
        var c = context
        c.opacity *= opacity
        let y = Layout.rangeY * s
        let span = Double(max(1, scale.high - scale.low))
        func px(_ note: Double) -> CGFloat { x + CGFloat((note - Double(scale.low)) / span) * width }
        var hair = Path()
        hair.move(to: CGPoint(x: x, y: y))
        hair.addLine(to: CGPoint(x: x + width, y: y))
        c.stroke(hair, with: .color(.white.opacity(0.3)), lineWidth: max(1, s))
        let ink = KaraokeCardInk(context: c, s: s)
        for note in stride(from: scale.low, through: scale.high, by: 12) {
            var tick = Path()
            tick.move(to: CGPoint(x: px(Double(note)), y: y - 7 * s))
            tick.addLine(to: CGPoint(x: px(Double(note)), y: y + 7 * s))
            c.stroke(tick, with: .color(.white.opacity(0.5)), lineWidth: max(1, s))
            ink.draw(ink.caps(KaraokeNoteName.name(note), 22, .regular, tracking: 0.06, opacity: 0.55), x: px(Double(note)),
                     baseline: Layout.rangeLabels, anchor: .centre)
        }
        guard let range, grow > 0.001 else { return }
        let a = px(Double(range.low)), b = a + (px(Double(range.high)) - a) * CGFloat(min(1, grow))
        guard b > a + 0.5 else { return }
        c.fill(Path(roundedRect: CGRect(x: a, y: y - 4 * s, width: b - a, height: 8 * s), cornerRadius: 4 * s),
               with: .color(colour))
        for end in [a, b] {
            c.fill(Path(ellipseIn: CGRect(x: end - 5 * s, y: y - 5 * s, width: 10 * s, height: 10 * s)), with: .color(.white))
            c.fill(Path(ellipseIn: CGRect(x: end - 3 * s, y: y - 3 * s, width: 6 * s, height: 6 * s)), with: .color(colour))
        }
    }
}
