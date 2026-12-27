// Makes the pictures the Promenade wallpaper is lit from, out of one photograph.
//
//   swiftc -O Tools/promenade.swift -o /tmp/promenade && /tmp/promenade photo.jpg out-folder
//
// The photograph: "Lights Promenade" by Sergei Gussev, stocksnap.io/photo/lights-promenade-QV2OIOPQBQ (CC0).
//
//   PromenadeDark.jpg    the avenue with its lamps out: no bulbs, no lanterns, and the wet stone without their light on it
//   PromenadeLight.jpg   only that light, bulbs, lanterns and what the stone shows of them: the two together are the photograph
//   PromenadeLamps.png   whose light a place is in: how far down the avenue its lamp hangs (red; 254 a lantern itself, 255 the lamps at the far end),
//                        how far to the side (green, 128 the middle), and how surely it is that one's (blue)
// A shop's name, a poster, some lettering and the two people near enough to be known are painted over first.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let photo = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: arguments[1])))?.cgImage else { print("promenade photo.jpg out-folder"); exit(1) }
let folder = URL(fileURLWithPath: arguments[2]), space = CGColorSpace(name: CGColorSpace.sRGB)!, look = ProcessInfo.processInfo.environment["LOOK"]
func context(_ w: Int, _ h: Int, _ data: UnsafeMutableRawPointer?) -> CGContext { CGContext(data: data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)! }
func save(_ image: CGImage, _ url: URL, quality: Double?) { try! NSBitmapImageRep(cgImage: image).representation(using: quality == nil ? .png : .jpeg, properties: quality.map { [.compressionFactor: $0] } ?? [:])!.write(to: url) }
var seed: UInt64 = 5
func random() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 40) / Double(1 << 24) }

