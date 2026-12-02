import CryptoKit
import Foundation

// MARK: - Karaoke: a song's tune known ahead of time
//
// Two sources, one form (`KaraokeTune`: notes, never sound), kept on this
// Mac in Application Support/Lunalyr/Melodies:
//   - learned: what Pitch heard of the song's own vocal (`KaraokeMelody`),
//     saved when its singing ends and used from the next play on, also with
//     the vocal turned down. Its notes are in the player's time.
//   - chart: an UltraStar .txt the owner adds (`KaraokeUltraStar`). Its
//     notes are in the chart's own time, for some recording of the song, so
//     they are placed by the lyrics' timing (`KaraokeChartFit`) and left out
//     when they don't fit this version.
// A chart that fits is used before a learned tune. The notes ahead are drawn
// on the strip, and Pitch is judged by them.

/// One note: seconds, and a fractional MIDI number.
struct KaraokeTuneNote: Codable, Equatable {
    var start: Double
    var end: Double
    var midi: Double
}

struct KaraokeTune: Codable, Equatable {
    enum Source: String, Codable { case learned, chart }

    var source: Source
    var title: String
    var artist: String
    /// The recording's length (s); nil for a chart, which doesn't say.
    var duration: Double?
    /// In time order.
    var notes: [KaraokeTuneNote]
    /// Where the chart's phrases begin (s), for placing it. Empty for learned.
    var phrases: [Double] = []
    /// Every syllable's start, also those with no note (rap, freestyle).
    var syllables: [Double] = []

    /// Seconds of tune.
    var seconds: Double { notes.reduce(0) { $0 + max(0, $1.end - $1.start) } }

    /// The middle note (by count), for choosing its octave.
    var median: Double? {
        guard !notes.isEmpty else { return nil }
        return notes.map(\.midi).sorted()[notes.count / 2]
    }

    /// Moved `by` seconds.
    func shifted(by seconds: Double) -> KaraokeTune {
        var moved = self
        moved.notes = notes.map { .init(start: $0.start + seconds, end: $0.end + seconds, midi: $0.midi) }
        moved.phrases = phrases.map { $0 + seconds }
        moved.syllables = syllables.map { $0 + seconds }
        return moved
    }

    // MARK: Learning

    /// The pitch is averaged over this long (s, about one vibrato period),
    /// and a note ends where that moves `step` semitones off it, or where
    /// nothing was heard for `gap` s. A note lasts at least `shortest`.
    static let smoothing = 0.18
    static let step = 0.7
    static let gap = 0.12
    static let shortest = 0.08

    /// The notes in a heard reference, confident frames only. `shift` is
    /// what the frames' time is ahead of the notes'.
    static func notes(_ frames: [KaraokeMelody.Frame], shift: Double = 0) -> [KaraokeTuneNote] {
        let heard = frames.compactMap { f in f.confident ? f.midi.map { (time: f.time, midi: $0) } : nil }
        var notes: [KaraokeTuneNote] = []
        var i = 0
        while i < heard.count {
            // One breath: no gap, no leap between neighbours.
            var end = i
            while end + 1 < heard.count, heard[end + 1].time - heard[end].time <= gap,
                  abs(heard[end + 1].midi - heard[end].midi) <= KaraokeSteadyTrail.leap { end += 1 }
            let run = heard[i...end]
            var low = i, high = i, sum = 0.0
            let smooth = run.indices.map { k -> Double in
                while high <= end, heard[high].time <= heard[k].time + smoothing / 2 { sum += heard[high].midi; high += 1 }
                while heard[low].time < heard[k].time - smoothing / 2 { sum -= heard[low].midi; low += 1 }
                return sum / Double(high - low)
            }
            var first = 0
            func close(_ last: Int) {
                let from = heard[i + first].time, to = heard[i + last].time + KaraokePitch.hopSeconds
                guard to - from >= shortest - 1e-6 else { return }
                let pitches = heard[(i + first)...(i + last)].map(\.midi).sorted()
                notes.append(.init(start: from - shift, end: to - shift, midi: pitches[pitches.count / 2]))
            }
            var mean = smooth[0], count = 1.0
            for k in smooth.indices.dropFirst() {
                if abs(smooth[k] - mean) > step {
                    close(k - 1)
                    first = k
                    mean = smooth[k]
                    count = 1
                } else {
                    count += 1
                    mean += (smooth[k] - mean) / count
                }
            }
            close(smooth.count - 1)
            i = end + 1
        }
        return notes
    }

