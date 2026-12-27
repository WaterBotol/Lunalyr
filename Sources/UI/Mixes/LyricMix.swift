import Foundation

// Layouts that take turns within a song (the owner, 27 Dec 2026: "curate a few
// different mixes of layouts that work well together and replace the ready made
// looks with those mix layouts", "an auto mode that selects mixes based on the
// song genre").
//
// A mix has a few layouts for each part of a song. A verse is given room, a
// chorus is given the whole screen, and a chorus looks the same every time it
// comes back. A layout keeps the stage for a few lines, because within a layout
// one line hands over to the next in that layout's own way; from one layout to
// another it goes by a seam (`MixSeam`).

/// A kind of music, as a mix is chosen by.
enum MusicKind: String, CaseIterable, Sendable {
    case rock, pop, electronic, hipHop, soul, jazz, acoustic, classical
    /// Slow and hazy: dream pop, shoegaze, bedroom pop.
    case dream
    /// "Alternative" and "Indie", which say next to nothing: Apple files Nirvana, Beach House and Bon Iver under the
    /// one name. The artist's own styles are asked for then (`SongGenres.style`).
    case indie

    /// Read from a genre's name as a player gives it ("Alternative", "K-Pop",
    /// "Hip-Hop/Rap"). The narrower names are asked first: "Pop/Rock" is rock,
    /// "Dance Pop" electronic, "Indie Folk" acoustic.
    static func of(_ genre: String?) -> MusicKind? {
        guard let genre = genre?.lowercased(), !genre.isEmpty else { return nil }
        let names: [(MusicKind, [String])] = [
            (.hipHop, ["hip-hop", "hip hop", "rap", "trap", "drill", "grime", "ヒップホップ", "嘻哈", "힙합"]),
            (.soul, ["r&b", "rnb", "soul", "funk", "disco", "reggae", "afrobeat", "latin", "reggaeton"]),
            (.jazz, ["jazz", "blues", "bossa", "swing", "ジャズ", "爵士"]),
            (.classical, ["classical", "opera", "orchestra", "soundtrack", "score", "new age", "クラシック", "古典"]),
            (.acoustic, ["folk", "acoustic", "singer", "country", "ambient", "bluegrass", "americana", "chill", "lo-fi", "lofi", "easy listening"]),
            (.dream, ["dream", "shoegaze", "slowcore", "sadcore", "bedroom", "psychedel", "chillwave"]),
            (.rock, ["metal", "punk", "grunge", "emo", "hard rock", "garage rock", "britpop"]),
            (.electronic, ["electro", "dance", "house", "techno", "edm", "trance", "dubstep", "drum", "garage", "hyperpop", "synth", "エレクトロニック", "电子"]),
            (.indie, ["alternative", "indie"]),
            (.rock, ["rock", "ロック", "摇滚", "록"]),
            (.pop, ["pop", "anime", "vocal", "musical", "ポップ", "アニメ", "歌謡", "流行", "가요"]),
        ]
        return names.first { $0.1.contains { genre.contains($0) } }?.0
    }

    /// What most of an artist's styles amount to ("dream pop" 18, "indie pop" 9, "shoegaze" 6), by how often each was given.
    static func of(styles: [String: Int]) -> MusicKind? {
        var sums: [MusicKind: Int] = [:]
        for (style, count) in styles where count > 0 && !style.lowercased().contains("vocals") {
            // (Here "indie rock" says rock, and "indie" by itself nothing.)
            let name = style.lowercased().replacingOccurrences(of: "alternative", with: "").replacingOccurrences(of: "indie", with: "")
            guard let kind = of(name), kind != .indie else { continue }
            sums[kind, default: 0] += count
        }
        return allCases.filter { sums[$0] != nil }.max { sums[$0]! < sums[$1]! }
    }

    /// Where the player names no genre (Spotify, a browser): what the pace of
    /// the words and the cover suggest.
    static func guessed(_ mood: TrackMood) -> MusicKind {
        switch (mood.energy, mood.organic) {
        case (0.72..., ..<0.5): return .electronic
        case (0.72..., _): return .rock
        case (..<0.42, 0.52...): return .acoustic
        case (..<0.42, _): return .soul
        default: return .pop
        }
    }
}

