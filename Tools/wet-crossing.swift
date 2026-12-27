// Makes the pictures the Wet Crossing wallpaper is lit from, out of one photograph.
//
//   swiftc -O Tools/wet-crossing.swift -o /tmp/wet-crossing && /tmp/wet-crossing photo.jpg out-folder
//
// The photograph: "Night City" by Mary, stocksnap.io/photo/night-city-MIONYWYWGU (CC0).
//
//   Crossing.jpg        the crossing, 2560 by 1440, without its signs' words, its people and the two cars that drive in the shader
//   CrossingLamps.png   whose light a place is in. red: the red signal (high half) and the green one (low half) it is lit by;
//                       green: the lamp its white light is from (low five bits), and 32 where something stands in front of the
//                       cars; blue: how far it is that lamp's (the rest is the haze over the town)
//   CrossingCar.png     one of the photograph's own cars from behind, cut out: its light (red, green, blue over black) beside its shape
//
// Places are written as they are on the photograph 1500 wide ("small"), or on the whole one, 4592 by 3448 ("full").
import AppKit

let arguments = CommandLine.arguments
guard arguments.count >= 3, let photo = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: arguments[1])))?.cgImage else { print("wet-crossing photo.jpg out-folder"); exit(1) }
let folder = URL(fileURLWithPath: arguments[2]), space = CGColorSpace(name: CGColorSpace.sRGB)!
let W = 2560, H = 1440, top = 560.0, scale = 2560.0 / 4592.0
typealias RGB = SIMD3<Float>

