// Makes the pictures and the star list the Northern Lights wallpaper is made of, out of one photograph.
//
//   swiftc -O Tools/northern-lights.swift -o /tmp/northern-lights && /tmp/northern-lights photo.jpg out-folder [stars.metal]
//
// The photograph: "Camping Night" by Ken Cheung, stocksnap.io/photo/camping-night-L29FUNSW0T (CC0).
//
//   NorthSky.jpg      the sky with its own soft aurora, without a star and without anything standing before it (0 to 0.86 of the height)
//   NorthGround.jpg   what stands on the ground, trees, tents and grass, each with its own colour to the very edge (0.48 to 1 of the height)
//   NorthShape.jpg    how much of the sky that keeps back, twig by twig (the same part)
//   NorthLight.png    how much of the light on a place comes from the left tent (red) and from the right one (green), and how
//                     much the wind moves it (blue) (the same part, small)
//   stars.metal       the 900 strongest stars, for the shader: how far from the pole each is, which way, how bright, what colour
import AppKit

let arguments = CommandLine.arguments
guard arguments.count >= 3, let photo = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: arguments[1])))?.cgImage else { print("northern-lights photo.jpg out-folder [stars.metal]"); exit(1) }
let folder = URL(fileURLWithPath: arguments[2]), space = CGColorSpace(name: CGColorSpace.sRGB)!
let W = photo.width, H = photo.height
typealias Colour = SIMD3<Float>
var raw = [UInt8](repeating: 0, count: W * H * 4)
do { let c = CGContext(data: &raw, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.draw(photo, in: CGRect(x: 0, y: 0, width: W, height: H)) }
let shot = (0..<W * H).map { Colour(Float(raw[$0 * 4]), Float(raw[$0 * 4 + 1]), Float(raw[$0 * 4 + 2])) / 255 }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
func light(_ c: Colour) -> Float { 0.30 * c.x + 0.59 * c.y + 0.11 * c.z }
var seed: UInt64 = 11
func chance() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40) / Float(1 << 24) }

// ------------------------------------------------ levels: holes are filled from what is about them, each scale from the one half its size
struct Level { var w: Int, h: Int, c: [SIMD4<Float>] }
func halved(_ l: Level) -> Level { var o = Level(w: max(1, (l.w + 1) / 2), h: max(1, (l.h + 1) / 2), c: []); o.c = .init(repeating: .zero, count: o.w * o.h)
    for y in 0..<o.h { for x in 0..<o.w { var s = SIMD4<Float>.zero; for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] { let q = l.c[min(l.h - 1, 2 * y + dy) * l.w + min(l.w - 1, 2 * x + dx)]; s += SIMD4(q.x * q.w, q.y * q.w, q.z * q.w, q.w) }
        if s.w > 0 { o.c[y * o.w + x] = SIMD4(s.x / s.w, s.y / s.w, s.z / s.w, min(1, s.w)) } } }; return o }
func filled(_ l: Level) -> Level { if l.w < 3 || l.h < 3 || !l.c.contains(where: { $0.w < 1 }) { return l }; let small = filled(halved(l)); var o = l
    for y in 0..<l.h { for x in 0..<l.w where l.c[y * l.w + x].w < 1 { let fx = max(0, (Float(x) + 0.5) / 2 - 0.5), fy = max(0, (Float(y) + 0.5) / 2 - 0.5), x0 = min(small.w - 1, Int(fx)), y0 = min(small.h - 1, Int(fy)), x1 = min(small.w - 1, x0 + 1), y1 = min(small.h - 1, y0 + 1), tx = fx - Float(x0), ty = fy - Float(y0)
        let a = small.c[y0 * small.w + x0], b = small.c[y0 * small.w + x1], c = small.c[y1 * small.w + x0], d = small.c[y1 * small.w + x1], top = a + (b - a) * tx, low = c + (d - c) * tx, m = top + (low - top) * ty, own = l.c[y * l.w + x]
        o.c[y * l.w + x] = SIMD4(own.x * own.w + m.x * (1 - own.w), own.y * own.w + m.y * (1 - own.w), own.z * own.w + m.z * (1 - own.w), 1) } }; return o }