struct LyricMix: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let detail: String
    /// The two typefaces all of it is set in, unless the user has chosen one of their own.
    let type: MixType
    var verse: [LyricComposition]
    var build: [LyricComposition]
    var chorus: [LyricComposition]
    var bridge: [LyricComposition]
    /// On to another part of the song: into a chorus, out of one, and to any other (a bridge), in turn. Inside a part one
    /// layout gives way to the next quietly (`within`), so that a big move says that the song has moved on. (The
    /// owner, 27 Dec 2026: "Build your picks".)
    var seams: [MixSeam]
    var into: MixSeam
    var out: MixSeam
    var within: MixSeam { paints ? .sheet : .step }
    /// Its layouts paint the whole wallpaper in the album's colours, those that can (`LyricComposition.canPaint`).
    var paints = false
    var suits: Set<MusicKind>

    /// What `Settings.lyricMix` holds for "whichever suits the song".
    static let automatic = "auto"

    // (The owner, 27 Dec 2026, of the first ones: "the mixes dont seem very visually cohesive so far". Every
    // layout brought a typeface of its own. Now a mix has two, for all of its layouts, only layouts that take
    // them, and Typeset, the pages between, in every one.)
    //
    // (The same day: "not enough layouts are in each mix or issit js me?"
    // They had three to five, the same in every song of a mix.)
    static let all: [LyricMix] = [
        LyricMix(id: "headliner", name: "Headliner", detail: "A gig poster: black condensed capitals, bands and towers.",
                 type: MixType(large: "HelveticaNeue-CondensedBlack", small: "Georgia-BoldItalic"),
                 verse: [.typeset, .shear, .strobe, .crossword, .bothWays], build: [.squeeze, .corner], chorus: [.heavy, .typeset, .spill, .dive], bridge: [.typeset, .shadow],
                 seams: [.whip, .drop, .push], into: .slam, out: .lift, suits: [.rock, .indie]),
        LyricMix(id: "showtime", name: "Showtime", detail: "A magazine cover: round heavy letters with a fine italic.",
                 type: MixType(large: "AvenirNext-Heavy", small: "Didot-Italic"),
                 verse: [.typeset, .bothWays, .register, .shadow, .strobe], build: [.swell, .corner], chorus: [.spill, .typeset, .heavy, .rise], bridge: [.finePrint, .typeset],
                 seams: [.push, .turn], into: .slam, out: .turn, suits: [.pop, .indie]),
        LyricMix(id: "club", name: "Club", detail: "A flyer: tall narrow capitals, small ones set wide, everything on the beat.",
                 type: MixType(large: "DINCondensed-Bold", small: "DINAlternate-Bold", spaced: true),
                 verse: [.typeset, .strobe, .bothWays, .crossword, .finePrint], build: [.shear, .swell], chorus: [.squeeze, .typeset, .dive, .corner], bridge: [.finePrint, .typeset, .register],
                 seams: [.whip, .through, .push], into: .slam, out: .whip, suits: [.electronic]),
        LyricMix(id: "block", name: "Block", detail: "Street posters: heavy slanted-off capitals, crosswords and corners.",
                 type: MixType(large: "Futura-CondensedExtraBold", small: "Futura-MediumItalic"),
                 verse: [.typeset, .crossword, .strobe, .bothWays, .shear], build: [.corner, .squeeze], chorus: [.heavy, .typeset, .rise, .spill], bridge: [.strobe, .shadow, .typeset],
                 seams: [.whip, .drop], into: .slam, out: .drop, suits: [.hipHop]),
        LyricMix(id: "afterHours", name: "After Hours", detail: "A record sleeve: fine serif capitals, long shadows, slow turns.",
                 type: MixType(large: "BodoniSvtyTwoITCTT-Bold", small: "BodoniSvtyTwoITCTT-BookIta"),
                 verse: [.typeset, .shadow, .register, .finePrint, .bothWays], build: [.rise, .corner], chorus: [.swell, .typeset, .dive, .heavy], bridge: [.crossword, .typeset, .finePrint],
                 seams: [.turn, .lift], into: .through, out: .turn, suits: [.soul, .jazz, .dream, .indie]),
        LyricMix(id: "daydream", name: "Daydream", detail: "A page of a book, seen from close by: small letters, a slow camera.",
                 type: MixType(large: "Charter-Black", small: "Charter-Italic", capitals: false),
                 verse: [.typeset, .register, .shadow, .crossword, .corner], build: [.strobe], chorus: [.dive, .typeset, .swell, .rise], bridge: [.finePrint, .typeset],
                 seams: [.lift, .through], into: .through, out: .lift, suits: [.acoustic, .classical, .dream, .indie]),
        LyricMix(id: "cutaways", name: "Cutaways", detail: "Every line another little scene: a metro line, a viewfinder, a list, a countdown.",
                 type: MixType(large: "Futura-Bold", small: "Futura-Medium", scenes: true),
                 verse: [.typeset, .crossword, .finePrint, .bothWays], build: [.typeset, .corner], chorus: [.typeset, .heavy, .strobe, .rise], bridge: [.typeset, .shadow],
                 seams: [.whip, .through], into: .slam, out: .whip, suits: []),
        LyricMix(id: "printShop", name: "Print Shop", detail: "Paper, ink and paint in the album’s colours, over the whole screen.",
                 type: MixType(large: "Superclarendon-Black", small: "Superclarendon-Italic"),
                 verse: [.register, .shear], build: [.shear], chorus: [.pour, .shear], bridge: [.register],
                 seams: [.sheet], into: .sheet, out: .sheet, paints: true, suits: []),
        // One layout each, all song long, made of several of ours that are alike (`Weld`).
        LyricMix(id: "elbowRoom", name: "Elbow Room", detail: "Swell, Squeeze, Dive and Rise as one: letters that grow, stretch and come at you.",
                 type: MixType(large: "", small: ""),
                 verse: [.elbowRoom], build: [.elbowRoom], chorus: [.elbowRoom], bridge: [.elbowRoom], seams: [], into: .cut, out: .cut, suits: []),
        LyricMix(id: "freshPaint", name: "Fresh Paint", detail: "Shear, Register, Pour and Both Ways as one: wood letters cut, inked and painted.",
                 type: MixType(large: "Superclarendon-Black", small: "Superclarendon-Italic"),
                 verse: [.freshPaint], build: [.freshPaint], chorus: [.freshPaint], bridge: [.freshPaint], seams: [], into: .cut, out: .cut, suits: []),
        LyricMix(id: "everyLine", name: "Every Line", detail: "A new layout for every line, sixteen of them: calm in a verse, loud in a chorus.",
                 type: MixType(large: "", small: ""),
                 verse: [.everyLine], build: [.everyLine], chorus: [.everyLine], bridge: [.everyLine], seams: [], into: .cut, out: .cut, suits: []),
        LyricMix(id: "dynamic", name: "Dynamic", detail: "A new arrangement for every line, sixty of them, picked by the part of the song it is in.",
                 type: DynamicLayout.type,
                 verse: [.dynamic], build: [.dynamic], chorus: [.dynamic], bridge: [.dynamic], seams: [], into: .cut, out: .cut, suits: []),
    ]

    static func named(_ id: String?) -> LyricMix? { all.first { $0.id == id } }
    /// What `Settings.lyricMix` is called; nil for none.
    static func title(_ setting: String?) -> String? { setting == automatic ? "Matched to the song" : named(setting)?.name }

    /// The mix for a song: by its genre, or by its mood where it has none. Where more than one suits, `seed` (the song's
    /// own) picks, so that songs of a kind are not all alike, and a song is the same every time.
    static func matching(_ kind: MusicKind?, mood: TrackMood, seed: Int = 0) -> LyricMix {
        let kind = kind ?? .guessed(mood), suited = all.filter { $0.suits.contains(kind) }
        return suited.isEmpty ? all[1] : suited[Int(seed.magnitude % UInt(suited.count))]
    }

    /// `setting` as it stands for this song; nil where no mix is chosen.
    static func playing(_ setting: String?, kind: MusicKind?, mood: TrackMood, seed: Int = 0) -> LyricMix? {
        setting == automatic ? matching(kind, mood: mood, seed: seed) : named(setting)
    }

    /// The four layouts its picture is made of: one of each part of a song.
    static func pictured(_ setting: String) -> [LyricComposition] {
        guard let mix = named(setting) else { return [.heavy, .shadow, .squeeze, .rise] }
        if mix.isOne, let one = mix.verse.first {
            // (Its pages have no picture of their own yet: those of ours nearest to them.)
            if one == .dynamic { return [.corner, .heavy, .slant, .rise] }
            var known = Set<LyricComposition>()
            let parts = [SongPart.verse, .build, .chorus, .bridge].map { Weld.kinds(one, $0) }
            return Array((parts.compactMap(\.first) + parts.flatMap { $0 }).filter { known.insert($0).inserted }.prefix(4))
        }
        // (Typeset has no picture of its own yet.)
        var four: [LyricComposition] = []
        for layout in [mix.verse.first, mix.chorus.first, mix.build.first, mix.bridge.first].compactMap({ $0 }) + mix.verse + mix.chorus where !four.contains(layout) && !LyricComposition.mixOnly.contains(layout) && four.count < 4 { four.append(layout) }
        for layout in mix.fills where !four.contains(layout) && four.count < 4 { four.append(layout) }
        return four
    }

    /// Others in its spirit, for a picture of four.
    private var fills: [LyricComposition] { paints ? [.pour, .shear, .register, .bothWays] : [.heavy, .swell, .corner, .shadow, .dive] }

    var layouts: Set<LyricComposition> { Set(verse + build + chorus + bridge) }
    /// All of a song in one layout, which knows where in the song it is.
    var isOne: Bool { layouts.count == 1 && layouts.allSatisfy(\.welds) }
    /// Each of them once, in the mix's own order.
    var ordered: [LyricComposition] { var known = Set<LyricComposition>(); return (verse + build + chorus + bridge).filter { known.insert($0).inserted } }
    func pool(_ part: SongPart) -> [LyricComposition] {
        let own: [LyricComposition]
        switch part { case .verse: own = verse; case .build: own = build; case .chorus: own = chorus; case .bridge: own = bridge }
        return own.isEmpty ? verse : own
    }
}