func save(_ data: [UInt8], _ w: Int, _ h: Int, _ name: String, quality: Double? = nil) {
    var data = data
    let context = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! rep.representation(using: quality == nil ? .png : .jpeg, properties: quality.map { [.compressionFactor: $0] } ?? [:])!.write(to: folder.appendingPathComponent(name))
}
var raw = [UInt8](repeating: 0, count: W * H * 4)
do { let c = CGContext(data: &raw, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.interpolationQuality = .high; let tall = Double(photo.height) * scale
    c.draw(photo, in: CGRect(x: 0, y: Double(H) - tall + top * scale, width: Double(W), height: tall)) }
var p = (0..<W * H).map { RGB(Float(raw[$0 * 4]), Float(raw[$0 * 4 + 1]), Float(raw[$0 * 4 + 2])) }
func sx(_ x: Double) -> Int { Int((x * scale).rounded()) }
func sy(_ y: Double) -> Int { Int(((y - top) * scale).rounded()) }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
var chance: UInt64 = 5
func grain() -> Float { chance = chance &* 6364136223846793005 &+ 1442695040888963407; return Float(chance >> 40) / Float(1 << 24) - 0.5 }
struct Box { var x0, y0, x1, y1: Int
    init(_ a: Double, _ b: Double, _ c: Double, _ d: Double) { x0 = max(1, sx(a)); y0 = max(1, sy(b)); x1 = min(W - 2, sx(c)); y1 = min(H - 2, sy(d)) }
    func inside(_ x: Int, _ y: Int, _ soft: Float) -> Float { smooth(0, soft, Float(min(min(x - x0, x1 - x), min(y - y0, y1 - y)) + 1)) } }
/// What is beside it, over it.
func clone(_ b: Box, dx: Double, dy: Double, soft: Float = 6) { let was = p, ox = sx(dx), oy = Int((dy * scale).rounded())
    for y in b.y0...b.y1 { for x in b.x0...b.x1 { let k = b.inside(x, y, soft), q = min(H - 1, max(0, y + oy)) * W + min(W - 1, max(0, x + ox)); p[y * W + x] = was[y * W + x] * (1 - k) + was[q] * k } } }
/// What is about it, run together over it. `sides`: which of its edges say so (left, top, right, bottom).
func heal(_ b: Box, _ sides: [Bool] = [true, true, true, true], noise: Float = 5) { let was = p
    func edge(_ x: Int, _ y: Int, _ dx: Int, _ dy: Int) -> RGB { var s = RGB(repeating: 0); for k in -2...2 { let i = min(W - 1, max(0, x + (dx == 0 ? k : 0))), j = min(H - 1, max(0, y + (dy == 0 ? k : 0))); s += was[j * W + i] }; return s / 5 }
    for y in b.y0...b.y1 { for x in b.x0...b.x1 { var s = RGB(repeating: 0), all: Float = 0
        for (k, (i, j, d)) in [(b.x0 - 1, y, x - b.x0 + 1), (x, b.y0 - 1, y - b.y0 + 1), (b.x1 + 1, y, b.x1 + 1 - x), (x, b.y1 + 1, b.y1 + 1 - y)].enumerated() where sides[k] { let w = 1 / Float(d * d); s += edge(i, j, k % 2 == 0 ? 1 : 0, k % 2) * w; all += w }
        p[y * W + x] = s / all + RGB(repeating: grain() * noise) } } }
func blur(_ b: Box, _ r: Int, soft: Float = 5) { for _ in 0..<2 { let was = p
    for y in b.y0...b.y1 { for x in b.x0...b.x1 { var s = RGB(repeating: 0), n: Float = 0; for j in stride(from: -r, through: r, by: max(1, r / 4)) { for i in stride(from: -r, through: r, by: max(1, r / 4)) { let a = min(b.x1, max(b.x0, x + i)), c = min(b.y1, max(b.y0, y + j)); s += was[c * W + a]; n += 1 } }
        let k = b.inside(x, y, soft); p[y * W + x] = was[y * W + x] * (1 - k) + s / n * k } } } }
/// Nothing in it is lighter than this.
func dim(_ b: Box, _ most: RGB, soft: Float = 16) { for y in b.y0...b.y1 { for x in b.x0...b.x1 { let v = p[y * W + x], k = b.inside(x, y, soft), m = most + RGB(repeating: grain() * 3); let low = RGB(min(v.x, m.x), min(v.y, m.y), min(v.z, m.z)); p[y * W + x] = v * (1 - k) + low * k } } }

if ProcessInfo.processInfo.environment["PLAIN"] != nil { save(raw, W, H, "plain.jpg", quality: 0.95) }

// The car that is furthest off, whole, before it is taken away: its light, and beside it its shape.
let car = Box(3170, 1922, 3286, 2016); do { let w = 128, h = 104; var out = [UInt8](repeating: 0, count: w * 2 * h * 4)
    // Its outline on the photograph, as shares of the box: roof, sides, tyres.
    let outline: [(Double, Double)] = [(0.27, 0.13), (0.66, 0.13), (0.78, 0.33), (0.90, 0.42), (0.91, 0.80), (0.80, 0.86), (0.25, 0.86), (0.13, 0.80), (0.12, 0.42), (0.20, 0.33)]
    func shape(_ x: Double, _ y: Double) -> Double { var near = 9.0, ins = false; for i in outline.indices { let a = outline[i], b = outline[(i + 1) % outline.count], dx = b.0 - a.0, dy = b.1 - a.1, t = min(1, max(0, ((x - a.0) * dx + (y - a.1) * dy) / (dx * dx + dy * dy))); near = min(near, hypot(x - a.0 - dx * t, y - a.1 - dy * t)); if (a.1 > y) != (b.1 > y), x < a.0 + (y - a.1) / dy * dx { ins.toggle() } }; return ins ? near : -near }
    let source = NSBitmapImageRep(cgImage: photo)
    for y in 0..<h { for x in 0..<w { let u = (Double(x) + 0.5) / Double(w), v = (Double(y) + 0.5) / Double(h), c = source.colorAt(x: Int(3170 + u * 116), y: Int(1922 + v * 94))!.usingColorSpace(.sRGB)!, a = min(1, max(0, 0.5 + shape(u, v) / 0.07)), edge = min(1, max(0, min(min(u, 1 - u), min(v, 1 - v)) / 0.12))
        for (k, value) in [c.redComponent, c.greenComponent, c.blueComponent].enumerated() { out[(y * w * 2 + x) * 4 + k] = UInt8(255 * Double(value) * edge); out[(y * w * 2 + w + x) * 4 + k] = UInt8(255 * a) }; out[(y * w * 2 + x) * 4 + 3] = 255; out[(y * w * 2 + w + x) * 4 + 3] = 255 } }
    save(out, w * 2, h, "CrossingCar.png") }

// The sign over the road, and the words on the small one.
clone(Box(2538, 1184, 2724, 1356), dx: -200, dy: 0)
heal(Box(3214, 1704, 3264, 1732), noise: 3); heal(Box(3222, 1684, 3258, 1702), noise: 3)
// What the lit panel beyond the road says.
blur(Box(2596, 1936, 2656, 2030), 10)
// The two in the tram stop, from behind, and the one beside them.
heal(Box(1994, 1990, 2102, 2098), [true, false, true, false], noise: 5); blur(Box(1902, 1940, 1936, 2060), 8)
// Those at the right edge go: the wall and the ground behind them are there again, and the stones they stood before.
heal(Box(3676, 1866, 4078, 2212), [false, true, true, true], noise: 4); dim(Box(3640, 1830, 4100, 2230), RGB(24, 28, 29), soft: 34)
clone(Box(3858, 2200, 3972, 2322), dx: -112, dy: 13, soft: 10); clone(Box(3966, 2186, 4064, 2332), dx: -218, dy: 26, soft: 10)
// Rain stood still in the air under the lamps: ours falls there.
blur(Box(1876, 1026, 2140, 1340), 16, soft: 14); blur(Box(620, 1078, 730, 1200), 12); blur(Box(940, 1148, 1020, 1230), 10); blur(Box(1490, 1342, 1580, 1440), 10)
// The cars on the road away from us: ours drive there.
let far = Box(3176, 1926, 3280, 2026); heal(far, noise: 4)
heal(Box(3082, 2030, 3120, 2114), [true, true, false, true], noise: 6); heal(Box(3158, 2010, 3202, 2114), [false, true, true, true], noise: 6)

var out = raw
for i in 0..<W * H { for c in 0..<3 { let v = p[i][c]; out[i * 4 + c] = UInt8(min(255, max(0, v))) } }
save(out, W, H, "Crossing.jpg", quality: Double(arguments.count > 3 ? arguments[3] : "0.82")!)

// ---- whose light it is
let w = 1280, h = 720
struct Lamp { var id: Int, x, y, r: Double; init(_ id: Int, _ x: Double, _ y: Double, _ r: Double) { self.id = id; self.x = x; self.y = y; self.r = r } }
let lamps: [Lamp] = [
    // Signals (their white middles): 1...8.
    Lamp(1, 236, 593, 14), Lamp(2, 407, 570, 13), Lamp(3, 425, 605, 17), Lamp(4, 655, 277, 24), Lamp(5, 846, 620, 9), Lamp(6, 897, 617, 8), Lamp(7, 906, 631, 10), Lamp(8, 1180, 538, 24),
    // Street lamps, near to far: 13...25.
    Lamp(13, 218, 348, 11), Lamp(14, 319, 371, 10), Lamp(15, 227, 507, 9), Lamp(16, 500, 435, 9), Lamp(17, 567, 457, 8), Lamp(18, 626, 328, 14), Lamp(19, 613, 475, 8), Lamp(20, 657, 493, 8), Lamp(19, 694, 509, 7), Lamp(16, 617, 533, 7),
    Lamp(17, 728, 520, 6), Lamp(20, 757, 521, 5), Lamp(14, 785, 531, 5), Lamp(23, 799, 533, 6), Lamp(21, 817, 533, 5), Lamp(22, 831, 513, 7), Lamp(25, 855, 525, 6), Lamp(21, 869, 384, 8), Lamp(22, 932, 460, 9), Lamp(23, 969, 481, 7), Lamp(24, 981, 496, 8), Lamp(25, 990, 506, 7),
    Lamp(20, 855, 555, 6), Lamp(22, 868, 554, 6), Lamp(18, 881, 552, 5), Lamp(24, 1010, 547, 6), Lamp(23, 1023, 515, 6), Lamp(25, 1123, 502, 6), Lamp(21, 1139, 545, 6), Lamp(24, 419, 404, 6), Lamp(22, 839, 594, 8), Lamp(25, 989, 590, 6),
    Lamp(24, 212, 596, 11), Lamp(20, 185, 628, 7), Lamp(17, 147, 625, 7), Lamp(24, 323, 688, 6),
    // The tram stops, 26, and the far one's lit panel.
    Lamp(26, 657, 634, 26), Lamp(26, 662, 665, 26), Lamp(26, 1102, 650, 42), Lamp(26, 1108, 628, 34), Lamp(26, 858, 645, 14),
    // Headlamps: the one that waits, 27, and those behind the signal and the lit fence there, 28; the shop on the left, 29.
    Lamp(27, 762, 684, 46), Lamp(28, 440, 721, 22), Lamp(28, 530, 714, 18), Lamp(28, 395, 720, 14), Lamp(28, 368, 712, 12), Lamp(29, 180, 720, 40), Lamp(29, 145, 716, 26), Lamp(29, 250, 722, 12)]
/// Poles and what else stands before the cars, on the whole photograph: across at the top and at the bottom of each.
let posts: [(Double, Double, Double, Double, Double, Double)] = [(1500, 255, 330, 2460, 280, 370), (1700, 690, 735, 1990, 690, 735), (1980, 698, 728, 2410, 716, 743), (1700, 865, 906, 2290, 890, 940), (1700, 1165, 1190, 2260, 1173, 1212),
    (1940, 1238, 1340, 2060, 1238, 1340), (2050, 1244, 1332, 2330, 1249, 1339), (1400, 1413, 1457, 2245, 1442, 1479), (1850, 1688, 1709, 2300, 1694, 1720), (1400, 1763, 1817, 2270, 1799, 1862), (1880, 1838, 2200, 2270, 1842, 2190),
    // On the right: the pole, the far stop.
    (1500, 3100, 3130, 2260, 3118, 3166), (1840, 3214, 3480, 1880, 3208, 3480), (1870, 3282, 3480, 2230, 3286, 3480)]
var map = [UInt8](repeating: 255, count: w * h * 4)
let lean = 0.068
for y in 0..<h { for x in 0..<w {
    let X = (Double(x) + 0.5) * 1500 / Double(w), Y = (Double(y) + 0.5) * 843.75 / Double(h) + top / 3.0613, i = y * w + x
    // The road: a reflection lies under its lamp, and leans as the camera did.
    let ground = Y > 744, R = X - lean * (Y - 640); var red = 0, green = 0, white = 31, share = 0.0, best = 9.0, close = 31
    for l in lamps { let d = hypot(X - l.x, Y - l.y) / l.r; if d < best { best = d; close = l.id } }
    let lamp = Double(1 - smooth(1.0, 2.6, Float(best)))
    if ground {
        red = R < 330 ? 1 : R < 600 ? 2 : R < 882 ? 5 : R < 985 ? 6 : 9
        green = R < 330 ? 10 : R < 545 ? 3 : R < 850 ? 4 : R < 1000 ? 7 : R < 1130 ? 12 : 8
        // (Its white light: streaks under the lamps they are of, and the wash of the headlamps.)
        let columns: [(Double, Int)] = [(95, 13), (235, 29), (330, 14), (395, 16), (480, 28), (560, 17), (800, 27), (835, 22), (880, 5), (925, 21), (962, 22), (1000, 24), (1050, 23), (1130, 26), (1260, 8), (9999, 31)]
        white = columns.first { R < $0.0 }!.1; share = white == 31 ? 0 : min(1, max(0, (Y - 744) / 26)); if lamp * (1 - share) > share { white = close; share = lamp }
    } else {
        red = X < 320 ? 1 : X < 560 ? 2 : X < 871 ? 5 : X < 1016 ? 6 : 9
        green = X < 320 ? 10 : X < 560 ? (Y > 470 ? 3 : 10) : X < 1000 && Y < 380 ? 4 : X > 688 && X < 716 && Y < 500 ? 11 : X < 720 && Y > 600 ? 12 : X < 874 ? 10 : X < 1016 ? (Y > 585 ? 7 : 10) : X < 1136 && Y > 590 ? 12 : X > 1090 && Y > 420 ? 8 : 10
        if X > 1000 && Y <= 420 { green = 8 }
        white = lamp > 0 ? close : 31; share = lamp
        // The street beyond, trees and pavement in the haze: 30.
        let beyond = Double(smooth(690, 790, Float(X)) * smooth(1024, 1000, Float(X)) * smooth(520, 610, Float(Y)) * smooth(744, 730, Float(Y))); if beyond > lamp { white = 30; share = beyond }
    }
    let fx = X * 3.0613, fy = Y * 3.0613; var before = false
    for q in posts where fy >= q.0 && fy <= q.3 { let t = (fy - q.0) / (q.3 - q.0); if fx > q.1 + (q.4 - q.1) * t, fx < q.2 + (q.5 - q.2) * t { before = true } }
    // The arrow on its post is round; between the bars of the fence and the trees one sees the cars.
    if hypot(fx - 1283, fy - 1998) < 58 { before = true }
    if !before, fx > 1720, fx < 2560, fy > 2050, fy < 2275 { let q = p[min(H - 1, y * 2 + 1) * W + min(W - 1, x * 2 + 1)]; if max(q.x, max(q.y, q.z)) < 44 { before = true } }
    map[i * 4] = UInt8(red << 4 | green); map[i * 4 + 1] = UInt8(white | (before ? 32 : 0)); map[i * 4 + 2] = UInt8(255 * share)
} }
save(map, w, h, "CrossingLamps.png")
// To look at: every lamp and what mirrors it in a colour of its own, over the photograph.
if ProcessInfo.processInfo.environment["LOOK"] != nil {
    var look = map
    for y in 0..<h { for x in 0..<w { let i = y * w + x, q = p[min(H - 1, y * 2 + 1) * W + min(W - 1, x * 2 + 1)] / 255; let white = min(q.x, min(q.y, q.z)), rest = q - RGB(repeating: white)
        let own = white > max(rest.x, rest.y) ? (map[i * 4 + 2] > 40 ? Int(map[i * 4 + 1] & 31) : 31) : rest.x > rest.y ? Int(map[i * 4] >> 4) : Int(map[i * 4] & 15), light = Double(max(q.x, max(q.y, q.z)))
        let c = NSColor(hue: (Double(own) * 0.618).truncatingRemainder(dividingBy: 1), saturation: own == 31 ? 0 : 0.85, brightness: 0.05 + 0.95 * light, alpha: 1).usingColorSpace(.sRGB)!, on = map[i * 4 + 1] & 32 != 0
        look[i * 4] = UInt8(255 * (on ? 0.7 + 0.3 * c.redComponent : c.redComponent)); look[i * 4 + 1] = UInt8(c.greenComponent * 255); look[i * 4 + 2] = UInt8(c.blueComponent * 255) } }
    save(look, w, h, "look.png")
}
