import Foundation
import os
#if canImport(FoundationModels)
import FoundationModels
#endif

// A song's lines translated together, on this Mac.
//
// One line at a time, a sentence that runs over several came out in scraps
// ("although the door has been there for a long time / leads to something
// different"; the owner, 23 Dec 2026: "translated general syntax is pretty
// bad"). So the lines of a sentence go together where the language shows
// which they are (`LyricSentences`), and the Mac's own language model (macOS
// 26 and later, with Apple Intelligence on) reads a verse at a time. What it
// will not or cannot do, Apple's Translation does.

/// Something that answers a prompt: the Mac's own language model, or a test's.
protocol LyricSongModel: Sendable {
    func reads(_ language: String) -> Bool
    func answer(to prompt: String, instructions: String) async throws -> String
}

struct LyricSongTranslator: LyricTranslating {
    /// Nil before macOS 26.
    let model: LyricSongModel?
    /// For what the model leaves.
    let lines: LyricTranslating
    /// How long the model waits first: a new song's page is still coming in,
    /// and it takes frames from that.
    var waits: Duration = .zero
    /// Lines at a time: a verse or two, which the model keeps count of.
    static let verse = 14
    /// Or sentences, where they are joined.
    static let sentences = 8

    private static let logger = Logger(subsystem: "local.verso.custom", category: "translation")

    /// `texts`, lines or whole sentences (`TranslationLineMap.units`), by the
    /// model a part at a time, and the rest by the translator.
    func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
        let sentences = LyricSentences.joins(source: source, target: target), size = sentences ? Self.sentences : Self.verse, began = Date()
        guard let model, model.reads(source), model.reads(target) else {
            let answers = try await lines.translate(texts, from: source, to: target)
            return sentences ? zip(answers, texts).map { Self.plain($0, as: $1) } : answers
        }
        try await Task.sleep(for: waits)
        let told = sentences ? Self.sentenceInstructions(target: target) : Self.instructions(target: target)
        var answers = [String](repeating: "", count: texts.count), left: [Int] = []
        // A part it fails is asked again in halves: one line it will not
        // touch does not cost the verse.
        var parts = Array(Self.parts(texts.count, of: size).reversed())
        while let part = parts.popLast() {
            try Task.checkCancellation()
            let asked = Array(texts[part])
            let said = try? await model.answer(to: Self.prompt(asked), instructions: told)
            if let said, let lines = Self.lines(in: said, for: asked, source: source, target: target) {
                for (index, line) in zip(part, lines) { answers[index] = line }
            } else if part.count > size / 2 {
                let middle = (part.lowerBound + part.upperBound) / 2
                parts += [middle..<part.upperBound, part.lowerBound..<middle]
            } else {
                left += part
            }
        }
        try Task.checkCancellation()
        // (Never the words themselves.)
        Self.logger.notice("\(source, privacy: .public) to \(target, privacy: .public): \(texts.count - left.count) of \(texts.count) by the language model, \(Date().timeIntervalSince(began), format: .fixed(precision: 1), privacy: .public) s")
        guard !left.isEmpty else { return answers }
        for (index, line) in zip(left, try await lines.translate(left.map { texts[$0] }, from: source, to: target)) {
            answers[index] = sentences ? Self.plain(line, as: texts[index]) : line
        }
        return answers
    }

    /// `count` lines in parts of about `size`, none of them a stray line or two.
    static func parts(_ count: Int, of size: Int = verse) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let n = Int((Double(count) / Double(size)).rounded(.up))
        return (0..<n).map { count * $0 / n..<count * ($0 + 1) / n }
    }

    static func sentenceInstructions(target: String) -> String {
        let name = Locale(identifier: "en").localizedString(forIdentifier: target) ?? target
        return """
        You are a skilled lyric translator. Translate each numbered sentence of the song into natural, correct \(name) that a songwriter would write. \
        Read the whole song to understand its story, who is speaking and what about. When the original has no subject, it is usually "I".
        Answer with the same numbers, one line for each, and nothing else.
        """
    }

    static func prompt(_ texts: [String]) -> String {
        texts.enumerated().map { "\($0.offset + 1). \($0.element.split(whereSeparator: \.isNewline).joined(separator: " "))" }.joined(separator: "\n")
    }

    static func instructions(target: String) -> String {
        let name = Locale(identifier: "en").localizedString(forIdentifier: target) ?? target
        var text = """
        You are a skilled lyric translator. Translate the song into \(name) that a songwriter would write.
        Lines are often pieces of one sentence. Find where each sentence begins and ends, then split its \(name) over the same lines. \
        A line may be a phrase that the next line finishes. When the original has no subject, it is usually "I" or, to someone, "you".
        Never add a full stop in the middle of a sentence. Answer with the same line numbers, one line each, and nothing else.
        """
        if MachineTranslationPolicy.key(target) == "en" {
            text += """


            Example
            1. 君がくれた手紙を
            2. まだ読めないまま
            3. 机の奥にしまった
            Answer
            1. The letter you gave me,
            2. still unread,
            3. I put away at the back of my desk
            """
        }
        return text
    }

    /// The lines of an answer, or nil if it is not one line for each asked:
    /// a refusal, a line dropped or run into the next, or one left as it was.
    static func lines(in answer: String, for texts: [String], source: String, target: String) -> [String]? {
        var found: [String] = []
        for row in answer.split(whereSeparator: \.isNewline) {
            let row = row.trimmingCharacters(in: .whitespaces)
            guard !row.isEmpty else { continue }
            let digits = row.prefix { $0.isASCII && $0.isNumber }
            guard let number = Int(digits), number == found.count + 1, row.dropFirst(digits.count).first == "." else { return nil }
            found.append(row.dropFirst(digits.count + 1).trimmingCharacters(in: .whitespaces))
        }
        guard found.count == texts.count else { return nil }
        let foreign = TranslationLanguages.scripts(ofLanguage: source).subtracting(TranslationLanguages.scripts(ofLanguage: target))
        for (line, text) in zip(found, texts) {
            guard !line.isEmpty, line.count <= 60 + text.count * 6,
                  foreign.isDisjoint(with: TranslationLanguages.scripts(of: line)) else { return nil }
        }
        return zip(found, texts).map { plain($0, as: $1) }
    }

    /// Without the comma or full stop it was closed with, where the lyric's
    /// line has none, as lyrics are printed.
    private static func plain(_ line: String, as text: String) -> String {
        let marks: Set<Character> = [",", ".", ";", "，", "。", "、"]
        guard let last = line.last, marks.contains(last), !line.hasSuffix("..") , text.last.map({ !marks.contains($0) }) ?? true else { return line }
        let cut = String(line.dropLast()).trimmingCharacters(in: .whitespaces)
        return cut.isEmpty ? line : cut
    }
}

#if canImport(FoundationModels) && compiler(>=6.2)
/// The language model Apple Intelligence keeps on the Mac. Nothing is sent
/// anywhere.
@available(macOS 26.0, *)
struct AppleSongModel: LyricSongModel {
    private static var model: SystemLanguageModel { SystemLanguageModel(guardrails: .permissiveContentTransformations) }

    func reads(_ language: String) -> Bool {
        let model = Self.model
        return model.isAvailable && model.supportsLocale(Locale(identifier: language))
    }

    func answer(to prompt: String, instructions: String) async throws -> String {
        // A session each: it would keep the last verse in mind, and run out of room.
        try await LanguageModelSession(model: Self.model, instructions: instructions)
            .respond(to: prompt, options: GenerationOptions(sampling: .greedy)).content
    }
}
#endif