/// How one layout gives the stage to another. The words themselves go, never
/// the wallpaper behind them.
enum MixSeam: String, CaseIterable, Sendable {
    /// Nothing but each layout's own coming and going.
    case cut
    /// The old line is pushed off to one side by the new one.
    case push
    /// It falls away, and the new one comes down after it.
    case drop
    /// It rises and thins out; the new one comes up under it.
    case lift
    /// The camera goes on through it, to the new one behind.
    case through
    /// Both turn a quarter, as two sides of one block.
    case turn
    /// Into a chorus: it is thrown back, and the new one lands in front.
    case slam
    /// The camera is torn off to one side, everything in it smeared, and stops on the new line. Also what a song set in
    /// one bold layout has where a new part of it begins (`LyricComposition.whips`).
    case whip
    /// From one layout to the next inside a part: the old one is gone in a moment, and the new one is all but there.
    case step
    /// Between two painted grounds: the new one is laid over the old, and what was written on that goes under it.
    case sheet
}

/// A song dealt out: which layout each of its lines is in, and how the stage
/// goes from one to the next.
struct LyricMixPlan: Equatable, Sendable {
    let mix: String
    let type: MixType
    let paints: Bool
    /// One for each line of the song, sung or not.
    let layouts: [LyricComposition]
    let parts: [SongPart]
    /// At each line that brings a new layout on.
    let seams: [Int: MixSeam]
    /// Where in their order the song's small choices begin (which page of Typeset's, for one). It goes with the song: one on
    /// its way out after a skip keeps its own.
    var turn = 0
    /// Where in the song each line is, for a layout that is a whole mix; empty where there is none.
    var places: [PosterPlace] = []