// ---- what must not be in it, painted over at full size
let fw = photo.width, fh = photo.height
var full = [UInt8](repeating: 0, count: fw * fh * 4)
context(fw, fh, &full).draw(photo, in: CGRect(x: 0, y: 0, width: fw, height: fh))
let shot = full
func from(_ source: [UInt8], _ x: Double, _ y: Double, _ c: Int) -> Double {
    let x = min(Double(fw) - 1.001, max(0, x)), y = min(Double(fh) - 1.001, max(0, y)), i = Int(x), j = Int(y), u = x - Double(i), v = y - Double(j)
    func p(_ i: Int, _ j: Int) -> Double { Double(source[(j * fw + i) * 4 + c]) }
    return (p(i, j) * (1 - u) + p(i + 1, j) * u) * (1 - v) + (p(i, j + 1) * (1 - u) + p(i + 1, j + 1) * u) * v
}
/// Every place in a box that `there` says is to go (0...1) takes what `source` finds for it.
func paint(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, there: (Double, Double) -> Double, _ source: (Double, Double, Int) -> Double) {
    for y in y0..<y1 { for x in x0..<x1 { let a = min(1, max(0, there(Double(x), Double(y)))); if a <= 0 { continue }
        for c in 0..<3 { let i = (y * fw + x) * 4 + c; full[i] = UInt8(min(255, max(0, Double(full[i]) * (1 - a) + source(Double(x), Double(y), c) * a))) } } }
}
/// 1 inside a box and 0 a few pixels outside.
func box(_ x: Double, _ y: Double, _ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ soft: Double = 3) -> Double { min(1, max(0, min(x - x0, x1 - x, y - y0, y1 - y) / soft + 1)) }
// The name on the shop: its board goes on across it.
paint(3582, 1955, 3672, 1992, there: { box($0, $1, 3587, 1959, 3667, 1989) }) { x, y, c in let t = (x - 3582) / 90; return from(shot, 3578 + 4 * sin(x), y, c) * (1 - t) + from(shot, 3668 - 2 + 2 * sin(x * 1.7), y, c) * t + 5 * (random() - 0.5) }
// Its poster: the shutter beside it, over and over.
paint(3478, 1994, 3580, 2146, there: { box($0, $1, 3486, 1999, 3576, 2146) }) { x, y, c in from(shot, 3450 + (x - 3486 + 340).truncatingRemainder(dividingBy: 34), y, c) }
// The one behind the bench: the shutter, the post and the grille come down behind.
paint(3520, 2040, 3625, 2240, there: { x, y in let bench = 1900 + (732 + max(0, (x - 3340) * 3 - 560) * 0.262) / 3 - 2; return x < 3594 ? min(box(x, y, 3526, 2046, 3900, 2400), bench - y) : box(x, y, 3000, 2046, 3616, 2224) }) { x, y, c in
    if y > 2150 { return from(shot, x - 3594 + 3634, min(2232, y + 24), c) }
    if x < 3576 { return from(shot, 3450 + (x - 3486 + 340).truncatingRemainder(dividingBy: 34), y, c) }
    return from(shot, x, 2001 + (y - 2001).truncatingRemainder(dividingBy: 44), c)
}
// (And the red bags beside the hedge.)
paint(3602, 2150, 3660, 2204, there: { box($0, $1, 3606, 2154, 3650, 2200, 5) }) { x, y, c in let g = 0.3 * from(shot, x, y, 0) + 0.7 * from(shot, x, y, 1); return g * [0.62, 0.58, 0.50][c] }
// The one by the next bench: the tree goes on down, and the hedge and the rest of the bench are those beside it.
paint(2850, 2058, 2945, 2222, there: { x, y in let r = (x - 2740) * 3.5, v = (y - 2000) * 3.5; return max(box(r, v, 440, 222, 645, 330, 8), box(r, v, v < 395 ? 452 : 440, 324, v < 395 ? 650 : 688, 764, 8)) }) { x, y, c in
    let r = (x - 2740) * 3.5, v = (y - 2000) * 3.5
    if v < 326 { return from(shot, x, 2000 + (v - 165) / 3.5, c) }
    if v < 700 { return from(shot, 2740 + (680 + (r - 285) / 0.93) / 3.5, 2000 + (515 + (v - 480) / 0.93) / 3.5, c) }
    return from(shot, x - 28, y, c)
}
// Lettering over the shop to its left, and in its window.
paint(2955, 1932, 3135, 1970, there: { box($0, $1, 2962, 1938, 3128, 1964) }) { x, y, c in let t = (y - 1934) / 34; return from(shot, x, 1934, c) * (1 - t) + from(shot, x, 1968, c) * t + 6 * (random() - 0.5) }
paint(3078, 1984, 3136, 2016, there: { box($0, $1, 3083, 1988, 3131, 2012) }) { x, y, c in let t = (y - 1986) / 28; return from(shot, x, 1985, c) * (1 - t) + from(shot, x, 2015, c) * t + 6 * (random() - 0.5) }

// ---- the cut: all of its width, and as much of its height as the tallest screen needs
let top = 412, tall = 2510, W = 2560, H = 1662
var small = [UInt8](repeating: 0, count: W * H * 4)
do { let whole = context(fw, fh, &full).makeImage()!.cropping(to: CGRect(x: 0, y: top, width: fw, height: tall))!, c = context(W, H, &small); c.interpolationQuality = .high; c.draw(whole, in: CGRect(x: 0, y: 0, width: W, height: H)) }
let k = Double(W) / 1500                       // (Everything below was measured on a copy 1500 wide.)
func X(_ x: Double) -> Double { x * k }
func Y(_ y: Double) -> Double { (y * 2.576 - Double(top)) * Double(H) / Double(tall) }
let x0 = X(754.5), y0 = Y(786)                 // where the avenue runs to
var light = small.map { pow(Float($0) / 255, 2.2) }
func lum(_ i: Int) -> Float { 0.25 * light[i * 4] + 0.60 * light[i * 4 + 1] + 0.15 * light[i * 4 + 2] }
func least(_ i: Int) -> Float { min(light[i * 4], light[i * 4 + 1], light[i * 4 + 2]) }

