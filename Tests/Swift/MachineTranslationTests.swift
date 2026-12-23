import XCTest
@testable import VersoCustom

/// On-device lyric translation, with every piece that would reach Apple's
/// Translation framework replaced by a fake.
@MainActor
final class MachineTranslationTests: XCTestCase {
    private struct FixedDetector: LyricLanguageDetecting {
        let language: String?
        func language(of texts: [String]) -> String? { language }
    }

    private final class FakeTranslator: LyricTranslating, @unchecked Sendable {
        private let lock = NSLock()
        private var _calls: [(texts: [String], source: String, target: String)] = []
        var calls: [(texts: [String], source: String, target: String)] { lock.lock(); defer { lock.unlock() }; return _calls }
        var error: Error?
        var delay: Duration = .zero
        func translate(_ texts: [String], from source: String, to target: String) async throws -> [String] {
            lock.lock(); _calls.append((texts, source, target)); lock.unlock()
            if delay > .zero { try await Task.sleep(for: delay) }
            if let error { throw error }
            return texts.map { "[\(target)] \($0)" }
        }
    }

    private final class MemoryCache: LyricTranslationCaching, @unchecked Sendable {
        private let lock = NSLock()
        private var store: [String: [String: String]] = [:]
        var count: Int { lock.lock(); defer { lock.unlock() }; return store.count }
        func translations(for key: String) -> [String: String]? { lock.lock(); defer { lock.unlock() }; return store[key] }
        func store(_ translations: [String: String], for key: String) { lock.lock(); store[key] = translations; lock.unlock() }
    }

    private func line(_ text: String, at start: Double, translation: String? = nil, instrumental: Bool = false) -> LyricsFetcher.Line {
        LyricsFetcher.Line(start: start, end: start + 2, text: text, words: [], isInstrumental: instrumental,
                           translation: translation)
    }

    private var japanese: [LyricsFetcher.Line] {
        [line("月が綺麗ですね", at: 0), line("♪", at: 2, instrumental: true), line("走り出す夜", at: 4),
         line("月が綺麗ですね", at: 6), line("…", at: 8)]
    }

    private func translator(detected: String? = "ja", fake: FakeTranslator = FakeTranslator(),
                            cache: MemoryCache = MemoryCache(), preferred: [String] = ["en-AU"]) -> LyricMachineTranslator {
        LyricMachineTranslator(detector: FixedDetector(language: detected), translator: fake, cache: cache,
                               preferredLanguages: { preferred })
    }

    private func settle(_ subject: LyricMachineTranslator) async {
        for _ in 0..<50 {
            await subject.pending?.value
            await Task.yield()
            if case .translating = subject.state { try? await Task.sleep(for: .milliseconds(10)); continue }
            if Task.isCancelled { return }
            return
        }
    }

    // MARK: Decision

