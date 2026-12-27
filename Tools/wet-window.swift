// Makes the pictures the Wet Window wallpaper is lit from, out of one photograph.
//
//   swiftc -O Tools/wet-window.swift -o /tmp/wet-window && /tmp/wet-window photo.jpg out-folder
//
// The photograph: "Rain Window" by Mary, stocksnap.io/photo/rain-window-UL48EW7VNB (CC0).
//
//   RainGlass.jpg    what the drops do to what is behind them, 2560 by 1440: grey nothing, darker less light, brighter a glint
//   RainBehind.jpg   what is behind the glass, without the drops, so that it can move by itself
//   RainLamps.png    whose light a place is in (red: the lamp's number, from the strongest), how much of it (green), and
//                    how far that lamp stands out of what is about it (blue): a patch of haze is not switched off
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3, let photo = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: arguments[1])))?.cgImage else { print("wet-window photo.jpg out-folder"); exit(1) }
let folder = URL(fileURLWithPath: arguments[2]), space = CGColorSpace(name: CGColorSpace.sRGB)!

/// The photograph at a size, cut to 16 by 9 about its middle.
func pixels(_ w: Int, _ h: Int) -> [UInt8] {
    var out = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &out, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    context.interpolationQuality = .high
    let scale = max(Double(w) / Double(photo.width), Double(h) / Double(photo.height)), wide = Double(photo.width) * scale, high = Double(photo.height) * scale
    context.draw(photo, in: CGRect(x: (Double(w) - wide) / 2, y: (Double(h) - high) / 2, width: wide, height: high))
    return out
}
func save(_ data: [UInt8], _ w: Int, _ h: Int, _ name: String, quality: Double? = nil) {
    var data = data
    let context = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let rep = NSBitmapImageRep(cgImage: context.makeImage()!)
    try! rep.representation(using: quality == nil ? .png : .jpeg, properties: quality.map { [.compressionFactor: $0] } ?? [:])!.write(to: folder.appendingPathComponent(name))
}

// Without its drops: each is small and has a dark side and a bright one, so the
// middle value of a neighbourhood wider than a drop is what is behind it.
let W = 1600, H = 900
let small = pixels(W, H)
func middled(_ source: [UInt8], _ r: Int, _ share: Double) -> [UInt8] {
    var out = source
    out.withUnsafeMutableBufferPointer { out in
        let to = UnsafeMutableBufferPointer(rebasing: out[...])
        DispatchQueue.concurrentPerform(iterations: H * 3) { job in
            let y = job / 3, c = job % 3
            var count = [Int](repeating: 0, count: 256), all = 0
            let rows = max(0, y - r)...min(H - 1, y + r)
            func add(_ x: Int, _ by: Int) { guard x >= 0, x < W else { return }; for j in rows { count[Int(source[(j * W + x) * 4 + c])] += by }; all += by * rows.count }
            for x in -1..<r { add(x, 1) }
            for x in 0..<W {
                add(x + r, 1); if x > 0 { add(x - r - 1, -1) }
                var sum = 0, value = 0
                let half = Int(Double(all) * share)
                while value < 255, sum + count[value] <= half { sum += count[value]; value += 1 }
                to[(y * W + x) * 4 + c] = UInt8(value)
            }
        }
    }
    return out
}
func blurred(_ source: [Float], _ r: Int) -> [Float] {
    var a = source, b = source
    for _ in 0..<3 {
        for y in 0..<H { var sum: Float = 0; for x in -r...r { sum += a[y * W + min(W - 1, max(0, x))] }
            for x in 0..<W { b[y * W + x] = sum / Float(2 * r + 1); sum += a[y * W + min(W - 1, x + r + 1)] - a[y * W + max(0, x - r)] } }
        for x in 0..<W { var sum: Float = 0; for y in -r...r { sum += b[min(H - 1, max(0, y)) * W + x] }
            for y in 0..<H { a[y * W + x] = sum / Float(2 * r + 1); sum += b[min(H - 1, y + r + 1) * W + x] - b[max(0, y - r) * W + x] } }
    }
    return a
}
let clear = middled(small, 14, 0.5)
var behind = clear
for c in 0..<3 {
    let soft = blurred((0..<W * H).map { Float(clear[$0 * 4 + c]) }, 1)
    for i in 0..<W * H { behind[i * 4 + c] = UInt8(min(255, max(0, soft[i]))) }
}
save(behind, W, H, "RainBehind.jpg", quality: 0.90)

