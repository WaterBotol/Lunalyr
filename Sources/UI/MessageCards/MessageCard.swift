import AppKit
import SwiftUI

/// A Text messages bubble that carries a picture: a lyric that plainly names
/// a place, rain, a time, a call and so on arrives as a card, as a link or a
/// map does in a chat (owner, 3 Dec). Pure: what a line is about, and which
/// lines of a song get one.
struct MessageCard: Equatable {
    enum Kind: Equatable {
        case place(MessagePlace), rain, time(minutes: Int, alarm: Bool), call, day(Int), sea, drive, flight, heart, money
        case moon, snow, fire, birthday

        /// Kinds are told apart by name; two places differ.
        var name: String {
            switch self {
            case .place(let place): return "place " + place.landmark
            case .rain: return "rain"
            case .time: return "time"
            case .call: return "call"
            case .day: return "day"
            case .sea: return "sea"
            case .drive: return "drive"
            case .flight: return "flight"
            case .heart: return "heart"
            case .money: return "money"
            case .moon: return "moon"
            case .snow: return "snow"
            case .fire: return "fire"
            case .birthday: return "birthday"
            }
        }
    }

    var kind: Kind

    /// Who the call card says is calling: the song's artist, with its cover.
    struct Caller: Equatable {
        var cover: NSImage?
        var artist = "Unknown"
    }

    /// The small line under the words.
    var caption: (symbol: String, text: String) {
        switch kind {
        case .place(let place): return ("mappin.and.ellipse", place.landmark)
        case .rain: return ("cloud.rain.fill", "Rain")
        case .time(let minutes, let alarm):
            let hour = minutes / 60 == 0 ? 12 : minutes / 60
            return (alarm ? "alarm.fill" : "clock.fill", String(format: "%d:%02d", hour, minutes % 60))
        case .call: return ("phone.fill", "Incoming call")
        case .day(let day): return ("calendar", Self.days[day][0].capitalized)
        case .sea: return ("water.waves", "The sea")
        case .drive: return ("car.fill", "On the road")
        case .flight: return ("airplane", "On the way")
        case .heart: return ("heart.fill", "Heartbeat")
        case .money: return ("creditcard.fill", "Paid")
        case .moon: return ("moon.fill", "Full moon")
        case .snow: return ("snowflake", "Snow")
        case .fire: return ("flame.fill", "Fire")
        case .birthday: return ("birthday.cake.fill", "Birthday")
        }
    }

    static let settingKey = "custom.messageCards"

    /// A card in ems of its bubble's type.
    static let widthEms: CGFloat = 13.4
    /// The tallest a card usually gets (two rows of words), and the thread's foot.
    static let sharpEms: CGFloat = 10.4
    /// The least room a thread needs to show cards: a small floating panel keeps plain bubbles.
    static let stageEms: CGFloat = 11.5
    static let wordShare: CGFloat = 0.92
    static let fill = Color(red: 0.075, green: 0.078, blue: 0.09)

    // MARK: Pace

    /// The picture moves this long after it arrives, then slows evenly to
    /// a stop over `settle` more, so an old card costs nothing.
    static let moves = 6.0
    static let settle = 2.4
    /// How long the frame clock keeps going for one.
    static let span = moves + settle

    /// The picture's own clock, `elapsed` after it arrived.
    static func clock(_ elapsed: Double, still: Bool) -> Double {
        if still { return 3 }
        guard elapsed > moves else { return max(0, elapsed) }
        let slowing = min(1, (elapsed - moves) / settle)
        return moves + settle * (slowing - slowing * slowing / 2)
    }

    // MARK: Which lines

    /// Lead lines between one card and the next: fewer when the verse or
    /// chorus has changed since.
    static let apart = 6
    static let apartInSection = 16
    /// Lead lines before the same kind comes back.
    static let apartAlike = 30

    /// The song's cards by row. `lines`: its sung rows in order, with their
    /// lead words and section. A line already sung never gets one, so a
    /// chorus coming back is plain bubbles again.
    static func cards(_ lines: [(row: Int, text: String, section: Int)]) -> [Int: MessageCard] {
        var out: [Int: MessageCard] = [:]
        var seen = Set<String>()
        var last: (index: Int, section: Int)?
        var alike: [String: Int] = [:]
        for (index, line) in lines.enumerated() {
            let fresh = seen.insert(TextThread.normalised(line.text)).inserted
            guard fresh, let kind = kind(of: line.text) else { continue }
            if let last, index - last.index < (last.section == line.section ? apartInSection : apart) { continue }
            if let before = alike[kind.name], index - before < apartAlike { continue }
            out[line.row] = MessageCard(kind: kind)
            last = (index, line.section)
            alike[kind.name] = index
        }
        return out
    }

