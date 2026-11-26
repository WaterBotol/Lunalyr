import SwiftUI
import XCTest
@testable import VersoCustom

/// Dead stops and steps in the flow and rolling layouts, from the 27 Nov
/// 2026 smoothness audit (findings 4, 5, 7, 9 and 15).
final class FlowSmoothnessTests: XCTestCase {
    typealias Word = LyricsFetcher.Word

    static func even(_ text: String, step: Double, from start: Double = 1) -> [Word] {
        text.split(separator: " ").enumerated().map { pair -> Word in
            let begin: Double = start + Double(pair.offset) * step
            return Word(text: String(pair.element), start: begin, end: begin + step * 0.88)
        }
    }

    // MARK: Finding 9: the preview finishes its ramp by the word's onset

    @MainActor
    func testThePreviewNeverStepsUpAtAQuickOnset() {
        let settings = Settings.shared
        let savedPreview = settings.nextWordPreviewByStyle, savedReveal = settings.wordRevealByStyle
        let savedLead = settings.nextWordPreviewLead
        defer {
            settings.nextWordPreviewByStyle = savedPreview; settings.wordRevealByStyle = savedReveal
            settings.nextWordPreviewLead = savedLead
        }
        settings.nextWordPreviewLead = 0.45
        settings.wordRevealByStyle[LyricComposition.scattered.rawValue] = true
        settings.nextWordPreviewByStyle[LyricComposition.scattered.rawValue] = true
        for gap in [0.05, 0.08, 0.12, 0.15, 0.3] {
            let words = Self.even("alpha wordb wordc wordd", step: gap)
            let k = 2
            func opacity(_ time: Double) -> Double {
                WordPresentation.make(word: words[k], index: k, nextIndex: words.firstIndex { $0.start > time },
                                      time: time, composition: .scattered, eligibleSince: words[k - 1].start,
                                      settings: settings).opacity
            }
            let onset: Double = words[k].start
            let before = opacity(onset - 0.0005), at = opacity(onset)
            XCTAssertEqual(at, 0.25, accuracy: 0.01, "the word's own reveal starts at a quarter")
            XCTAssertLessThan(abs(at - before), 0.01, "no step at the onset, words \(gap) s apart")
        }
        XCTAssertEqual(WordPresentation.previewRamp(start: 5, eligibleSince: 4), WallpaperMotion.previewRamp)
        XCTAssertEqual(WordPresentation.previewRamp(start: 5, eligibleSince: 4.92), 0.08, accuracy: 1e-9)
        XCTAssertEqual(WordPresentation.previewRamp(start: 5, eligibleSince: -.infinity), WallpaperMotion.previewRamp)
    }
}