    // MARK: Judging

    /// The guide as the reference Pitch judges by: a frame each 10 ms.
    var frames: [KaraokeMelody.Frame] {
        notes.flatMap { note -> [KaraokeMelody.Frame] in
            let count = max(1, Int(((note.end - note.start) / KaraokePitch.hopSeconds).rounded()))
            return (0..<count).map {
                .init(time: note.start + Double($0) * KaraokePitch.hopSeconds, midi: note.midi, confidence: 1, confident: true,
                      margin: -120)
            }
        }
    }

    /// What Pitch judges a play by: a chart on its own; else what was heard
    /// this time, with the learned notes where nothing confident was.
    func reference(heard: KaraokeMelody.Reference?) -> KaraokeMelody.Reference {
        guard source == .learned, let heard else { return KaraokeMelody.Reference(frames: frames) }
        let confident = KaraokeMelody.Reference(frames: heard.frames.filter(\.confident))
        let missing = frames.filter { confident.frames(in: ($0.time - 0.05)...($0.time + 0.05)).isEmpty }
        return KaraokeMelody.Reference(frames: heard.frames + missing)
    }
}

// MARK: - UltraStar charts

/// Reads UltraStar .txt charts: `#TAG:value` lines, then notes as
/// `: startBeat length pitch syllable` (pitch 0 is C4), phrase breaks as
/// `- beat`, and `E`. https://usdx.eu/format
enum KaraokeUltraStar {
    enum Failure: LocalizedError, Equatable {
        case notAChart, noTiming, changesSpeed, noNotes

        var errorDescription: String? {
            switch self {
            case .notAChart: return "isn’t an UltraStar chart"
            case .noTiming: return "has no tempo (#BPM)"
            case .changesSpeed: return "changes tempo part-way, which Lunalyr can’t read"
            case .noNotes: return "has no notes"
            }
        }
    }

    /// The largest file read: charts are tens of kilobytes.
    static let maximumBytes = 2_000_000
    /// The longest beat count taken as real.
    private static let maximumBeat = 10_000_000.0

    static func chart(_ data: Data) throws -> KaraokeTune { try chart(text(data)) }

