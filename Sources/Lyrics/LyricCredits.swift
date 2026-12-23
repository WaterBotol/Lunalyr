import Foundation
import NaturalLanguage

/// Production credits that lyric services publish as timed lines, e.g.
/// "作词 : 方文山", "人声录音室 : 雅旺录音室", "词版权管理方：…" or "Producer: …".
/// A line counts as a credit only when it opens with a label made entirely of
/// credit terms, followed by a colon. A term inside an ordinary lyric
/// ("我 鼓起勇气 说爱你", "弹着 吉他 唱歌", "高鳴る鼓動が") never matches.
/// A label that is one everyday word a lyric could also open with ("音乐",
/// "鼓", "Music", "Drums") needs names after the colon, and a place among
/// other credits, so "鼓：咚咚" and "Music: it's all I need" stay lyrics.
enum LyricCredits {
    /// `inCredits`: no lyric has come before this line yet, or the line just
    /// before it was a credit.
    static func isCredit(_ text: String, inCredits: Bool = true) -> Bool {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // A line wholly in brackets is a sung aside: "(和声：啦啦啦)".
        if let first = line.first, let last = line.last, "(（".contains(first), ")）".contains(last) { return false }
        guard let colon = line.prefix(48).firstIndex(where: { $0 == ":" || $0 == "：" }) else {
            return inCredits && isColonlessCredit(line)
        }
        let label = line[..<colon].trimmingCharacters(in: CharacterSet.whitespaces.union(brackets))
        guard !label.isEmpty, label.count <= 32,
              let kind = englishRole(label) ?? chineseRole(Array(label)) else { return false }
        return kind == .specific || (inCredits && looksLikeNames(line[line.index(after: colon)...]))
    }

    /// Every source's lines, whichever parser made them: credits the parsers
    /// did not already set apart (KPoe, LRCLIB's lyrics files, a cached
    /// result) are flagged here, in song order. Safe to run again.
    static func flagging(_ lines: [LyricsFetcher.Line], title: String = "", artist: String = "") -> [LyricsFetcher.Line] {
        let names = TrackNames(title: title, artist: artist)
        var result = lines
        func convert(_ index: Int) {
            result[index].isInstrumental = true
            result[index].words = []
            result[index].wordTimed = false
            result[index].romanization = nil
            result[index].translation = nil
            result[index].credit = true
            result[index].end = result[index].start + 0.01
        }
        func nextSung(after index: Int) -> Int? {
            result.indices.dropFirst(index + 1).first { !result[$0].isInstrumental || result[$0].credit == true }
        }
        var inCredits = true, sungYet = false
        for index in result.indices {
            if result[index].credit == true { inCredits = true; continue }
            if result[index].isInstrumental { continue }
            let text = result[index].text
            // "[Verse 1]", "[ Chorus ]", "Verse 3]": section labels, not sung.
            if isSectionLabel(text) {
                result[index].isInstrumental = true
                result[index].text = ""
                result[index].words = []
                result[index].wordTimed = false
                result[index].romanization = nil
                result[index].translation = nil
                continue
            }
            var credit = isCredit(text, inCredits: inCredits)
            if !credit, inCredits, names.isHeading(text) { credit = true }
            // A bare title or artist line heading the credits.
            if !credit, inCredits, names.isLoneName(text), let next = nextSung(after: index),
               result[next].credit == true || isCredit(result[next].text, inCredits: true) || names.isHeading(result[next].text) {
                credit = true
            }
            // The opening line is the artist alone, or the title alone when
            // the title is not sung as a line later on: a header ("周杰伦").
            if !credit, !sungYet, names.isLeadingHeader(text, later: result[(index + 1)...].lazy.map(\.text)) { credit = true }
            // The song's writer by name alone ("Kevin Parker"), before the singing.
            if !credit, !sungYet, isWriterAlone(at: index, in: result, title: names.title) { credit = true }
            if credit { inCredits = true; convert(index) } else { inCredits = false; sungYet = true }
        }
        // Credits closing the song ("吉他：张三" after the last lyric).
        var index = result.count - 1
        while index > 0, result[..<index].contains(where: { !$0.isInstrumental }) {
            if result[index].isInstrumental { index -= 1; continue }
            guard isCredit(result[index].text, inCredits: true) else { break }
            convert(index)
            index -= 1
        }
        return markingTitleHeader(result)
    }