// ---- the lamps
struct Lamp { var x, y, z, side: Double, reach: Double }
let lanterns: [(Double, Double)] = [(209, 651), (361, 687), (452, 710), (510, 723), (618, 751), (634, 756), (646, 759), (657, 762), (1301, 660), (1141, 698), (1048, 717), (988, 731), (947, 739), (899, 750), (883, 755), (859, 760), (848, 765)]
let ends: [(Double, Double)] = [(697, 730), (808, 731)]
/// A string hangs between two trees, lower in the middle: which one a bulb is on, 1 the nearest and 2 twice as far.
func string(_ x: Double, _ y: Double) -> Double { let dx = (x - x0) / k, h = max(8, (y0 - y) / k), s = 2.15e-4 * dx * dx, d = h * h - 560 * s; if d < -0.12 * h * h { return 0 }; return s < 0.5 ? 140 / h : (h - max(0, d).squareRoot()) / (2 * s) }
var bulbs: [Lamp] = []
do {
    var soft = [Float](repeating: 0, count: W * H)
    for y in 1..<H - 1 { for x in 1..<W - 1 { var s: Float = 0; for j in -1...1 { for i in -1...1 { s += least((y + j) * W + x + i) } }; soft[y * W + x] = s / 9 } }
    var found: [(Float, Int, Int)] = []
    for y in Int(Y(575))..<Int(Y(774)) { for x in Int(X(215))..<Int(X(1312)) {
        let v = soft[y * W + x], deep = (y0 - Double(y)) / k; guard v > (deep < 60 ? 0.20 : 0.30) else { continue }; let r = deep < 60 ? 2 : deep < 100 ? 3 : 5; var best = true
        for j in -r...r where best { for i in -r...r where soft[(y + j) * W + x + i] > v || (soft[(y + j) * W + x + i] == v && (j < 0 || (j == 0 && i < 0))) { best = false; break } }
        guard best else { continue }
        // Bright alone: a wet branch is bright along its length.
        let ring = deep < 60 ? 4.0 : deep < 100 ? 8.0 : 13.0; var over = 0, near = 0; for n in 0..<16 { let a = Double(n) * .pi / 8, q = soft[(y + Int((ring * sin(a)).rounded())) * W + x + Int((ring * cos(a)).rounded())]; if q > v * 0.62 { over += 1 }; if q > v * 0.90 { near += 1 } }
        guard over == 0 || (deep < 60 ? near < 2 : near == 0 && over < (v > 0.72 ? 5 : 2)) else { continue }
        if lanterns.contains(where: { let near = abs($0.0 - 754.5) / 546; return abs(Double(x) - X($0.0)) < (8 + 24 * near) * k && abs(Double(y) - Y($0.1)) < (6 + 14 * near) * k }) || ends.contains(where: { hypot(Double(x) - X($0.0), Double(y) - Y($0.1)) < 13 * k }) { continue }
        found.append((v, x, y)) } }
    for (_, x, y) in found.sorted(by: { $0.0 > $1.0 }) { let z = string(Double(x), Double(y)), r = max(4.5, 24 / z); if bulbs.contains(where: { hypot($0.x - Double(x), $0.y - Double(y)) < 0.45 * r }) { continue }
        let side = (Double(x) - x0) / k * z / 540; if abs(side) > 1.02 || z > 9 || z < 0.965 { continue }
        // How large it is: some are turned away and small, and a wet twig is long and thin.
        var area = 0.0, xx = 0.0, yy = 0.0, xy = 0.0, mx = 0.0, my = 0.0; let n = Int(r * 0.5), half_ = 0.45 * soft[y * W + x]
        for j in -n...n { for i in -n...n where soft[(y + j) * W + x + i] > half_ { let u = Double(i), v = Double(j); area += 1; mx += u; my += v; xx += u * u; yy += v * v; xy += u * v } }
        xx = xx / area - mx * mx / area / area; yy = yy / area - my * my / area / area; xy = xy / area - mx * my / area / area; let mean = (xx + yy) / 2, off = (pow((xx - yy) / 2, 2) + xy * xy).squareRoot(), long = (mean + off) / max(0.1, mean - off)
        if look != nil, z < 1.5 { print(String(format: "= %4.0f %4.0f z %.2f area %3.0f long %.1f", Double(x) / k, (Double(y) - y0) / k + 786, z, area * z * z, long)) }
        if z < 2, long > 2.85 { continue }
        bulbs.append(Lamp(x: Double(x), y: Double(y), z: z, side: side, reach: z < 2 && area * z * z < 45 ? r * 0.36 : r)) }
}
print("bulbs:", bulbs.count); if look != nil { for b in bulbs.sorted(by: { $0.z < $1.z }).prefix(60) { print(String(format: "%.0f %.0f z %.2f side %.2f", b.x / k, (b.y - y0) / k + 786, b.z, b.side)) } }

