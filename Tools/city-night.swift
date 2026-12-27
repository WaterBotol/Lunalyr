// The city of Light Trails from its photograph: `CityNight.jpg`, the light and
// the colour of each place with its traffic taken off, `CityRoad.jpg`, that traffic and its
// road by themselves, in colour, and `CityWindows.png`, which window each place belongs to
// (1...255 at random, one number a window), and `CityWalls.jpg`, the walls between the windows, for the shader to light by.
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
// The street lamps: on the photograph they are stars with long spikes, and dyed with the traffic they were little pink stars on
// sticks (the owner: "the lamposts near the roads look a bit goof"). What lies under each is what the road has before and behind
// it, and the shader puts a small warm light there (`cityLamps`, the same places).
let lamps: [(Double, Double)] = [(0.4277, 0.3067), (0.4091, 0.3249), (0.3885, 0.3417), (0.3663, 0.3600), (0.3445, 0.3808), (0.3650, 0.4089), (0.3538, 0.4308), (0.3333, 0.4638), (0.3185, 0.4939), (0.3014, 0.5274), (0.2878, 0.5642), (0.2772, 0.6051), (0.2720, 0.8500), (0.4806, 0.3528), (0.4676, 0.3685), (0.4299, 0.4369), (0.4178, 0.4717), (0.4106, 0.5071), (0.4007, 0.5787), (0.3520, 0.6620), (0.4097, 0.6837), (0.3607, 0.7780), (0.3744, 0.8527), (0.3951, 0.9421), (0.4907, 0.2595)]
do { let was = colour, old = grey, R = 0.0112 * Double(W)
    for (a, b) in lamps { let cx = a * Double(W), cy = b * Double(H); var least = 9.0, dir = (1.0, 0.0)
        for road in roads { for (p, q) in zip(road, road.dropFirst()) { let ax = p.0 * Double(W), ay = p.1 * Double(H), dx = q.0 * Double(W) - ax, dy = q.1 * Double(H) - ay, t = min(1, max(0, ((cx - ax) * dx + (cy - ay) * dy) / (dx * dx + dy * dy))), d = hypot(cx - ax - dx * t, cy - ay - dy * t) / Double(W); if d < least { least = d; let l = hypot(dx, dy); dir = (dx / l, dy / l) } } }
        for y in max(0, Int(cy - R))...min(H - 1, Int(cy + R)) { for x in max(0, Int(cx - R))...min(W - 1, Int(cx + R)) { let ox = Double(x) - cx, oy = Double(y) - cy, r = hypot(ox, oy) / R; if r >= 1 { continue }
            let along = ox * dir.0 + oy * dir.1, side = (ox - along * dir.0, oy - along * dir.1), half = (1 - min(1, hypot(side.0, side.1) / R) * min(1, hypot(side.0, side.1) / R)).squareRoot() * R + 3, f = (along / half + 1) / 2, keep = max(0, min(1, (r - 0.80) / 0.20))
            func at(_ s: Double) -> Int { min(H - 1, max(0, Int(cy + side.1 + dir.1 * half * s))) * W + min(W - 1, max(0, Int(cx + side.0 + dir.0 * half * s))) }
            let p = at(-1), q = at(1), k = y * W + x; for c in 0..<3 { let v = Double(was[p * 4 + c]) * (1 - f) + Double(was[q * 4 + c]) * f; colour[k * 4 + c] = UInt8(v * (1 - keep) + Double(was[k * 4 + c]) * keep) }
            grey[k] = UInt8((Double(old[p]) * (1 - f) + Double(old[q]) * f) * (1 - keep) + Double(old[k]) * keep) } } } }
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
// The photograph in its own light, for what follows.
var photo = [Float](repeating: 0, count: source.width * source.height * 4)
let full = CGContext(data: &photo, width: source.width, height: source.height, bitsPerComponent: 32, bytesPerRow: source.width * 16, space: CGColorSpace(name: CGColorSpace.linearSRGB)!,
                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
full.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
func tint(_ x: Int, _ y: Int) -> SIMD3<Float> { let k = (min(source.height - 1, max(0, y)) * source.width + min(source.width - 1, max(0, x))) * 4; return SIMD3(photo[k], photo[k + 1], photo[k + 2]) }
func light(_ x: Int, _ y: Int) -> Float { let k = (min(source.height - 1, max(0, y)) * source.width + min(source.width - 1, max(0, x))) * 4; return 0.30 * photo[k] + 0.55 * photo[k + 1] + 0.15 * photo[k + 2] }
// How the two towers on the right stand, measured on the photograph's own
// windows and floors (`towerAt` in SceneShaders.metal has the same). A flat
// grid over both made them one flat thing (the owner, 26 Dec 2026: "the non 3d
// non depth feeling of the city"). The round one: seen from above, so its
// floors dip as they come round, and its rooms get narrow towards its edge.
func smooth(_ a: Double, _ b: Double, _ x: Double) -> Double { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
func parting(_ v: Double) -> Double { 0.660 - 0.036 * (v - 0.5) }
func roundEdge(_ v: Double) -> Double { 0.5245 - 0.007 * smooth(0.55, 0.78, v) }
func dip(_ u: Double, _ v: Double) -> Double { let d = max(0, u - 0.527); return (0.0125 * (1 - exp(-d / 0.010)) + 0.125 * d) * (-0.196 + 1.196 * min(1, max(0, (v - 0.05) / 0.35))) }
func floorOf(_ v: Double, _ first: Double, _ tall: Double, _ less: Double) -> Double { (-tall + (max(0, tall * tall + 4 * less * (v - first))).squareRoot()) / (2 * less) }
/// Which floor (whole at the middle of its windows, 0 the top) and how far round (0...1) or along a place is.
func roundAt(_ u: Double, _ v: Double) -> (floor: Double, along: Double) { let e = roundEdge(v), f = parting(v) + 0.006; return (floorOf(v - dip(u, v), 0.0268763, 0.0244928, -1.38e-5), acos(min(1, max(-1, (f - u) / (f - e)))) / (.pi / 2)) }
func flatAt(_ u: Double, _ v: Double) -> (floor: Double, along: Double) { (floorOf(v - (0.028155 + 0.109599 * v) * (u - 0.78), 0.025988, 0.036185, -6.6e-5), u + 0.0427 * (v - 0.5)) }
/// More of their rooms, for the music to light: each one of the same tower's own windows (left, top, right, bottom in
/// points of a 5184 picture halved and moved, as they were read off it), at its floor, bent and narrowed as it is there.
typealias Box = (Double, Double, Double, Double)
let near_: [Box] = [(805, 26, 858, 68), (558, 387, 607, 433), (635, 388, 697, 440), (870, 343, 941, 383), (893, 403, 938, 441), (783, 520, 826, 562), (768, 642, 829, 677), (614, 752, 678, 803), (762, 822, 810, 858), (843, 826, 910, 866), (758, 937, 810, 975), (603, 985, 666, 1045), (529, 1045, 575, 1077), (412, 1090, 488, 1133), (745, 1118, 803, 1156), (595, 1166, 657, 1207), (820, 1240, 886, 1278), (812, 1411, 871, 1449), (808, 1468, 867, 1505), (581, 1450, 641, 1490), (728, 1520, 770, 1554), (576, 1562, 637, 1603), (434, 138, 536, 190), (436, 258, 530, 313)]
let far_: [Box] = [(200, 425, 257, 460), (240, 828, 312, 866), (205, 612, 250, 650), (290, 665, 325, 690), (265, 342, 330, 376), (145, 245, 220, 278), (195, 470, 255, 500), (190, 655, 248, 688)]
var chance: UInt64 = 26; func next() -> Double { chance = chance &* 6364136223846793005 &+ 1442695040888963407; return Double(chance >> 40) / Double(1 << 24) }
let columns: [(middle: Double, wide: Double)] = [(0.6805, 0.034), (0.7065, 0.011), (0.7275, 0.018), (0.7585, 0.024), (0.7870, 0.018), (0.8135, 0.021), (0.8480, 0.026), (0.8790, 0.021)], around = 9.0
/// How bright a room's lamp is: most are dim, a few very bright. (All alike, they look drawn.)
func lamp() -> Double { let r = next(); return r < 0.22 ? 0.10 + 0.16 * next() : r < 0.68 ? 0.34 + 0.34 * next() : 0.80 + 0.45 * next() }
struct Room { var from: Box, turned: Bool, bright: Double, left: Double, right: Double }
var round: [Int: Room] = [:], flat: [Int: Room] = [:]
for floor in 0..<44 { for c in 0..<9 where next() < 0.80 { let keep = 0.10 + 0.08 * next(); round[floor * 16 + c] = Room(from: far_[Int(next() * 7.99)], turned: next() < 0.5, bright: lamp(), left: keep, right: 1 - 0.10 - 0.14 * next()) }
    for c in 0..<8 where next() < 0.86 { flat[floor * 16 + c] = Room(from: near_[c == 0 ? 22 + Int(next() * 1.99) : Int(next() * 21.99)], turned: next() < 0.5, bright: lamp(), left: 0.10 * next(), right: 1 - 0.10 * next()) } }
// (Where the photograph has a light already, that stays.)
func taken(_ x: Int, _ y: Int, _ rw: Int, _ rh: Int, _ g: [UInt8]) -> Bool { var n = 0; for v in stride(from: max(0, y - rh), to: min(H, y + rh), by: 2) { for u in stride(from: max(0, x - rw), to: min(W, x + rw), by: 2) where g[v * W + u] > 60 { n += 1 } }; return Double(n) > 0.05 * Double(rw * rh) }
let before = grey; var full_: [Int: Bool] = [:], dye = [SIMD3<Float>](repeating: SIMD3(0, 0, 0), count: W * H)
for k in 0..<(W * H) { dye[k] = SIMD3(pow(Float(colour[k * 4]) / 255, 2.2), pow(Float(colour[k * 4 + 1]) / 255, 2.2), pow(Float(colour[k * 4 + 2]) / 255, 2.2)) }
for y in 0..<Int(0.965 * Double(H)) { let v = (Double(y) + 0.5) / Double(H); for x in Int(0.515 * Double(W))..<Int(0.925 * Double(W)) { let u = (Double(x) + 0.5) / Double(W)
    if u < roundEdge(v) + 0.002 || u > 0.9065 - 0.036 * (v - 0.5) - 0.004 { continue }
    let inRound = u < parting(v) - 0.006; if !inRound, u < parting(v) + 0.003 { continue }
    let at = inRound ? roundAt(u, v) : flatAt(u, v), floor = Int(at.floor.rounded()), down = at.floor - at.floor.rounded(), tall = inRound ? 0.29 : 0.34; if abs(down) > tall { continue }
    var c = -1, across = 0.0, wide = 0.0
    if inRound { let k = at.along * around; c = min(8, Int(k)); across = k - Double(c); wide = 0.012 } else { for (n, one) in columns.enumerated() where abs(at.along - one.middle) < one.wide / 2 { c = n; across = (at.along - one.middle) / one.wide + 0.5; wide = one.wide } }
    guard c >= 0, let room = inRound ? round[floor * 16 + c] : flat[floor * 16 + c], across > room.left, across < room.right else { continue }
    let key = (inRound ? 0 : 100_000) + floor * 16 + c
    if full_[key] == nil { let mx = inRound ? x + Int(0.004 * Double(W)) : x + Int(0.5 * wide * Double(W)); full_[key] = taken(mx, y + Int(tall * 0.030 * Double(H)), Int((inRound ? 0.5 : 0.5) * wide * Double(W)), Int(0.013 * Double(H)), before) }
    if full_[key]! { continue }
    var s = (across - room.left) / (room.right - room.left), t = (down / tall + 1) / 2; if room.turned { s = 1 - s }
    // (Between the photograph's points: it is finer than this.)
    let b = room.from, px = 2640 + 2.0037 * (b.0 + s * (b.2 - b.0)), py = 2.0037 * (b.1 + t * (b.3 - b.1)); var g: Float = 0, own = SIMD3<Float>(0, 0, 0)
    for i in 0..<9 { let u = Int(px + Double(i % 3 - 1) * 0.9), v = Int(py + Double(i / 3 - 1) * 0.9); g += light(u, v) / 9; own += tint(u, v) / 9 }
    let rim = smooth(0, 0.05, s) * smooth(0, 0.05, 1 - s) * smooth(0, 0.06, t) * smooth(0, 0.06, 1 - t), value = 255 * pow(max(0, Double(g) - 0.0114) * room.bright * rim, 1 / 2.2)
    if UInt8(min(255, value)) > grey[y * W + x] { grey[y * W + x] = UInt8(min(255, value)); dye[y * W + x] = own } } }
// (Every place as light as it is, in the colour its own lamp gave it.)
do { var rgb = [UInt8](repeating: 255, count: W * H * 4)
    for k in 0..<(W * H) { let d = dye[k], l = max(1e-5, 0.30 * d.x + 0.55 * d.y + 0.15 * d.z), g = pow(Float(grey[k]) / 255, 2.2); for c in 0..<3 { rgb[k * 4 + c] = UInt8(255 * pow(min(1, max(0, g * min(4, d[c] / l))), 1 / 2.2)) } }
    let made = CGContext(data: &rgb, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!
    try! NSBitmapImageRep(cgImage: made).representation(using: .jpeg, properties: [.compressionFactor: 0.84])!.write(to: URL(fileURLWithPath: a[2] + "/CityNight.jpg")) }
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
// The walls: what the photograph keeps in its shadows, floors and balconies
// and the far towers' sides, which the light of a window puts out of sight. Its
// black is lifted a little (0.0112 of its light) and all that a wall shows lies
// in the next few hundredths. At two thirds of the size, and where a lamp or a
// window is, the wall round it carries on: those have pictures of their own.
let ww = W * 2 / 3, wh = ww * source.height / source.width, step = Double(source.width) / Double(ww), black: Float = 0.0114
var wall = [Float](repeating: 0, count: ww * wh), sure = [Float](repeating: 0, count: ww * wh)
for y in 0..<wh { for x in 0..<ww {
    var sum: Float = 0, most: Float = 0, n: Float = 0
    for v in Int(Double(y) * step)..<min(source.height, Int(Double(y + 1) * step) + 1) { for u in Int(Double(x) * step)..<min(source.width, Int(Double(x + 1) * step) + 1) {
        let g = light(u, v); sum += g; most = max(most, g); n += 1 } }
    let lamp = min(1, max(0, (most - 0.045) / 0.05)); wall[y * ww + x] = pow(max(0, min(1, (sum / max(1, n) - black) / 0.050)), 0.5)
    sure[y * ww + x] = (1 - lamp) * (1 - min(1, 1.6 * traffic[min(H - 1, y * H / wh) * W + min(W - 1, x * W / ww)])) } }
/// Each place the least (or the mean) of those within `r` of it.
func near(_ a: [Float], _ r: Int, least: Bool) -> [Float] {
    var out = a
    for turned in [false, true] { let from = out, m = turned ? wh : ww, other = turned ? ww : wh
        DispatchQueue.concurrentPerform(iterations: 1) { _ in for j in 0..<other { func at(_ i: Int) -> Int { turned ? i * ww + j : j * ww + i }
            if least { for i in 0..<m { var v: Float = 1; for k in max(0, i - r)...min(m - 1, i + r) { v = min(v, from[at(k)]) }; out[at(i)] = v } }
            else { var run: Float = 0; for k in 0..<min(m, r) { run += from[at(k)] }
                for i in 0..<m { if i + r < m { run += from[at(i + r)] }; if i - r - 1 >= 0 { run -= from[at(i - r - 1)] }; out[at(i)] = max(0, run) / Float(2 * r + 1) } } } } }
    return out
}
sure = near(near(sure, max(2, ww / 640), least: true), 2, least: false)
var filled = wall, trust = sure
for r in [ww / 400, ww / 160, ww / 60, ww / 24] {
    let a = near(near(zip(wall, sure).map { $0 * $1 }, r, least: false), r, least: false), b = near(near(sure, r, least: false), r, least: false)
    for k in 0..<filled.count { let has = min(1, b[k] * 6), take = (1 - trust[k]) * has; if trust[k] < 1 { filled[k] = (filled[k] * trust[k] + a[k] / max(1e-4, b[k]) * take) / max(1e-4, trust[k] + take); trust[k] = min(1, trust[k] + take) } }
}
// (The near tower's face has gone black in the photograph. Its floors are where its windows say they are: the edge of each
// floor, and the piers between its rooms, faintly.)
for y in 0..<Int(0.965 * Double(wh)) { let v = (Double(y) + 0.5) / Double(wh); for x in Int(0.63 * Double(ww))..<Int(0.93 * Double(ww)) { let u = (Double(x) + 0.5) / Double(ww); if u < parting(v) + 0.004 || u > 0.9065 - 0.036 * (v - 0.5) { continue }
    let at = flatAt(u, v), from = abs(at.floor - at.floor.rounded()), slab = smooth(0.395, 0.425, from), under = smooth(0.30, 0.395, from) * (at.floor < at.floor.rounded() ? 1 : 0.4), pier = columns.reduce(1.0) { min($0, smooth(0.47, 0.60, abs(at.along - $1.middle) / $1.wide)) }
    let face = Float(0.13 + 0.17 * slab - 0.05 * under * (1 - slab) + 0.06 * pier * (1 - slab)) * Float(0.90 + 0.10 * sin(at.along * 900) * sin(at.along * 377)); filled[y * ww + x] = max(filled[y * ww + x], face) } }
// (The name on a building is taken off it here too.)
for y in Int(0.225 * Double(wh))..<Int(0.275 * Double(wh)) { for x in Int(0.912 * Double(ww))..<Int(0.962 * Double(ww)) { filled[y * ww + x] = min(filled[y * ww + x], 0.10) } }
var walls = filled.enumerated().map { k, v in UInt8(255 * max(0, min(1, v)) * (1 - min(1, traffic[min(H - 1, (k / ww) * H / wh) * W + min(W - 1, (k % ww) * W / ww)]) * ((Double(k % ww) / Double(ww)) > 0.25 ? 1 : 0))) }
save(&walls, ww, wh, "CityWalls.jpg", .jpeg)