func blurred(_ source: [Colour], _ w: Int, _ h: Int, _ r: Int, times: Int = 3) -> [Colour] {
    var a = source, b = source; let n = Float(2 * r + 1)
    for _ in 0..<times {
        for y in 0..<h { var sum = Colour.zero; for x in -r...r { sum += a[y * w + min(w - 1, max(0, x))] }; for x in 0..<w { b[y * w + x] = sum / n; sum += a[y * w + min(w - 1, x + r + 1)] - a[y * w + max(0, x - r)] } }
        for x in 0..<w { var sum = Colour.zero; for y in -r...r { sum += b[min(h - 1, max(0, y)) * w + x] }; for y in 0..<h { a[y * w + x] = sum / n; sum += b[min(h - 1, y + r + 1) * w + x] - b[max(0, y - r) * w + x] } }
    }
    return a
}

// ------------------------------------------------ the sky
// In shares of the photograph: nothing below this is sky, nor are the tents and the poles they stand in.
let lowest: Float = 0.834
func inside(_ x: Float, _ y: Float, _ t: [SIMD2<Float>]) -> Bool { var sign: Float = 0; for k in 0..<t.count { let a = t[k], b = t[(k + 1) % t.count], c = (b.x - a.x) * (y - a.y) - (b.y - a.y) * (x - a.x); if c * sign < 0 { return false }; sign = c }; return true }
/// (In the measure of the small photograph, 1500 by 999.)
let tents: [[SIMD2<Float>]] = [[SIMD2(419, 735), SIMD2(428, 735), SIMD2(514, 884), SIMD2(346, 876)], [SIMD2(612, 764), SIMD2(642, 764), SIMD2(716, 914), SIMD2(530, 906)]]
func tented(_ u: Float, _ v: Float) -> Bool { tents.contains { inside(u * 1500, v * 999, $0) } }
let sw = W / 2, sh = Int(0.86 * Float(H)) / 2, near = 7
func earthy(_ x: Int, _ y: Int) -> Bool { let c = shot[y * W + x]; return c.z < 0.165 || c.y < 0.215 || c.x > c.y + 0.01 }
var earth = [Bool](repeating: false, count: W * H)
for y in H / 2..<H { for x in 0..<W { let v = (Float(y) + 0.5) / Float(H), u = (Float(x) + 0.5) / Float(W); earth[y * W + x] = v > lowest || tented(u, v) || earthy(x, y) } }
var full = Level(w: sw, h: sh, c: .init(repeating: .zero, count: sw * sh))
for y in 0..<sh { for x in 0..<sw {
    var stands = false
    if 2 * y + near > H / 2 { find: for dy in stride(from: -near, through: near, by: 1) { for dx in stride(from: -near, through: near, by: 1) where dx * dx + dy * dy <= near * near { let X = min(W - 1, max(0, 2 * x + dx)), Y = min(H - 1, max(0, 2 * y + dy)); if earth[Y * W + X] { stands = true; break find } } } }
    if stands { continue }
    var s = Colour.zero; for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] { s += shot[(2 * y + dy) * W + 2 * x + dx] }; s /= 4; full.c[y * sw + x] = SIMD4(s, 1)
} }
// Without its stars: they are small and brighter than what is about them, so the middle value of a neighbourhood wider than one is the sky's own.
do { let from = full.c, r = 5
    full.c.withUnsafeMutableBufferPointer { out in let to = UnsafeMutableBufferPointer(rebasing: out[...])
        DispatchQueue.concurrentPerform(iterations: sh) { y in var v = [[Float]](repeating: [], count: 3)
            for x in 0..<sw where from[y * sw + x].w > 0 { for c in 0..<3 { v[c].removeAll(keepingCapacity: true) }
                for j in stride(from: max(0, y - r), through: min(sh - 1, y + r), by: 1) { for i in stride(from: max(0, x - r), through: min(sw - 1, x + r), by: 1) { let q = from[j * sw + i]; if q.w > 0 { v[0].append(q.x); v[1].append(q.y); v[2].append(q.z) } } }
                for c in 0..<3 { v[c].sort(); to[y * sw + x][c] = v[c][v[c].count * 2 / 5] } } } } }