    func layout(at row: Int) -> LyricComposition { layouts.isEmpty ? .scattered : layouts[min(max(0, row), layouts.count - 1)] }

    /// A layout is given at least this long, and no more lines than `most`.
    static let least = 3.2, most = 3

    /// `seed`: the song's own, so that not every song of a mix opens the same way.
    static func make(_ mix: LyricMix, lines: [LyricsFetcher.Line], seed: Int) -> LyricMixPlan {
        let rows = lines.indices.filter { SongParts.sung(lines[$0]) }, parts = SongParts.of(lines)
        var layouts = [LyricComposition](repeating: mix.verse.first ?? .scattered, count: lines.count), seams: [Int: MixSeam] = [:]
        guard !rows.isEmpty else { return LyricMixPlan(mix: mix.id, type: mix.type, paints: mix.paints, layouts: layouts, parts: parts, seams: [:], turn: abs(seed % 97)) }
        // With no chorus to be found, its layouts take every third turn.
        // (It is counted on from, so it is never the largest number there is.)
        let plain = !parts.contains(.chorus), start = Int(seed.magnitude % UInt(Int.max / 2))
        var uses: [LyricComposition: Int] = [:], kept: [String: LyricComposition] = [:]
        var last: LyricComposition?, before: SongPart?, high = false, seam = start, count = 0
        var from = 0
        while from < rows.count {
            var end = from
            while end < rows.count, parts[rows[end]] == parts[rows[from]] { end += 1 }
            let part = parts[rows[from]]
            let sung: [LyricsFetcher.Line] = rows[from..<end].map { lines[$0] }
            for stretch in stretches(sung) {
                let own = Array(rows[(from + stretch.lowerBound)..<(from + stretch.upperBound)]), first = own[0]
                let key = TextThread.normalised(lines[first].text), lifted = plain && count % 3 == 2
                var pool = mix.pool(lifted ? .chorus : part)
                // (Not the one before again, where there is another.)
                if let last {
                    let others = pool.filter { $0 != last }
                    if !others.isEmpty { pool = others }
                }
                let suited = pool.filter { layout in own.allSatisfy { layout.takes(lines[$0]) } }
                if !suited.isEmpty { pool = suited }
                // The one that has had the stage least so far, beginning elsewhere in every song: all of them come, in an
                // order of the song's own. (Pages far more often than any other: they are fifteen, a new one for every line.)
                func had(_ layout: LyricComposition) -> Double { Double(uses[layout] ?? 0) / (layout == .typeset ? 4 : 1) }
                let least = pool.map(had).min() ?? 0, offset = (start / [1, 3, 5][count % 3]) % pool.count
                var layout = (0..<pool.count).map { pool[($0 + offset) % pool.count] }.first { had($0) <= least } ?? pool[0]
                if part == .chorus {
                    // The same each time it comes back.
                    if let known = kept[key], mix.pool(.chorus).contains(known) { layout = known }
                    kept[key] = layout
                }
                uses[layout, default: 0] += 1
                if let last, last != layout {
                    // (What leads into a chorus belongs to what is before it, as in `SongParts.begin`: the chorus is the move. A song
                    // whose parts cannot be told goes on where it is given a chorus's layout.)
                    if part == .chorus, before != .chorus { seams[first] = mix.into }
                    else if part != .chorus, part != .bridge, before == .chorus { seams[first] = mix.out }
                    else if !mix.seams.isEmpty, part != before && part != .build && before != .build || lifted && !high { seams[first] = mix.seams[seam % mix.seams.count]; seam += 1 }
                    else { seams[first] = mix.within }
                }
                high = lifted
                for row in own { layouts[row] = layout }
                last = layout; before = part; count += 1
            }
            from = end
        }
        // What is not sung (a break, a credit) stays with the line before it; ahead of the first, with that.
        var now = layouts[rows[0]]
        for row in lines.indices { if SongParts.sung(lines[row]) { now = layouts[row] } else { layouts[row] = now } }
        return LyricMixPlan(mix: mix.id, type: mix.type, paints: mix.paints, layouts: layouts, parts: parts, seams: seams, turn: abs(seed % 97), places: !mix.isOne ? [] : dealt(mix, places(parts, lines), lines, turn: abs(seed % 97)))
    }

