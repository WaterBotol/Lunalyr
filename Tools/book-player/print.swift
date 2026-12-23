// The small print on the pages of Book's own player: print.swift BookLayout.swift OUT.png [which]
// The app's own invented prose, white on black, a right hand page.
import AppKit
let source = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8)
// Its English sentences: the array holding the one below.
let mark = source.range(of: "The streetlights came on one by one")!.lowerBound
let from = source[..<mark].range(of: "[", options: .backwards)!.upperBound, to = source[mark...].range(of: "]")!.lowerBound
let said = source[from..<to].split(separator: "\n").flatMap { line -> [String] in
    guard let a = line.firstIndex(of: "\""), let b = line.lastIndex(of: "\""), a < b else { return [] }
    return line[line.index(after: a)..<b].components(separatedBy: "\", \"")
}
let scale = 5.0, w = 398.0, h = 538.0, pitch = 13.6, head = 40.0, inner = 46.0, outer = 36.0
let g = CGContext(data: nil, width: Int(w * scale), height: Int(h * scale), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
g.scaleBy(x: scale, y: scale); g.setFillColor(gray: 1, alpha: 1)
let font = CTFontCreateWithName("IowanOldStyle-Roman" as CFString, 10.2, nil), measure = w - inner - outer
var row = 0, next = CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3])! : 0
while row < 34 {
    let text = (0..<[4, 6, 3, 5, 7][next % 5]).map { said[(next * 7 + $0 * 3) % said.count] }.joined(separator: " "); next += 1
    let set = CTTypesetterCreateWithAttributedString(NSAttributedString(string: text, attributes: [.init(kCTFontAttributeName as String): font, .init(kCTForegroundColorFromContextAttributeName as String): true]))
    var at = 0; let all = (text as NSString).length
    while at < all, row < 34 {
        let start = at == 0 ? 14.0 : 0, count = CTTypesetterSuggestLineBreak(set, at, measure - start); if count <= 0 { break }
        var line = CTTypesetterCreateLine(set, CFRange(location: at, length: count))
        if at + count < all, let full = CTLineCreateJustifiedLine(line, 1, measure - start) { line = full }
        g.textPosition = CGPoint(x: inner + start, y: h - head - (Double(row) + 0.76) * pitch); CTLineDraw(line, g); at += count; row += 1
    }
}
let r = NSBitmapImageRep(cgImage: g.makeImage()!); try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2])); print(said.count, "sentences")