let plate = filled(full).c, calm = blurred(plate.map { Colour($0.x, $0.y, $0.z) }, sw, sh, 2)
let far = blurred(calm, sw, sh, 9)
// (What was filled in is softer still, and meets the rest softly.)
var sky = calm; let known = blurred(full.c.map { Colour(repeating: $0.w) }, sw, sh, 4).map { $0.x }
for i in 0..<sw * sh { sky[i] = far[i] + (calm[i] - far[i]) * smooth(0.5, 1, known[i]) }
// One knot of it at the left is so bright that the camera lost its shape: it is spread out.
do { let wide_ = blurred(sky, sw, sh, 26); for y in 0..<sh { for x in 0..<sw { let dx: Float = (Float(x) / Float(sw) * 1500 - 162) / 105, dy: Float = (Float(y) / Float(sw) * 1500 - 545) / 85, much: Float = smooth(1, 0.35, (dx * dx + dy * dy).squareRoot()); if much > 0 { let i = y * sw + x; sky[i] += (wide_[i] - sky[i]) * much } } } }
func behind(_ x: Int, _ y: Int) -> Colour {
    let fx = max(0, (Float(x) + 0.5) / 2 - 0.5), fy = max(0, (Float(y) + 0.5) / 2 - 0.5), x0 = min(sw - 1, Int(fx)), y0 = min(sh - 1, Int(fy)), x1 = min(sw - 1, x0 + 1), y1 = min(sh - 1, y0 + 1), tx = fx - Float(x0), ty = min(1, fy - Float(y0))
    let a = sky[y0 * sw + x0], b = sky[y0 * sw + x1], c = sky[y1 * sw + x0], d = sky[y1 * sw + x1]; let top = a + (b - a) * tx, low = c + (d - c) * tx; return top + (low - top) * ty
}

// ------------------------------------------------ what stands before it
// Leaves and grass have next to no blue in them, lit or not, and every part of this sky has: how much of its blue is left says how much of it shows.
let first = Int(0.48 * Float(H)), gh = H - first
var shape = [Float](repeating: 1, count: W * gh), own = Level(w: W, h: gh, c: .init(repeating: .zero, count: W * gh))
for y in 0..<gh { let Y = y + first, v = (Float(Y) + 0.5) / Float(H); for x in 0..<W { let i = y * W + x, c = shot[Y * W + x], u = (Float(x) + 0.5) / Float(W)
    var a: Float = 1; var colour = c
    if v < lowest, !tented(u, v) {
        let s = behind(x, Y), blue = 1 - (c.z / max(0.02, s.z) - 0.27) / 0.58, dark = 1 - (light(c) / max(0.02, light(s)) - 0.10) / 0.72
        a = min(1, max(0, max(blue, dark))); a = a * (1 + 0.35 * a * (1 - a))
        if v > lowest - 0.012 { a = max(a, smooth(lowest - 0.012, lowest, v)) }
        // (No tree stands as high as this.)
        a *= smooth(0.500, 0.520, v)
        if a < 1 { colour = (c - s * (1 - a)) / max(0.25, a) }
        // Nothing on the ground is as green as the light behind it.
        colour.y = min(colour.y, max(colour.x * 1.02, colour.z * 1.02)); colour.z = min(colour.z, 0.40 * colour.x + 0.02)
        colour = Colour(max(0, colour.x), max(0, colour.y), max(0, colour.z))
    }
    shape[i] = a; own.c[i] = SIMD4(colour, a > 0.55 ? 1 : 0) } }