    /// UTF-8 (with or without a mark) or UTF-16 with one, else the encoding
    /// old Windows charts are in.
    static func text(_ data: Data) throws -> String {
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let wide = String(data: data, encoding: .utf16) { return wide }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8.hasPrefix("\u{FEFF}") ? String(utf8.dropFirst()) : utf8
        }
        guard let old = String(data: data, encoding: .windowsCP1252) else { throw Failure.notAChart }
        return old
    }

    static func chart(_ text: String) throws -> KaraokeTune {
        var tags: [String: String] = [:]
        var notes: [KaraokeTuneNote] = [], phrases: [Double] = [], syllables: [Double] = []
        var beatSeconds = 0.0, gap = 0.0, offset = 0.0
        var relative = false, started = false, newPhrase = true
        func seconds(_ beat: Double) -> Double { gap + beat * beatSeconds }
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.drop { $0 == " " || $0 == "\t" }
            guard let kind = line.first else { continue }
            if kind == "#" {
                guard !started, let colon = line.firstIndex(of: ":") else { continue }
                let name = line[line.index(after: line.startIndex)..<colon].trimmingCharacters(in: .whitespaces).uppercased()
                tags[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                continue
            }
            if !started {
                guard ":*FRG-PB".contains(kind) else { continue }
                guard tags["TITLE"] != nil || tags["BPM"] != nil else { throw Failure.notAChart }
                guard let bpm = number(tags["BPM"]), bpm > 0, bpm < 100_000 else { throw Failure.noTiming }
                // The chart's BPM counts quarters of its beats.
                beatSeconds = 60 / (bpm * 4)
                gap = (number(tags["GAP"]) ?? 0) / 1000
                relative = tags["RELATIVE"]?.uppercased() == "YES"
                started = true
            }
            let parts = line.dropFirst().split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            switch kind {
            case ":", "*", "F", "R", "G":
                guard parts.count >= 3, let start = Double(parts[0]), let length = Double(parts[1]), let pitch = Double(parts[2]),
                      abs(start) < maximumBeat, length >= 0, length < maximumBeat, abs(pitch) < 100 else { continue }
                let from = seconds(start + offset), to = seconds(start + offset + length)
                if newPhrase { phrases.append(from); newPhrase = false }
                // "~" holds the syllable before it on another note.
                if !(parts.count > 3 && parts[3].trimmingCharacters(in: .whitespaces) == "~") { syllables.append(from) }
                if kind == ":" || kind == "*", to > from { notes.append(.init(start: from, end: to, midi: 60 + pitch)) }
            case "-":
                newPhrase = true
                if relative, let shift = parts.count > 1 ? Double(parts[1]) : parts.first.flatMap({ Double($0) }),
                   abs(shift) < maximumBeat { offset += shift }
            case "P":
                // A duet's other singer, from the top.
                offset = 0
                newPhrase = true
            case "B": throw Failure.changesSpeed
            default: break
            }
            if kind == "E" { break }
        }
        guard started else { throw Failure.notAChart }
        guard !notes.isEmpty else { throw Failure.noNotes }
        return KaraokeTune(source: .chart, title: tags["TITLE"] ?? "", artist: tags["ARTIST"] ?? "", duration: nil,
                            notes: notes.sorted { $0.start < $1.start }, phrases: phrases.sorted(), syllables: syllables.sorted())
    }

    /// Tags write decimals with a point or a comma.
    private static func number(_ text: String?) -> Double? {
        text.flatMap { Double($0.replacingOccurrences(of: ",", with: ".")) }.flatMap { $0.isFinite ? $0 : nil }
    }
}

// MARK: - Placing a chart on this recording

/// A chart is timed to whatever file its author had; its notes are slid to
/// where the lyrics' lines and words begin. Timing alone, no text: charts
/// spell Japanese in romaji, and lyrics may be in kana. Pure.
enum KaraokeChartFit {
    /// Looked for this far either way (s), in `coarse` steps, then `fine`.
    static let reach = 30.0
    static let coarse = 0.04
    static let fine = 0.01
    /// How near a start counts: e-folding widths (s) for words and lines.
    static let wordWidth = 0.07
    static let lineWidth = 0.15
    /// The least fit taken (0…1), and how much better than the best place
    /// over `apart` s away it must be: a wrong song fits nowhere well, and
    /// a repeating one almost as well a bar along.
    static let minimum = 0.55
    static let margin = 1.12
    static let apart = 0.3
    /// Fewer lyric lines than this say too little.
    static let minimumLines = 6

    struct Fit: Equatable {
        /// Seconds to add to the chart's times.
        var offset: Double
        var score: Double
        /// The best score over `apart` s away.
        var rival: Double
        var accepted: Bool { score >= KaraokeChartFit.minimum && score >= rival * KaraokeChartFit.margin }
    }

