// Which row of the village each place of Misty Lake's hill is in, so that its fog can lie between the rows.
//
//   swiftc -O Tools/misty-lake-misty-lake-rows.swift -o /tmp/rows && /tmp/rows Sources/Resources/Mist/MistHill.jpg Sources/Resources/Mist/MistRows.png
//
// Red: the row, 0 along the shore to 1 for the woods above the last houses. Green (for odd rows) and
// blue (for even ones): how deep a place is in the fog that lies behind the row before it. The rows' outlines were drawn over the picture by hand, roughly;
// the picture's own edges then say where a tree or a roof really ends (He, Sun and Tang's guided filter).
import AppKit
let a = CommandLine.arguments, source = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!.cgImage!, W = source.width, H = source.height
var px = [UInt8](repeating: 0, count: W * H)
CGContext(data: &px, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W, space: CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!, bitmapInfo: 0)!.draw(source, in: CGRect(x: 0, y: 0, width: W, height: H))
let light = px.map { Float($0) / 255 }

/// The top of each row, nearest first: across and down, in points of the left half and of the right one, drawn half as large again.
let left: [[(Float, Float)]] = [
    [(0, 640), (60, 640), (100, 665), (240, 690), (262, 650), (330, 638), (388, 690), (410, 700), (490, 698), (512, 640), (580, 610), (650, 620), (675, 700), (950, 750), (1200, 750), (1220, 690), (1500, 682), (1720, 682), (1760, 700), (1950, 690)],
    [(0, 540), (60, 520), (90, 460), (140, 465), (165, 545), (260, 540), (290, 560), (370, 560), (450, 548), (545, 545), (640, 580), (690, 520), (760, 500), (850, 510), (872, 590), (1020, 585), (1060, 612), (1180, 580), (1260, 585), (1320, 575), (1400, 602), (1510, 605), (1570, 560), (1620, 520), (1690, 560), (1722, 500), (1800, 480), (1880, 500), (1905, 575), (1950, 590)],
    [(0, 440), (100, 430), (200, 440), (290, 450), (370, 440), (440, 470), (530, 440), (545, 360), (620, 330), (700, 345), (728, 400), (760, 430), (780, 470), (880, 428), (1010, 428), (1050, 455), (1140, 430), (1310, 440), (1360, 480), (1420, 495), (1560, 505), (1620, 500), (1720, 470), (1840, 460), (1900, 475), (1950, 470)],
    [(0, 415), (350, 405), (500, 415), (735, 400), (740, 360), (840, 345), (880, 362), (900, 315), (985, 298), (1095, 298), (1110, 330), (1180, 350), (1200, 355), (1265, 355), (1290, 372), (1340, 380), (1410, 375), (1530, 378), (1640, 388), (1720, 395), (1830, 372), (1845, 350), (1900, 330), (1950, 330)],
    [(0, 390), (500, 385), (700, 335), (765, 270), (820, 250), (872, 280), (985, 250), (1095, 250), (1110, 275), (1182, 260), (1295, 258), (1375, 292), (1450, 296), (1530, 276), (1605, 238), (1740, 250), (1805, 245), (1930, 235), (1950, 235)]]
let right: [[(Float, Float)]] = [
    [(0, 690), (250, 720), (470, 720), (520, 705), (600, 702), (612, 640), (650, 570), (720, 640), (755, 610), (850, 595), (875, 510), (960, 475), (1040, 505), (1085, 565), (1110, 605), (1200, 612), (1240, 685), (1290, 692), (1325, 635), (1400, 620), (1500, 605), (1560, 545), (1650, 535), (1750, 565), (1800, 545), (1950, 525)],
    [(0, 600), (40, 568), (120, 562), (150, 540), (250, 542), (330, 605), (400, 612), (460, 600), (520, 595), (560, 555), (620, 535), (640, 530), (690, 510), (820, 520), (850, 540), (872, 495), (960, 470), (1060, 505), (1200, 545), (1330, 525), (1450, 555), (1520, 575), (1600, 485), (1700, 475), (1800, 485), (1950, 465)],
    [(0, 470), (50, 466), (172, 468), (290, 460), (420, 466), (490, 485), (590, 488), (640, 505), (700, 505), (810, 510), (850, 490), (950, 466), (1040, 462), (1090, 456), (1200, 460), (1232, 490), (1310, 505), (1430, 505), (1500, 485), (1560, 425), (1650, 405), (1750, 415), (1850, 395), (1950, 402)],
    [(0, 340), (50, 330), (180, 335), (220, 400), (330, 425), (450, 430), (500, 400), (550, 380), (690, 384), (742, 365), (880, 355), (892, 410), (960, 420), (1060, 400), (1150, 420), (1250, 410), (1350, 420), (1450, 400), (1550, 362), (1700, 342), (1800, 352), (1950, 332)],
    [(0, 235), (90, 240), (150, 215), (280, 220), (300, 212), (380, 222), (440, 250), (520, 282), (620, 300), (730, 305), (812, 312), (850, 335), (1000, 335), (1080, 312), (1200, 352), (1350, 342), (1500, 332), (1650, 312), (1800, 302), (1950, 292)]]
func top(_ row: Int, _ x: Float) -> Float {
    let (line, at) = x < 1280 ? (left[row], x * 1.5) : (right[row], (x - 1260) * 1.5)
    guard let k = line.firstIndex(where: { $0.0 >= at }), k > 0 else { return (at <= line[0].0 ? line[0].1 : line[line.count - 1].1) / 1.5 }
    let p = line[k - 1], q = line[k]; return (p.1 + (q.1 - p.1) * (at - p.0) / max(1, q.0 - p.0)) / 1.5
}

