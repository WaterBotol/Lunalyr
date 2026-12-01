import AppKit
import CoreText
import SwiftUI
@testable import VersoCustom

// Karaoke lyrics, round 3: readings and translations, the stack-aware rows,
// duet colours and voice-lit words, drawn by the real `KaraokeStage` at
// 1920 x 1080 (960 x 540 points at 2x) over a synthetic backdrop, to compare
// with the approved renders in work/karaoke-mode-renders/round2/features/
// and round2e/. The panel's Readings row is the existing "menu-bar/karaoke"
// case. Synthetic data only: no audio, no microphone.
//
//   Scripts/render-ui.sh <absolute outdir> karaoke-lyrics/ dark

extension UISnapshotCatalogue {
    static var karaokeLyrics: [UISnapshotCase] {
        typealias K = KaraokeLyricsRenders
        func frame<V: View>(_ name: String, _ note: String, _ view: @escaping @MainActor () -> V) -> UISnapshotCase {
            UISnapshotCase("karaoke-lyrics/\(name)", note: note, chrome: .plain, size: .frame(K.size), looks: [.dark],
                           view: { _ in view() })
        }
        // As the approved R1: the first line mid-wipe, the second waiting.
        let r1 = K.wordTime(K.japanese, line: 0, word: 3, share: 0.5)
        let backing = K.japanese[2].words.last.map { $0.start + 0.45 } ?? r1
        return [
            frame("R1-stage-both", "Stage, Readings Both: romaji wiped with the line, the translation never wiped") {
                K.tv(K.stage(K.japanese, at: r1, readings: .both), at: r1)
            },
            frame("R1-stage-both-bright-beach", "R1 over round 2f's very bright frame (option A's known weakness)") {
                K.tv(K.stage(K.japanese, at: r1, readings: .both), at: r1, bright: true)
            },
            frame("E1-duet-main-and-duet-bright-beach", "E1 over round 2f's very bright frame") {
                let time = K.wordTime(K.duet, line: 1, word: 0, share: 0.8)
                return K.tv(K.stage(K.duet, at: time, parts: .fromLyrics), at: time, bright: true)
            },
            frame("R1b-stage-romanisation", "Stage, Readings Romanisation") {
                K.tv(K.stage(K.japanese, at: r1, readings: .romanisation), at: r1)
            },
            frame("R1c-stage-translation", "Stage, Readings Translation") {
                K.tv(K.stage(K.japanese, at: r1, readings: .translation), at: r1)
            },
            frame("R2-band-romaji", "Band, romaji only (a focus line without backing)") {
                let time = K.wordTime(K.japanese, line: 3, word: 2, share: 0.5)
                return K.tv(K.stage(K.japanese, at: time, look: .band, readings: .both), at: time)
            },
            frame("R2b-band-bright-beach", "Band over round 2f's very bright frame: its lines' legibility without a band") {
                let time = K.wordTime(K.japanese, line: 3, word: 2, share: 0.5)
                return K.tv(K.stage(K.japanese, at: time, look: .band, readings: .both), at: time, bright: true)
            },
            frame("R3-scroll-romaji", "Scroll, romaji only") {
                let time = K.wordTime(K.japanese, line: 3, word: 2, share: 0.5)
                return K.tv(K.stage(K.japanese, at: time, look: .scroll, readings: .both), at: time)
            },
            frame("R4b-collision-fixed", "Stage, Romanisation, the backing word sung: rows spaced by the deepest stack") {
                K.tv(K.stage(K.japanese, at: backing, readings: .romanisation), at: backing)
            },
            frame("R4c-collision-fixed-both", "Stage, Both, the backing word sung: the deepest stack") {
                K.tv(K.stage(K.japanese, at: backing, readings: .both), at: backing)
            },
            frame("R4d-band-collision-fixed", "Band, romaji, the backing word sung: the line moved up clear of the next") {
                K.tv(K.stage(K.japanese, at: backing, look: .band, readings: .romanisation), at: backing)
            },
            frame("R4e-neon-collision-fixed", "Neon, Romanisation, the backing word sung") {
                K.tv(K.stage(K.japanese, at: backing, look: .neon, readings: .romanisation), at: backing)
            },
            frame("E1-duet-main-and-duet", "A main line sung in karaoke blue above a duet line wiping in coral; no chips") {
                let time = K.wordTime(K.duet, line: 1, word: 0, share: 0.8)
                return K.tv(K.stage(K.duet, at: time, parts: .fromLyrics), at: time)
            },
            frame("E1a-duet-both-duet-colour", "A line both sing wipes in plain coral (the owner's pick, option a)") {
                let time = K.wordTime(K.duet, line: 2, word: 3, share: 0.5)
                return K.tv(K.stage(K.duet, at: time, parts: .fromLyrics), at: time)
            },
            frame("D3-duet-alternate", "Lyrics without parts, Alternate Lines: the bottom row's lines in coral; no chips") {
                let time = K.wordTime(K.duet, line: 1, word: 0, share: 0.8)
                return K.tv(K.stage(K.duetWithoutParts, at: time, parts: .alternateLines), at: time)
            },
            frame("E1n-duet-neon-band-scroll", "The duet colour in Neon, Band and Scroll (each look's own colour for main lines)") {
                K.looksStrip()
            },
            UISnapshotCase("karaoke-lyrics/T1-title-card-corner-shade", note: "The title card in Karaoke over a dim video: "
                           + "with the dark corner shade (2.3.0, left) and without it (now, right)", chrome: .plain,
                           size: .frame(K.storyboard), looks: [.dark], view: { _ in K.titleCardStrip(bright: false) }),
            UISnapshotCase("karaoke-lyrics/T1b-title-card-corner-shade-bright", note: "The same over a very bright video",
                           chrome: .plain, size: .frame(K.storyboard), looks: [.dark],
                           view: { _ in K.titleCardStrip(bright: true) }),
            // Dense kanji at karaoke sizes (Test Build 192): invented lines, not lyrics.
            frame("C1-cjk-japanese-band", "Japanese in Band, dense kanji (舞 野 晒 愛 鬱 龍) mid-wipe") {
                K.cjk(K.cjkJapanese, script: .japanese)
            },
            frame("C2-cjk-chinese-band", "Simplified Chinese in Band, dense characters mid-wipe") {
                K.cjk(K.cjkChinese, script: .simplifiedChinese)
            },
            frame("C3-cjk-korean-band", "Korean in Band (a real heavy face, no added weight)") {
                K.cjk(K.cjkKorean, script: .korean)
            },
            frame("C4-cjk-japanese-stage", "Japanese in Stage, dense kanji mid-wipe") {
                K.cjk(K.cjkJapanese, script: .japanese, look: .stage)
            },
            frame("S1-karaoke-screen-display-choice",
                  "The karaoke screen on a display set to Floating lyrics or None: no lyrics before, the lyrics now") {
                K.screenChoiceStrip()
            },
            frame("V2-voice-lit", "Voice-lit: level 0.76, vibrato, the singer's own pitch shape") {
                K.tv(K.stage(K.english, at: K.voiceTime, voice: K.voice(level: 0.76, vibrato: 0.6, shape: true)), at: K.voiceTime)
            },
            UISnapshotCase("karaoke-lyrics/V1-voice-lit-sheet", note: "Six 1:1 cuts: none, quiet, medium, loud, vibrato, pitch shape",
                           chrome: .plain, size: .frame(CGSize(width: 960, height: 540)), looks: [.dark],
                           view: { _ in K.voiceSheet() }),
            UISnapshotCase("karaoke-lyrics/Me-readings-storyboard", note: "Romaji then translation coming in with their line",
                           chrome: .plain, size: .frame(K.storyboard), looks: [.dark], view: { _ in K.readingsStoryboard() }),
            UISnapshotCase("karaoke-lyrics/Md-duet-switch-storyboard", note: "The duet colour switching only as a new line comes in",
                           chrome: .plain, size: .frame(K.storyboard), looks: [.dark], view: { _ in K.duetStoryboard() }),
            UISnapshotCase("karaoke-lyrics/Mg-voice-lit-storyboard", note: "The glow following the level over about 1 s",
                           chrome: .plain, size: .frame(K.storyboard), looks: [.dark], view: { _ in K.voiceStoryboard() }),
        ]
    }
}