// The glass by itself: the photograph against what is behind it. Not along the
// edges of the lights, where the two never quite agree: that would stay put as
// they move.
do {
    let w = 2560, h = 1440, whole = pixels(w, h)
    func at(_ x: Double, _ y: Double, _ c: Int) -> Double {
        let x = min(Double(W) - 1.001, max(0, x)), y = min(Double(H) - 1.001, max(0, y)), i = Int(x), j = Int(y), u = x - Double(i), v = y - Double(j)
        func p(_ i: Int, _ j: Int) -> Double { Double(clear[(j * W + i) * 4 + c]) }
        return (p(i, j) * (1 - u) + p(i + 1, j) * u) * (1 - v) + (p(i, j + 1) * (1 - u) + p(i + 1, j + 1) * u) * v
    }
    var glass = [UInt8](repeating: 128, count: w * h * 4)
    glass.withUnsafeMutableBufferPointer { out in
        let to = UnsafeMutableBufferPointer(rebasing: out[...])
        DispatchQueue.concurrentPerform(iterations: h) { y in
            for x in 0..<w {
                let sx = (Double(x) + 0.5) * Double(W) / Double(w) - 0.5, sy = (Double(y) + 0.5) * Double(H) / Double(h) - 0.5
                var own = 0.0, back = 0.0, steep = 0.0
                for (c, share) in [(0, 0.35), (1, 0.45), (2, 0.20)] {
                    own += share * Double(whole[(y * w + x) * 4 + c]); back += share * at(sx, sy, c)
                    steep += share * (abs(at(sx + 4, sy, c) - at(sx - 4, sy, c)) + abs(at(sx, sy + 4, c) - at(sx, sy - 4, c)))
                }
                let keep = 1 - min(1, max(0, (steep - 26) / 60)), value = UInt8(min(255, max(0, 128 + (own - back) * 0.5 * keep)))
                for c in 0..<3 { to[(y * w + x) * 4 + c] = value }
            }
        }
    }
    let grey = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    let bytes = grey.data!.assumingMemoryBound(to: UInt8.self)
    for i in 0..<w * h { bytes[i] = glass[i * 4] }
    try! NSBitmapImageRep(cgImage: grey.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.80])!.write(to: folder.appendingPathComponent("RainGlass.jpg"))
}

// The lamps: out of focus each is a disc. From every place the way up to the
// brightest spot near it says whose light it is in.
func linear(_ v: UInt8) -> Float { pow(Float(v) / 255, 2.2) }
let light = (0..<W * H).map { i in max(linear(behind[i * 4]), linear(behind[i * 4 + 1]), linear(behind[i * 4 + 2])) }
let hill = blurred(light, 6), wide = blurred(light, 47)
var top = [Int](repeating: -1, count: W * H)
func climb(_ from: Int) -> Int {
    var at = from, way: [Int] = []
    while top[at] < 0 {
        way.append(at)
        var best = at
        let x = at % W, y = at / W
        for j in max(0, y - 1)...min(H - 1, y + 1) { for i in max(0, x - 1)...min(W - 1, x + 1) where hill[j * W + i] > hill[best] { best = j * W + i } }
        if best == at { top[at] = at; break }
        at = best
    }
    let end = top[at]
    for i in way { top[i] = end }
    return end
}
for i in 0..<W * H { _ = climb(i) }
// Hills a shallow saddle apart, and of one colour, are one lamp.
func colour(_ i: Int) -> SIMD3<Float> { SIMD3(linear(behind[i * 4]), linear(behind[i * 4 + 1]), linear(behind[i * 4 + 2])) }
var joins: [Int: Int] = [:]
func root(_ i: Int) -> Int { var i = i; while let next = joins[i] { i = next }; return i }
var saddles: [(Float, Int, Int)] = [], seen: [Int: Float] = [:]
for y in 0..<H - 1 { for x in 0..<W - 1 { let i = y * W + x
    for j in [i + 1, i + W] where top[i] != top[j] { let a = min(top[i], top[j]), b = max(top[i], top[j]), key = a * W * H + b, high = min(hill[i], hill[j]); if high > seen[key] ?? 0 { seen[key] = high } } } }