    /// The song's sung rows with words of their own outside backing
    /// vocals' brackets, as `cards` takes them.
    static func leads(_ lines: [LyricsFetcher.Line], lifts: Bool, chunks: [Int: Int]) -> [(row: Int, text: String, section: Int)] {
        lines.indices.compactMap { row in
            let line = lines[row]
            guard !line.isInstrumental, line.credit != true, !line.words.isEmpty else { return nil }
            var text = line.text
            if lifts, line.wordTimed {
                let split = BackingVocals.split(line.words, glue: LyricRuns.glue(line: line, words: line.words))
                guard split.main.contains(where: { LyricRuns.isVisible($0.text) }) else { return nil }
                if !split.backing.isEmpty { text = split.main.map(\.text).joined(separator: " ") }
            }
            return (row, text, chunks[row] ?? 0)
        }
    }

    // MARK: What a line is about

    /// The one thing `text` plainly pictures, or nil. Deliberately narrow:
    /// words songs use for anything ("love", "night", "burn", "fly") are out.
    static func kind(of text: String) -> Kind? {
        let line = Line(text)
        if line.has(birthdayWords) || line.contains(["誕生日", "生日", "생일"]) { return .birthday }
        if let place = MessagePlace.named(in: line) { return .place(place) }
        if let time = time(in: line) { return .time(minutes: time, alarm: line.has(["wake", "waking", "woke", "alarm", "alarms"])) }
        if let day = day(in: line) { return .day(day) }
        if calls(line) || line.contains(["電話", "电话", "전화"]) { return .call }
        if line.has(["airplane", "airplanes", "aeroplane", "plane", "planes", "airport", "boarding pass", "flight", "avión", "aeropuerto"])
            || line.contains(["飛行機", "飞机", "空港", "機場", "机场", "비행기", "공항"]) { return .flight }
        if line.has(["moon", "full moon", "moonlight", "moonlit", "luna", "la lune"])
            || line.contains(["満月", "月明かり", "月光", "お月様", "月が", "月は", "月の下", "月夜", "月亮", "달빛", "보름달"]) { return .moon }
        if line.has(["snow", "snowing", "snowed", "snows", "snowfall", "snowflake", "snowflakes", "nieve", "la neige"])
            || line.contains(["雪", "첫눈", "눈이 내", "함박눈"]) { return .snow }
        if line.has(["rain", "raining", "rained", "rainy", "rains", "rainfall", "lluvia", "la pluie"])
            || line.contains(["雨", "비가", "빗속", "빗소리"]) { return .rain }
        if fires(line) || line.contains(["焚き火", "炎", "火焰", "불길"]) { return .fire }
        if line.has(["sea", "seaside", "seashore", "ocean", "oceans", "ocean waves", "océano"])
            || line.contains(["海へ", "海が", "海の", "海に", "海を", "海は", "海辺", "大海", "看海", "海边", "海邊", "바다"]) { return .sea }
        if drives(line) || line.contains(["ドライブ", "高速道路", "드라이브"]) { return .drive }
        if line.has(["heartbeat", "heartbeats", "heart beat", "heart beats", "heart beating", "heart is beating", "hearts beating",
                     "heart racing", "heart is racing", "heart races", "heart skips", "heart skipped", "heart pounding", "heart is pounding"])
            || line.contains(["鼓動", "心跳", "심장 소리", "심장이 뛰"]) { return .heart }
        if line.has(["money", "cash", "dollar", "dollars", "paycheck", "paycheque", "credit card", "dinero"])
            || line.contains(["お金", "金钱", "돈이", "돈을"]) { return .money }
        return nil
    }

    /// A line folded for matching: its words, lower-case and without
    /// punctuation, with a space either side of each.
    struct Line {
        let raw: String
        let words: [String]
        private let spaced: String