@MainActor
enum KaraokeLyricsRenders {
    static let size = CGSize(width: 960, height: 540)
    /// 4 x 2 frames, each a 1080p frame at half size.
    static let storyboard = CGSize(width: 1920, height: 540)
    static let font: (CGFloat) -> CTFont = { KaraokeType.font(.lyric, size: $0) }
    static let readingFont: (CGFloat) -> CTFont = { KaraokeType.font(.reading, size: $0) }
    static let translationFont: (CGFloat) -> CTFont = { KaraokeType.font(.translation, size: $0) }

    // MARK: Songs

    /// A word-timed line: `tokens` one after another, each `each` s, the
    /// last held `hold` s; a bracketed backing run after it when given.
    static func timed(_ text: String, _ tokens: [String], start: Double, each: Double = 0.34, hold: Double = 1.2,
                      backing: (text: String, seconds: Double)? = nil, translation: String? = nil) -> LyricsFetcher.Line {
        var words: [LyricsFetcher.Word] = []
        var cursor = start
        for (index, token) in tokens.enumerated() {
            let last = index == tokens.count - 1
            let length = last ? hold : each
            words.append(LyricsFetcher.Word(text: token, start: cursor, end: cursor + length - (last ? 0 : 0.03)))
            cursor += length
        }
        if let backing {
            words.append(LyricsFetcher.Word(text: backing.text, start: cursor + 0.1, end: cursor + 0.1 + backing.seconds))
            cursor += 0.1 + backing.seconds
        }
        var line = LyricsFetcher.Line(start: start, end: cursor + 0.3, text: text, words: words, isInstrumental: false,
                                      wordTimed: true)
        line.translation = translation
        return line
    }