    /// The best place for `chart` on `song`'s lines, accepted or not.
    static func best(_ chart: KaraokeTune, on song: KaraokeScoringSong) -> Fit? {
        guard song.lines.count >= minimumLines, chart.phrases.count >= minimumLines else { return nil }
        let lines = song.lines.map(\.start)
        // Word times of line-timed lyrics are guesses: their lines only.
        let words = song.words.filter { song.lines[$0.line].wordTimed }.map(\.start)
        func score(_ offset: Double) -> Double {
            let byLine = near(lines, chart.phrases, offset: offset, width: lineWidth)
            return words.isEmpty ? byLine : 0.5 * byLine + 0.5 * near(words, chart.syllables, offset: offset, width: wordWidth)
        }
        let count = Int((reach / coarse).rounded())
        let scores = (-count...count).map { (offset: Double($0) * coarse, score: score(Double($0) * coarse)) }
        guard let peak = scores.max(by: { $0.score < $1.score }) else { return nil }
        var best = peak
        for k in -Int(coarse / fine)...Int(coarse / fine) {
            let offset = peak.offset + Double(k) * fine, value = score(offset)
            if value > best.score { best = (offset, value) }
        }
        let rival = scores.filter { abs($0.offset - best.offset) > apart }.map(\.score).max() ?? 0
        return Fit(offset: best.offset, score: best.score, rival: rival)
    }

    /// The mean nearness of each of `targets` to the nearest of `starts`
    /// moved by `offset`. Both in time order.
    private static func near(_ targets: [Double], _ starts: [Double], offset: Double, width: Double) -> Double {
        guard !targets.isEmpty, !starts.isEmpty else { return 0 }
        var k = 0, sum = 0.0
        for target in targets {
            while k + 1 < starts.count, abs(starts[k + 1] + offset - target) <= abs(starts[k] + offset - target) { k += 1 }
            let d = (starts[k] + offset - target) / width
            if abs(d) < 4 { sum += exp(-d * d) }
        }
        return sum / Double(targets.count)
    }
}

// MARK: - Kept on this Mac