        init(_ text: String) {
            raw = text
            let bare = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "'", with: "")
            // "3:30" and "a.m." stay whole.
            let dotted = bare.replacingOccurrences(of: "a.m", with: "am").replacingOccurrences(of: "p.m", with: "pm")
            let kept = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: ":"))
            words = dotted.unicodeScalars.split { !kept.contains($0) }.map { String(String.UnicodeScalarView($0)) }
                .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ":")) }.filter { !$0.isEmpty }
            spaced = " " + words.joined(separator: " ") + " "
        }

        /// Any of these words or phrases, whole.
        func has(_ phrases: [String]) -> Bool { phrases.contains { spaced.contains(" " + $0 + " ") } }
        /// Any of these anywhere: for writing without spaces.
        func contains(_ parts: [String]) -> Bool { parts.contains { raw.contains($0) } }
        /// The word after each place `phrase` stands; nil at the line's end.
        func after(_ phrase: String) -> [String?] {
            let parts = phrase.split(separator: " ").map(String.init)
            guard parts.count <= words.count else { return [] }
            let n = parts.count, last = words.count - n
            var found: [String?] = []
            for start in 0...last where Array(words[start..<(start + n)]) == parts {
                let next: Int = start + n
                found.append(next < words.count ? words[next] : nil)
            }
            return found
        }
    }

    private static let birthdayWords = ["birthday", "birthdays", "cumpleaños", "anniversaire"]

    /// "Call me", but not "call me crazy".
    private static func calls(_ line: Line) -> Bool {
        if line.has(["phone call", "pick up the phone", "on the phone", "answer the phone", "telephone", "phone rings", "phone is ringing",
                     "phones ringing", "phone keeps ringing", "by the phone", "missed call", "missed calls"]) { return true }
        let onward: Set<String> = ["when", "if", "up", "back", "tonight", "tomorrow", "later", "now", "maybe", "on", "in", "at", "late",
                                   "from", "sometime", "any", "anytime", "again", "and", "every", "after", "before"]
        return ["call me", "called me", "calling me"].contains { phrase in
            line.after(phrase).contains { $0.map(onward.contains) ?? true }
        }
    }

    private static func fires(_ line: Line) -> Bool {
        if line.has(["bonfire", "campfire", "fireplace", "by the fire", "flames", "wildfire"]) { return true }
        return !line.has(["fire me", "cease fire", "open fire", "fire away", "under fire"]) && line.has(["fire", "fires"])
    }

    /// Driving, but not "drive me crazy".
    private static func drives(_ line: Line) -> Bool {
        if line.has(["highway", "highways", "freeway", "motorway", "road trip", "on the road", "down the road"]) { return true }
        let mad: Set<String> = ["me", "you", "us", "him", "her", "them", "myself", "everybody", "everyone"]
        return ["drive", "drives", "driving", "drove"].contains { word in
            line.after(word).contains { !($0.map(mad.contains) ?? false) }
        }
    }

    static let days = [["monday", "mondays", "lunes"], ["tuesday", "tuesdays", "martes"], ["wednesday", "wednesdays", "miércoles"],
                       ["thursday", "thursdays", "jueves"], ["friday", "fridays", "viernes"], ["saturday", "saturdays", "sábado"],
                       ["sunday", "sundays", "domingo"]]
    private static let eastDays = [["月曜", "월요일"], ["火曜", "화요일"], ["水曜", "수요일"], ["木曜", "목요일"], ["金曜", "금요일"], ["土曜", "토요일"], ["日曜", "일요일"]]

    /// The first weekday a line names, Monday 0.
    private static func day(in line: Line) -> Int? {
        for word in line.words { if let day = days.firstIndex(where: { $0.contains(word) }) { return day } }
        return eastDays.firstIndex { line.contains($0) }
    }

    private static let numbers = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9,
                                  "ten": 10, "eleven": 11, "twelve": 12]

    /// A clock time a line plainly says, in minutes past twelve (0…719).
    static func time(in line: Line) -> Int? {
        if line.has(["midnight", "noon"]) || line.contains(["真夜中の12時", "자정"]) { return 0 }
        let words = line.words
        func hour(_ word: String) -> Int? {
            if let named = numbers[word] { return named }
            guard word.count <= 2, let value = Int(word), (1...12).contains(value) else { return nil }
            return value
        }
        for (index, word) in words.enumerated() {
            let next = index + 1 < words.count ? words[index + 1] : nil
            let after = index + 2 < words.count ? words[index + 2] : nil
            let before = index > 0 ? words[index - 1] : nil
            // 3:30, 3:30am
            let digits = word.replacingOccurrences(of: "am", with: "").replacingOccurrences(of: "pm", with: "")
            let parts = digits.split(separator: ":")
            if parts.count == 2, parts[1].count == 2, let h = Int(parts[0]), let m = Int(parts[1]), (0...23).contains(h), (0...59).contains(m) {
                return (h % 12) * 60 + m
            }
            // 3am
            if digits != word, let h = hour(digits) { return (h % 12) * 60 }
            guard let h = hour(word) else { continue }
            // three oclock, three am, "three thirty", three in the morning
            // ("no one am I" is not one in the morning)
            if let next, ["oclock", "am", "pm"].contains(next), !(next == "am" && after == "i") { return (h % 12) * 60 }
            if next == "in", after == "the", index + 3 < words.count, ["morning", "afternoon", "evening"].contains(words[index + 3]) { return (h % 12) * 60 }
            if before == "past", index > 1, words[index - 2] == "half" { return (h % 12) * 60 + 30 }
            if before == "past", index > 1, words[index - 2] == "quarter" { return (h % 12) * 60 + 15 }
            if before == "to", index > 1, words[index - 2] == "quarter" { return ((h + 11) % 12) * 60 + 45 }
            // "wake me up at seven": only with waking, or "at one" could be anything.
            if before == "at", line.has(["wake", "waking", "woke", "alarm"]) { return (h % 12) * 60 }
        }
        return eastTime(line.raw)
    }

    /// 3時, 三時, 3時半 (never 3時間, a length of time), 3点, 세 시 is left out.
    private static func eastTime(_ raw: String) -> Int? {
        let text = raw.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? raw
        guard let match = text.range(of: "([0-9]{1,2}|十[一二]?|[一二三四五六七八九])時(?!間|代)", options: .regularExpression) else { return nil }
        let found = text[match].dropLast()
        let named = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9, "十": 10, "十一": 11, "十二": 12]
        guard let hour = Int(found) ?? named[String(found)], (0...24).contains(hour) else { return nil }
        return (hour % 12) * 60 + (text[match.upperBound...].hasPrefix("半") ? 30 : 0)
    }
}