    /// QQ Music heads some songs with who wrote them and no label, timed
    /// over the intro like a sung line. Before the first lyric, a line that
    /// is people's names and nothing else is that, when the words wait a
    /// while after it (`writerPause`), are not written in capitals like it,
    /// and never sing it, nor does the title have it.
    private static func isWriterAlone(at index: Int, in lines: [LyricsFetcher.Line], title: String) -> Bool {
        let text = lines[index].text
        guard isPeople(text) else { return false }
        let name = TrackNames.normalize(text)
        let later = lines[(index + 1)...].filter { !$0.isInstrumental }
        guard !name.isEmpty, !" \(title) ".contains(" \(name) "),
              let next = later.first(where: { !isPeople($0.text) }), next.start - lines[index].start >= writerPause,
              next.text.split(whereSeparator: \.isWhitespace).contains(where: { $0.first?.isLowercase == true }) else { return false }
        return !later.contains { " \(TrackNames.normalize($0.text)) ".contains(" \(name) ") }
    }

    private static let writerPause = 4.0

    /// Whether the line is the full names of people, in Latin letters, and
    /// nothing else: "Kevin Parker", "Max Martin / Tove Lo"; not "Hey Mama".
    static func isPeople(_ text: String) -> Bool {
        let names = text.split(whereSeparator: { "/／、,，&＆;；|".contains($0) }).map { $0.trimmingCharacters(in: .whitespaces) }
        guard !names.isEmpty, names.count <= 8 else { return false }
        return names.allSatisfy { name in
            let words = name.split(whereSeparator: \.isWhitespace)
            guard (2...4).contains(words.count), words.allSatisfy({ word in
                (word.first?.isUppercase == true || particles.contains(word.lowercased()))
                    && word.allSatisfy { ($0.isLetter && !LyricScript.keepsSyllables(String($0))) || ".'’-".contains($0) }
            }) else { return false }
            let tagger = NLTagger(tagSchemes: [.nameType]), whole = name.startIndex..<name.endIndex
            tagger.string = name
            tagger.setLanguage(.english, range: whole)
            var person = false, other = false
            tagger.enumerateTags(in: whole, unit: .word, scheme: .nameType, options: [.omitWhitespace, .omitPunctuation, .joinNames]) { tag, _ in
                if tag == .personalName { person = true } else { other = true }
                return true
            }
            return person && !other
        }
    }

    private static let sectionWords = "verse|chorus|pre-?chorus|post-?chorus|bridge|intro|outro|hook|refrain|interlude|instrumental|solo|breakdown|drop|ad-?libs?"

