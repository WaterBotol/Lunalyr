// The lake of Flock from its photograph, parted so that each part can move by
// itself: `LakeSky.jpg`, the evening without anything standing before it, and
// `LakeShapes.jpg`, what stands before it (white): above the bank the trees,
// below it the reeds and grass. What the water shows is the shader's to make.
// swiftc -O Tools/lake-evening.swift -o lake-evening && ./lake-evening photo.jpg Sources/Resources/Lake 2880
import AppKit
let a = CommandLine.arguments, W = Int(a[3])!, source = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!.cgImage!, H = W * source.height / source.width
var px = [UInt8](repeating: 0, count: W * H * 4)
let c = CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
c.interpolationQuality = .high; c.draw(source, in: CGRect(x: 0, y: 0, width: W, height: H))
func light(_ k: Int) -> Float { (0.30 * Float(px[4 * k]) + 0.59 * Float(px[4 * k + 1]) + 0.11 * Float(px[4 * k + 2])) / 255 }
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
/// The bank's upper edge and the water's, in shares of the height.
let bank: Float = 0.5835, water: Float = 0.6020
var grey = [Float](repeating: 0, count: W * H); for k in 0..<(W * H) { grey[k] = light(k) }
// Above the bank, first the evening behind: what is near black is left out, a
// little round it as well, and the holes are filled from what shows between
// (each scale from the one half its size).
let sw = W / 2, sh = Int(bank * Float(H)) / 2
struct Level { var w: Int, h: Int, c: [SIMD4<Float>] }
var full = Level(w: sw, h: sh, c: .init(repeating: .zero, count: sw * sh)); let grow = max(2, W / 170), low: Float = 0.535
for y in 0..<sh { let v = (Float(y) + 0.5) / Float(sh) * bank; for x in 0..<sw { var near = false
    // (Down at the far shore the picture is left as it is: there the trees hardly move.)
    if v > 0.36, v < low { for dy in stride(from: -grow, through: grow, by: 2) { for dx in stride(from: -grow, through: grow, by: 2) where dx * dx + dy * dy <= grow * grow { let X = min(W - 1, max(0, 2 * x + dx)), Y = min(Int(low * Float(H)), max(0, 2 * y + dy)); if grey[Y * W + X] < 0.16 { near = true } } } }
    if near { continue }; var sum = SIMD4<Float>.zero
    for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] { let k = (2 * y + dy) * W + 2 * x + dx; sum += SIMD4(Float(px[4 * k]), Float(px[4 * k + 1]), Float(px[4 * k + 2]), 1) }; full.c[y * sw + x] = SIMD4(sum.x / 4, sum.y / 4, sum.z / 4, 1) } }
func halved(_ l: Level) -> Level { var o = Level(w: max(1, l.w / 2), h: max(1, l.h / 2), c: []); o.c = .init(repeating: .zero, count: o.w * o.h)
    for y in 0..<o.h { for x in 0..<o.w { var s = SIMD4<Float>.zero; for (dx, dy) in [(0, 0), (1, 0), (0, 1), (1, 1)] { let q = l.c[min(l.h - 1, 2 * y + dy) * l.w + min(l.w - 1, 2 * x + dx)]; s += SIMD4(q.x * q.w, q.y * q.w, q.z * q.w, q.w) }
        if s.w > 0 { o.c[y * o.w + x] = SIMD4(s.x / s.w, s.y / s.w, s.z / s.w, min(1, s.w)) } } }; return o }
func filled(_ l: Level) -> Level { if l.w < 3 || l.h < 3 || !l.c.contains(where: { $0.w < 1 }) { return l }; let small = filled(halved(l)); var o = l
    for y in 0..<l.h { for x in 0..<l.w where l.c[y * l.w + x].w < 1 { let fx = max(0, (Float(x) + 0.5) / 2 - 0.5), fy = max(0, (Float(y) + 0.5) / 2 - 0.5), x0 = min(small.w - 1, Int(fx)), y0 = min(small.h - 1, Int(fy)), x1 = min(small.w - 1, x0 + 1), y1 = min(small.h - 1, y0 + 1), tx = fx - Float(x0), ty = fy - Float(y0)
        let a = small.c[y0 * small.w + x0], b = small.c[y0 * small.w + x1], c = small.c[y1 * small.w + x0], d = small.c[y1 * small.w + x1], top = a + (b - a) * tx, low = c + (d - c) * tx, m = top + (low - top) * ty, own = l.c[y * l.w + x]
        o.c[y * l.w + x] = SIMD4(own.x * own.w + m.x * (1 - own.w), own.y * own.w + m.y * (1 - own.w), own.z * own.w + m.z * (1 - own.w), 1) } }; return o }
