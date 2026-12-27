import CoreGraphics
import SwiftUI

// MARK: - A song that opens on its title
//
// The other introduction, beside the cover's (`MusicVideoOpening`): the title
// large across the middle of the wallpaper, one word of it huge and the rest
// small above and under it, with a glow in the cover's colour that follows
// the music. It holds until the singing is about to begin. The owner, 28 Dec
// 2026, of another wallpaper's: "i lowk like their introduction, maybe add
// that as an option too? ensure the way it fades in from previous song is
// good thoughh".
//
// So the last song goes first: its words fade, and the title comes on to a
// wallpaper that is empty. Words come first all the same: with too little
// time before the first line there is no title at all.
//
// This file has the rules and what stands where, `TitleOpeningRun` follows a
// song by them, and `TitleOpeningStage` has the layers.

/// How each song begins.
enum SongIntroduction: String, CaseIterable, Identifiable {
    case cover, title, none
    var id: String { rawValue }
    var name: String {
        switch self {
        case .cover: return "Album cover"
        case .title: return "Song title"
        case .none: return "Nothing"
        }
    }
    var detail: String {
        switch self {
        case .cover: return "Each song opens on its cover, which then opens out into your wallpaper."
        case .title: return "The title glows large over your wallpaper until the singing starts."
        case .none: return "Your wallpaper stays as it is, and the lyrics come in."
        }
    }
}

extension Settings {
    var introduction: SongIntroduction {
        get { !musicVideoOpening ? .none : opensOnTitle ? .title : .cover }
        set {
            musicVideoOpening = newValue != .none
            if newValue != .none { opensOnTitle = newValue == .title }
        }
    }
}

enum TitleOpening {
    static let key = "custom.opensOnTitle"

    // Seconds.

    /// The last song's words are given this long to go before the title starts to come.
    static let clears = 0.40
    /// And this long is waited for the new song's lyrics (it may sing at once), and for its colours.
    static let waitsForWords = 0.90, waitsForColour = 1.20
    /// How long it takes to come, and to go.
    static let comes = 1.0, goes = 0.45
    /// Going because another song has come, or a word is due.
    static let goesAtOnce = 0.28
    /// The lyrics show again this long after it starts to go.
    static let wordsBack = 0.25
    /// It is worth coming only to be all there for this long.
    static let worthHolding = 0.8
    /// Where nothing is known of the singing, or there is none.
    static let longest = 14.0

    /// The screen is the words' from this long before the first is sung: they come on in it.
    static let wordsLead = 0.55
    /// When it starts to go, for a first line at `words`.
    static func leaves(for words: Double) -> Double { words - wordsLead - goes }
    /// When the lyrics show again after a title that started to go at `song`: with the first line, not sooner, or the dots of the
    /// break before it were there for a moment between the two.
    static func returns(for words: Double?, from song: Double) -> Double { max(song + wordsBack, (words ?? 0) - wordsLead) }
    /// Whether a break at `time` is what is left of the one the title, gone at `left`, was in.
    static func covers(_ time: Double, left: Double?) -> Bool { left.map { time > $0 - 0.5 && time < $0 + 1.8 } ?? false }

    /// Whether there is time for it, `song` seconds in.
    static func fits(song: Double, words: Double?, wordsShowing: Bool) -> Bool {
        guard !wordsShowing else { return false }
        return words.map { leaves(for: $0) - song >= comes + worthHolding } ?? true
    }

    /// Whether it may start, `waited` seconds after the song changed.
    static func starts(waited: Double, wordsKnown: Bool, colourKnown: Bool) -> Bool {
        waited >= clears && (wordsKnown || waited >= waitsForWords) && (colourKnown || waited >= waitsForColour)
    }

    struct State: Equatable {
        /// Time up while the song played.
        var up = 0.0
        var lastSong: Double
    }

    /// Whether it goes now. A paused song holds its title.
    static func isOver(_ state: State, _ now: MusicVideoOpening.Moment) -> Bool {
        if abs(now.song - state.lastSong) > MusicVideoOpening.scrub || now.wordsShowing { return true }
        guard now.playing else { return false }
        return now.words.map { now.song >= leaves(for: $0) } ?? (state.up >= longest)
    }

    // MARK: What it is set as

    /// Filled or only an outline, in white or in the cover's colour; its typeface; and how it leans. The same for a song every time.
    struct Look: Equatable {
        var outlined: Bool, coloured: Bool
        var face: DynamicLayout.Face
        /// Radians.
        var tilt: Double

        init(outlined: Bool, coloured: Bool, face: DynamicLayout.Face, tilt: Double) { self.outlined = outlined; self.coloured = coloured; self.face = face; self.tilt = tilt }
        init(_ title: String, _ artist: String) {
            var dice = Dice(title + "\u{1F}" + artist, 5)
            outlined = dice.chance(0.5); coloured = dice.chance(0.5)
            face = dice.pick(outlined ? [.serif, .heavy, .block] : [.heavy, .block, .tall])
            tilt = dice.pick([0, 4, -4]) * .pi / 180
        }
    }

    /// The title's longest word, and what stands before and after it. Titles written without spaces are one word.
    static func parts(_ title: String) -> (before: String, word: String, after: String) {
        let words = plain(title).split(whereSeparator: \.isWhitespace).map(String.init)
        guard let most = words.map({ $0.filter { $0.isLetter || $0.isNumber }.count }).max(), let k = words.firstIndex(where: { $0.filter { $0.isLetter || $0.isNumber }.count == most }) else { return ("", title, "") }
        return (words[..<k].joined(separator: " "), words[k], words[(k + 1)...].joined(separator: " "))
    }

    /// Without what a shop adds to it: who else sings, which version. (All of it, where nothing would be left.)
    static func plain(_ title: String) -> String {
        var text = title
        for pattern in [#"\s*[\(\[][^\)\]]*\b(feat|ft|remaster|remastered|version|edit|mix|live|deluxe|explicit|bonus)\b[^\)\]]*[\)\]]"#, #"\s+-\s+[^-]*\b(remaster|remastered|version|edit|mix|live|single|mono|stereo)\b.*$"#, #"\s+(feat|ft)\.\s.*$"#] {
            text = text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? title : text
    }

    // Shares of the screen.

    /// The most the word has of its width and height.
    static let widest = 0.84, tallest = 0.50
    /// The small lines' capitals.
    static let small = 0.031, artist = 0.021

    /// An em of a word that is `wide` and `tall` ems: as large as the screen has room for, less where it leans.
    static func size(wide: Double, tall: Double, tilt: Double, on screen: CGSize) -> Double {
        let c = cos(abs(tilt)), s = sin(abs(tilt))
        return min(widest * screen.width / max(0.01, wide * c + tall * s), tallest * screen.height / max(0.01, tall * c + wide * s))
    }
}

private struct TitleLeftKey: EnvironmentKey { static let defaultValue: Double? = nil }
extension EnvironmentValues {
    /// Where in the song its title went (`TitleOpeningRun.left`).
    var lyricTitleLeft: Double? { get { self[TitleLeftKey.self] } set { self[TitleLeftKey.self] = newValue } }
}