// Single specks in the open sky are grain, not twigs.
do { let was = shape; for y in 2..<gh - 2 { for x in 2..<W - 2 where was[y * W + x] > 0 { var sum: Float = 0; for j in -2...2 { for i in -2...2 { sum += was[(y + j) * W + x + i] } }; shape[y * W + x] = was[y * W + x] * smooth(1.2, 3.6, sum) } } }
let whole = filled(own).c.map { Colour($0.x, $0.y, $0.z) }
// A little sharper than it was taken: it is shown larger than it is.
let hazy = blurred(whole, W, gh, 1, times: 2)
var ground = [Colour](repeating: .zero, count: W * gh)
for i in 0..<W * gh { let much = 0.75 * (1 - smooth(0.55, 0.9, light(whole[i]))), d = whole[i] - hazy[i]; ground[i] = whole[i] + d * much }

// ------------------------------------------------ light and wind
/// How far beside a tent a place is.
func aside(_ u: Float, _ v: Float, _ t: [SIMD2<Float>]) -> Float {
    if v > t[2].y + 14 { return 99 }
    let e: Float = (v - t[0].y) / (t[2].y - t[0].y), l: Float = t[0].x + (t[3].x - t[0].x) * e, r: Float = t[1].x + (t[2].x - t[1].x) * e
    return max(0, max(l - u, u - r))
}
let lw = 384, lh = lw * gh / W
var parts = [Colour](repeating: .zero, count: lw * lh)
for y in 0..<lh { for x in 0..<lw {
    let u = (Float(x) + 0.5) / Float(lw) * 1500, v = (0.48 + (Float(y) + 0.5) / Float(lh) * 0.52) * 999
    // The lamp stands in the tent; on the ground a step back is many times shorter than one aside.
    func from(_ cx: Float, _ foot: Float, _ size: Float) -> Float { let dx: Float = (u - cx) / size, down: Float = (v - foot) / (size * 0.42), up: Float = (foot - v) / (size * 1.15); let dy: Float = max(down, up), r: Float = dx * dx + dy * dy; return 1 / (1 + 1.6 * r + 0.55 * r * r) }
    var c = Colour(from(432, 872, 118), from(625, 902, 112), 0)
    // The wind: in the thin birches and at the tops of all of them; in the grass beside the right tent; not in what is tied down.
    func about(_ cx: Float, _ cy: Float, _ rx: Float, _ ry: Float) -> Float { let dx: Float = (u - cx) / rx, dy: Float = (v - cy) / ry; return smooth(1.15, 0.45, (dx * dx + dy * dy).squareRoot()) }
    let places: [Float] = [about(240, 640, 110, 130), about(330, 690, 90, 130), about(430, 650, 50, 80), about(20, 590, 60, 90), about(960, 790, 85, 85), about(1340, 720, 130, 120), about(1490, 710, 50, 90), about(740, 790, 270, 70) * 0.6, about(880, 885, 200, 45) * 0.9, about(1250, 860, 160, 50) * 0.6]
    var w: Float = places.max()!
    let one: Float = min(1, max(0, (abs(u - 425) - 32) / 26)), two: Float = min(1, max(0, (abs(u - 632) - 50) / 26)); if v > 660 { w *= one }; if v > 700 { w *= two }
    if v > 735 { w *= smooth(2, 18, min(aside(u, v, tents[0]), aside(u, v, tents[1]))) }
    c.z = w; parts[y * lw + x] = c } }

// ------------------------------------------------ the stars
struct Star { var r: Float, a: Float, much: Float, hue: Int }
/// What the sky turns about, in heights of the photograph from its middle and its top.
let pole = SIMD2<Float>(0.04, -0.03), wide = Float(W) / Float(H), reach: Float = 1.30
func open(_ x: Float, _ y: Float) -> Bool { // (heights, from the photograph's top left)
    guard x > 0.004, x < wide - 0.004, y > 0.004, y < 0.80 else { return false }
    let X = min(W - 1, Int(x * Float(H))), Y = min(H - 1, Int(y * Float(H))); return Y / 2 < sh && known[Y / 2 * sw + X / 2] > 0.97 }
