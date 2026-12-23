import Foundation

/// Which lines of a song make one sentence, and a sentence's translation
/// shared out over them again, as film subtitles do it.
///
/// Japanese puts its verb last and marks what is still to come: a line that
/// ends in は, を or たら is not finished. Translated by itself it is a scrap
/// ("The way my heart beats so painfully is"); with the lines it belongs to it
/// is a sentence. (Apple's translator reads a sentence well, and the Mac's
/// language model loses count when asked to join the lines itself.)
enum LyricSentences {
    /// The most lines taken as one sentence: more and a translator loses its thread.
    static let longest = 4

    /// Endings that always go on.
    private static let on = ["は", "を", "に", "へ", "も", "と", "や", "が", "まで", "より", "ば", "たら", "なら", "ても", "でも", "ながら", "まま", "ほど", "度", "たび",
                             "ような", "そうな", "みたいな", "だけで", "ままで", "なく", "ずに", "って", "という", "時", "とき"]
    /// Endings that may as well close a sentence: only the first line of one goes on after them.
    private static let maybe = ["て", "で", "から", "けど", "けれど", "のに", "ので", "し"]

    /// Whether lyrics in `source` are joined into sentences for `target`: a
    /// language written with spaces, which can be cut between words.
    static func joins(source: String, target: String) -> Bool {
        MachineTranslationPolicy.key(source) == "ja" && !["zh", "ja", "th", "lo", "km", "my"].contains { MachineTranslationPolicy.key(target).hasPrefix($0) }
    }

    /// The lines in sentences, in order.
    static func groups(_ lines: [String]) -> [Range<Int>] {
        var out: [Range<Int>] = [], first = 0
        let said = lines.map(spoken)
        for i in lines.indices {
            let n = i - first + 1
            let goesOn = i + 1 < lines.count && n < longest && japanese(said[i]) && japanese(said[i + 1]) && !finished(said[i], first: n == 1)
            if !goesOn { out.append(first..<i + 1); first = i + 1 }
        }
        return out
    }

    /// Whether `line` could end its sentence.
    private static func finished(_ line: String, first: Bool) -> Bool {
        if maybe.contains(where: line.hasSuffix) { return !first || line.hasSuffix("ないで") }
        if line.hasSuffix("の") {
            // 君の, a thing of yours; but どうするの, a question.
            return line.dropLast().last.map { "なるいたうんだす".contains($0) } ?? true
        }
        return !on.contains(where: line.hasSuffix)
    }

    /// A sentence of these lines, as it is sent: closed up, without what is
    /// sung behind it.
    static func sentence(_ lines: ArraySlice<String>) -> String {
        guard lines.count > 1 else { return lines.first ?? "" }
        return lines.map(spoken).joined().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "　", with: "")
    }

    /// A line without what is in brackets, or its spaces and quotes at the ends.
    private static func spoken(_ line: String) -> String {
        line.replacingOccurrences(of: #"[（(][^）)]*[）)]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " 　、。…"))
    }

    private static func japanese(_ text: String) -> Bool { !TranslationLanguages.scripts(of: text).isDisjoint(with: TranslationLanguages.scripts(ofLanguage: "ja")) }

    // MARK: Sharing out

    /// `text` over as many lines as there are `weights`, each about as long
    /// as its weight, cut where a reader would breathe.
    static func share(_ text: String, over weights: [Double]) -> [String] {
        let words = text.split(separator: " ").map(String.init), n = weights.count
        guard n > 1 else { return [text] }
        guard words.count >= n else { return [text] + [String](repeating: "", count: n - 1) }
        // How far into the text each word ends, and each line should.
        var ends: [Double] = [], length = 0.0
        for word in words { length += Double(word.count) + 1; ends.append(length) }
        let whole = max(0.001, weights.reduce(0, +))
        var sum = 0.0
        let marks: [Double] = weights.map { sum += $0; return sum / whole * length }
        let line = length / Double(n)
        // The best way to have cut line k after word i.
        var best = [[Double]](repeating: [Double](repeating: .infinity, count: words.count), count: n), from = [[Int]](repeating: [Int](repeating: 0, count: words.count), count: n)
        for k in 0..<n {
            for i in k..<(words.count - (n - 1 - k)) {
                let off = (ends[i] - marks[k]) / line
                let cost = k == n - 1 ? 0 : off * off * 2.2 + breath(after: words[i], before: words[i + 1])
                if k == 0 { best[k][i] = cost + scrap(ends[i] / line); continue }
                for j in (k - 1)..<i {
                    let all = best[k - 1][j] + cost + scrap((ends[i] - ends[j]) / line)
                    if all < best[k][i] { best[k][i] = all; from[k][i] = j }
                }
            }
        }
        var cuts = [words.count - 1]
        for k in stride(from: n - 1, to: 0, by: -1) { cuts.append(from[k][cuts.last!]) }
        var start = 0
        return cuts.reversed().map { end in
            defer { start = end + 1 }
            return words[start...end].joined(separator: " ")
        }
    }

    /// What a line much shorter than the others costs: "I," is no line.
    private static func scrap(_ share: Double) -> Double { share < 0.55 ? (0.55 - share) * 4 : 0 }

    /// What it costs to break a line between two words: nothing at a comma,
    /// little before "because" or "to", a lot between "the" and its noun.
    private static func breath(after: String, before: String) -> Double {
        if let last = after.last, ",;:.!?—–".contains(last) { return 0 }
        if holds.contains(after.lowercased()) { return 1.6 }
        return opens.contains(before.lowercased()) ? 0.18 : 0.6
    }
    private static let opens: Set<String> = ["and", "but", "or", "so", "because", "when", "whenever", "while", "if", "that", "who", "which", "where", "until", "before", "after",
                                             "though", "although", "as", "like", "than", "to", "in", "on", "at", "of", "with", "without", "for", "from", "by", "into", "between",
                                             "even", "just", "only", "every", "still"]
    private static let holds: Set<String> = ["the", "a", "an", "my", "your", "our", "his", "her", "their", "its", "this", "these", "those", "of", "to", "in", "on", "at", "with",
                                             "for", "from", "by", "into", "and", "but", "or", "so", "because", "when", "while", "if", "that", "who", "which", "until", "even", "very",
                                             "i", "we", "you", "he", "she", "they", "it", "i'm", "we're", "you're", "is", "are", "was", "were", "be", "every", "no", "not", "as", "than", "like",
                                             "don't", "can't", "couldn't", "won't", "didn't", "never", "i’m", "we’re", "you’re", "don’t", "can’t", "couldn’t", "won’t", "didn’t"]
}