    static func after(_ line: LyricsFetcher.Line) -> Double { (line.words.last?.end ?? line.end) + 0.5 }

    /// "星の名前", as in the features renders.
    static let japanese: [LyricsFetcher.Line] = {
        var l: [LyricsFetcher.Line] = []
        l.append(timed("夜空に光る星を見て", ["夜空", "に", "光る", "星", "を", "見て"], start: 3.0,
                       translation: "Looking up at the stars shining in the night sky"))
        l.append(timed("君の名前を呼んでいる", ["君", "の", "名前", "を", "呼んで", "いる"], start: after(l[0]),
                       translation: "I keep calling out your name"))
        l.append(timed("遠い街の灯りが揺れて (揺れて)", ["遠い", "街", "の", "灯り", "が", "揺れて"], start: after(l[1]),
                       backing: ("(揺れて)", 0.9), translation: "The lights of a far-off town flicker (flicker)"))
        l.append(timed("明日もここで歌おう", ["明日", "も", "ここ", "で", "歌おう"], start: after(l[2]),
                       translation: "Let’s sing here again tomorrow"))
        l.append(timed("涙のあとに虹が出る", ["涙", "の", "あと", "に", "虹", "が", "出る"], start: after(l[3]),
                       translation: "After the tears, a rainbow comes out"))
        l.append(timed("二人で見上げた空", ["二人", "で", "見上げた", "空"], start: after(l[4]),
                       translation: "The sky the two of us looked up at"))
        return l
    }()

    /// The app's own romaniser on it.
    static let japaneseReadings: [Int: [LyricsFetcher.Word]] = LyricRomanizer.readings(
        japanese, options: RomanizationOptions.Snapshot(display: .below, language: .japanese, toneMarks: true, preferSaved: true))