var stars: [Star] = []
do {
    var over = [Float](repeating: 0, count: W * H); let last = Int(0.82 * Float(H))
    for y in 1..<last { for x in 1..<W - 1 { over[y * W + x] = max(0, light(shot[y * W + x]) - light(behind(x, y))) } }
    for y in 4..<last - 4 { for x in 4..<W - 4 { let v = over[y * W + x]; guard v > 0.055, open((Float(x) + 0.5) / Float(H), (Float(y) + 0.5) / Float(H)) else { continue }
        var top = true, sum: Float = 0, at = SIMD2<Float>.zero, colour = Colour.zero
        for j in -3...3 { for i in -3...3 { let q = over[(y + j) * W + x + i]; if q > v || (q == v && (j < 0 || (j == 0 && i < 0))) { top = false }; if abs(i) < 3, abs(j) < 3 { sum += q; at.x += Float(i) * q; at.y += Float(j) * q; let more: Colour = shot[(y + j) * W + x + i] - behind(x + i, y + j); colour += pointwiseMax(Colour.zero, more) } } }
        guard top, sum > 0.16 else { continue }
        // A star stands alone: what is as bright three dots away on the average is the edge of something.
        var round: Float = 0; for k in -4...4 { round += over[(y - 4) * W + x + k] + over[(y + 4) * W + x + k] + over[(y + k) * W + x - 4] + over[(y + k) * W + x + 4] }; if round / 36 > 0.16 * v { continue }
        let p = SIMD2((Float(x) + 0.5 + at.x / sum) / Float(H) - wide / 2, (Float(y) + 0.5 + at.y / sum) / Float(H)) - pole, warm = colour.x / max(0.01, colour.z)
        stars.append(Star(r: (p.x * p.x + p.y * p.y).squareRoot(), a: atan2(p.x, p.y), much: min(1, sum / 5.5), hue: warm > 1.9 ? 3 : warm > 1.25 ? 2 : warm > 0.85 ? 1 : 0)) } }
}
stars.sort { $0.much > $1.much }
print("stars found", stars.count); stars = Array(stars.prefix(900))
if arguments.count > 3 {
    let pi = Float.pi, packed = stars.map { s -> String in let r = UInt32(min(2047, max(0, s.r / reach * 2047))), a = UInt32((s.a + pi) / (2 * pi) * 8191.99) & 8191, m = UInt32(min(63, max(0, (s.much.squareRoot() * 63).rounded()))); return String(r | a << 11 | m << 24 | UInt32(s.hue) << 30) + "u" }
    var text = "constant uint northStars[\(packed.count)] = {\n"; for k in stride(from: 0, to: packed.count, by: 30) { text += packed[k..<min(packed.count, k + 30)].joined(separator: ",") + ",\n" }
    try! (text + "};\n").write(toFile: arguments[3], atomically: true, encoding: .utf8)
}

// ------------------------------------------------ and out
func save(_ data: [Colour], _ w: Int, _ h: Int, _ name: String, quality: Double?, grain: Float = 0) {
    var bytes = [UInt8](repeating: 255, count: w * h * 4)
    for i in 0..<w * h { let n = (chance() - 0.5) * grain; for c in 0..<3 { bytes[i * 4 + c] = UInt8(min(255, max(0, (data[i][c] * 255 + n).rounded()))) } }
    let context = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    try! NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: quality == nil ? .png : .jpeg, properties: quality.map { [.compressionFactor: $0] } ?? [:])!.write(to: folder.appendingPathComponent(name))
}
save(sky, sw, sh, "NorthSky.jpg", quality: 0.93, grain: 1)
save(ground, W, gh, "NorthGround.jpg", quality: 0.80)
save(parts, lw, lh, "NorthLight.png", quality: nil)
var grey = shape.map { UInt8(min(255, max(0, $0 * 255))) }
try! NSBitmapImageRep(cgImage: CGContext(data: &grey, width: W, height: gh, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.72])!.write(to: folder.appendingPathComponent("NorthShape.jpg"))
print("sky", sw, sh, "ground", W, gh)