// ---- the avenue with its lamps out
/// A lamp is taken out in two steps. The bloom about it is as bright as the darker third of what lies as far from it, and
/// that is taken off, less and less outwards, so that the twigs in it stay and it has no edge; the lamp itself is filled in from what then stands round it.
var dark = light
func out(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, core: Double) {
    let n = 24, x1 = max(1, Int(x - rx)), x2 = min(W - 2, Int(x + rx)), y1 = max(1, Int(y - ry)), y2 = min(H - 2, Int(y + ry)); var ring = [[Float]](repeating: [0, 0, 0], count: n + 1)
    for q in 0...n { let r = max(0.02, Double(q) / Double(n)); for c in 0..<3 { var all: [Float] = []; for m in 0..<40 { let a = Double(m) * .pi / 20, i = min(W - 1, max(0, Int(x + r * rx * cos(a) + 0.5))), j = min(H - 1, max(0, Int(y + r * ry * sin(a) + 0.5))); all.append(dark[(j * W + i) * 4 + c]) }; all.sort(); ring[q][c] = all[q > n / 2 ? 10 : 14] } }
    for c in 0..<3 { let last = ring[n][c]; for q in 0...n { ring[q][c] = max(0, ring[q][c] - last) }; for q in (0..<n).reversed() { ring[q][c] = max(ring[q][c], ring[q + 1][c]) } }
    var holes: [Int] = []
    for j in y1...y2 { for i in x1...x2 { let d = hypot((Double(i) - x) / rx, (Double(j) - y) / ry); guard d < 1 else { continue }; let at = j * W + i
        if d < core { holes.append(at); continue }
        let q = d * Double(n), u = Float(q - floor(q)), fade = Float(min(1, (1 - d) * 1.9)); for c in 0..<3 { let p = dark[at * 4 + c]; dark[at * 4 + c] = max(p * 0.12, p - (ring[Int(q)][c] * (1 - u) + ring[min(n, Int(q) + 1)][c] * u) * 1.05 * fade) } } }
    for i in holes { for c in 0..<3 { dark[i * 4 + c] = 0.01 } }
    for n in 0..<160 { for i in n % 2 == 0 ? holes : holes.reversed() { for c in 0..<3 { let a = dark[(i - 1) * 4 + c] + dark[(i + 1) * 4 + c] + dark[(i - W) * 4 + c] + dark[(i + W) * 4 + c]; dark[i * 4 + c] += 1.5 * (a * 0.25 - dark[i * 4 + c]) } } }
    for i in holes { let grain = Float(random() - 0.5) * 0.25; for c in 0..<3 { dark[i * 4 + c] = min(light[i * 4 + c], max(0, dark[i * 4 + c] * (1 + grain))) } }
}
for l in lanterns { let near = abs(l.0 - 754.5) / 546; out(X(l.0), Y(l.1), (8 + 44 * near) * k, (8 + 36 * near) * k, core: 0.50) }
for l in ends { out(X(l.0), Y(l.1), 18 * k, 18 * k, core: 0.62) }
for b in bulbs.sorted(by: { $0.z > $1.z }) { out(b.x, b.y, b.reach, b.reach, core: b.z > 2.2 ? 0.7 : 0.42) }
/// How far onto the wet stone this is, 0 not on it.
func stone(_ x: Double, _ y: Double) -> Double { let dx = abs(x - x0) / k, v = (y - y0) / k; return min(1, max(0, (v - max(22.5, (x < x0 ? 0.166 : 0.166) * dx + 3)) / 5)) }
// The yellow in it is the lanterns'; of the rest, what stands out of the stone round it is the bulbs'.
do {
    var rest = [Float](repeating: 0, count: W * H)
    for y in Int(y0)..<H { for x in 0..<W { let i = y * W + x, s = Float(stone(Double(x), Double(y))); guard s > 0 else { continue }; let b = light[i * 4 + 2]
        for (c, own) in [(0, Float(1.45)), (1, Float(1.25))] { let p = light[i * 4 + c]; dark[i * 4 + c] = p - s * max(0, p - b * own - 0.012) }
        rest[i] = min(dark[i * 4], dark[i * 4 + 1], dark[i * 4 + 2]) } }
    // Row by row, for each slab is as it is: the lower third of what lies to both sides.
    let r = 58, floor_ = rest; var under = rest
    under.withUnsafeMutableBufferPointer { out in let to = UnsafeMutableBufferPointer(rebasing: out[...]); DispatchQueue.concurrentPerform(iterations: H - Int(y0)) { n in let y = n + Int(y0), rows = max(Int(y0), y - 2)...min(H - 1, y + 2); var count = [Int](repeating: 0, count: 512)
        func bin(_ v: Float) -> Int { min(511, Int(v.squareRoot() * 511)) }
        var all = 0; func add(_ x: Int, _ by: Int) { guard x >= 0, x < W else { return }; for j in rows where floor_[j * W + x] > 0 { count[bin(floor_[j * W + x])] += by; all += by } }
        for x in -1..<r { add(x, 1) }
        for x in 0..<W { add(x + r, 1); if x > 0 { add(x - r - 1, -1) }; var sum = 0, v = 0; while v < 511, sum + count[v] <= all * 30 / 100 { sum += count[v]; v += 1 }; let q = Float(v) / 511; to[y * W + x] = q * q } } }
    for y in Int(y0)..<H { for x in 0..<W { let i = y * W + x, s = Float(stone(Double(x), Double(y))); guard s > 0, rest[i] > 0 else { continue }; let white = max(0, rest[i] - under[i] * 1.10 - 0.002) * s * 0.85, keep = 1 - white / max(1e-5, rest[i]); for c in 0..<3 { dark[i * 4 + c] *= keep } } }
}
func written(_ v: [Float], _ name: String, _ w: Int, _ h: Int, quality: Double) {
    var bytes = v.map { UInt8(min(255, max(0, pow(max(0, $0), 1 / 2.2) * 255 + 0.5))) }; let image = context(W, H, &bytes).makeImage()!
    if w == W { save(image, folder.appendingPathComponent(name), quality: quality); return }
    let c = context(w, h, nil); c.interpolationQuality = .high; c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h)); save(c.makeImage()!, folder.appendingPathComponent(name), quality: quality)
}
written(dark, "PromenadeDark.jpg", W, H, quality: 0.56)
let lamps = zip(light, dark).map { max(0, $0 - $1) }
written(lamps, "PromenadeLight.jpg", W, H, quality: 0.58)
if look != nil { save(context(W, H, &small).makeImage()!, URL(fileURLWithPath: look! + "/cut.jpg"), quality: 0.9) }