var sky = filled(full).c
// The high sky has no detail but the camera's own grain: calmed, and what was filled too.
for pass in 0..<4 { let raw = sky, b = max(2, sw / 110); for y in 0..<sh { for x in 0..<sw where full.c[y * sw + x].w < 1 || (pass < 2 && y < Int(0.78 * Float(sh))) { var s = SIMD4<Float>.zero; for d in stride(from: -b, through: b, by: 1) { s += pass % 2 == 0 ? raw[y * sw + min(sw - 1, max(0, x + d))] : raw[min(sh - 1, max(0, y + d)) * sw + x] }; sky[y * sw + x] = s / Float(2 * b + 1) } } }
func behind(_ x: Int, _ y: Int) -> Float { let q = sky[min(sh - 1, y / 2) * sw + min(sw - 1, x / 2)]; return (0.30 * q.x + 0.59 * q.y + 0.11 * q.z) / 255 }
// Then what stands before it: how much of that evening each place keeps back.
var shape = [Float](repeating: 0, count: W * H)
for y in Int(0.36 * Float(H))..<Int((water + 0.006) * Float(H)) { let v = (Float(y) + 0.5) / Float(H); for x in 0..<W { if v > low, v <= bank { shape[y * W + x] = 1 - smooth(0.060, 0.125, grey[y * W + x]); continue }; let back = max(0.12, behind(x, y)); shape[y * W + x] = v > bank ? 1 : smooth(0.14, 0.86, (back - grey[y * W + x]) / (back - 0.045)) } }
// Below it: the dark that grows up from the picture's foot. The trees' own reflection hangs from the bank and is left out.
var seen = [Bool](repeating: false, count: W * H), queue: [Int] = []
func dark(_ k: Int) -> Float { let right = smooth(0.78, 0.90, Float(k % W) / Float(W)); return 1 - smooth(0.115 - 0.035 * right, 0.225 - 0.085 * right, grey[k]) }
for x in 0..<W { let k = (H - 2) * W + x; seen[k] = true; queue.append(k) }
var i = 0; let highest = Int(0.765 * Float(H)), underTrees = Int(0.803 * Float(H))
while i < queue.count { let k = queue[i]; i += 1; let x = k % W, y = k / W; for (dx, dy) in [(1, 0), (-1, 0), (0, -1), (0, 1), (1, -1), (-1, -1)] { let u = x + dx, v = y + dy
    if u < 0 || u >= W || v < highest || v >= H { continue }; if Float(u) / Float(W) < 0.392, v < underTrees { continue }
    let q = v * W + u; if !seen[q], dark(q) > 0.22 || v > Int(0.955 * Float(H)) { seen[q] = true; queue.append(q) } } }
for y in highest..<H { for x in 0..<W { let k = y * W + x, v = Float(y) / Float(H); if seen[k] { shape[k] = max(dark(k), smooth(0.93, 0.97, v)) } } }
var out = shape.map { UInt8(min(255, max(0, $0 * 255))) }
func save(_ image: CGImage, _ name: String, _ q: Double) { try! NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: q])!.write(to: URL(fileURLWithPath: a[2] + "/" + name)) }
save(CGContext(data: &out, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: CGImageAlphaInfo.none.rawValue)!.makeImage()!, "LakeShapes.jpg", 0.80)
var plate = [UInt8](repeating: 255, count: sw * sh * 4); for k in 0..<(sw * sh) { for ch in 0..<3 { plate[k * 4 + ch] = UInt8(min(255, max(0, sky[k][ch].rounded()))) } }
save(CGContext(data: &plate, width: sw, height: sh, bitsPerComponent: 8, bytesPerRow: sw * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.makeImage()!, "LakeSky.jpg", 0.90)
print(W, H, "sky", sw, sh)