    /// "Porch Light": main, duet, both, main, duet, both.
    static let duetWithoutParts: [LyricsFetcher.Line] = {
        func words(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }
        var l: [LyricsFetcher.Line] = []
        for text in ["I left the porch light on for you", "I saw it glowing through the rain",
                     "Now we’re singing all the way home", "Every mile was worth the wait",
                     "Every word I meant to say", "Singing all the way home"] {
            l.append(timed(text, words(text), start: l.last.map(after) ?? 3.0, each: 0.32, hold: 1.1))
        }
        return l
    }()

    static let duet: [LyricsFetcher.Line] = {
        var lines = duetWithoutParts
        let parts: [LyricsFetcher.Line.Part] = [.main, .duet, .both, .main, .duet, .both]
        for index in lines.indices { lines[index].part = parts[index] }
        return lines
    }()

    static let english: [LyricsFetcher.Line] = {
        func words(_ s: String) -> [String] { s.split(separator: " ").map(String.init) }
        var l: [LyricsFetcher.Line] = []
        for text in ["We sing it loud tonight", "Under every city light", "Hold the note and let it ring"] {
            l.append(timed(text, words(text), start: l.last.map(after) ?? 3.0, each: 0.4, hold: 1.6))
        }
        return l
    }()

    static func wordTime(_ lines: [LyricsFetcher.Line], line: Int, word: Int, share: Double) -> Double {
        let w = lines[line].words[word]
        return w.start + (w.end - w.start) * share
    }

    // MARK: Frames

    static func stage(_ lines: [LyricsFetcher.Line], at time: Double, look: KaraokeLook = .stage,
                      readings: KaraokeReadingsMode = .off, parts: KaraokeDuetParts = .fromLyrics,
                      voice: KaraokeVoiceLight? = nil, reduceMotion: Bool = false) -> some View {
        let schedule = KaraokeSchedule(lines: lines)
        var content = LyricSceneContent()
        content.lines = lines
        let translations = LyricLayer.karaokeTranslations(content, mode: readings, look: look)
        let romaji = readings.romanises && lines == japanese ? japaneseReadings : [:]
        let colours = KaraokeDuet.colours(lines, schedule: schedule, parts: parts, duet: KaraokeRGB.coral.color)
        return KaraokeStage(lines: lines, readings: romaji, schedule: schedule, time: time, look: look,
                            reduceMotion: reduceMotion, font: font, readingFont: readingFont, cache: KaraokeTextCache(),
                            translations: translations, translationFont: translationFont, partColours: colours,
                            voice: voice)
    }