for (key, high) in seen { saddles.append((high, key / (W * H), key % (W * H))) }
for (high, a, b) in saddles.sorted(by: { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 > $1.0 }) {
    let p = root(a), q = root(b)
    guard p != q else { continue }
    let lower = min(hill[p], hill[q]), one = colour(p) / max(0.02, light[p]), two = colour(q) / max(0.02, light[q]), apart = one - two
    let alike = abs(apart.x) + abs(apart.y) + abs(apart.z) < 0.34
    if high > lower * (alike ? 0.90 : 0.985) || lower < 0.035 { if hill[p] >= hill[q] { joins[q] = p } else { joins[p] = q } }
}
var size: [Int: Float] = [:]
for i in 0..<W * H { size[root(top[i]), default: 0] += max(0, light[i] - wide[i] * 0.8) }
// Sky, and light spread over the wet street, are nobody's: a lamp is small, or bright.
var area: [Int: Int] = [:]
for i in 0..<W * H where light[i] > hill[root(top[i])] * 0.4 { area[root(top[i]), default: 0] += 1 }
let order = size.keys.filter { hill[$0] > 0.045 && size[$0]! > 15 && (area[$0] ?? 0 < 3700 || hill[$0] > 0.16) }.sorted { size[$0]! == size[$1]! ? $0 < $1 : size[$0]! > size[$1]! }
let number = Dictionary(uniqueKeysWithValues: order.prefix(64).enumerated().map { ($0.element, $0.offset + 1) })
print("lamps:", number.count, "of", order.count)
// How far each place is from the next lamp's: they meet softly.
var edge = [Int](repeating: 99, count: W * H)
let owner = (0..<W * H).map { number[root(top[$0])] ?? 0 }
for y in 0..<H { for x in 0..<W { let i = y * W + x; for j in [x > 0 ? i - 1 : i, y > 0 ? i - W : i] { edge[i] = min(edge[i], owner[j] == owner[i] ? edge[j] + 1 : 0) } } }
for y in (0..<H).reversed() { for x in (0..<W).reversed() { let i = y * W + x; for j in [x < W - 1 ? i + 1 : i, y < H - 1 ? i + W : i] { edge[i] = min(edge[i], owner[j] == owner[i] ? edge[j] + 1 : 0) } } }
var lamps = [UInt8](repeating: 255, count: W * H * 4)
for i in 0..<W * H {
    let peak = root(top[i]), own = number[peak] ?? 0
    // All of the disc, and a little of the haze about it.
    let share = own == 0 ? 0 : min(1, max(0, (light[i] / max(0.01, hill[peak]) - 0.05) / 0.36)) * min(1, Float(edge[i]) / min(28, max(3, Float(area[peak] ?? 0).squareRoot() * 0.22)))
    lamps[i * 4] = UInt8(own); lamps[i * 4 + 1] = UInt8(255 * share * share * (3 - 2 * share)); let apart = min(1, max(0, (hill[peak] / max(0.004, wide[peak]) - 2.2) / 2.6))
    lamps[i * 4 + 2] = UInt8(255 * apart * apart * (3 - 2 * apart))
}
save(lamps, W, H, "RainLamps.png")
// To look at: every lamp in a colour of its own.
if ProcessInfo.processInfo.environment["LOOK"] != nil {
    var look = lamps
    for i in 0..<W * H { let n = Double(lamps[i * 4]), g = Double(lamps[i * 4 + 1]); let c = NSColor(hue: (n * 0.618).truncatingRemainder(dividingBy: 1), saturation: n == 0 ? 0 : 0.8, brightness: 0.15 + 0.85 * g / 255, alpha: 1).usingColorSpace(.sRGB)!
        look[i * 4] = UInt8(c.redComponent * 255); look[i * 4 + 1] = UInt8(c.greenComponent * 255); look[i * 4 + 2] = UInt8(c.blueComponent * 255) }
    save(look, W, H, "look.png")
}
