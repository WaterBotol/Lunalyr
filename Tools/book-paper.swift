// book-paper.swift BookPaper.jpg BookPaperLayers.jpg
//
// Book's paper for its shader (`wlBookPaper`), four pictures of it in one, so
// that a pixel reads each once: worked out afresh in every frame, its clouds
// and its softness were 45 steps for every pixel of the page.
//
//   top left      the scan as it is (`BookPaper.scan`)
//   top right     the same a little out of focus (a disc of 4 pixels)
//   bottom left   and well out of it (14 pixels)
//   bottom right  the clouds of the pulp, over a wider stretch of page
//                 (`BookPaper.cloudTile` ems)
//
// Each is mirrored from tile to tile, so no seam shows. In sRGB, as the scan is,
// so that SwiftUI hands both to a shader alike.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let source = NSImage(contentsOfFile: arguments[1])?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { print("book-paper.swift scan.jpg layers.jpg"); exit(1) }
let width = source.width, height = source.height
let scan: [Float] = {
    var bytes = [UInt8](repeating: 0, count: width * height * 4)
    let context = CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: source.colorSpace!.model == .rgb ? source.colorSpace! : CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
    return (0..<width * height).map { Float(bytes[$0 * 4]) / 255 }
}()
func mirrored(_ i: Int, _ n: Int) -> Int { let k = ((i % (2 * n)) + 2 * n) % (2 * n); return k < n ? k : 2 * n - 1 - k }
/// `scan` seen through a lens that spreads each point over a disc.
func soft(_ radius: Int) -> [Float] {
    let rows = (-radius...radius).map { dy in (dy, Int(sqrt(Double(radius * radius - dy * dy)))) }, count = Float(rows.reduce(0) { $0 + 2 * $1.1 + 1 })
    // (Running sums along each row, over the mirrored edges.)
    let pad = radius + 1; var sums = [[Float]](repeating: [], count: height)
    for y in 0..<height { var sum: Float = 0; sums[y] = (-pad...(width + pad)).map { x in sum += scan[y * width + mirrored(x, width)]; return sum } }
    var out = [Float](repeating: 0, count: width * height)
    for y in 0..<height { for x in 0..<width { var sum: Float = 0
        for (dy, half) in rows { let row = sums[mirrored(y + dy, height)]; sum += row[x + half + pad] - row[x - half - 1 + pad] }
        out[y * width + x] = sum / count } }
    return out
}
// The clouds as the shader made them (`wlBookFbm`, at two sizes).
func fract(_ x: Double) -> Double { x - x.rounded(.down) }
func hash(_ x: Double, _ y: Double) -> Double { var a = fract(x * 123.34), b = fract(y * 456.21); let d = a * (a + 45.32) + b * (b + 45.32); a += d; b += d; return fract(a * b) }
func noise(_ x: Double, _ y: Double) -> Double {
    let i = x.rounded(.down), j = y.rounded(.down), f = x - i, g = y - j, u = f * f * (3 - 2 * f), v = g * g * (3 - 2 * g)
    return (hash(i, j) * (1 - u) + hash(i + 1, j) * u) * (1 - v) + (hash(i, j + 1) * (1 - u) + hash(i + 1, j + 1) * u) * v
}
func clouds(_ x: Double, _ y: Double) -> Double { var x = x, y = y, sum = 0.0, much = 0.5; for _ in 0..<4 { sum += much * noise(x, y); x = x * 2.03 + 17.1; y = y * 2.03 + 17.1; much *= 0.5 }; return sum }
let cloudTile = 45.0, near = soft(4), far = soft(14)
var layers = [UInt8](repeating: 255, count: 16 * width * height)
func put(_ value: Float, _ column: Int, _ row: Int, _ x: Int, _ y: Int) { for part in 0..<3 { layers[((row * height + y) * 2 * width + column * width + x) * 4 + part] = UInt8(max(0, min(255, (value * 255).rounded()))) } }
for y in 0..<height { for x in 0..<width {
    let k = y * width + x, ems = cloudTile / Double(width), px = (Double(x) + 0.5) * ems, py = (Double(y) + 0.5) * ems
    put(scan[k], 0, 0, x, y); put(near[k], 1, 0, x, y); put(far[k], 0, 1, x, y)
    put(Float(0.5 + 0.6 * ((clouds(px * 0.22, py * 0.22) - 0.5) + (clouds(px * 1.1 + 9, py * 1.1 + 9) - 0.5) * 0.6)), 1, 1, x, y)
} }
let made = CGImage(width: 2 * width, height: 2 * height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 8 * width, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                   provider: CGDataProvider(data: Data(layers) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
let file = CGImageDestinationCreateWithURL(URL(fileURLWithPath: arguments[2]) as CFURL, "public.jpeg" as CFString, 1, nil)!
CGImageDestinationAddImage(file, made, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
CGImageDestinationFinalize(file)