/// Which cards are up: a line's picture must be here a little before it is
/// sung, or it is an ordinary bubble, and stays one while it shows. Going
/// back to before the line decides again.
struct MessageCardShow {
    /// Decided this long before the line (s).
    static let ahead = 1.0
    /// Pictures are fetched for the lines this far ahead.
    static let fetch = 90.0
    private var decided: [Int: Bool] = [:]

    /// `cards` by row in, by message id out.
    @MainActor mutating func shown(_ cards: [Int: MessageCard], starts: (Int) -> Double, at time: Double,
                        pictures: MessageCardPictures) -> [Int: MessageCard] {
        var out: [Int: MessageCard] = [:]
        for (row, card) in cards.sorted(by: { $0.key < $1.key }) {
            let start = starts(row)
            guard start <= time + Self.fetch else { break }
            if time < start - Self.ahead {
                decided[row] = nil
                pictures.prepare([card])
                continue
            }
            if decided[row] == nil {
                decided[row] = pictures.ready(card)
                if decided[row] == false { pictures.prepare([card]) }
            }
            // A picture long gone from memory: plain again.
            if decided[row] == true, pictures.ready(card) { out[row &* 32] = card }
        }
        return out
    }
}

/// Somewhere songs name that has one unmistakable sight. Only the sight's
/// own coordinates go to Apple Maps for its picture, never the lyric.
struct MessagePlace: Equatable {
    let names: [String]
    let landmark: String
    let latitude: Double
    let longitude: Double
    /// Metres, degrees, degrees.
    var distance = 1_500.0
    var pitch = 62.0
    var heading = 20.0
    var symbol = "building.columns.fill"

    static func named(in line: MessageCard.Line) -> MessagePlace? {
        if line.raw.contains("L.A."), let angeles = all.first(where: { $0.names.contains("los angeles") }) { return angeles }
        return all.first { place in
            place.names.contains { name in
                name.unicodeScalars.allSatisfy { $0.value < 0x2E80 } ? line.has([name]) : line.contains([name])
            }
        }
    }

    /// The narrower name first where one holds another (Shibuya before Tokyo).
    static let all: [MessagePlace] = europe + americas + asiaAndOceania + africa