    /// Which of its layouts, or arrangements, each line has, where that is settled for the whole song at once.
    private static func dealt(_ mix: LyricMix, _ places: [PosterPlace], _ lines: [LyricsFetcher.Line], turn: Int) -> [PosterPlace] {
        switch mix.verse.first {
        case .everyLine: return Weld.deal(places, lines, turn: turn)
        case .dynamic: return DynamicLayout.deal(places, lines, turn: turn)
        default: return places
        }
    }

    /// Where in the song each line is. A song whose chorus cannot be told has one all the same: every third or fourth stretch
    /// of it, as the other mixes have (`make`).
    static func places(_ parts: [SongPart], _ lines: [LyricsFetcher.Line]) -> [PosterPlace] {
        let rows = lines.indices.filter { SongParts.sung(lines[$0]) }
        var own = parts, places = [PosterPlace](repeating: PosterPlace(), count: lines.count)
        guard !rows.isEmpty else { return places }
        if !rows.contains(where: { parts[$0] == .chorus }) {
            for (count, stretch) in stretches(rows.map { lines[$0] }).enumerated() where count % 3 != 0 { for i in stretch { own[rows[i]] = count % 3 == 2 ? .chorus : .build } }
        }
        var from = 0, visits: [SongPart: Int] = [:], last: SongPart?, section = 0
        while from < rows.count {
            let part = own[rows[from]]
            var end = from
            while end < rows.count, own[rows[end]] == part { end += 1 }
            for i in from..<end { places[rows[i]] = PosterPlace(part: part, row: i - from, rows: end - from, visit: visits[part, default: 0], section: section, last: last, next: end < rows.count ? own[rows[end]] : nil) }
            visits[part, default: 0] += 1; last = part; from = end; section += 1
        }
        return places
    }

