// The city of Light Trails from its photograph: `CityNight.jpg`, how light
// each place is with its traffic taken off, `CityRoad.jpg`, that traffic and its
// road by themselves, in colour, and `CityWindows.png`, which window each place belongs to
// (1...255 at random, one number a window), for the shader to light by.
// swiftc -O Tools/city-night.swift -o city-night && ./city-night photo.jpg Sources/Resources/City 2880
import AppKit
let a = CommandLine.arguments, W = Int(a[3])!, source = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!.cgImage!, H = W * source.height / source.width
var grey = [UInt8](repeating: 0, count: W * H)
let c = CGContext(data: &grey, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!
c.interpolationQuality = .high; c.draw(source, in: CGRect(x: 0, y: 0, width: W, height: H))
// The name on a building is taken off it.
func at(_ x: Double, _ y: Double) -> Int { min(H - 1, Int(y * Double(H))) * W + min(W - 1, Int(x * Double(W))) }
for y in Int(0.232 * Double(H))..<Int(0.270 * Double(H)) { for x in Int(0.9185 * Double(W))..<Int(0.957 * Double(W)) { grey[y * W + x] = min(grey[y * W + x], 14) } }
// Its own traffic is taken off the roads, softly; ours goes there. Each road
// as points: across, down, half its width, in shares of the picture.
let roads: [[(Double, Double, Double)]] = [
    [(0.517, 0.262, 0.012), (0.492, 0.30, 0.040), (0.454, 0.35, 0.052), (0.420, 0.40, 0.056), (0.374, 0.50, 0.066), (0.350, 0.60, 0.076), (0.335, 0.70, 0.085), (0.332, 0.80, 0.098), (0.345, 0.90, 0.108), (0.360, 1.0, 0.115), (0.365, 1.1, 0.12)],
    [(0.240, 0.575, 0.035), (0.262, 0.52, 0.030), (0.305, 0.459, 0.026), (0.366, 0.404, 0.026), (0.451, 0.344, 0.022)],
    [(0.315, 0.52, 0.020), (0.270, 0.60, 0.028), (0.252, 0.70, 0.022), (0.262, 0.85, 0.030), (0.285, 1.0, 0.030)],
    [(0.507, 0.40, 0.012), (0.503, 0.455, 0.014), (0.480, 0.50, 0.014)], [(0.408, 0.715, 0.014), (0.462, 0.722, 0.014)], [(0.205, 0.715, 0.012), (0.243, 0.718, 0.012)]]
let tall = Double(H) / Double(W)
var colour = [UInt8](repeating: 0, count: W * H * 4), traffic = [Float](repeating: 0, count: W * H)
let cc = CGContext(data: &colour, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
cc.interpolationQuality = .high; cc.draw(source, in: CGRect(x: 0, y: 0, width: W, height: H))
for y in 0..<H { for x in 0..<W { let u = (Double(x) + 0.5) / Double(W), v = (Double(y) + 0.5) / Double(H); if u < 0.2 || u > 0.53 || v < 0.24 { continue }; var on = 0.0
    // (The glass of the tower on the left keeps what it mirrors.)
    if u < 0.2445 && !(v > 0.69 && v < 0.75) { continue }
    for road in roads { for (a, b) in zip(road, road.dropFirst()) { let ax = a.0, ay = a.1 * tall, bx = b.0, by = b.1 * tall, px = u - ax, py = v * tall - ay, dx = bx - ax, dy = by - ay, t = min(1, max(0, (px * dx + py * dy) / (dx * dx + dy * dy))), d = hypot(px - dx * t, py - dy * t), r = a.2 + (b.2 - a.2) * t; on = max(on, min(1, max(0, (r * 1.18 - d) / (r * 0.18)))) } }
    if on > 0 { let k = y * W + x, was = Double(grey[k]); traffic[k] = Float(on * on * (3 - 2 * on)); grey[k] = UInt8(max(0, min(255, was + (min(was, 13 + 7 * Double((x &* 7919 &+ y &* 104729) % 97) / 97) - was) * on * on * (3 - 2 * on)))) } } }
// (What the shader cuts it out of the picture by: `cityRoad`.)
let rx = Int(0.19 * Double(W)), ry = Int(0.22 * Double(H)), rw = Int(0.36 * Double(W)), rh = Int(0.78 * Double(H)); var road = [UInt8](repeating: 0, count: rw * rh * 4)
for y in 0..<rh { for x in 0..<rw { let k = (y + ry) * W + x + rx; for c in 0..<3 { road[(y * rw + x) * 4 + c] = UInt8(Float(colour[k * 4 + c]) * traffic[k]) } } }
let roadImage = CGContext(data: &road, width: rw, height: rh, bitsPerComponent: 8, bytesPerRow: rw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
try! NSBitmapImageRep(cgImage: roadImage).representation(using: .jpeg, properties: [.compressionFactor: 0.84])!.write(to: URL(fileURLWithPath: a[2] + "/CityRoad.jpg"))
func save(_ bytes: inout [UInt8], _ w: Int, _ h: Int, _ name: String, _ type: NSBitmapImageRep.FileType) {
    let made = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!.makeImage()!
    try! NSBitmapImageRep(cgImage: made).representation(using: type, properties: [.compressionFactor: 0.82])!.write(to: URL(fileURLWithPath: a[2] + "/" + name))
}
save(&grey, W, H, "CityNight.jpg", .jpeg)
// Windows: what is lit, joined across its frame, at half the size.
let w = W / 2, h = H / 2; var lit = [Bool](repeating: false, count: w * h)
for y in 0..<h { for x in 0..<w { let s = Int(grey[2 * y * W + 2 * x]) + Int(grey[2 * y * W + 2 * x + 1]) + Int(grey[(2 * y + 1) * W + 2 * x]) + Int(grey[(2 * y + 1) * W + 2 * x + 1]); lit[y * w + x] = s > 4 * 62 } }
let reach = max(1, w / 640); var near = lit
for y in 0..<h { for x in 0..<w where lit[y * w + x] { for v in max(0, y - reach)...min(h - 1, y + reach) { for u in max(0, x - reach)...min(w - 1, x + reach) { near[v * w + u] = true } } } }
var id = [UInt8](repeating: 0, count: w * h), seed: UInt64 = 11, count = 0, queue: [Int] = []
// (No window is wider or taller than this: what runs on is cut into floors.)
let floorHigh = max(4, h / 14), roomWide = max(4, w / 13)
for start in 0..<(w * h) where near[start] && id[start] == 0 {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407; let own = UInt8(1 + (seed >> 40) % 255), y0 = start / w, x0 = start % w; count += 1
    queue = [start]; id[start] = own; var k = 0
    while k < queue.count { let p = queue[k]; k += 1; let x = p % w, y = p / w; for (u, v) in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)] where u >= 0 && v >= 0 && u < w && v < h && abs(u - x0) < roomWide && v - y0 < floorHigh { let q = v * w + u; if near[q] && id[q] == 0 { id[q] = own; queue.append(q) } } }
}
// (The screen on the roof is one window, however large.)
for y in Int(0.10 * Double(h))..<Int(0.244 * Double(h)) { for x in Int(0.918 * Double(w))..<w where id[y * w + x] != 0 { id[y * w + x] = 200 } }
// Round each, its own number too, for its glow.
for _ in 0..<(reach * 4) { let was = id; for y in 1..<(h - 1) { for x in 1..<(w - 1) where was[y * w + x] == 0 { id[y * w + x] = max(max(was[y * w + x - 1], was[y * w + x + 1]), max(was[(y - 1) * w + x], was[(y + 1) * w + x])) } } }
save(&id, w, h, "CityWindows.png", .png); print(W, H, "windows", count)