    private static let europe: [MessagePlace] = [
        .init(names: ["lisbon", "lisboa"], landmark: "Praça do Comércio, Lisbon", latitude: 38.7075, longitude: -9.1365),
        .init(names: ["paris", "パリ", "巴黎", "파리의"], landmark: "Eiffel Tower, Paris", latitude: 48.8584, longitude: 2.2945, symbol: "star.fill"),
        .init(names: ["london", "ロンドン", "伦敦"], landmark: "Big Ben, London", latitude: 51.5007, longitude: -0.1246, distance: 1_100, heading: 300, symbol: "clock.fill"),
        .init(names: ["rome"], landmark: "Colosseum, Rome", latitude: 41.8902, longitude: 12.4922, distance: 1_100),
        .init(names: ["venice"], landmark: "St Mark\u{2019}s, Venice", latitude: 45.4341, longitude: 12.3388, distance: 1_100),
        .init(names: ["milan", "milano"], landmark: "Duomo, Milan", latitude: 45.4642, longitude: 9.1916, distance: 1_000),
        .init(names: ["barcelona"], landmark: "Sagrada Família, Barcelona", latitude: 41.4036, longitude: 2.1744, distance: 1_100),
        .init(names: ["madrid"], landmark: "Plaza Mayor, Madrid", latitude: 40.4155, longitude: -3.7074, distance: 900),
        .init(names: ["berlin"], landmark: "Brandenburg Gate, Berlin", latitude: 52.5163, longitude: 13.3777, distance: 900, heading: 250),
        .init(names: ["amsterdam"], landmark: "Dam Square, Amsterdam", latitude: 52.3731, longitude: 4.8926, distance: 900),
        .init(names: ["vienna"], landmark: "Schönbrunn, Vienna", latitude: 48.1845, longitude: 16.3122, distance: 1_300, heading: 180),
        .init(names: ["prague"], landmark: "Old Town Square, Prague", latitude: 50.0875, longitude: 14.4213, distance: 900),
        .init(names: ["budapest"], landmark: "Parliament, Budapest", latitude: 47.5071, longitude: 19.0457, distance: 1_300, heading: 90),
        .init(names: ["athens"], landmark: "Acropolis, Athens", latitude: 37.9716, longitude: 23.7267, distance: 1_100),
        .init(names: ["dublin"], landmark: "Ha\u{2019}penny Bridge, Dublin", latitude: 53.3464, longitude: -6.2631, distance: 900, symbol: "star.fill"),
        .init(names: ["edinburgh"], landmark: "Edinburgh Castle", latitude: 55.9486, longitude: -3.1999, distance: 1_200),
        .init(names: ["liverpool"], landmark: "Pier Head, Liverpool", latitude: 53.4044, longitude: -2.9960, distance: 1_100, heading: 100),
        .init(names: ["brighton"], landmark: "Palace Pier, Brighton", latitude: 50.8169, longitude: -0.1367, distance: 1_100, heading: 340, symbol: "star.fill"),
        .init(names: ["stockholm"], landmark: "Royal Palace, Stockholm", latitude: 59.3268, longitude: 18.0717, distance: 1_200),
        .init(names: ["copenhagen"], landmark: "Nyhavn, Copenhagen", latitude: 55.6798, longitude: 12.5914, distance: 900, symbol: "sailboat.fill"),
    ]