    /// A dark, busy-enough stand-in for a music video: soft coloured
    /// shapes, the same for every frame.
    static func backdrop(_ time: Double) -> some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.10, green: 0.08, blue: 0.22), Color(red: 0.24, green: 0.10, blue: 0.24),
                                  Color(red: 0.06, green: 0.10, blue: 0.16)]),
                startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            let blobs: [(CGFloat, CGFloat, CGFloat, Color)] = [
                (0.18, 0.30, 0.22, Color(red: 0.95, green: 0.55, blue: 0.25)), (0.72, 0.22, 0.18, Color(red: 0.35, green: 0.6, blue: 1)),
                (0.55, 0.78, 0.25, Color(red: 0.9, green: 0.3, blue: 0.6)), (0.9, 0.7, 0.14, Color(red: 0.5, green: 0.9, blue: 0.7)),
            ]
            context.drawLayer { layer in
                layer.addFilter(.blur(radius: size.height * 0.08))
                for (x, y, r, colour) in blobs {
                    let radius = size.height * r
                    layer.fill(Path(ellipseIn: CGRect(x: size.width * x - radius, y: size.height * y - radius,
                                                      width: 2 * radius, height: 2 * radius)), with: .color(colour.opacity(0.55)))
                }
            }
        }
    }

    /// Round 2f's very bright frame (a sunny beach), drawn at 1080p pixel
    /// size and halved into the 960 x 540 point frame.
    static func beach() -> some View {
        beachPicture().scaleEffect(0.5, anchor: .topLeading).frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// A very bright frame, like a sunny beach: pale sky, sun glare, sea
    /// with white foam, then near-white sand under the lyric rows.
    static func beachPicture() -> some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            let horizon = h * 0.50, shore = h * 0.68
            c.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.42, green: 0.72, blue: 1.0), Color(red: 0.80, green: 0.92, blue: 1.0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            c.fill(Path(CGRect(x: 0, y: horizon, width: w, height: shore - horizon)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.10, green: 0.62, blue: 0.80), Color(red: 0.35, green: 0.86, blue: 0.86)]),
                startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: shore)))
            c.fill(Path(CGRect(x: 0, y: shore, width: w, height: h - shore)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.98, green: 0.93, blue: 0.80), Color(red: 1.0, green: 0.97, blue: 0.90)]),
                startPoint: CGPoint(x: 0, y: shore), endPoint: CGPoint(x: 0, y: h)))
            // Sun, its bloom and the glitter path down the sea.
            let sun = CGPoint(x: w * 0.74, y: h * 0.16)
            c.fill(Path(ellipseIn: CGRect(x: sun.x - h * 0.6, y: sun.y - h * 0.6, width: h * 1.2, height: h * 1.2)),
                   with: .radialGradient(Gradient(colors: [.white, .white.opacity(0.85), Color(red: 1, green: 0.95, blue: 0.8).opacity(0.35), .clear]),
                                         center: sun, startRadius: 0, endRadius: h * 0.6))
            var glitter = c
            glitter.blendMode = .plusLighter
            for i in 0..<160 {
                let seed: Double = Double(i) * 7.31
                let fx: CGFloat = CGFloat((sin(seed) * 15731.743).truncatingRemainder(dividingBy: 1))
                let fy: CGFloat = abs(CGFloat((sin(seed * 2.3) * 7841.21).truncatingRemainder(dividingBy: 1)))
                let y: CGFloat = horizon + (shore - horizon) * fy
                let spread: CGFloat = 0.06 + 0.22 * fy
                let x: CGFloat = sun.x + w * spread * fx * 1.6
                let len: CGFloat = 10 + 50 * fy
                glitter.fill(Path(roundedRect: CGRect(x: x - len / 2, y: y, width: len, height: 3 + 4 * fy), cornerRadius: 2),
                             with: .color(.white.opacity(0.85)))
            }
            // Foam lines and wet sand.
            for i in 0..<5 {
                let y: CGFloat = shore - 40 + CGFloat(i) * 26
                var foam = Path()
                foam.move(to: CGPoint(x: 0, y: y))
                for k in 0...24 {
                    let x = w * CGFloat(k) / 24
                    let angle: Double = Double(k) * 1.3 + Double(i) * 2
                    let wave: CGFloat = 10 * CGFloat(sin(angle))
                    foam.addLine(to: CGPoint(x: x, y: y + wave))
                }
                c.stroke(foam, with: .color(.white.opacity(0.9 - 0.12 * Double(i))), style: StrokeStyle(lineWidth: 14 - CGFloat(i) * 2, lineCap: .round))
            }
            for i in 0..<90 {
                let seed = Double(i) * 3.77
                let fx: CGFloat = abs(CGFloat((sin(seed) * 9187.13).truncatingRemainder(dividingBy: 1)))
                let fy: CGFloat = abs(CGFloat((sin(seed * 1.9) * 3311.7).truncatingRemainder(dividingBy: 1)))
                let sandY: CGFloat = shore + 60 + (h - shore - 60) * fy
                let p = CGPoint(x: w * fx, y: sandY)
                let r: CGFloat = 4 + 14 * CGFloat(abs(sin(seed * 5)))
                c.fill(Path(ellipseIn: CGRect(x: p.x - r * 1.6, y: p.y - r * 0.5, width: r * 3.2, height: r)),
                       with: .color(i % 3 == 0 ? Color(red: 0.86, green: 0.78, blue: 0.62).opacity(0.7) : .white.opacity(0.9)))
            }
            // Two parasols, for a little colour under the rows.
            for (x, hue) in [(0.12, 0.0), (0.58, 0.14)] as [(CGFloat, Double)] {
                let top = CGPoint(x: w * x, y: shore + 20)
                var canopy = Path()
                canopy.addArc(center: CGPoint(x: top.x, y: top.y + 60), radius: 120, startAngle: .degrees(200), endAngle: .degrees(340), clockwise: false)
                canopy.closeSubpath()
                c.fill(canopy, with: .color(Color(hue: hue, saturation: 0.75, brightness: 1)))
                c.fill(Path(CGRect(x: top.x - 3, y: top.y + 20, width: 6, height: 220)), with: .color(.white))
            }
        }
        .frame(width: 1920, height: 1080)
    }

    static func caption(_ text: String, size: CGFloat = 13) -> some View {
        Text(text)
            .font(.system(size: size, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, size * 0.55).padding(.vertical, size * 0.28)
            .background(.black.opacity(0.66), in: Capsule())
    }

    static func tv(_ content: some View, at time: Double, caption text: String? = nil, size: CGSize = size,
                   bright: Bool = false) -> some View {
        ZStack(alignment: .topTrailing) {
            if bright { beach() } else { backdrop(time) }
            content
            if let text { caption(text, size: size.height * 0.024).padding(size.height * 0.026) }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    // MARK: The duet colour in the other looks

    static func looksStrip() -> some View {
        let half = CGSize(width: size.width / 2, height: size.height / 2)
        let time = wordTime(duet, line: 1, word: 0, share: 0.8)
        func cell(_ look: KaraokeLook, _ label: String) -> some View {
            tv(stage(duet, at: time, look: look, parts: .fromLyrics).frame(width: half.width, height: half.height),
               at: time, caption: label, size: half)
        }
        return VStack(spacing: 0) {
            HStack(spacing: 0) { cell(.stage, "Stage"); cell(.neon, "Neon") }
            HStack(spacing: 0) { cell(.band, "Band"); cell(.scroll, "Scroll") }
        }
    }

    // MARK: Dense CJK at karaoke sizes

    /// Invented lines (not lyrics), dense characters first.
    static let cjkJapanese: [LyricsFetcher.Line] = [
        timed("野原の舞台で愛を歌う", ["野原", "の", "舞台", "で", "愛", "を", "歌う"], start: 3.0, each: 0.45, hold: 1.4),
        timed("鬱蒼とした森に龍が舞う", ["鬱蒼", "と", "した", "森", "に", "龍", "が", "舞う"], start: 7.4, each: 0.45, hold: 1.4),
    ]
    static let cjkChinese: [LyricsFetcher.Line] = [
        timed("舞台上的爱与梦", ["舞台", "上", "的", "爱", "与", "梦"], start: 3.0, each: 0.5, hold: 1.4),
        timed("龙在夜空中飞舞", ["龙", "在", "夜空", "中", "飞舞"], start: 7.0, each: 0.5, hold: 1.4),
    ]
    static let cjkKorean: [LyricsFetcher.Line] = [
        timed("무대 위에서 노래해", ["무대", "위에서", "노래해"], start: 3.0, each: 0.6, hold: 1.4),
        timed("밤하늘을 날아올라", ["밤하늘을", "날아올라"], start: 6.6, each: 0.6, hold: 1.4),
    ]

    /// Two invented lines in `script`'s faces, the first one half sung.
    static func cjk(_ lines: [LyricsFetcher.Line], script: KaraokeType.Script, look: KaraokeLook = .band) -> some View {
        let time = wordTime(lines, line: 0, word: lines[0].words.count / 2, share: 0.5)
        let lyric: (CGFloat) -> CTFont = { KaraokeType.font(.lyric, size: $0, script: script) }
        let reading: (CGFloat) -> CTFont = { KaraokeType.font(.reading, size: $0, script: script) }
        let stage = KaraokeStage(lines: lines, schedule: KaraokeSchedule(lines: lines), time: time, look: look,
                                 font: lyric, readingFont: reading, cache: KaraokeTextCache())
        return tv(stage.frame(width: size.width, height: size.height), at: time)
    }

    // MARK: The title card's corner shade

    /// The title card in a 1080p frame (half size), over the dim backdrop or
    /// the very bright one: left with the corner shade 2.3.0 drew in Karaoke
    /// too, right as Karaoke draws it now.
    static func titleCardStrip(bright: Bool) -> some View {
        let cover: NSImage = {
            let image = NSImage(size: NSSize(width: 240, height: 240))
            image.lockFocus()
            NSGradient(colors: [NSColor(red: 0.95, green: 0.55, blue: 0.35, alpha: 1),
                                NSColor(red: 0.35, green: 0.2, blue: 0.55, alpha: 1)])?
                .draw(in: NSRect(x: 0, y: 0, width: 240, height: 240), angle: -90)
            image.unlockFocus()
            return image
        }()
        func cell(shade: Bool, _ label: String) -> some View {
            let card = OpeningTitleCard(phase: OpeningTitle.Phase(age: 10, exit: 0, size: .full, moving: false),
                                        title: "Golden Hour Static", artist: "Lunar Tides", album: nil, reading: nil,
                                        cover: cover, baseSize: LyricViewportMetrics(size: size).baseSize, mood: .neutral,
                                        cornerShade: shade)
                .environment(\.lyricReduceMotion, true)
            return tv(card.frame(width: size.width, height: size.height), at: 2, caption: label, bright: bright)
        }
        return HStack(spacing: 0) {
            cell(shade: true, "Before (2.3.0)")
            cell(shade: OpeningTitle.shadesCorner(karaoke: true), "Now, in Karaoke")
        }
    }

    // MARK: The karaoke screen on a display set to Floating or None

    /// The karaoke screen (Band, the owner's look) on a display whose lyrics
    /// are set to Floating or None, through the wallpaper's own gate
    /// (`NowPlayingView.drawsLyrics`): the top row as 2.3.0 drew it (no
    /// lyrics), the bottom row now.
    static func screenChoiceStrip() -> some View {
        let half = CGSize(width: size.width / 2, height: size.height / 2)
        let time = wordTime(english, line: 1, word: 2, share: 0.5)
        func cell(_ choice: DisplayLyrics, fixed: Bool, _ label: String) -> some View {
            let draws = NowPlayingView.drawsLyrics(settingsPreview: false, choice: choice, karaokeScreen: fixed)
            return tv(Group {
                if draws { stage(english, at: time, look: .band).frame(width: half.width, height: half.height) }
            }, at: time, caption: label, size: half)
        }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                cell(.floating, fixed: false, "Before · Floating lyrics")
                cell(.none, fixed: false, "Before · None")
            }
            HStack(spacing: 0) {
                cell(.floating, fixed: true, "Now · Floating lyrics")
                cell(.none, fixed: true, "Now · None")
            }
        }
    }

    // MARK: Voice-lit

    static var voiceWord: LyricsFetcher.Word { english[0].words[3] }
    /// Most of the way through "loud".
    static var voiceTime: Double { voiceWord.start + 0.3 }

    /// A synthetic singer: steady, or rising a semitone and back over the word.
    static func voice(level: Double, vibrato: Double = 0, shape: Bool = false, motion: Bool = true) -> KaraokeVoiceLight {
        let word = voiceWord
        var trail: [KaraokeVoiceLight.Point] = []
        var t = word.start - 1.4
        while t <= voiceTime {
            let into = max(0, min(1, (t - word.start) / (word.end - word.start)))
            let rise = shape ? sin(Double.pi * into * 1.4) * 1.1 : 0
            trail.append(.init(time: t, midi: 62 + rise))
            t += 0.03
        }
        return KaraokeVoiceLight(level: level, vibrato: vibrato, vibratoRate: 5.6, trail: trail, motion: motion)
    }

    /// Six 1:1 cuts of the 1080p frame on the same word at the same wipe:
    /// no voice, quiet, medium, loud, vibrato, pitch shape.
    static func voiceSheet() -> some View {
        let cells: [(String, KaraokeVoiceLight?)] = [
            ("No voice", nil), ("Quiet · level 0.20", voice(level: 0.2)), ("Medium · 0.55", voice(level: 0.55)),
            ("Loud · 0.95", voice(level: 0.95)), ("Vibrato · 0.55, depth 0.8", voice(level: 0.55, vibrato: 0.8)),
            ("Pitch shape · 0.55", voice(level: 0.55, shape: true)),
        ]
        let cut = CGSize(width: 480, height: 180)
        func cell(_ label: String, _ light: KaraokeVoiceLight?) -> some View {
            ZStack(alignment: .topLeading) {
                tv(stage(english, at: voiceTime, voice: light), at: voiceTime)
                    .offset(x: -10, y: -330)
                caption(label, size: 12).padding(8)
            }
            .frame(width: cut.width, height: cut.height, alignment: .topLeading)
            .clipped()
        }
        return VStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { row in
                HStack(spacing: 0) {
                    cell(cells[row * 2].0, cells[row * 2].1)
                    cell(cells[row * 2 + 1].0, cells[row * 2 + 1].1)
                }
            }
        }
    }

    // MARK: Storyboards (4 x 2, each a 1080p frame at half size)

    static func filmstrip(_ frames: [(label: String, view: AnyView)]) -> some View {
        let cell = CGSize(width: storyboard.width / 4, height: storyboard.height / 2)
        return VStack(spacing: 0) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { column in
                        let index = row * 4 + column
                        ZStack(alignment: .bottomLeading) {
                            frames[index].view.frame(width: cell.width, height: cell.height)
                            caption(frames[index].label, size: 11).padding(6)
                        }
                        .frame(width: cell.width, height: cell.height)
                        .clipped()
                        .border(Color.black, width: 1)
                    }
                }
            }
        }
    }

    static func readingsStoryboard() -> some View {
        let lines = japanese
        let schedule = KaraokeSchedule(lines: lines)
        let entry = schedule.entries[2]
        let half = CGSize(width: size.width / 2, height: size.height / 2)
        let offsets = [-0.02, 0.03, 0.06, 0.09, 0.12, 0.18, 0.24, 0.32]
        return filmstrip(offsets.map { offset in
            let time = entry.appear + offset
            return (offset < 0 ? "−\(Int((-offset * 1000).rounded())) ms" : "+\(Int((offset * 1000).rounded())) ms",
                    AnyView(tv(stage(lines, at: time, readings: .both).frame(width: half.width, height: half.height),
                               at: time, size: half)))
        })
    }

    static func duetStoryboard() -> some View {
        let lines = duet
        let schedule = KaraokeSchedule(lines: lines)
        let half = CGSize(width: size.width / 2, height: size.height / 2)
        let next = schedule.entries[2]
        let times = [lines[1].words[2].start, lines[1].words.last!.end - 0.2, next.appear - 0.05, next.appear + 0.09,
                     next.appear + 0.2, lines[2].words[1].start, lines[2].words[4].start, lines[2].words.last!.end]
        return filmstrip(times.map { time in
            (String(format: "%.2f s", time),
             AnyView(tv(stage(lines, at: time, parts: .fromLyrics).frame(width: half.width, height: half.height),
                        at: time, size: half)))
        })
    }

    static func voiceStoryboard() -> some View {
        var follower = KaraokeLevelFollower()
        let start = voiceWord.start
        follower.step(to: 0.12, at: start - 1)
        follower.step(to: 0.95, at: start)
        let release = start + 0.55
        let offsets = [0.0, 0.12, 0.2, 0.35, 0.55, 0.7, 0.85, 1.1]
        let half = CGSize(width: size.width / 2, height: size.height / 2)
        return filmstrip(offsets.map { offset in
            let time = start + offset
            var level = follower
            if time >= release { level.step(to: 0.2, at: release) }
            var light = voice(level: level.level(at: time))
            light.trail = []
            return (String(format: "+%d ms · level %.2f", Int(offset * 1000), light.level),
                    AnyView(tv(stage(english, at: time, voice: light).frame(width: half.width, height: half.height),
                               at: time, size: half)))
        })
    }
}
