import AppKit
import CoreText

// MARK: - The small print of Book's own player
//
// The page on the stage is a close-up; as the camera draws up from it, it is
// one of a book's pages, set in type of an ordinary size. This is such a page:
// the same prose, in the same face, as dark ink on nothing. `wlPageInk` lays
// it on every page of the closing book, and turns its lines about so that no
// two are alike.

@MainActor
enum BookPrint {
    /// A page's lines, each `pitch` high, from `head`, between its margins
    /// (book points; the inner margin is at the spine). As in `wlPageInk`.
    static let pitch = 14.0, rows = 33, head = 42.0, inner = 46.0, outer = 38.0, scale = 3
    static var size: CGSize { BookPose.page }

    private static var last: (language: BookLanguage, page: CGImage)?

    /// A right hand page of `language`, its ink in grey.
    static func page(in language: BookLanguage) -> CGImage? {
        if let last, last.language == language { return last.page }
        let w = Int(size.width) * scale, h = Int(size.height) * scale
        guard let g = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        g.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        g.setFillColor(gray: 1, alpha: 1)
        let metrics = BookMetrics.book.written(in: language), measure = size.width - inner - outer
        let font = CTFontCreateWithName(metrics.face as CFString, language.spaced ? 10.6 : 9.6, nil)
        let sentences = language.bridges, indent = 15.0
        var row = 0, next = 0
        while row < rows {
            // A paragraph of a few sentences, not all as long.
            let many = [4, 6, 3, 5, 7][next % 5]
            let text = (0..<many).map { sentences[(next * 7 + $0 * 3) % sentences.count] }.joined(separator: language.spaced ? " " : "")
            next += 1
            let set = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [
                .init(kCTFontAttributeName as String): font, .init(kCTForegroundColorFromContextAttributeName as String): true]))
            var at = 0
            let all = (text as NSString).length
            while at < all, row < rows {
                let start = at == 0 ? indent : 0, room = measure - start
                let count = CTTypesetterSuggestLineBreak(set, at, room)
                guard count > 0 else { break }
                var line = CTTypesetterCreateLine(set, CFRange(location: at, length: count))
                if at + count < all, let full = CTLineCreateJustifiedLine(line, 1, room) { line = full }
                g.textPosition = CGPoint(x: inner + start, y: size.height - head - (Double(row) + 0.76) * pitch)
                CTLineDraw(line, g)
                at += count; row += 1
            }
        }
        guard let page = g.makeImage() else { return nil }
        last = (language, page)
        return page
    }

    /// The board and the page side by side, as `wlBookClose` takes them: it
    /// is given one picture.
    static func sheet(board: CGImage, language: BookLanguage) -> CGImage? {
        guard let page = page(in: language), let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        guard let g = CGContext(data: nil, width: board.width + page.width, height: max(board.height, page.height), bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        g.setBlendMode(.copy)
        g.interpolationQuality = .none
        g.draw(board, in: CGRect(x: 0, y: g.height - board.height, width: board.width, height: board.height))
        g.draw(page, in: CGRect(x: board.width, y: g.height - page.height, width: page.width, height: page.height))
        return g.makeImage()
    }
}
