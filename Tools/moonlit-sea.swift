// The sea of Moonlit Sea from its photograph, parted so that the light on it can move by itself:
// `SeaSurface.jpg`, how readily each place of the water catches the moon, 0 to 1, counted against the water round
// it (so any share of it can be lit, in the photograph's own shapes), `SeaTone.png`, three small pictures under
// each other: the dark water's colour, the light's, and how much of the water is lit and how sharply, and
// `SeaSky.jpg`, the clouds over it, with their contrast drawn out. The horizon is levelled, and a speck on it is gone.
// swiftc -O Tools/moonlit-sea.swift -o /tmp/moonlit-sea && /tmp/moonlit-sea photo.jpg pics 2560 0.5
import AppKit
let a = CommandLine.arguments, W = Int(a[3])!, image = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!.cgImage!
let full = Float(image.width), scale = Float(W) / full
/// Where the horizon is, in the photograph's pixels (it leans by 0.4 degrees), and the cut's height: 16:9 of its width.
let horizon: Float = 748, lean: Float = 0.0072, cut: Float = full * 9 / 16
let bytes = CGColorSpace(name: CGColorSpace.sRGB)!
/// The photograph, levelled, `w` wide, from `top` to `bottom` (its own pixels, at its middle).
func levelled(_ w: Int, _ top: Float, _ bottom: Float) -> (h: Int, px: [UInt8]) {
    let s = CGFloat(w) / CGFloat(full), h = Int((CGFloat(bottom - top) * s).rounded()); var px = [UInt8](repeating: 0, count: w * h * 4)
    let c = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: bytes, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.interpolationQuality = .high
    // (A lean is taken out by a shear: at 0.4 degrees it is the same as a turn, and the picture keeps its full width.)
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: s, y: -s); c.translateBy(x: 0, y: -CGFloat(top)); c.concatenate(CGAffineTransform(a: 1, b: -CGFloat(lean), c: 0, d: 1, tx: 0, ty: CGFloat(lean * full / 2)))
    c.translateBy(x: 0, y: CGFloat(image.height)); c.scaleBy(x: 1, y: -1); c.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height)); return (h, px) }
func linear(_ v: UInt8) -> Float { pow(Float(v) / 255, 2.2) }
let line = (0...255).map { linear(UInt8($0)) }
func blur(_ x: [Float], _ w: Int, _ h: Int, _ r: Int) -> [Float] { var o = x, t = x; if r < 1 { return x }
    for pass in 0..<4 { let across = pass % 2 == 0; for i in 0..<(across ? h : w) { let n = across ? w : h, step = across ? 1 : w, at = across ? i * w : i; var sum: Float = 0
        for k in -r...r { sum += o[at + min(n - 1, max(0, k)) * step] }
        for k in 0..<n { t[at + k * step] = sum / Float(2 * r + 1); sum += o[at + min(n - 1, k + r + 1) * step] - o[at + max(0, k - r) * step] } }; swap(&o, &t) }; return o }
func save(_ px: [UInt8], _ w: Int, _ h: Int, grey: Bool, _ name: String, _ q: Double?) { var p = px
    let c = CGContext(data: &p, width: w, height: h, bitsPerComponent: 8, bytesPerRow: grey ? w : w * 4, space: grey ? CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)! : bytes, bitmapInfo: grey ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue)!
    try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: q == nil ? .png : .jpeg, properties: q == nil ? [:] : [.compressionFactor: q!])!.write(to: URL(fileURLWithPath: a[2] + "/" + name)) }
func byte(_ v: Float) -> UInt8 { UInt8(min(255, max(0, v.rounded()))) }

