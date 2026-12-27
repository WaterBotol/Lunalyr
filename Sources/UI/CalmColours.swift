import Foundation

/// The colours a song's words are in: out of its cover, and always ones that go together, calmly.
///
/// The owner, 28 Dec 2026: "any way to make it so a colour combo always looks good??", "research what makes colours look good
/// together in a calm way and then make thst into a rule for the app". What the studies found, read in full that day:
///
/// - Two colours go together better the nearer their hues are, and are liked best near in hue and apart in lightness. Opposite
///   hues are no exception. The lighter and softer of them go together best. (Schloss and Palmer 2011, 992 pairs.)
/// - In sets of five, two or three colours do best: many is worst, all alike not good either; a spread from light to deep is.
///   Fixed patterns round the wheel say nothing about what is liked. (O'Donovan, Agarwala and Hertzmann 2011.)
/// - What excites is above all how strong a colour is. Weak ones are calm whatever their hue or lightness; that was at a
///   saturation (CIELAB, chroma over lightness) of about a half. (Wilms and Oberfeld 2018.)
/// - Dark yellow and dark orange are liked least. (Palmer and Schloss 2010.)
///
/// So: one hue of the cover's and one neighbour, never more than `reach` apart; light and soft, no stronger than `calm`; and the
/// word a line is about in the cover's colour at its fullest, with the others pale beside it. (Colours the user picked are not
/// touched by any of this.)
struct CalmColours: Equatable {
    /// Degrees round the OKLCH wheel.
    private(set) var main: Double
    private(set) var near: Double
    /// How much colour there is in it at all: 1, or for a cover that is grey itself down to `grey`.
    private(set) var much = 1.0
    var faint: Bool { much < 0.5 }
    /// A cover with next to no colour: a very light blue (the owner, 29 Nov 2026: "very faint"; and on 28 Dec: "colours on
    /// monochromatic grey album covers are too much rn make it a good chunk less but still noticeable").
    static let grey = 0.36

    /// The furthest apart two hues of a set may be.
    static let reach = 60.0
    /// The strongest a colour may be: CIELAB chroma over lightness.
    static let calm = 0.52
    static let blue = CalmColours(main: 247, near: 266, much: grey)

    /// A cover's fullest colour for words, sRGB, for what is not a line of lyrics.
    @MainActor static func key(of album: [SIMD3<Float>], plain: Double) -> SIMD3<Double> {
        let colours = album.map { Perceptual.oklab(sRGB: SIMD3(Double($0.x), Double($0.y), Double($0.z))) }
        return Perceptual.sRGB(CalmColours(colours, lead: LyricInkDirector.sweepPair(colours)?.0 ?? colours.filter { $0.chroma >= 0.012 }.max { $0.chroma < $1.chroma }, plain: plain).key(strength: 1.4, pastel: false))
    }

    private init(main: Double, near: Double, much: Double) { self.main = main; self.near = near; self.much = much }

    /// `lead`: the hue the cover is mostly in, nil where it has none to speak of.
    /// `plain`: how nearly it is grey, 0 to 1. The wallpapers' palette of such a cover is icy blues and lilac that are not in
    /// it (`ColorExtractor.varied`), and here they looked like a cover's own.
    init(_ cover: [OKLab], lead: OKLab?, plain: Double = 0) {
        guard let lead, lead.chroma >= 0.012 else { self = .blue; return }
        let hue = Self.clean(Self.degrees(lead.hue)), coloured = cover.filter { $0.chroma >= 0.035 }
        main = hue; much = 1 - (1 - Self.grey) * min(1, max(0, plain))
        // The cover's own neighbour of it, where there is one: the one there is most of.
        func share(_ h: Double) -> Double { coloured.reduce(0) { $0 + $1.chroma * max(0, 1 - Self.apart(Self.degrees($1.hue), h) / 25) } }
        let beside = coloured.map { Self.clean(Self.degrees($0.hue)) }.filter { (24...Self.reach).contains(Self.apart($0, hue)) }
        near = beside.max { share($0) < share($1) } ?? Self.clean(hue + Self.turn(hue))
    }

    static func degrees(_ hue: Double) -> Double { let d = (hue * 180 / .pi).truncatingRemainder(dividingBy: 360); return d < 0 ? d + 360 : d }
    static func apart(_ a: Double, _ b: Double) -> Double { abs(remainder(a - b, 360)) }

    /// Between gold and green lies what turns to olive and to acid lime: out of it to the nearer side.
    static func clean(_ hue: Double) -> Double {
        let h = (hue.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return h > 98 && h < 142 ? (h < 119 ? 98 : 142) : h
    }
    /// Which way a cover of one hue finds its neighbour: warm ones towards gold or rose, green to sea, blue to sky.
    static func turn(_ hue: Double) -> Double {
        switch hue {
        case ..<45: 34
        case ..<75: -34
        case ..<120: -36
        case ..<205: 38
        case ..<280: -36
        case ..<320: 36
        default: 38
        }
    }

    /// A colour of the set: as strong as asked for, and never stronger than is calm.
    private func colour(_ hue: Double, _ l: Double, _ chroma: Double, _ strength: Double, _ pastel: Bool) -> OKLab {
        let more = max(0, strength - 1), wanted = chroma * (min(1, strength) + 0.45 * more) * much * (pastel ? 0.8 : 1)
        var lab = Perceptual.clipped(OKLab(l: min(0.95, l - 0.02 * more + (pastel ? 0.01 : 0)), chroma: wanted, hue: hue * .pi / 180))
        for _ in 0..<40 where Self.saturation(lab) > Self.calm { lab = OKLab(l: lab.l, chroma: lab.chroma * 0.96, hue: hue * .pi / 180) }
        return lab
    }

    /// The colours a line goes through: the two in turn, each full and then pale.
    func stops(strength: Double, pastel: Bool) -> (OKLab, OKLab, OKLab, OKLab) {
        (colour(main, 0.84, 0.100, strength, pastel), colour(main, 0.895, 0.068, strength, pastel),
         colour(near, 0.86, 0.095, strength, pastel), colour(near, 0.895, 0.068, strength, pastel))
    }
    /// The word a line is about.
    func key(strength: Double, pastel: Bool) -> OKLab { colour(main, 0.80, 0.140, strength, pastel) }

    /// What the other words of such a line are in: pale, so that they and the word stand apart by lightness and strength.
    /// (Not so pale that they are white: `tint`.)
    static func beside(_ colour: OKLab) -> OKLab {
        OKLab(l: max(colour.l, 0.89), chroma: min(colour.chroma, max(tint, min(colour.chroma * 0.6, 0.06))), hue: colour.hue)
    }
    /// The least colour a word of a coloured cover's has.
    static let tint = 0.060

    /// CIELAB chroma over lightness.
    static func saturation(_ lab: OKLab) -> Double {
        let c = Perceptual.linearRGB(lab)
        func f(_ t: Double) -> Double { t > 0.008856 ? cbrt(t) : 7.787 * t + 16.0 / 116 }
        let x = f((0.4124564 * c.x + 0.3575761 * c.y + 0.1804375 * c.z) / 0.95047), y = f(0.2126729 * c.x + 0.7151522 * c.y + 0.0721750 * c.z)
        let z = f((0.0193339 * c.x + 0.1191920 * c.y + 0.9503041 * c.z) / 1.08883), l = 116 * y - 16
        return l < 1 ? 0 : hypot(500 * (x - y), 200 * (y - z)) / l
    }
}