/// Treetops are never a line: crowns and what stands out between them, smaller the further back.
func own(_ n: Int, _ row: Int) -> Float { var h = UInt32(truncatingIfNeeded: n &* 374761393 &+ row &* 668265263); h = (h ^ (h >> 13)) &* 1274126177; return Float((h ^ (h >> 16)) & 0xffff) / 65535 }
func crowns(_ row: Int, _ x: Float) -> Float {
    var sum: Float = 0
    for (k, (wide, tall)) in [(Float(38), Float(11)), (17, 7), (7, 3.5)].enumerated() {
        let u = x / wide * (1 + 0.14 * Float(row)), i = floor(u), f = u - i, a = own(Int(i), row * 7 + k), b = own(Int(i) + 1, row * 7 + k), t = f * f * (3 - 2 * f)
        sum += tall * (1 - 0.11 * Float(row)) * (a + (b - a) * t - 0.5)
    }
    return sum
}

func mean(_ v: [Float], _ r: Int) -> [Float] {
    var across = v, out = v
    for y in 0..<H { var sum: Float = 0; for x in -r...r { sum += v[y * W + min(W - 1, max(0, x))] }
        for x in 0..<W { across[y * W + x] = sum / Float(2 * r + 1); sum += v[y * W + min(W - 1, x + r + 1)] - v[y * W + max(0, x - r)] } }
    for x in 0..<W { var sum: Float = 0; for y in -r...r { sum += across[min(H - 1, max(0, y)) * W + x] }
        for y in 0..<H { out[y * W + x] = sum / Float(2 * r + 1); sum += across[min(H - 1, y + r + 1) * W + x] - across[max(0, y - r) * W + x] } }
    return out
}
func snapped(_ mask: [Float], _ r: Int, _ even: Float) -> [Float] {
    let mi = mean(light, r), mp = mean(mask, r), both = mean(zip(light, mask).map { $0 * $1 }, r), square = mean(light.map { $0 * $0 }, r)
    var s = mi, o = mi
    for k in mi.indices { s[k] = (both[k] - mi[k] * mp[k]) / (square[k] - mi[k] * mi[k] + even); o[k] = mp[k] - s[k] * mi[k] }
    let ms = mean(s, r), mo = mean(o, r); return light.indices.map { min(1, max(0, ms[$0] * light[$0] + mo[$0])) }
}
func step(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
var row = [Float](repeating: 0, count: W * H), before = [Float](repeating: 0, count: W * H)
for r in left.indices {
    var mask = [Float](repeating: 0, count: W * H); for x in 0..<W { let t = top(r, Float(x)) + crowns(r, Float(x)); for y in 0..<H { mask[y * W + x] = min(1, max(0, Float(y) - t + 0.5)) } }
    let edge = snapped(mask, 8, 0.0004).enumerated().map { k, v -> Float in
        // (Only near the line that was drawn; and what is in a row is in the next one's too.)
        let off = Float(k / W) - top(r, Float(k % W)); return max(before[k], abs(off) > 22 ? (off > 0 ? 1 : 0) : step(0.36, 0.64, v)) }
    before = edge; for k in row.indices { row[k] += 1 - edge[k] }
}
// Fog lies level, near enough: over the dips between the crowns and roofs before it, which stand out of it.
var near = [Float](repeating: 0, count: W * H)
let levels = left.indices.map { r -> [Float] in
    let tops = (0..<W).map { top(r, Float($0)) }
    return (0..<W).map { x in var sum: Float = 0, all: Float = 0; for d in stride(from: -300, through: 300, by: 6) { let w = exp(-Float(d * d) / (2 * 105 * 105)); sum += w * tops[min(W - 1, max(0, x + d))]; all += w }; return sum / all }
}
// (Two pictures of it, one for the odd rows and one for the even: at the edge of a row the next one's depth is there too, or
// blending them over that edge would make a bright thread of fog along it.)
var other = near
func depth(_ r: Int, _ x: Int, _ y: Int) -> Float { r < 1 ? 0 : step(-58, 26, Float(y) - levels[r - 1][x]) }
for x in 0..<W {
    let rows = (0..<H).map { Int(row[$0 * W + x].rounded()) }
    var above = rows, below = rows, far = [Int](repeating: 9999, count: H), deep = far   // the row beyond the edge above, and below, and how far that edge is
    for y in 1..<H { if rows[y - 1] != rows[y] { above[y] = rows[y - 1]; far[y] = 0 } else { above[y] = above[y - 1]; far[y] = far[y - 1] + 1 } }
    for y in stride(from: H - 2, through: 0, by: -1) { if rows[y + 1] != rows[y] { below[y] = rows[y + 1]; deep[y] = 0 } else { below[y] = below[y + 1]; deep[y] = deep[y + 1] + 1 } }
    for y in 0..<H { let r = rows[y], next = far[y] <= deep[y] ? above[y] : below[y], own = depth(r, x, y), its = (next - r) % 2 == 0 ? own : depth(next, x, y)
        near[y * W + x] = r % 2 == 1 ? own : its; other[y * W + x] = r % 2 == 1 ? its : own }
}
var out = [UInt8](repeating: 255, count: W * H * 4)
for k in row.indices { out[k * 4] = UInt8((row[k] / 5 * 60).rounded() * 4); out[k * 4 + 1] = UInt8((near[k] * 30).rounded() * 8); out[k * 4 + 2] = UInt8((other[k] * 30).rounded() * 8) }
let c = CGContext(data: &out, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
try! NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[2]))