/// The guides kept on this Mac, as JSON files in one folder.
@MainActor
final class KaraokeTuneStore: ObservableObject {
    /// The app's own; in the test host a folder of its own, never the owner's.
    static let shared = KaraokeTuneStore(folder: AppRuntime.isUnitTesting
        ? FileManager.default.temporaryDirectory.appendingPathComponent("KaraokeMelodies-\(UUID().uuidString)", isDirectory: true)
        : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Lunalyr/Melodies", isDirectory: true))

    /// How many songs' tunes were learned, and how many charts were added.
    @Published private(set) var learnedCount = 0
    @Published private(set) var chartCount = 0

    let folder: URL
    /// The charts, read at the first look-up (there are few, and their names
    /// are compared loosely).
    private var charts: [URL: KaraokeTune]?

    /// A learned tune is this recording's when their lengths are this near (s).
    nonisolated static let sameLength = 2.0

    init(folder: URL) {
        self.folder = folder
        count()
    }

    // MARK: Finding

    /// The tune learned from this very recording, if any.
    func learned(title: String, artist: String, duration: Double) -> KaraokeTune? {
        guard let guide = read(file(.learned, title: title, artist: artist)), let length = guide.duration,
              abs(length - duration) <= Self.sameLength else { return nil }
        return guide
    }

    /// The charts whose names match the song's, best match first.
    func charts(title: String, artist: String) -> [KaraokeTune] {
        if charts == nil {
            var read: [URL: KaraokeTune] = [:]
            for url in files(.chart) { read[url] = self.read(url) }
            charts = read
        }
        return (charts ?? [:]).values
            .map { (guide: $0, title: LyricQuery.similarity($0.title, title), artist: LyricQuery.similarity($0.artist, artist)) }
            .filter { $0.title >= 0.95 && $0.artist >= 0.85 }
            .sorted { ($0.title + $0.artist, $0.guide.seconds) > ($1.title + $1.artist, $1.guide.seconds) }
            .map(\.guide)
    }

    // MARK: Keeping

    /// Keeps `guide` if it has more of the song than what is kept for this
    /// recording. Returns whether it was kept.
    @discardableResult
    func keepLearned(_ guide: KaraokeTune) -> Bool {
        guard guide.source == .learned, let duration = guide.duration, !guide.notes.isEmpty else { return false }
        if let kept = learned(title: guide.title, artist: guide.artist, duration: duration), kept.seconds >= guide.seconds {
            return false
        }
        return write(guide)
    }

    /// Adds a chart, under another song's name if given (a chart whose title
    /// is spelled another way). It replaces one of the same name.
    func add(chart: KaraokeTune, as song: (title: String, artist: String)? = nil) -> Bool {
        var chart = chart
        if let song { chart.title = song.title; chart.artist = song.artist }
        guard chart.source == .chart else { return false }
        charts = nil
        return write(chart)
    }

    /// The most files one Add reads (a wrong folder chosen, such as Home).
    static let maximumCharts = 5_000

    /// Reads and adds the .txt files at `urls`; a folder adds those in it and
    /// in the folders inside it. Returns how many were added and why the others weren't.
    func addCharts(_ urls: [URL], as song: (title: String, artist: String)? = nil) -> (added: Int, problems: [String]) {
        var files: [URL] = []
        for url in urls {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true {
                // UltraStar libraries keep a folder per song.
                let inside = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil,
                                                            options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while files.count < Self.maximumCharts, let file = inside?.nextObject() as? URL {
                    if file.pathExtension.lowercased() == "txt" { files.append(file) }
                }
            } else {
                files.append(url)
            }
        }
        var added = 0, problems: [String] = []
        for file in files.sorted(by: { $0.path < $1.path }) {
            do {
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard size <= KaraokeUltraStar.maximumBytes else { throw KaraokeUltraStar.Failure.notAChart }
                let chart = try KaraokeUltraStar.chart(Data(contentsOf: file))
                guard song != nil || (!chart.title.isEmpty && !chart.artist.isEmpty) else {
                    problems.append("\(file.lastPathComponent) doesn’t name its song: use Add for This Song while it plays")
                    continue
                }
                if add(chart: chart, as: song) { added += 1 } else { problems.append("\(file.lastPathComponent) couldn’t be saved") }
            } catch let failure as KaraokeUltraStar.Failure {
                problems.append("\(file.lastPathComponent) \(failure.localizedDescription)")
            } catch {
                problems.append("\(file.lastPathComponent) couldn’t be read")
            }
        }
        if files.isEmpty { problems.append("No .txt charts there") }
        return (added, problems)
    }

    /// Forgets every tune and chart kept.
    func clear() {
        for url in files(.learned) + files(.chart) { try? FileManager.default.removeItem(at: url) }
        charts = nil
        count()
    }

    // MARK: Files

    private func file(_ source: KaraokeTune.Source, title: String, artist: String) -> URL {
        // Symbols-only names have nothing left once normalised.
        func plain(_ text: String) -> String {
            let normal = LyricQuery.normalize(text)
            return normal.isEmpty ? text : normal
        }
        let hash = SHA256.hash(data: Data("\(plain(artist))\n\(plain(title))".utf8)).map { String(format: "%02x", $0) }.joined()
        return folder.appendingPathComponent("\(source.rawValue)-\(hash).json")
    }

    private func files(_ source: KaraokeTune.Source) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(source.rawValue + "-") && $0.pathExtension == "json" }
    }

    private func read(_ url: URL) -> KaraokeTune? {
        guard let data = try? Data(contentsOf: url), data.count <= 8_000_000 else { return nil }
        return try? JSONDecoder().decode(KaraokeTune.self, from: data)
    }

    private func write(_ guide: KaraokeTune) -> Bool {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(guide).write(to: file(guide.source, title: guide.title, artist: guide.artist), options: .atomic)
        } catch { return false }
        count()
        return true
    }

    private func count() {
        learnedCount = files(.learned).count
        chartCount = files(.chart).count
    }
}