    func testPolicyTranslatesOnlyUnreadLanguagesWithoutSourceTranslations() {
        let lines = japanese
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: lines, enabled: true, available: true, detected: "ja",
                                                       target: "en", preferred: ["en-AU"]),
                       .translate(source: "ja", target: "en"))
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: lines, enabled: false, available: true, detected: "ja",
                                                       target: "en", preferred: ["en-AU"]), .skip(.off))
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: lines, enabled: true, available: false, detected: "ja",
                                                       target: "en", preferred: ["en-AU"]), .skip(.unavailable))
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: lines, enabled: true, available: true, detected: "ja",
                                                       target: "en", preferred: ["en-AU", "ja-JP"]), .skip(.readsLanguage),
                       "A listener who also reads Japanese gets no translation")
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: lines, enabled: true, available: true, detected: "en",
                                                       target: "en-GB", preferred: []), .skip(.readsLanguage))
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: lines, enabled: true, available: true, detected: nil,
                                                       target: "en", preferred: ["en"]), .skip(.unknownLanguage))
        var withSource = lines
        withSource[2].translation = "Running into the night"
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: withSource, enabled: true, available: true, detected: "ja",
                                                       target: "en", preferred: ["en"]), .translate(source: "ja", target: "en"),
                       "One stray source translation in three sung lines leaves the rest to the machine")
        withSource[0].translation = "The moon is lovely"
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: withSource, enabled: true, available: true, detected: "ja",
                                                       target: "en", preferred: ["en"]), .skip(.sourceHasTranslations))
        XCTAssertEqual(MachineTranslationPolicy.decide(lines: [line("♪", at: 0, instrumental: true)], enabled: true,
                                                       available: true, detected: "ja", target: "en", preferred: []),
                       .skip(.noLines))
    }

    func testAStraySourceTranslationKeepsItsLineAndTheMachineTranslatesTheRest() {
        var lines = japanese
        lines[2].translation = "Running into the night"
        XCTAssertFalse(MachineTranslationPolicy.hasSourceTranslations(lines))
        let shown = TranslationLineMap.lineTranslations(for: lines, translations: [
            "月が綺麗ですね": "The moon is beautiful", "走り出す夜": "A night that starts running",
        ])
        XCTAssertEqual(shown, [0: "The moon is beautiful", 3: "The moon is beautiful"],
                       "the source's own translation stays on its line")
    }

    func testLanguageKeysKeepChineseScripts() {
        XCTAssertEqual(MachineTranslationPolicy.key("en-AU"), "en")
        XCTAssertEqual(MachineTranslationPolicy.key("zh-Hans"), "zh-Hans")
        XCTAssertEqual(MachineTranslationPolicy.key("zh-Hant-TW"), "zh-Hant")
        XCTAssertEqual(MachineTranslationPolicy.key("zh-TW"), "zh-Hant")
        XCTAssertFalse(MachineTranslationPolicy.sameLanguage("zh-Hans", "zh-Hant"))
        XCTAssertTrue(MachineTranslationPolicy.sameLanguage("pt-BR", "pt-PT"))
        XCTAssertEqual(MachineTranslationPolicy.systemLanguage(["fr-CA", "en"]), "fr")
        XCTAssertEqual(MachineTranslationPolicy.systemLanguage([]), "en")
    }

    func testOptionsAreOnByDefaultAndSaved() {
        let defaults = LunalyrTestEnvironment.isolatedDefaults("MachineTranslationTests")
        let options = MachineTranslationOptions(defaults: defaults)
        XCTAssertTrue(options.enabled, "on-device, so on by default since November 2026")
        options.enabled = false
        XCTAssertFalse(MachineTranslationOptions(defaults: defaults).enabled)
        XCTAssertEqual(options.target, "")
        options.enabled = true
        options.target = "de"
        let again = MachineTranslationOptions(defaults: defaults)
        XCTAssertTrue(again.enabled)
        XCTAssertEqual(again.resolvedTarget, "de")
    }

    // MARK: Line mapping

    func testLineMappingSendsEachSungLineOnceAndMapsBack() {
        let lines = japanese
        let texts = TranslationLineMap.texts(for: lines)
        XCTAssertEqual(texts, ["月が綺麗ですね", "走り出す夜"], "Repeats, breaks and lines without letters are left out")
        let map = TranslationLineMap.lineTranslations(for: lines, translations: TranslationLineMap.pairs(
            texts, ["The moon is lovely", "  "]))
        XCTAssertEqual(map, [0: "The moon is lovely", 3: "The moon is lovely"], "A blank answer shows nothing")
        var mixed = lines
        mixed[0].translation = "Source"
        XCTAssertNil(TranslationLineMap.lineTranslations(for: mixed, translations: ["月が綺麗ですね": "Machine"])[0],
                     "A line with a translation of its own keeps it")
        XCTAssertTrue(TranslationLineMap.lineTranslations(for: [line("Tokyo", at: 0)], translations: ["Tokyo": "tokyo"]).isEmpty,
                      "An answer that only repeats the line is not shown")
    }

    func testCacheKeysDifferByLinesAndLanguages() {
        let a = TranslationLineMap.cacheKey(texts: ["a", "b"], source: "ja", target: "en")
        XCTAssertEqual(a, TranslationLineMap.cacheKey(texts: ["a", "b"], source: "ja", target: "en"))
        XCTAssertNotEqual(a, TranslationLineMap.cacheKey(texts: ["a", "b"], source: "ja", target: "fr"))
        XCTAssertNotEqual(a, TranslationLineMap.cacheKey(texts: ["ab"], source: "ja", target: "en"))
    }

    // MARK: Disk cache

    func testDiskCacheRoundTripsAndStaysBounded() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("lt-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let cache = DiskLyricTranslationCache(directory: directory, limit: 3)
        cache.store(["月": "Moon"], for: "song0")
        XCTAssertEqual(cache.translations(for: "song0"), ["月": "Moon"])
        let old = Date(timeIntervalSinceNow: -1000)
        try FileManager.default.setAttributes([.modificationDate: old],
                                              ofItemAtPath: directory.appendingPathComponent("song0.json").path)
        for index in 1...3 { cache.store(["x": "\(index)"], for: "song\(index)") }
        let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(files.count, 3)
        XCTAssertNil(cache.translations(for: "song0"), "The least recently used song goes first")
        XCTAssertEqual(cache.translations(for: "song3"), ["x": "3"])
        XCTAssertNil(cache.translations(for: "missing"))
    }

    // MARK: Coordinator

    func testTranslatesTheSongInOneBatchAndCachesIt() async {
        let fake = FakeTranslator(), cache = MemoryCache()
        let subject = translator(fake: fake, cache: cache)
        subject.update(lines: japanese, enabled: true, target: "en")
        await settle(subject)
        XCTAssertEqual(fake.calls.count, 1)
        XCTAssertEqual(fake.calls.first?.texts, ["月が綺麗ですね", "走り出す夜"])
        XCTAssertEqual(fake.calls.first?.source, "ja")
        XCTAssertEqual(subject.translations[0], "[en] 月が綺麗ですね")
        XCTAssertEqual(subject.translations[2], "[en] 走り出す夜")
        XCTAssertNil(subject.translations[1])
        XCTAssertEqual(subject.state, .translated(source: "ja", target: "en", lines: 3))

        // The same song later comes from the cache, without a request.
        for _ in 0..<50 where cache.count == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        let again = translator(fake: fake, cache: cache)
        again.update(lines: japanese, enabled: true, target: "en")
        await settle(again)
        XCTAssertEqual(fake.calls.count, 1)
        XCTAssertEqual(again.translations[0], "[en] 月が綺麗ですね")
    }

    /// The owner's "jap songs with english lines have english and then translated english".
    func testLinesAlreadyInAnotherLanguageAreLeftAsTheyAre() async {
        let fake = FakeTranslator(), subject = translator(fake: fake)
        subject.update(lines: japanese + [line("I'll wait for the morning", at: 10), line("夜の midnight train", at: 12)], enabled: true, target: "en")
        await settle(subject)
        XCTAssertEqual(fake.calls.first?.texts, ["月が綺麗ですね", "走り出す夜", "夜の midnight train"])
        XCTAssertNil(subject.translations[5])
        XCTAssertNotNil(subject.translations[6], "a line partly in Japanese is still translated")

        let left = { TranslationLineMap.leaves($0, source: $1, target: "en") }
        XCTAssertTrue(left("Baby, don't go", "ko"))
        XCTAssertFalse(left("가지 마 baby", "ko"))
        // Between languages in the same letters, only a line plainly in the listener's own.
        XCTAssertTrue(left("I will wait for you until the morning comes", "es"))
        XCTAssertFalse(left("recuerdo el olor de la lluvia en tu ventana", "es"))
        XCTAssertFalse(TranslationLineMap.leaves("I will wait for you", source: "es", target: "ja"))
    }

    func testOffSettingAndSourceTranslationsNeverAskTheTranslator() async {
        let fake = FakeTranslator()
        let subject = translator(fake: fake)
        subject.update(lines: japanese, enabled: false, target: "en")
        await settle(subject)
        XCTAssertEqual(subject.state, .skipped(.off))
        var sourced = japanese
        sourced[0].translation = "The moon is lovely"
        sourced[2].translation = "Running into the night"
        subject.update(lines: sourced, enabled: true, target: "en")
        await settle(subject)
        XCTAssertEqual(subject.state, .skipped(.sourceHasTranslations))
        XCTAssertTrue(subject.translations.isEmpty)
        let unavailable = LyricMachineTranslator(detector: FixedDetector(language: "ja"), translator: nil,
                                                 cache: MemoryCache(), preferredLanguages: { ["en"] })
        unavailable.update(lines: japanese, enabled: true, target: "en")
        XCTAssertEqual(unavailable.state, .skipped(.unavailable))
        XCTAssertTrue(fake.calls.isEmpty)
    }

    func testASongChangeCancelsTheTranslationInFlight() async {
        let fake = FakeTranslator()
        fake.delay = .milliseconds(300)
        let subject = translator(fake: fake)
        subject.update(lines: japanese, enabled: true, target: "en")
        for _ in 0..<100 where fake.calls.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        let next = [line("次の歌", at: 0)]
        fake.delay = .zero
        subject.update(lines: next, enabled: true, target: "en")
        await settle(subject)
        try? await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(subject.translations, [0: "[en] 次の歌"], "The earlier song's answer never shows")
        subject.update(lines: [], enabled: true, target: "en")
        XCTAssertTrue(subject.translations.isEmpty)
        XCTAssertEqual(subject.state, .idle)
    }

    func testMissingLanguagesWaitForTheListener() async {
        let fake = FakeTranslator()
        fake.error = LyricTranslationError.needsDownload
        let subject = translator(fake: fake)
        subject.update(lines: japanese, enabled: true, target: "en")
        await settle(subject)
        XCTAssertEqual(subject.state, .needsDownload(source: "ja", target: "en"))
        // The same lines again change nothing until a retry is asked for.
        subject.update(lines: japanese, enabled: true, target: "en")
        await settle(subject)
        XCTAssertEqual(fake.calls.count, 1)
        fake.error = nil
        subject.update(lines: japanese, enabled: true, target: "en", force: true)
        await settle(subject)
        XCTAssertEqual(fake.calls.count, 2)
        XCTAssertFalse(subject.translations.isEmpty)
    }

    // MARK: Whole verses

    private struct FakeModel: LyricSongModel {
        var languages: Set<String> = ["ja", "ko", "en"]
        var says: @Sendable (String) throws -> String
        func reads(_ language: String) -> Bool { languages.contains(language) }
        func answer(to prompt: String, instructions: String) async throws -> String { try says(prompt) }
    }

    /// Lines are translated together ("translated general syntax is pretty
    /// bad", the owner, 23 Dec 2026), and one by one only where that fails.
    func testAVerseIsTranslatedTogetherAndWhatFailsLineByLine() async throws {
        let fake = FakeTranslator()
        let whole = LyricSongTranslator(model: FakeModel { _ in "1. The letter you gave me,\n2. still unread" }, lines: fake)
        let answers = try await whole.translate(["네가 준 편지를", "아직 읽지 못한 채"], from: "ko", to: "en")
        XCTAssertEqual(answers, ["The letter you gave me", "still unread"], "without the comma the lyric has not")
        XCTAssertTrue(fake.calls.isEmpty)
        // Twenty lines are two verses; the model refuses the second.
        let song = (1...20).map { "노래 \($0)째 줄" }
        let half = LyricSongTranslator(model: FakeModel { prompt in
            if prompt.contains("노래 11째 줄") { throw LyricTranslationError.unsupported }
            return (1...prompt.split(separator: "\n").count).map { "\($0). line \($0)" }.joined(separator: "\n")
        }, lines: fake)
        let both = try await half.translate(song, from: "ko", to: "en")
        XCTAssertEqual(both.count, 20)
        XCTAssertEqual(both[9], "line 10")
        XCTAssertEqual(fake.calls.count, 1, "the rest in one batch")
        XCTAssertEqual(fake.calls.last?.texts.count, 5, "and only the half it would not do")
        XCTAssertFalse(both[10].isEmpty)
        // A language it has not: line by line.
        _ = try await LyricSongTranslator(model: FakeModel { _ in "" }, lines: fake).translate(["Привет"], from: "ru", to: "en")
        XCTAssertEqual(fake.calls.count, 2)
    }

    /// The lines of one Japanese sentence go together, and its translation
    /// is shared out over them.
    func testJapaneseLinesAreTranslatedAsSentences() {
        let song = ["君がくれた手紙を", "まだ読めないまま", "机の奥にしまった", "雨が止んだ", "窓は開けないから", "ここにいて", "どうするの", "Oh oh", "君の (君の)", "声が聞こえる"]
        XCTAssertEqual(LyricSentences.groups(song), [0..<3, 3..<4, 4..<6, 6..<7, 7..<8, 8..<10])
        XCTAssertEqual(LyricSentences.sentence(song[8..<10]), "君の声が聞こえる")
        let long = [String](repeating: "君と", count: 9)
        XCTAssertEqual(LyricSentences.groups(long).map(\.count), [4, 4, 1], "never more than four")
        XCTAssertFalse(LyricSentences.joins(source: "ja", target: "zh-Hans"))
        XCTAssertFalse(LyricSentences.joins(source: "es", target: "en"))
    }

    /// Sentences are joined in the order the song is sung, not across a break
    /// or a line left out, and a line sung again in another sentence shows
    /// that sentence's words.
    func testSentencesFollowTheSongAndNotItsListOfLines() async {
        let song = [line("君がくれた手紙を", at: 0), line("机の奥にしまった", at: 3), line("♪", at: 6, instrumental: true),
                    line("君がくれた手紙を", at: 9), line("今日も読んでいる", at: 12), line("雨の音は", at: 15), line("Hold on", at: 18), line("消えていく", at: 21),
                    line("窓の外に", at: 24), line("♪", at: 27, instrumental: true), line("夜が明けた", at: 30), line("君がくれた手紙を", at: 33), line("机の奥にしまった", at: 36)]
        let units = TranslationLineMap.units(for: song, joined: true) { $0 == "Hold on" }
        XCTAssertEqual(units.map(\.lines), [0..<2, 3..<5, 5..<6, 7..<8, 8..<9, 10..<11, 11..<13])
        XCTAssertEqual(TranslationLineMap.texts(of: units).count, 6, "a sentence sung twice is sent once")
        let fake = FakeTranslator(), cache = MemoryCache(), subject = translator(fake: fake, cache: cache)
        subject.update(lines: song, enabled: true, target: "en")
        await settle(subject)
        XCTAssertEqual(fake.calls.first?.texts, ["君がくれた手紙を机の奥にしまった", "君がくれた手紙を今日も読んでいる", "雨の音は", "消えていく", "窓の外に", "夜が明けた"])
        let shown = TranslationLineMap.lineTranslations(for: song, units: units, translations: [
            "君がくれた手紙を机の奥にしまった": "I put your letter away, at the back of my desk", "君がくれた手紙を今日も読んでいる": "Your letter to me, I am reading it again today"])
        XCTAssertEqual(shown[0], "I put your letter away,"); XCTAssertEqual(shown[3], "Your letter to me,"); XCTAssertEqual(shown[11], shown[0])
        XCTAssertNil(shown[2]); XCTAssertNil(shown[6])
    }

    func testASentenceIsCutWhereAReaderWouldBreathe() {
        XCTAssertEqual(LyricSentences.share("I put the letter you gave me away, still unread, at the back of my desk", over: [8, 8, 8]),
                       ["I put the letter you gave me away,", "still unread,", "at the back of my desk"])
        XCTAssertEqual(LyricSentences.share("I realize", over: [3, 3, 3]), ["I realize", "", ""])
        XCTAssertEqual(LyricSentences.share("one", over: [1]), ["one"])
        for text in ["Every time I touch the world next to me, I realize it", "What I've been searching for has always been close to me"] {
            for n in 2...4 {
                let parts = LyricSentences.share(text, over: [Double](repeating: 1, count: n))
                XCTAssertEqual(parts.count, n)
                XCTAssertEqual(parts.joined(separator: " "), text, "not a word lost")
                for part in parts.dropLast() { XCTAssertFalse(part.hasSuffix(" the") || part.hasSuffix(" to"), part) }
            }
        }
    }

    func testAnAnswerThatIsNotOneLineForEachIsNotUsed() {
        func lines(_ answer: String) -> [String]? {
            LyricSongTranslator.lines(in: answer, for: ["窓を開けて", "雨を待つ"], source: "ja", target: "en")
        }
        XCTAssertEqual(lines("1. I open the window\n\n2. and wait for rain.  "), ["I open the window", "and wait for rain"])
        for bad in ["", "I can't help with that.", "1. I open the window and wait for rain", "1. I open the window\n3. rain",
                    "1. I open the window\n2. ", "1. I open the 窓\n2. and wait", "1. a\n2. b\n3. c", "1. a\n2. " + String(repeating: "rain ", count: 60)] {
            XCTAssertNil(lines(bad), bad)
        }
        XCTAssertEqual(LyricSongTranslator.parts(15), [0..<7, 7..<15])
        XCTAssertEqual(LyricSongTranslator.parts(14), [0..<14])
        XCTAssertEqual(LyricSongTranslator.parts(0), [])
    }

    func testTheTestHostNeverGetsTheRealTranslator() {
        XCTAssertNil(LyricMachineTranslator.systemTranslator())
    }

    func testStatusLabelsMachineTranslations() {
        let english = Locale(identifier: "en")
        XCTAssertTrue(MachineTranslationCopy.status(.translated(source: "ja", target: "en", lines: 3), enabled: true,
                                                    showing: true, locale: english).contains("translated on this Mac from Japanese"))
        XCTAssertTrue(MachineTranslationCopy.status(.idle, enabled: true, showing: false, locale: english)
            .contains("Show translations”"))
        XCTAssertTrue(MachineTranslationCopy.about.contains("never sent anywhere"))
    }
}