    private static let americas: [MessagePlace] = [
        .init(names: ["brooklyn"], landmark: "Brooklyn Bridge", latitude: 40.7061, longitude: -73.9969, distance: 1_700, heading: 310, symbol: "star.fill"),
        .init(names: ["times square"], landmark: "Times Square, New York", latitude: 40.7580, longitude: -73.9855, distance: 1_300, heading: 200, symbol: "star.fill"),
        .init(names: ["central park"], landmark: "Central Park, New York", latitude: 40.7712, longitude: -73.9742, distance: 2_600, heading: 200, symbol: "tree.fill"),
        .init(names: ["new york", "nyc", "manhattan", "ニューヨーク", "纽约", "뉴욕"], landmark: "Empire State Building, New York",
              latitude: 40.7484, longitude: -73.9857, distance: 1_800, heading: 200, symbol: "building.2.fill"),
        .init(names: ["hollywood"], landmark: "Hollywood Sign, Los Angeles", latitude: 34.1347, longitude: -118.3217, distance: 1_300, heading: 0, symbol: "star.fill"),
        .init(names: ["santa monica"], landmark: "Santa Monica Pier", latitude: 34.0083, longitude: -118.4987, distance: 1_200, heading: 60, symbol: "star.fill"),
        .init(names: ["malibu"], landmark: "Malibu Pier", latitude: 34.0370, longitude: -118.6770, distance: 1_100, heading: 340, symbol: "water.waves"),
        .init(names: ["los angeles"], landmark: "Griffith Observatory, Los Angeles", latitude: 34.1184, longitude: -118.3004, distance: 1_100, heading: 0, symbol: "star.fill"),
        .init(names: ["san francisco"], landmark: "Golden Gate Bridge, San Francisco", latitude: 37.8256, longitude: -122.4793, distance: 1_900, heading: 340, symbol: "star.fill"),
        .init(names: ["las vegas", "vegas"], landmark: "The Strip, Las Vegas", latitude: 36.1126, longitude: -115.1728, distance: 1_500, heading: 340, symbol: "star.fill"),
        .init(names: ["chicago"], landmark: "Willis Tower, Chicago", latitude: 41.8789, longitude: -87.6359, distance: 1_900, heading: 60, symbol: "building.2.fill"),
        .init(names: ["miami"], landmark: "South Beach, Miami", latitude: 25.7826, longitude: -80.1300, distance: 1_400, heading: 340, symbol: "beach.umbrella.fill"),
        .init(names: ["seattle"], landmark: "Space Needle, Seattle", latitude: 47.6205, longitude: -122.3493, distance: 1_300, heading: 160, symbol: "star.fill"),
        .init(names: ["nashville"], landmark: "Ryman Auditorium, Nashville", latitude: 36.1612, longitude: -86.7785, distance: 1_000, symbol: "music.note"),
        .init(names: ["new orleans"], landmark: "Jackson Square, New Orleans", latitude: 29.9574, longitude: -90.0629, distance: 900, heading: 330),
        .init(names: ["hawaii", "honolulu", "waikiki", "ハワイ", "하와이"], landmark: "Diamond Head, Hawaii", latitude: 21.2620, longitude: -157.8060, distance: 5_200, pitch: 58, heading: 90, symbol: "mountain.2.fill"),
        .init(names: ["toronto"], landmark: "CN Tower, Toronto", latitude: 43.6426, longitude: -79.3871, distance: 1_800, heading: 20, symbol: "star.fill"),
        .init(names: ["vancouver"], landmark: "Canada Place, Vancouver", latitude: 49.2888, longitude: -123.1111, distance: 1_400, heading: 190, symbol: "sailboat.fill"),
        .init(names: ["rio de janeiro"], landmark: "Copacabana, Rio de Janeiro", latitude: -22.9725, longitude: -43.1830, distance: 2_200, heading: 20, symbol: "beach.umbrella.fill"),
    ]

    private static let asiaAndOceania: [MessagePlace] = [
        .init(names: ["shibuya", "渋谷"], landmark: "Shibuya Crossing, Tokyo", latitude: 35.6595, longitude: 139.7005, distance: 750, pitch: 50, heading: 140, symbol: "figure.walk"),
        .init(names: ["shinjuku", "新宿"], landmark: "Shinjuku, Tokyo", latitude: 35.6896, longitude: 139.6917, distance: 1_700, heading: 60, symbol: "building.2.fill"),
        .init(names: ["tokyo", "東京", "东京", "도쿄"], landmark: "Tokyo Tower", latitude: 35.6586, longitude: 139.7454, distance: 1_400, heading: 20, symbol: "star.fill"),
        .init(names: ["kyoto", "京都"], landmark: "Kinkaku-ji, Kyoto", latitude: 35.0395, longitude: 135.7285, distance: 800, heading: 350),
        .init(names: ["osaka", "大阪"], landmark: "Osaka Castle", latitude: 34.6874, longitude: 135.5258, distance: 1_100),
        .init(names: ["mount fuji", "mt fuji", "富士山"], landmark: "Mount Fuji", latitude: 35.3606, longitude: 138.7274, distance: 17_000, pitch: 66, heading: 190, symbol: "mountain.2.fill"),
        .init(names: ["seoul", "서울", "首爾", "首尔"], landmark: "Gyeongbokgung, Seoul", latitude: 37.5788, longitude: 126.9770, distance: 1_300, heading: 0),
        .init(names: ["sydney"], landmark: "Sydney Opera House", latitude: -33.8568, longitude: 151.2153, distance: 1_300, heading: 200, symbol: "music.note"),
        .init(names: ["melbourne"], landmark: "Flinders Street, Melbourne", latitude: -37.8183, longitude: 144.9671, distance: 1_100, heading: 330, symbol: "tram.fill"),
        .init(names: ["auckland"], landmark: "Sky Tower, Auckland", latitude: -36.8485, longitude: 174.7622, distance: 1_500, heading: 0, symbol: "star.fill"),
    ]

    private static let africa: [MessagePlace] = [
        .init(names: ["cairo", "egypt"], landmark: "Pyramids of Giza", latitude: 29.9792, longitude: 31.1342, distance: 2_300, heading: 330, symbol: "triangle.fill"),
    ]
}
