import CoreText
import XCTest
@testable import VersoCustom

/// Test Build 192: "ya cant even tell what the characters are". The light
/// Japanese face is thickened to meet the heavy Latin one; dense kanji now
/// take less of it, so their strokes stay apart.
final class KaraokeDenseGlyphTests: XCTestCase {
    private func density(_ character: Character) throws -> CGFloat {
        let base = CTFontCreateWithName("HiraMaruProN-W4" as CFString, 100, nil)
        var units = Array(String(character).utf16)
        var glyphs = [CGGlyph](repeating: 0, count: units.count)
        XCTAssertTrue(CTFontGetGlyphsForCharacters(base, &units, &glyphs, units.count))
        let path = try XCTUnwrap(CTFontCreatePathForGlyph(base, glyphs[0], nil))
        return KaraokeType.density(path, size: 100)
    }

    func testKanaKeepTheirWeightAndDenseKanjiTakeLess() throws {
        for kana in "しのでやらな" {
            XCTAssertEqual(KaraokeType.emboldenShare(density: try density(kana)), 1, accuracy: 0.05, "\(kana)")
        }
        for dense in "舞愛鬱龍" {
            XCTAssertLessThan(KaraokeType.emboldenShare(density: try density(dense)), 0.45, "\(dense)")
        }
        XCTAssertEqual(KaraokeType.emboldenShare(density: 30), 0.25, accuracy: 1e-9, "never less than a quarter")
        XCTAssertEqual(KaraokeType.emboldenShare(density: 0), 1)
    }

    func testTheSpacingIsUnchanged() {
        // Only the outline thickens; advances (and so the wipe) stay the face's.
        let font = KaraokeType.font(.lyric, size: 80, script: .japanese)
        let cache = KaraokeTextCache()
        let line = cache.text("舞台で愛を", words: [], start: 0, end: 1, size: 80, font: { _ in font })
        let plain = CTLineCreateWithAttributedString(NSAttributedString(string: "舞台で愛を", attributes: [
            .init(kCTFontAttributeName as String): font, .init(kCTKernAttributeName as String): 80 * KaraokeType.tracking]))
        XCTAssertEqual(line.width, CGFloat(CTLineGetTypographicBounds(plain, nil, nil, nil)), accuracy: 1)
    }
}