    /// A bracketed section label ("[Verse 1]", "[Chorus: Name]", "Verse 3]").
    /// A bare "Chorus" is left alone: it could be sung, and so could a line
    /// that only starts with a section word and ends with an ad-lib in
    /// brackets ("Drop it low and pick it up just like this (Yeah)").
    static func isSectionLabel(_ text: String) -> Bool {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = line.first, let last = line.last else { return false }
        let opens = "[【(（".contains(first)
        guard opens || "]】)）".contains(last) else { return false }
        // Without its opening bracket ("Verse 3]"), the closing bracket must
        // close the label itself, not an ad-lib opened inside the line.
        let body = opens ? "[^\\]】)）]*" : "[^\\[【(（\\]】)）]*"
        let pattern = "^[\\[【(（]?\\s*(\(sectionWords))\\b\(body)[\\]】)）]?$"
        return line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The playing song's names, and the ways a lyric file repeats them in
    /// its heading: "Title - Artist", "Artist - Title", "Title (Artist)",
    /// "Title by Artist", "Artist: Title", "Title / Artist".
    struct TrackNames {
        let title: String
        let artist: String
        let primaryArtist: String

        init(title: String, artist: String) {
            self.title = Self.normalize(title)
            self.artist = Self.normalize(artist)
            // "Yot Club & Someone", "A, B", "A feat. B": the first name.
            let first = artist.components(separatedBy: CharacterSet(charactersIn: ",&;/、")).first ?? artist
            let lead = first.components(separatedBy: " feat").first?.components(separatedBy: " ft").first ?? first
            self.primaryArtist = Self.normalize(lead)
        }

        private static let simplified = StringTransform("Hant-Hans")

        /// `LyricQuery.normalize`, with traditional Chinese folded into
        /// simplified, so "周杰倫" names the same artist as "周杰伦".
        static func normalize(_ text: String) -> String {
            let plain = LyricQuery.normalize(text)
            guard LyricScript.keepsSyllables(plain) else { return plain }
            return plain.applyingTransform(simplified, reverse: false) ?? plain
        }

        private var usable: Bool { !title.isEmpty }

        /// A line carrying both the title and the artist and little else.
        func isHeading(_ text: String) -> Bool {
            guard usable, !primaryArtist.isEmpty else { return false }
            let line = Self.normalize(text)
            guard line.count <= title.count + artist.count + 14,
                  Self.contains(line, title), Self.contains(line, primaryArtist) else { return false }
            return true
        }

        /// A line that is only the title, or only the artist.
        func isLoneName(_ text: String) -> Bool {
            guard usable else { return false }
            let line = Self.normalize(text)
            return !line.isEmpty && (line == title || line == artist || line == primaryArtist)
        }

        /// The song's first line, when it only names the song: the artist
        /// alone, or the title alone unless the title is sung as a line of
        /// its own later (`later`, the lines after it), when it may be sung
        /// at the start too. "Title - Artist" and the like are `isHeading`.
        func isLeadingHeader<Lines: Sequence>(_ text: String, later: Lines) -> Bool where Lines.Element == String {
            guard usable else { return false }
            let line = Self.normalize(text)
            guard !line.isEmpty else { return false }
            if line != title, line == artist || line == primaryArtist { return true }
            guard line == title else { return false }
            return !later.contains { Self.normalize($0) == line }
        }

        /// Whole-word containment on normalised text.
        private static func contains(_ line: String, _ phrase: String) -> Bool {
            !phrase.isEmpty && " \(line) ".contains(" \(phrase) ")
        }

    }

    /// "纯音乐，请欣赏" ("instrumental, please enjoy"): a notice Chinese
    /// lyric services put in place of lyrics, sometimes timed over the intro
    /// ahead of the real ones. Only a line that is the notice and nothing
    /// else counts. The line is NFKC-normalised (full-width punctuation and
    /// spaces become half-width), stripped of every space, punctuation mark
    /// and symbol, has the traditional characters 純樂請賞為沒詞 mapped to
    /// simplified, and must then be exactly
    /// `(此歌曲为没有填词的)?纯音乐请您?欣赏`.
    static func isInstrumentalNotice(_ text: String) -> Bool {
        let folded = text.precomposedStringWithCompatibilityMapping
        var kept = ""
        for scalar in folded.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .spaceSeparator, .lineSeparator, .paragraphSeparator, .control, .format,
                 .connectorPunctuation, .dashPunctuation, .openPunctuation, .closePunctuation,
                 .initialPunctuation, .finalPunctuation, .otherPunctuation,
                 .mathSymbol, .currencySymbol, .modifierSymbol, .otherSymbol:
                continue
            default:
                kept.unicodeScalars.append(noticeSimplified[scalar] ?? scalar)
            }
        }
        guard kept.count <= 24 else { return false }
        return kept.range(of: "^(此歌曲为没有填词的)?纯音乐请您?欣赏$", options: .regularExpression) != nil
    }

    private static let noticeSimplified: [Unicode.Scalar: Unicode.Scalar] = [
        "純": "纯", "樂": "乐", "請": "请", "賞": "赏", "為": "为", "沒": "没", "詞": "词",
    ]

    /// The lines without any "纯音乐，请欣赏" notice. Every line being one
    /// leaves nothing: the song then shows as having no lyrics.
    static func droppingInstrumentalNotices(_ lines: [LyricsFetcher.Line]) -> [LyricsFetcher.Line] {
        lines.filter { !isInstrumentalNotice($0.text) }
    }

    static func droppingInstrumentalNotices(_ lines: [String]) -> [String] {
        lines.filter { !isInstrumentalNotice($0) }
    }

    /// Unsynced lyrics have no time to show a credit at, so the ones opening
    /// the text (and the heading above them) are dropped.
    static func droppingLeadingCredits(_ lines: [String], title: String = "", artist: String = "") -> [String] {
        let names = TrackNames(title: title, artist: artist)
        func blank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespaces).isEmpty }
        var index = lines.firstIndex { !blank($0) } ?? lines.count
        // The song's names alone heading the lyrics ("周杰伦", "晴天 - 周杰伦").
        if index < lines.count, names.isHeading(lines[index]) || names.isLeadingHeader(lines[index], later: lines[(index + 1)...]) {
            return droppingLeadingCredits(Array(lines[(index + 1)...].drop(while: blank)), title: title, artist: artist)
        }
        // "Title - Artist" heading right above the credits.
        if index < lines.count, lines[index].contains(" - ") || lines[index].contains(" – ") || names.isHeading(lines[index]),
           let next = lines[(index + 1)...].first(where: { !blank($0) }), isCredit(next, inCredits: true) {
            index += 1
        }
        let heading = index
        while index < lines.count, blank(lines[index]) || isCredit(lines[index], inCredits: true) { index += 1 }
        return index == heading ? lines : Array(lines[index...])
    }

    /// Services open the credits with the song's own heading ("Human Nature -
    /// Yot Club"). That line is not sung either, so when it sits right ahead
    /// of the credits it becomes one.
    static func markingTitleHeader(_ lines: [LyricsFetcher.Line]) -> [LyricsFetcher.Line] {
        guard let index = lines.firstIndex(where: { !$0.isInstrumental }), index + 1 < lines.count,
              lines[..<index].allSatisfy({ $0.isInstrumental }), lines[index + 1].credit == true, lines[index].start < 20,
              lines[index].text.contains(" - ") || lines[index].text.contains(" – ") else { return lines }
        var result = lines
        result[index].isInstrumental = true
        result[index].words = []
        result[index].wordTimed = false
        result[index].romanization = nil
        result[index].translation = nil
        result[index].credit = true
        result[index].end = result[index].start + 0.01
        return result
    }

    /// "Produced by Max Martin", "Written by Tove Lo & Ali Payami": a role
    /// word, "by", then names, with no colon. Only before the first lyric or
    /// straight after another credit, and only past-tense roles, so a lyric
    /// like "Written by the stars" (no names) or later in the song never
    /// matches.
    private static func isColonlessCredit(_ line: String) -> Bool {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard words.count >= 3, words.count <= 12,
              let by = words.prefix(4).firstIndex(where: { $0.lowercased() == "by" }), by >= 1,
              !words.prefix(by).contains(where: { $0.lowercased() == "by" }) else { return false }
        let label = words[...by].joined(separator: " ")
        guard let kind = englishRole(label), kind == .specific,
              words[..<by].allSatisfy({ englishRoles.contains($0.lowercased()) || englishQualifiers.contains($0.lowercased()) }),
              words[..<by].contains(where: { $0.lowercased().hasSuffix("ed") || ["written", "prod."].contains($0.lowercased()) }) else { return false }
        return looksLikeNames(Substring(words[(by + 1)...].joined(separator: " ")))
    }

    private enum Kind { case specific, everyday }

    private static let brackets = CharacterSet(charactersIn: "[]()（）【】「」〔〕<>《》")

    /// Terms that can begin a credit label or follow another one: "人声" +
    /// "录音" + "室", "词" + "版权" + "管理方", "出品" + "监制".
    private static let roles: [String] = [
        "作词作曲", "作词", "作詞", "作曲", "编曲", "編曲", "词曲", "詞曲", "词", "詞", "曲", "作者",
        "制作人", "製作人", "制作", "製作", "监制", "監製", "出品人", "出品", "联合", "聯合", "发行", "發行",
        "混音", "混缩", "母带", "母帶", "录音", "錄音", "录制", "錄製", "人声", "人聲", "和声", "和聲",
        "和音", "合声", "合聲", "伴唱", "伴奏", "配唱", "主唱", "演唱", "原唱", "翻唱", "合唱", "童声", "童聲",
        "编写", "編寫", "编辑", "編輯", "编配", "編配", "配器", "编程", "編程", "采样", "採樣", "音效",
        "音频", "音頻", "吉他", "贝斯", "貝斯", "鼓", "键盘", "鍵盤", "钢琴", "鋼琴", "弦乐", "弦樂",
        "管乐", "管樂", "打击乐", "打擊樂", "提琴", "小提琴", "大提琴", "中提琴", "长笛", "長笛", "笛子",
        "二胡", "古筝", "古箏", "琵琶", "口琴", "合成器", "乐队", "樂隊", "乐团", "樂團", "乐手", "樂手", "器乐", "器樂",
        "乐器", "樂器", "电子琴", "電子琴", "萨克斯", "薩克斯", "小号", "小號", "长号", "長號", "圆号", "圓號",
        "手风琴", "手風琴", "竖琴", "豎琴", "扬琴", "揚琴", "唢呐", "嗩吶", "尤克里里",
        "演奏", "工程师", "工程師", "版权", "版權", "管理方", "管理", "作品", "统筹", "統籌", "策划",
        "策劃", "企划", "企劃", "宣传", "宣傳", "推广", "推廣", "营销", "營銷", "封面", "设计", "設計",
        "摄影", "攝影", "视觉", "視覺", "后期", "後期", "美术", "美術", "文案", "音乐", "音樂", "总监",
        "總監", "艺人", "藝人", "经纪", "經紀", "项目", "項目", "执行", "執行", "助理", "指导", "指導",
        "声乐", "聲樂", "鸣谢", "鳴謝", "艺术", "藝術", "混音室", "混音師", "混音师",
        // Japanese and Korean credits.
        "ギター", "エレキギター", "アコースティックギター", "ベース", "ドラム", "ドラムス", "キーボード", "ピアノ",
        "ストリングス", "コーラス", "プロデューサー", "プロデュース", "ミックス", "マスタリング", "レコーディング",
        "エンジニア", "작사", "작곡", "편곡", "프로듀서", "기타", "베이스", "드럼", "키보드", "피아노", "코러스",
        "믹싱", "마스터링", "녹음", "MV", "OP", "SP", "ISRC",
    ]
    /// Terms that only qualify the role after them: "电" + "吉他", "架子" + "鼓",
    /// "总" + "监制", "特别" + "鸣谢".
    private static let modifiers: [String] = [
        "电", "電", "木", "原声", "原聲", "架子", "总", "總", "主", "副", "低音", "第一", "第二", "首席", "特别", "特別",
    ]
    /// Terms that only complete a preceding one: "吉他" + "手", "管理" + "方",
    /// "母带" + "处理", "录音" + "棚", "弦乐" + "团".
    private static let suffixes: [String] = [
        "工程师", "工程師", "工作室", "公司", "团队", "團隊", "处理", "處理", "师", "師", "手", "方", "室", "棚",
        "团", "團", "组", "組", "队", "隊", "部", "人", "者",
    ]
    /// Separators between two terms: "作词/作曲", "录音作品及MV版权".
    private static let joins: [String] = ["和", "及", "与", "與", "/", "／", "&", "＆", "、", ",", "，", "·", "・", "+", "＋", " ", "\u{3000}"]
    /// Whole labels a lyric could also begin with: instruments, "music", and
    /// the vocal parts that duets mark in the lyric itself ("合唱：…").
    private static let everyday: Set<String> = [
        "音乐", "音樂", "鼓", "和声", "和聲", "合声", "合聲", "和音", "人声", "人聲", "合唱", "伴唱", "主唱", "演唱",
        "童声", "童聲", "吉他", "贝斯", "貝斯", "钢琴", "鋼琴", "键盘", "鍵盤", "弦乐", "弦樂", "提琴", "笛子", "口琴",
        "二胡", "古筝", "古箏", "琵琶", "ギター", "ベース", "ドラム", "ドラムス", "キーボード", "ピアノ", "コーラス",
        "기타", "베이스", "드럼", "키보드", "피아노", "코러스",
    ]

    private static let roleTerms = roles.map(Array.init)
    private static let modifierTerms = modifiers.map(Array.init)
    private static let suffixTerms = suffixes.map(Array.init)
    private static let joinTerms = joins.map(Array.init)

    /// Segments the label into credit terms; an English role may follow
    /// ("作词 Lyricist", "鼓 Drums").
    private static func chineseRole(_ label: [Character]) -> Kind? {
        let count = label.count
        // complete[i]: label[..<i] is a run of terms ending in a role or suffix.
        // open[i]: it is empty or ends in a separator or modifier, so a role
        // must follow.
        var complete = [Bool](repeating: false, count: count + 1)
        var open = [Bool](repeating: false, count: count + 1)
        open[0] = true
        func mark(_ terms: [[Character]], at index: Int, in table: inout [Bool]) {
            for term in terms where index + term.count <= count && label[index..<index + term.count].elementsEqual(term) {
                table[index + term.count] = true
            }
        }
        for index in 0..<count where complete[index] || open[index] {
            if complete[index] {
                let rest = String(label[index...]).trimmingCharacters(in: .whitespaces)
                if rest.first?.isASCII == true, englishRole(rest) != nil { return .specific }
                mark(suffixTerms, at: index, in: &complete)
                mark(joinTerms, at: index, in: &open)
            }
            mark(roleTerms, at: index, in: &complete)
            mark(modifierTerms, at: index, in: &open)
        }
        guard complete[count] else { return nil }
        return everyday.contains(String(label)) ? .everyday : .specific
    }

    /// Role words: one of them, with any qualifiers and joins, makes a label.
    private static let englishRoles: Set<String> = [
        "producer", "producers", "production", "produced", "prod", "prod.", "coproducer", "composer", "composers", "composed",
        "composition", "lyricist", "lyricists", "lyrics", "lyric", "writer", "writers", "written", "songwriter",
        "songwriters", "songwriting", "arranger", "arrangers", "arranged", "arrangement", "arrangements", "engineer",
        "engineers", "engineered", "engineering", "mixer", "mixing", "mixed", "mix", "mastering", "mastered",
        "recording", "recorded", "programming", "programmed", "programmer", "publisher", "publishers", "publishing",
        "published", "copyright", "isrc", "a&r", "op", "sp", "studio", "studios", "editor", "editing", "edited",
        "director", "conductor", "orchestrator", "orchestration", "orchestrated", "coordinator", "management",
        "manager", "label", "remix", "remixer", "remixed", "performer", "performers", "performed", "supervisor",
        "supervision", "supervised", "direction", "coordination", "presented", "presenter", "release", "released",
        "distribution", "distributed", "distributor", "marketing", "promotion", "design", "designer", "designed",
        "photography", "photographer", "artwork", "planning", "planner", "mv",
    ]
    /// Instruments and other everyday words: alone, they need names after the
    /// colon ("Drums: Steve Gadd", not "Drums: boom boom").
    private static let englishEveryday: Set<String> = [
        "music", "words", "vocals", "vocal", "voice", "guitar", "guitars", "bass", "drums", "drum", "percussion",
        "piano", "keys", "keyboard", "keyboards", "synth", "synths", "synthesizer", "strings", "string", "violin",
        "violins", "viola", "cello", "horns", "horn", "brass", "saxophone", "sax", "trumpet", "trombone", "flute",
        "harp", "organ", "choir", "orchestra", "beat", "beats",
    ]
    /// Words that only qualify the rest: "Executive", "Electric", "by".
    private static let englishQualifiers: Set<String> = [
        "executive", "co", "additional", "assistant", "associate", "lead", "background", "backing", "original",
        "sub", "electric", "acoustic", "by", "chief", "head", "main", "rhythm", "steel", "pedal", "upright",
        "double", "grand", "first", "second", "solo", "art", "artistic", "creative", "visual", "cover", "graphic",
        "project",
    ]

    /// "Producer", "Lyrics by", "Executive Producers", "Mixed & Mastered by",
    /// "Electric Guitar", "A&R", "OP"; a lone "Keyboard" is an everyday label.
    private static func englishRole(_ label: String) -> Kind? {
        var words: [String] = []
        for token in label.lowercased().split(whereSeparator: { $0.isWhitespace || "/,+-".contains($0) }) {
            words += token == "a&r" ? ["a&r"] : token.split(separator: "&").map(String.init)
        }
        words.removeAll { $0 == "and" }
        guard !words.isEmpty,
              words.allSatisfy({ englishRoles.contains($0) || englishEveryday.contains($0) || englishQualifiers.contains($0) }),
              words.contains(where: { !englishQualifiers.contains($0) }) else { return nil }
        return words.count == 1 && englishEveryday.contains(words[0]) ? .everyday : .specific
    }

    /// A word cut where it changes between a syllable script (Han, kana,
    /// Hangul) and letters of another, such as Latin.
    private static func scriptRuns(_ word: Substring) -> [String] {
        var runs: [String] = [], current = "", currentKeeps: Bool?
        for character in word {
            let keeps = LyricScript.keepsSyllables(String(character))
            if let previous = currentKeeps, previous != keeps, character.isLetter {
                runs.append(current); current = ""
            }
            if character.isLetter || currentKeeps == nil { currentKeeps = keeps }
            current.append(character)
        }
        if !current.isEmpty { runs.append(current) }
        return runs
    }

    private static let particles: Set<String> = ["van", "von", "de", "da", "di", "del", "der", "den", "du", "la", "le", "y"]
    /// Pronouns and particles of sung Chinese that names do not contain.
    private static let sungCharacters = Set("我你妳他她它们們的了吗嗎呢吧啊哦喔啦呀么麼着著过過")
    /// Endings of the studios, orchestras and companies credited by name.
    private static let organisations = ["团", "團", "队", "隊", "组合", "組合", "公司", "工作室", "录音棚", "錄音棚",
                                        "录音室", "錄音室", "传媒", "傳媒", "文化", "唱片", "音乐", "音樂"]

    /// Names as credits list them: "高飞", "霍锦 卢泓宇", "Max Martin", "Sony
    /// Music", "西田修大/玉田豊夢", "国际首席爱乐乐团". Sung words rarely look
    /// like that: "我们一起", "咚咚", "叮咚叮咚", "it's all I need", "boom boom".
    private static func looksLikeNames(_ value: Substring) -> Bool {
        let items = value.split(whereSeparator: { "/／、,，&＆;；|".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !items.isEmpty, items.count <= 12 else { return false }
        return items.allSatisfy { item in
            // "蔡科俊Again": a Han name run straight into a Latin one is two.
            let words = item.split(whereSeparator: \.isWhitespace).flatMap(scriptRuns)
            guard words.count <= 5, words.contains(where: { !particles.contains($0.lowercased()) }) else { return false }
            return words.allSatisfy { word in
                guard LyricScript.keepsSyllables(word) else {
                    return (word.first?.isUppercase ?? false) || particles.contains(word.lowercased())
                }
                // Han, kana or Hangul names have no pronoun or particle in them,
                // and people's names run two to four characters without being
                // one sound repeated.
                guard sungCharacters.isDisjoint(with: word) else { return false }
                if word.count <= 24, organisations.contains(where: { word.count > $0.count && word.hasSuffix($0) }) { return true }
                return (2...4).contains(word.count) && Set(word).count * 2 > word.count
            }
        }
    }
}

// MARK: - Chinese credit labels in songs sung in another language

extension LyricCredits {
    /// Whether the song is sung in something other than Chinese: its sung
    /// lines are under 30% Han, or at least a tenth kana (Japanese, however
    /// many kanji it has). No sung lines: unknown, so false (credits are
    /// kept as they are).
    static func sungInAnotherLanguage(_ lines: [LyricsFetcher.Line]) -> Bool {
        var han = 0, kana = 0, letters = 0
        for line in lines where line.credit != true {
            for scalar in line.text.unicodeScalars where CharacterSet.letters.contains(scalar) {
                letters += 1
                if (0x4E00...0x9FFF).contains(scalar.value) || (0x3400...0x4DBF).contains(scalar.value) { han += 1 }
                if (0x3041...0x30FF).contains(scalar.value) { kana += 1 }
            }
        }
        return letters > 0 && (Double(han) / Double(letters) < 0.3 || Double(kana) / Double(letters) >= 0.1)
    }

    /// Chinese catalogues (QQ Music, Kuwo, Kugou) head an English song's
    /// lyrics with credits labelled in Chinese ("作词 : Dylan Minnette") and
    /// notices ("未经许可，不得翻唱"). The label in English, the value kept;
    /// nil drops the line: a notice, or a label with no common English name.
    static func englishCredit(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if notices.contains(where: { trimmed.contains($0) }) { return nil }
        guard let colon = trimmed.firstIndex(where: { $0 == ":" || $0 == "：" }) else {
            return containsHan(trimmed) ? nil : trimmed
        }
        let label = trimmed[..<colon].trimmingCharacters(in: .whitespaces)
        let value = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard containsHan(label) else { return trimmed }
        guard !value.isEmpty, let english = englishLabels[label] else { return nil }
        return "\(english): \(value)"
    }

    private static func containsHan(_ text: some StringProtocol) -> Bool {
        text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) || (0x3400...0x4DBF).contains($0.value) }
    }

    /// Copyright and licensing notices: never credits worth showing.
    private static let notices = ["未经", "未經", "许可", "許可", "著作权", "著作權", "版权所有", "版權所有", "享有", "不得", "禁止", "授权", "授權"]

    /// Common labels, Simplified and Traditional, in the English credits' wording.
    static let englishLabels: [String: String] = {
        var table: [String: String] = [:]
        func add(_ english: String, _ labels: String...) { for label in labels { table[label] = english } }
        add("Lyrics by", "作词", "作詞", "词", "詞", "填词", "填詞")
        add("Composed by", "作曲", "曲", "谱曲", "譜曲")
        add("Written by", "作词作曲", "作詞作曲", "词曲", "詞曲", "词/曲", "詞/曲", "作词/作曲", "作詞/作曲")
        add("Arranged by", "编曲", "編曲", "编配", "編配")
        add("Produced by", "制作人", "製作人", "制作", "製作", "音乐制作", "音樂製作", "制作人/编曲")
        add("Executive producer", "监制", "監製", "总监制", "總監製", "音乐总监", "音樂總監")
        add("Mixed by", "混音", "混缩", "混音师", "混音師", "混音工程师", "混音工程師")
        add("Mastered by", "母带", "母帶", "母带处理", "母帶處理", "母带工程师", "母帶工程師")
        add("Mixed & mastered by", "混音/母带", "混音/母帶", "混音&母带", "混音及母带")
        add("Recorded by", "录音", "錄音", "录制", "錄製", "录音师", "錄音師", "录音工程师", "錄音工程師")
        add("Vocals recorded by", "人声录音", "人聲錄音", "人声录音师", "人聲錄音師")
        add("Vocal producer", "配唱制作人", "配唱製作人", "人声制作", "人聲製作", "配唱")
        add("Backing vocals", "和声", "和聲", "合声", "合聲", "和音", "伴唱", "和声编写", "和聲編寫")
        add("Guitar", "吉他", "吉他手")
        add("Electric guitar", "电吉他", "電吉他")
        add("Acoustic guitar", "木吉他", "原声吉他", "原聲吉他")
        add("Bass", "贝斯", "貝斯")
        add("Drums", "鼓", "架子鼓", "鼓手")
        add("Keyboards", "键盘", "鍵盤")
        add("Piano", "钢琴", "鋼琴")
        add("Strings", "弦乐", "弦樂")
        add("Programming", "编程", "編程")
        add("Presented by", "出品", "出品人", "出品方")
        add("Released by", "发行", "發行", "发行方", "發行方")
        add("Recording studio", "录音室", "錄音室", "录音棚", "錄音棚")
        add("Mixing studio", "混音室")
        return table
    }()
}