// ---- The water, from the horizon to the photograph's own foot (further down than the screen shows).
let (H, sea) = levelled(W, horizon, Float(image.height) - lean * full / 2), tallest = Float(H) / Float(W) * 16 / 9
var light = [Float](repeating: 0, count: W * H); for k in 0..<(W * H) { light[k] = 0.25 * line[Int(sea[4 * k])] + 0.60 * line[Int(sea[4 * k + 1])] + 0.15 * line[Int(sea[4 * k + 2])] }
// (Where the photograph is burnt out to white there is no more and less: the light round a place decides, so the middle of a bright patch comes first.)
let near = blur(light, W, H, 1), wide = blur(light, W, H, max(2, W / 640)); var order = light; for k in 0..<(W * H) { order[k] = pow(0.50 * light[k] + 0.28 * near[k] + 0.22 * wide[k], 0.45) }
// (And a bright patch is many glints, not one: half of the order is how a place stands out of the hand's breadth of water round it.)
let reach = W / 300, mean = blur(order, W, H, reach), square = blur(order.map { $0 * $0 }, W, H, reach)
for k in 0..<(W * H) { let own = (order[k] - mean[k]) / (sqrt(max(0, square[k] - mean[k] * mean[k])) + 0.035); order[k] = min(0.999, max(0, 0.38 * order[k] + 0.62 * (0.45 + 0.20 * own))) }
// What each stretch of water has of dark and light: counted in windows that are as wide as they are because of the perspective.
let nx = 20, ny = 16, bins = 400
func middle(_ j: Int) -> Float { 0.008 + (tallest - 0.03) * pow(Float(j) / Float(ny - 1), 1.7) }
var share = [[Float]](), tones = [(dark: SIMD3<Float>, bright: SIMD3<Float>, much: Float, soft: Float)]()
let cutH = Float(W) * 9 / 16
for j in 0..<ny { let v = middle(j), half = min(0.15, max(0.012, 0.30 * v)); for i in 0..<nx { let x = Float(i) / Float(nx - 1), wx = 0.075 * Float(W)
    let x0 = max(0, Int(x * Float(W) - wx)), x1 = min(W, Int(x * Float(W) + wx)), y0 = max(0, Int((v - half) * cutH)), y1 = min(H, Int((v + half) * cutH)); var h = [Float](repeating: 0, count: bins), all: [(Float, Int)] = []; let step = max(1, Int(sqrt(Float((x1 - x0) * (y1 - y0)) / 24000)))
    for y in stride(from: y0, to: y1, by: 1) { for q in stride(from: x0, to: x1, by: 1) { h[min(bins - 1, Int(order[y * W + q] * Float(bins)))] += 1 } }
    for y in stride(from: y0, to: y1, by: step) { for q in stride(from: x0, to: x1, by: step) { all.append((light[y * W + q], y * W + q)) } }
    let total = h.reduce(0, +); var run: Float = 0; for b in 0..<bins { let own = h[b]; h[b] = (run + own / 2) / total; run += own }; share.append(h); all.sort { $0.0 < $1.0 }
    func mean(_ from: Float, _ to: Float) -> SIMD3<Float> { var s = SIMD3<Float>.zero; let r = Int(from * Float(all.count))..<max(Int(from * Float(all.count)) + 1, Int(to * Float(all.count))); for k in r { let p = all[k].1 * 4; s += SIMD3(line[Int(sea[p])], line[Int(sea[p + 1])], line[Int(sea[p + 2])]) }; return s / Float(r.count) }
    let lo = all[all.count / 5].0, hi = all[all.count * 49 / 50].0, average = all.reduce(0) { $0 + $1.0 } / Float(all.count), between = Float(all.filter { $0.0 > lo + 0.25 * (hi - lo) && $0.0 < lo + 0.75 * (hi - lo) }.count) / Float(all.count)
    tones.append((mean(0.05, 0.35), mean(0.95, 1.0), min(1, max(0, (average - lo) / max(1e-4, hi - lo))), min(1, between / 0.7))) } }