    /// A part cut into the stretches a layout keeps: two or three lines, and
    /// long enough to be taken in, cut where the singer takes longest to breathe.
    /// Where the lines are too quick for that, a few more of them.
    static func stretches(_ lines: [LyricsFetcher.Line]) -> [Range<Int>] {
        guard let last = lines.last else { return [] }
        let over = SongParts.ended(last)
        var cuts: [Range<Int>] = [], from = 0
        while from < lines.count {
            let began = lines[from].start
            // Where it may end: with something worth a turn of its own on either side.
            var good: [Int] = [], end = from + 2
            while end < lines.count - 1 {
                let now = lines[end].start
                if now - began >= least, over - now >= least { good.append(end) }
                if end >= from + most, !good.isEmpty { break }
                end += 1
            }
            var cut = lines.count, widest = -Double.infinity
            for row in good {
                let breath = lines[row].start - SongParts.ended(lines[row - 1])
                if breath > widest { widest = breath; cut = row }
            }
            cuts.append(from..<cut); from = cut
        }
        return cuts
    }
}

extension LyricComposition {
    /// Whether a song in this layout goes to its next verse or chorus by a whip (`MixSeam.whip`): the bold ones, but for
    /// Dive, whose camera has a way of its own to the next line, and Pour, where the paint is what goes.
    var whips: Bool { isPoster && self != .dive && self != .pour && !Self.mixOnly.contains(self) }
    /// Whether a line of a mix is one this layout can show at its best.
    func takes(_ line: LyricsFetcher.Line) -> Bool { takes(words: line.words.count) }
    func takes(words: Int) -> Bool {
        switch self {
        // (Too few words to cross, or too many to be read as one figure.)
        case .crossword: return (3...12).contains(words)
        // (The whole line is as wide as the screen.)
        case .squeeze: return (2...9).contains(words)
        case .bothWays, .shadow: return words >= 2
        default: return true
        }
    }
    /// It is told where in the song each line is (`PosterPlace`).
    var welds: Bool { Self.welded.contains(self) }
    /// The layouts that have a ground of their own to paint (`PosterGround`).
    var canPaint: Bool { [.pour, .shear, .register].contains(self) }
}