// ---- whose light it is
do {
    let w = 1280, h = 831; var map = [UInt8](repeating: 255, count: w * h * 4), show = map
    map.withUnsafeMutableBufferPointer { m in show.withUnsafeMutableBufferPointer { l in let m = UnsafeMutableBufferPointer(rebasing: m[...]), l = UnsafeMutableBufferPointer(rebasing: l[...])
    DispatchQueue.concurrentPerform(iterations: h) { row in for col in 0..<w {
        let x = (Double(col) + 0.5) * 2, y = (Double(row) + 0.5) * 2, dx = (x - x0) / k, v = (y - y0) / k; var one = (9e9, -1), two = 9e9, r = 0, g = 128, b = 0.0
        if v < 22 { for (n, a) in bulbs.enumerated() { let d = hypot(a.x - x, a.y - y); if d < one.0 { two = one.0; one = (d, n) } else if d < two { two = d } }
            // (No surer than it is near: half way between two it is nobody's.)
            if one.0 < 40 * k { b = min(1, max(0, (two - one.0) / max(3, 0.6 * bulbs[one.1].reach))) } else { one.1 = -1 } }
        // On the stone a bulb is under itself, twice as far below as it hangs above and a little more, and drawn out towards you.
        else { for (n, a) in bulbs.enumerated() { let across = abs(a.x - x) / (6 + 13 / a.z), down = log(max(8, v) / (2.2 * max(6, (y0 - a.y) / k))), d = across + 3.4 * abs(down < 0 ? 1.4 * down : down); if d < one.0 { two = one.0; one = (d, n) } else if d < two { two = d } }
            b = min(1, max(0, (two - one.0) / 0.9)); if one.0 > 6 { b = 0 } }
        if one.1 >= 0 { let a = bulbs[one.1]; r = Int(min(250, max(1, 25 * a.z))); g = Int(min(255, max(0, 128 + 125 * a.side))) } else { b = 0 }
        for e in ends { if hypot(X(e.0) - x, Y(e.1) - y) < 17 * k || (v > 21 && abs(X(e.0) - x) < (e.0 > 754 ? 15 : 13) * k && v < 135) { r = 255; g = e.0 > 754 ? 200 : 50; b = v > 21 ? min(1, max(0, (135 - v) / 60)) * min(1, ((e.0 > 754 ? 15 : 13) * k - abs(X(e.0) - x)) / 8) : 1 } }
        // (254: a lantern and the glow about it, but for the bulbs that hang before it.)
        if v < 22 { for l in lanterns { let near = abs(l.0 - 754.5) / 546; if hypot((X(l.0) - x) / (8 + 44 * near), (Y(l.1) - y) / (8 + 36 * near)) < k, one.1 < 0 || one.0 > 0.45 * bulbs[one.1].reach || hypot((X(l.0) - x) / (5 + 25 * near), (Y(l.1) - y) / (4 + 15 * near)) < k { r = 254; g = l.0 > 754 ? 200 : 50; b = 1 } } }
        // (The cold patch on the left is the floodlight in the tree.)
        if v > 40, dx < -350, v < 260, one.0 > 1.6 { r = 255; g = 20; b = 1 }
        let i = (row * w + col) * 4; m[i] = UInt8(r); m[i + 1] = UInt8(g); m[i + 2] = UInt8((b * 15).rounded() * 17)
        let own = (Double(r) * 0.37 + Double(g) * 0.618).truncatingRemainder(dividingBy: 1), at = (min(H - 1, Int(y)) * W + min(W - 1, Int(x))) * 4, c = NSColor(hue: own, saturation: 0.8, brightness: 1, alpha: 1).usingColorSpace(.sRGB)!, p = Double(pow(max(lamps[at], lamps[at + 1], lamps[at + 2]), 1 / 2.2)) * 0.9 + 0.06
        l[i] = UInt8(255 * c.redComponent * p * b); l[i + 1] = UInt8(255 * c.greenComponent * p * b); l[i + 2] = UInt8(255 * c.blueComponent * p * b + 30 * (1 - b)) } } } }
    save(context(w, h, &map).makeImage()!, folder.appendingPathComponent("PromenadeLamps.png"), quality: nil)
    if look != nil { save(context(w, h, &show).makeImage()!, URL(fileURLWithPath: look! + "/owners.jpg"), quality: 0.9) }
}