var rows = [Float](repeating: 0, count: H); for y in 0..<H { let v = Float(y) / cutH; rows[y] = Float(ny - 1) * pow(max(0, (v - 0.008) / (tallest - 0.03)), 1 / 1.7) }
var surface = [UInt8](repeating: 0, count: W * H)
for y in 0..<H { let r = min(Float(ny) - 1.001, rows[y]), j = Int(r), fy = r - Float(j); for x in 0..<W { let g = min(Float(nx) - 1.001, Float(x) / Float(W) * Float(nx - 1)), i = Int(g), fx = g - Float(i), b = min(bins - 1, Int(order[y * W + x] * Float(bins)))
    let top = share[j * nx + i][b] * (1 - fx) + share[j * nx + i + 1][b] * fx, low = share[(j + 1) * nx + i][b] * (1 - fx) + share[(j + 1) * nx + i + 1][b] * fx; surface[y * W + x] = byte(255 * (top * (1 - fy) + low * fy)) } }
save(surface, W, H, grey: true, "SeaSurface.jpg", Double(a.count > 4 ? a[4] : "0.5")!)
// The tones, small and smooth.
let tw = 128, th = 96; var tone = [UInt8](repeating: 255, count: tw * th * 3 * 4)
for y in 0..<th { let v = (Float(y) + 0.5) / Float(th) * tallest, r = min(Float(ny) - 1.001, Float(ny - 1) * pow(max(0, (v - 0.008) / (tallest - 0.03)), 1 / 1.7)), j = Int(r), fy = r - Float(j); for x in 0..<tw { let g = min(Float(nx) - 1.001, (Float(x) + 0.5) / Float(tw) * Float(nx - 1)), i = Int(g), fx = g - Float(i)
    func mix4(_ f: (Int) -> SIMD3<Float>) -> SIMD3<Float> { let p = f(j * nx + i) * (1 - fx) + f(j * nx + i + 1) * fx, q = f((j + 1) * nx + i) * (1 - fx) + f((j + 1) * nx + i + 1) * fx; return p * (1 - fy) + q * fy }
    let three = [mix4 { tones[$0].dark }, mix4 { tones[$0].bright }, mix4 { SIMD3(tones[$0].much, tones[$0].soft, 0) }]
    for n in 0..<3 { let k = ((n * th + y) * tw + x) * 4; for c in 0..<3 { tone[k + c] = byte(255 * (n < 2 ? pow(three[n][c], 1 / 2.2) : three[n][c])) } } } }
save(tone, tw, th * 3, grey: false, "SeaTone.png", nil)

// ---- The sky: its clouds are there in the photograph, within a few steps of black. Its grain is calmed first.
let sw = 1024, (sh, raw) = levelled(sw, lean * full / 2, horizon - 20); var three = [[Float]]()
for c in 0..<3 { var x = [Float](repeating: 0, count: sw * sh); for k in 0..<(sw * sh) { x[k] = Float(raw[4 * k + c]) }
    // The speck over the horizon (0.57 across): what is beside it instead.
    let x0 = Int(0.545 * Float(sw)), x1 = Int(0.60 * Float(sw)); for y in (sh - 26)..<sh { for q in x0..<x1 { let t = Float(q - x0) / Float(x1 - x0); func side(_ at: Int) -> Float { var s: Float = 0; for d in 0..<12 { s += x[y * sw + at + d] }; return s / 12 }; x[y * sw + q] = side(x0 - 12) * (1 - t) + side(x1) * t } }
    three.append(blur(x, sw, sh, 2)) }
let grey = (0..<(sw * sh)).map { 0.25 * three[0][$0] + 0.55 * three[1][$0] + 0.20 * three[2][$0] }, broad = blur(grey, sw, sh, sw / 14); var sky = [UInt8](repeating: 0, count: sw * sh)
for k in 0..<(sw * sh) { sky[k] = byte(255 * min(1, max(0, 0.44 + 0.070 * (grey[k] - broad[k]) + 0.019 * (broad[k] - 25)))) }
save(sky, sw, sh, grey: true, "SeaSky.jpg", 0.8)
print("water", W, H, "tallest", tallest, "sky", sw, sh)
for j in stride(from: 0, to: ny, by: 3) { print(String(format: "v %.3f ", middle(j)), stride(from: 0, to: nx, by: 4).map { let t = tones[j * nx + $0]; return String(format: "%.2f/%.2f d%.3f b%.2f", t.much, t.soft, t.dark.y, t.bright.y) }.joined(separator: "  ")) }
