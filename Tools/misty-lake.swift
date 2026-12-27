// The pictures Misty Lake is made from, out of one photograph: "Fog Lake" by Sergei Gussev, stocksnap.io/photo/fog-lake-8TMXNMEQXJ (CC0).
//
//   swiftc -O Tools/misty-lake.swift -o /tmp/misty-lake && /tmp/misty-lake photo.jpg pics
//
//   MistHill.jpg    the far shore with the fog taken off it, from above the hill down to the water's edge, 2560 wide
//   MistDepth.jpg   how much fog stood before each place (0 none, white all of it; its root): how far back it is, for the shader's cloud to go by
//   MistLamps.png   the light behind the glass of the houses' own windows, and the road's lamps (red), what those fall on (green), what of a room's light falls on its own sill and reveal (blue); all as roots
//   MistOwners.png  which window or lamp a place is nearest to (red, 0 far from all), and how white it burns (green: 0 amber, 200 white, 255 a television)
//   MistCloud.jpg   a tile of cloud, MistRipple.jpg a tile of ripples (how they lean towards you)
import AppKit
let words = CommandLine.arguments, source = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: words[1])))!.cgImage!, sRGB = CGColorSpace(name: CGColorSpace.sRGB)!, grey = CGColorSpace(name: CGColorSpace.genericGrayGamma2_2)!
let PW = source.width, PH = source.height
var px = [UInt8](repeating: 0, count: PW * PH * 4)
CGContext(data: &px, width: PW, height: PH, bitsPerComponent: 8, bytesPerRow: PW * 4, space: sRGB, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!.draw(source, in: CGRect(x: 0, y: 0, width: PW, height: PH))
typealias V = SIMD3<Float>
func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(1, max(0, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
let toLinear = (0..<256).map { pow(Float($0) / 255, 2.2) }
func byte(_ v: Float) -> UInt8 { UInt8(min(255, max(0, (v * 255).rounded()))) }
func coded(_ v: Float) -> UInt8 { byte(pow(min(1, max(0, v)), 1 / 2.2)) }

// Taken off it: the sign on its post, the two people on the jetty and three white vans. What lies left and right of each goes there.
struct Patch { var x: Int, y: Int, w: Int, h: Int }
for p in [Patch(x: 2356, y: 1586, w: 21, h: 26), Patch(x: 1232, y: 1719, w: 16, h: 20), Patch(x: 1279, y: 1719, w: 15, h: 18), Patch(x: 2398, y: 1560, w: 28, h: 15), Patch(x: 2428, y: 1558, w: 48, h: 17), Patch(x: 2400, y: 1655, w: 36, h: 24)] {
    for y in p.y..<(p.y + p.h) { for x in p.x..<(p.x + p.w) { let f = Float(x - p.x) / Float(p.w), edge = min(1, min(min(Float(x - p.x), Float(p.x + p.w - 1 - x)), min(Float(y - p.y), Float(p.y + p.h - 1 - y))) / 2)
        // (From a stretch each side, not one column: no smear.)
        let l = p.x - 1 - (x - p.x) % 9, r = p.x + p.w + (p.x + p.w - 1 - x) % 9
        for c in 0..<3 { let k = (y * PW + x) * 4 + c, v = Float(px[(y * PW + l) * 4 + c]) * (1 - f) + Float(px[(y * PW + r) * 4 + c]) * f; px[k] = UInt8(Float(px[k]) * (1 - edge) + v * edge) } } } }

// The cut: 2800 of the photograph's points across, shown 2560 wide. The water's edge is one level line in it.
let X0 = 700, CW = 2800, W = 2560, scale = Float(CW) / Float(W), above = 604
var edges: [(Float, Float)] = []
for x in stride(from: X0, to: X0 + CW, by: 20) { var best: (Float, Int) = (0, 1785); for y in 1762..<1806 { var d: Float = 0; for i in 0..<20 { for j in 0..<4 { d += toLinear[Int(px[((y + j) * PW + x + i) * 4 + 1])] - toLinear[Int(px[((y - 1 - j) * PW + x + i) * 4 + 1])] } }; if d > best.0 { best = (d, y) } }; edges.append((Float(x + 10), Float(best.1))) }
func line(_ e: [(Float, Float)]) -> (Float, Float) { let n = Float(e.count), mx = e.reduce(0) { $0 + $1.0 } / n, my = e.reduce(0) { $0 + $1.1 } / n; var u: Float = 0, v: Float = 0; for p in e { u += (p.0 - mx) * (p.1 - my); v += (p.0 - mx) * (p.0 - mx) }; return (u / v, my - u / v * mx) }
var shore = line(edges); for _ in 0..<5 { shore = line(edges.filter { abs($0.1 - shore.0 * $0.0 - shore.1) < 5 }) }
print("shore", shore, "at", shore.0 * Float(X0) + shore.1, shore.0 * Float(X0 + CW) + shore.1)
let H = Int(Float(above) / scale)
func across(_ x: Float) -> Float { (x - Float(X0)) / scale }
func down(_ x: Float, _ y: Float) -> Float { Float(H) + (y + 2 - (shore.0 * x + shore.1)) / scale }
var raw = [V](repeating: V(), count: W * H)
for y in 0..<H { for x in 0..<W { let sx = Float(X0) + (Float(x) + 0.5) * scale, sy = shore.0 * sx + shore.1 - 2 + (Float(y - H) + 0.5) * scale, fx = sx - 0.5, fy = sy - 0.5, ix = Int(fx), iy = Int(fy), tx = fx - Float(ix), ty = fy - Float(iy)
    func at(_ x: Int, _ y: Int) -> V { let k = (y * PW + x) * 4; return V(toLinear[Int(px[k])], toLinear[Int(px[k + 1])], toLinear[Int(px[k + 2])]) }
    raw[y * W + x] = (at(ix, iy) * (1 - tx) + at(ix + 1, iy) * tx) * (1 - ty) + (at(ix, iy + 1) * (1 - tx) + at(ix + 1, iy + 1) * tx) * ty } }

func boxed(_ s: [Float], _ r: Int) -> [Float] { var t = s, o = s
    for y in 0..<H { var sum: Float = 0; for x in -r...r { sum += s[y * W + min(W - 1, max(0, x))] }; for x in 0..<W { t[y * W + x] = sum / Float(2 * r + 1); sum += s[y * W + min(W - 1, x + r + 1)] - s[y * W + max(0, x - r)] } }
    for x in 0..<W { var sum: Float = 0; for y in -r...r { sum += t[min(H - 1, max(0, y)) * W + x] }; for y in 0..<H { o[y * W + x] = sum / Float(2 * r + 1); sum += t[min(H - 1, y + r + 1) * W + x] - t[max(0, y - r) * W + x] } }
    return o }
func least(_ s: [Float], _ r: Int) -> [Float] { var t = s, o = s
    for y in 0..<H { for x in 0..<W { var m = s[y * W + x]; for i in max(0, x - r)...min(W - 1, x + r) { m = min(m, s[y * W + i]) }; t[y * W + x] = m } }
    for y in 0..<H { for x in 0..<W { var m = t[y * W + x]; for j in max(0, y - r)...min(H - 1, y + r) { m = min(m, t[j * W + x]) }; o[y * W + x] = m } }
    return o }
/// `p` smoothed, but with the edges of `g`.
func guided(_ g: [Float], _ p: [Float], _ r: Int, _ e: Float) -> [Float] { let mg = boxed(g, r), mp = boxed(p, r), gg = boxed(zip(g, g).map(*), r), gp = boxed(zip(g, p).map(*), r); var A = g, B = g
    for k in g.indices { A[k] = (gp[k] - mg[k] * mp[k]) / (gg[k] - mg[k] * mg[k] + e); B[k] = mp[k] - A[k] * mg[k] }; A = boxed(A, r); B = boxed(B, r); return g.indices.map { A[$0] * g[$0] + B[$0] } }

// How much of each place is fog: what its darkest leaves are lit by, against the cloud's own light.
let fog = V(0.500, 0.520, 0.625), light = raw.map { 0.30 * $0.x + 0.59 * $0.y + 0.11 * $0.z }
var veil = boxed(least(boxed(raw.map { min($0.x / fog.x, min($0.y / fog.y, $0.z / fog.z)) }, 1), 13), 9)
veil = guided(light, veil, 26, 0.0006).map { min(0.93, max(0, $0 * 0.94)) }
var hill = raw
let calm = (0..<3).map { c in boxed(boxed(raw.map { $0[c] }, 2), 2) }, calmer = (0..<3).map { c in boxed(boxed(raw.map { $0[c] }, 5), 5) }
for k in raw.indices { let t = max(0.10, 1 - veil[k]), rough = smooth(0.62, 0.30, t), lost = smooth(0.30, 0.14, t); let soft = V(calm[0][k], calm[1][k], calm[2][k]), softer = V(calmer[0][k], calmer[1][k], calmer[2][k])
    var i = raw[k] + (soft - raw[k]) * rough * 0.75; i += (softer - i) * lost; let j = (i - fog * (1 - t)) / t; hill[k] = V(max(0.004, j.x), max(0.005, j.y), max(0.006, j.z)) }
// Where the cloud had the hill whole, its woods go on: those of the slope on the right, once each way round.
let bx = Int(across(2960)), bw = Int(480 / scale), by = Int(down(3200, 1426)), bh = Int(120 / scale)
func wood(_ x: Int, _ y: Int) -> V { func fold(_ v: Int, _ n: Int) -> Int { let m = ((v % (2 * n)) + 2 * n) % (2 * n); return m < n ? m : 2 * n - 1 - m }; return hill[min(H - 1, by + fold(y, bh)) * W + min(W - 1, bx + fold(x + (y / 90) * 57, bw))] }
let whole = hill
for y in 0..<H { for x in 0..<W { let k = y * W + x, t = 1 - veil[k], gone = smooth(0.42, 0.22, t); if gone > 0 { hill[k] = whole[k] + (wood(x, y) * 0.8 - whole[k]) * gone } } }

// The houses' windows. Each is a box round a pane that can be made out in the photograph (its left, top, right and
// bottom edge, in points of it); what is lit is not the box but the glass found in it: what is as dark as its darkest
// part and not as light as the wall round it, so frames, bars, rails, leaves and sills stay before the light as they are.
// "p" is one whose curtain or blind is lighter than what is round it: there it is the pale part that is lit.
// (Then how bright a room it is, 0 to 1, and how white its lamp, 0 amber, 1 white, 2 a television, where that is not left to chance.)
// "a" is one more pane of the same room as the one before it: one lamp lights both.
struct Pane { var x0: Float, y0: Float, x1: Float, y1: Float, much: Float?, tone: Float?, pale = false, more = false }
func g(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ much: Float? = nil, _ tone: Float? = nil) -> Pane { Pane(x0: a, y0: b, x1: c, y1: d, much: much, tone: tone) }
func p(_ a: Float, _ b: Float, _ c: Float, _ d: Float, _ much: Float? = nil, _ tone: Float? = nil) -> Pane { Pane(x0: a, y0: b, x1: c, y1: d, much: much, tone: tone, pale: true) }
func a(_ a: Float, _ b: Float, _ c: Float, _ d: Float) -> Pane { Pane(x0: a, y0: b, x1: c, y1: d, much: nil, tone: nil, more: true) }
let houses: [[Pane]] = [
    [g(1426.5,1384.5,1430.5,1391), g(1438,1384,1442,1391), g(1457.5,1384,1464,1391,0.25,2), g(1472.8,1384,1475.8,1400), g(1485,1385,1491,1392)],
    [g(1416.5,1413.5,1432,1422), g(1439,1413.5,1447,1425), g(1453.8,1412.5,1457.5,1420.5), g(1470,1417,1477,1424), g(1373.3,1418.5,1377.3,1425), a(1379.3,1418,1382.5,1422), g(1361,1435,1366,1440.5), g(1375.5,1433.5,1384.5,1441), g(1401,1438.5,1409,1447), g(1417,1431,1426,1437), g(1434,1426,1440,1437)],
    [g(1562,1383.5,1567.3,1392), g(1569.5,1383.5,1577,1392), g(1579.5,1383.5,1586.5,1392), g(1588.5,1383.5,1595,1392), g(1583,1400,1589,1407.5), g(1607,1384,1611,1392)],
    [g(1289,1447,1292,1454)], [g(1287.5,1498,1296,1505)],
    [g(1653,1485,1659,1493.5), g(1641,1470,1645.5,1479)], [g(1586.5,1470.5,1590.5,1474.5,0.35,0.3), g(1595,1469,1598.5,1473,0.10,0.1)],
    [g(1543.5,1504,1547,1511.5), g(1551,1527,1557.5,1533), g(1587,1527,1598,1534), g(1615.5,1528,1623,1534.5), g(1634.5,1529,1645,1536.5)],
    [g(1740,1480,1745,1483), a(1745.5,1480,1750,1483), g(1786,1480,1795,1489.5)], [g(1864,1499,1868.5,1502), g(1864.5,1518.5,1868.5,1524)],
    [g(1895,1385,1897.5,1391.5), g(1904.7,1384,1908,1397), g(1921,1385,1927,1391)], [g(1866,1362,1868.5,1372,0.18,0.3)],
    [g(1952,1417,1961,1421), g(1952,1434,1961,1440), g(1985,1401,1989,1404.5)],
    [g(2034,1380,2038.5,1385)],
    [g(2102.5,1457.5,2107.5,1463.5), g(2118,1457.5,2123,1463.5), g(2050.5,1459,2053.5,1466)],
    [g(2151,1450,2157,1457), g(2154.5,1467.5,2163,1474), g(2170,1451,2178,1458), a(2181,1451,2185,1458), g(2200.5,1450,2208,1459), g(2173,1468,2188,1475), g(2195,1469,2212,1481,0.40,0.2), a(2212,1470,2221,1482)],
    [g(2126.5,1548,2131,1556), g(2148,1548.5,2157,1556), g(2163.5,1549,2173,1556.5,0.22,2), g(2178,1549,2188,1557), g(2150,1568,2156,1576), g(2182.5,1569,2188.5,1577), g(2110,1549,2114,1557), g(2124,1568.5,2130,1572)], [g(2212,1573,2215,1580)],
    [p(2331.5,1382.5,2346,1390,0.28,0.4)],
    [g(2501.5,1492.5,2504.5,1503.5), g(2501,1510,2504,1520), a(2506,1510,2510.5,1520), a(2512.5,1510,2518,1520), a(2519.5,1510,2524,1520), g(2447,1509,2451,1519,0.20,0.2), a(2454,1509,2458,1519), g(2468,1494,2478,1505)],
    [g(2302.5,1532,2304.5,1536), g(2313.5,1532,2315.5,1535.5), g(2323.5,1531.5,2326,1535), g(2333.5,1530.5,2336,1535), g(2298,1543,2301,1551.5), g(2308.5,1543,2312,1551), g(2319,1542,2322,1550.5), g(2341,1541,2355.5,1559,0.5,0.3), g(2372.5,1546,2378.5,1560), a(2382.5,1545,2388,1560)],
    [g(2636,1481,2654.5,1488.5), g(2662,1482,2665.5,1486.5), g(2651,1461,2653.5,1471)], [g(2568,1571.5,2572,1578)],
    [p(1081,1618.5,1095,1632), p(1038,1631.5,1044.5,1640)], [g(1353.5,1643,1361,1653.5), g(1376,1642.5,1389,1664,0.55,0.35)],
    [g(1612.8,1652,1620.5,1668,0.50,0.35), a(1622,1652,1629.5,1667), a(1632.5,1651,1640.5,1671), a(1643,1652,1649,1669), a(1652,1652,1658,1668)],
    [g(1035,1713.5,1043,1721.5)], [g(799,1631.5,808.5,1639)],
    [g(1757,1589,1760,1598), g(1773.5,1589,1778,1598), g(1780,1566,1799,1575.5)],
    [g(2206.5,1616.5,2209,1625), a(2210.3,1616.5,2212.7,1625), g(2174.5,1639,2178.3,1650.5), a(2181,1639,2191.5,1650.5), a(2194.5,1638,2200,1650.5), g(2234,1641,2240,1647), g(2243,1641,2250,1650), g(2246,1603.5,2250,1608.5)],
    [g(2276.5,1650.5,2282,1660), a(2276.5,1661.5,2282,1669.5), g(2317,1651,2324,1668,0.4,0.2)],
    [g(2871,1546,2874.5,1551), g(2882,1544,2888,1551), g(2946.5,1552,2952,1559,0.22,2), g(2961.5,1552,2967.5,1559), g(2908.5,1569,2914.5,1576.5), g(2923,1568,2930,1575), g(2941,1570,2947.5,1583), g(2955,1570,2961,1576), a(2955,1577,2960,1583)],
    [g(3065,1595,3069.5,1607), g(3112,1577,3115,1585)]]
/// The lamps on the posts by the road, as the photograph has them, and how far each reaches.
let posts: [(Float, Float, Float)] = [(1092.5,1671.5,20),(1114,1673.5,20),(1201,1653,24),(2524,1658,26),(3000,1530.5,24)]

/// The photograph's own light at a place of it, between its points too (Catmull and Rom's curve), as the eye has it.
let seen = (0..<(PW * PH)).map { k in (0.30 * Float(px[k * 4]) + 0.59 * Float(px[k * 4 + 1]) + 0.11 * Float(px[k * 4 + 2])) / 255 }
func looked(_ x: Float, _ y: Float) -> Float { let u = x - 0.5, v = y - 0.5, i = Int(floor(u)), j = Int(floor(v)), f = u - floor(u), h = v - floor(v)
    func w(_ t: Float) -> SIMD4<Float> { SIMD4(((-0.5 * t + 1) * t - 0.5) * t, (1.5 * t - 2.5) * t * t + 1, ((-1.5 * t + 2) * t + 0.5) * t, (0.5 * t - 0.5) * t * t) }
    let p = w(f), q = w(h); var s: Float = 0; for b in 0..<4 { for c in 0..<4 { s += p[c] * q[b] * seen[(j + b - 1) * PW + i + c - 1] } }; return s }
func own(_ a: Float, _ b: Float, _ k: Float) -> Float { let v = sin(a * 12.9898 + b * 78.233 + k * 37.719) * 43758.5453; return v - floor(v) }
var glass = [Float](repeating: 0, count: W * H), fall = glass, spill = glass, plain = glass, nearest = [Float](repeating: 1e9, count: W * H), owner = [(UInt8, UInt8)](repeating: (0, 0), count: W * H), number = 0, dropped: [Pane] = []
func belong(_ x: Int, _ y: Int, _ d: Float, _ o: (UInt8, UInt8)) { if x >= 0, y >= 0, x < W, y < H, d < nearest[y * W + x] { nearest[y * W + x] = d; owner[y * W + x] = o } }
func pour(_ x: Float, _ y: Float, _ reach: Float, _ much: Float) { let cx = across(x), cy = down(x, y), r = reach / scale * 1.5
    for v in max(0, Int(cy - r))..<min(H, Int(cy + r) + 1) { for u in max(0, Int(cx - r))..<min(W, Int(cx + r) + 1) { // (More falls below a lamp than above it.)
        let dx = Float(u) - cx, dy = (Float(v) - cy) * (Float(v) < cy ? 1.9 : 0.95), d = (dx * dx + dy * dy).squareRoot() / r; if d < 1 { let k = v * W + u, g = much * (1 / (1 + 9 * d * d) - 0.1) / 0.9 * (1 - d); fall[k] = 1 - (1 - fall[k]) * (1 - g) } } } }
for (h, house) in houses.enumerated() { var first = house[0], room0 = SIMD4<Float>(), panes = 0, begun = false
    for (i, w) in house.enumerated() {
    if !w.more { first = w; begun = false; let same = [w] + house[(i + 1)...].prefix { $0.more }; panes = same.count; room0 = SIMD4(same.map(\.x0).min()!, same.map(\.y0).min()!, same.map(\.x1).max()!, same.map(\.y1).max()!) }
    // How light the wall is round the box, and how dark the glass in it.
    var ring: [Float] = [], inner: [Float] = []; for y in stride(from: w.y0 - 4, through: w.y1 + 4, by: 0.5) { for x in stride(from: w.x0 - 4, through: w.x1 + 4, by: 0.5) { let far = max(max(w.x0 - x, x - w.x1), max(w.y0 - y, y - w.y1)); if far > 1 { ring.append(looked(x, y)) } else if far < 0 { inner.append(looked(x, y)) } } }
    ring.sort(); inner.sort(); let wall = w.pale ? ring[ring.count / 4] : ring[ring.count * 7 / 10], deepest = w.pale ? inner[inner.count * 9 / 10] : inner[inner.count / 8], contrast = abs(wall - deepest) / max(wall, deepest)
    let x0 = Int(across(w.x0)) - 3, x1 = Int(across(w.x1)) + 4, y0 = Int(down(w.x0, w.y0)) - 3, y1 = Int(down(w.x1, w.y1)) + 4
    var found = [Float](repeating: 0, count: (x1 - x0) * (y1 - y0)), area: Float = 0
    for y in y0..<y1 { for x in x0..<x1 { var sum: Float = 0
        for j in 0..<4 { for i in 0..<4 { let sx = Float(X0) + (Float(x) + (Float(i) + 0.5) / 4) * scale, sy = shore.0 * sx + shore.1 - 2 + (Float(y - H) + (Float(j) + 0.5) / 4) * scale, far = max(max(w.x0 - sx, sx - w.x1), max(w.y0 - sy, sy - w.y1)); if far > 1 { continue }
            sum += (w.pale ? smooth(0.0, 0.8, (looked(sx, sy) * 2 + looked(sx - 1, sy) + looked(sx + 1, sy) + looked(sx, sy - 1) + looked(sx, sy + 1) - 6 * wall) / (deepest - wall) / 6) : smooth(0.30, 0.74, (wall - looked(sx, sy)) / (wall - deepest))) * smooth(1, 0, far) } }
        found[(y - y0) * (x1 - x0) + x - x0] = sum / 16; area += sum / 16 } }
    let good = contrast > (w.pale ? 0.12 : 0.17) && area > 2.5 && (w.pale ? deepest > wall : deepest < wall)
    print(String(format: "house %2d  %6.1f %6.1f  wall %.2f glass %.2f contrast %.2f area %5.1f of %5.1f  %@%@", h, w.x0, w.y0, wall, deepest, contrast, area, (w.x1 - w.x0) * (w.y1 - w.y0) / scale / scale, good ? "" : "DROPPED", w.more ? "same room" : "")); if !good { dropped.append(w); continue }
    if !begun { number += 1; begun = true }
    // The room behind it: a lamp somewhere in it, a blind let down part of the way, a curtain drawn half across; through a wide one, what stands in it.
    let r = (0..<9).map { own(first.x0, first.y0, Float($0)) }, lampX = r[0] * 1.4 - 0.2, lampY = 0.15 + 0.6 * r[1], wide = (room0.z - room0.x) / scale, tall = (room0.w - room0.y) / scale, kind = panes > 1 ? 1 : r[2], much = first.much ?? 0.07 + 0.93 * pow(r[3], 2.4), big = wide > 8.5 && tall > 6.5
    let blind = tall > 6 && kind < 0.36 ? 0.25 + 0.45 * r[4] : 0, drawn = !big && wide > 4.4 && kind > 0.36 && kind < 0.70 ? 0.3 + 0.35 * r[4] : 0, tone = first.tone ?? (r[5] > 0.95 ? 1.0 : min(0.78, 0.50 * r[5] + 0.45 * much)), o = (UInt8(number), tone > 1.5 ? 255 : UInt8(tone * 200))
    for y in y0..<y1 { for x in x0..<x1 { let f = found[(y - y0) * (x1 - x0) + x - x0]; if x < 0 || y < 0 || x >= W || y >= H { continue }
        let u = (Float(x) + 0.5 - across(room0.x)) / wide, v = (Float(y) + 0.5 - down(w.x0, room0.y)) / tall, k = y * W + x, dx = (u - lampX) * min(1, wide / 7), dy = (v - lampY) * min(1, tall / 7)
        var room = 0.24 + 0.76 / (1 + 5.5 * (dx * dx + dy * dy)); room *= 1 - 0.45 * smooth(0.40, 0.0, v)
        if big { let left = 0.12 + 0.24 * r[4], right = 1 - 0.08 - 0.28 * r[6], cloth = max(smooth(left + 0.04, left - 0.04, u), smooth(right - 0.04, right + 0.04, u)), stands = 0.76 + 0.13 * sin(u * 5.0 + r[7] * 6) * sin(u * 9.0 + r[8] * 6)
            room = room * (1 - 0.62 * smooth(stands - 0.05, stands + 0.05, v)) * (1 - cloth) + cloth * (0.20 + 0.07 * sin(u * wide * 2.1 + r[1] * 6)) * (0.6 + 0.4 * smooth(0, 0.6, v)) }
        if blind > 0 { room *= 0.06 + 0.94 * smooth(blind - 0.06, blind + 0.06, v) }
        if drawn > 0 { let from = r[6] < 0.5 ? u : 1 - u; room *= from < drawn ? 0.30 : 1 }
        glass[k] = max(glass[k], f * room * much); plain[k] = max(plain[k], f); if f > 0.02 { belong(x, y, 0, o) } } }
    // What leaves by it lights its own sill and reveal, a little below it more than above.
    for y in max(0, y0 - 3)..<min(H, y1 + 6) { for x in max(0, x0 - 3)..<min(W, x1 + 3) { var sum: Float = 0
        for b in y0..<y1 { for a in x0..<x1 { let f = found[(b - y0) * (x1 - x0) + a - x0]; if f < 0.02 { continue }; let dx = Float(x - a), dy = Float(y - b) * (y > b ? 0.6 : 1.5), d = dx * dx + dy * dy; if d < 9 { sum += f * (1 - d / 9) * (1 - d / 9) } } }
        let k = y * W + x, i = (y >= y0 && y < y1 && x >= x0 && x < x1) ? found[(y - y0) * (x1 - x0) + x - x0] : 0; spill[k] = max(spill[k], min(1, sum / 9) * (1 - i) * much) } }
    let cx = (across(w.x0) + across(w.x1)) / 2, cy = (down(w.x0, w.y0) + down(w.x1, w.y1)) / 2, halfW = (w.x1 - w.x0) / scale / 2, halfH = (w.y1 - w.y0) / scale / 2; for y in Int(cy) - 46..<Int(cy) + 47 { for x in Int(cx) - 46..<Int(cx) + 47 { let d = max(0, max(abs(Float(x) - cx) - halfW, abs(Float(y) - cy) - halfH)); if d < 40 { belong(x, y, 0.5 + d, o) } } } } }
for (i, p) in posts.enumerated() { pour(p.0, p.1, p.2, 0.7); let q = Int(p.2 / scale * 1.5), cx = across(p.0), cy = down(p.0, p.1)
    for b in -q...q { for a in -q...q { let d = hypot(Float(a), Float(b)); if d < Float(q) { belong(Int(cx) + a, Int(cy) + b, 0.4 + 0.25 * d, (UInt8(249 - i), 90)) } } }
    for y in Int(cy) - 3...Int(cy) + 3 { for x in Int(cx) - 3...Int(cx) + 3 { let dx = (Float(x) + 0.5 - cx) / 1.5, dy = (Float(y) + 0.5 - cy) / 1.0, d = dx * dx + dy * dy; glass[y * W + x] = max(glass[y * W + x], 0.9 * smooth(1.6, 0.4, d)) } } }
print("rooms", number, "dropped", dropped.count, "houses", houses.count)
// (Where the hill was smoothed because the fog had it, so is the light in it.)
let once = boxed(glass, 1); for k in glass.indices { glass[k] += (once[k] - glass[k]) * smooth(0.62, 0.30, max(0.10, 1 - veil[k])) * 0.75 }

let folder = URL(fileURLWithPath: words[2])
func save(_ data: [UInt8], _ w: Int, _ h: Int, _ name: String, colour: Bool, quality: Double?) { var data = data
    let c = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * (colour ? 4 : 1), space: colour ? sRGB : grey, bitmapInfo: colour ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.none.rawValue)!, rep = NSBitmapImageRep(cgImage: c.makeImage()!)
    try! rep.representation(using: quality == nil ? .png : .jpeg, properties: quality.map { [.compressionFactor: $0] } ?? [:])!.write(to: folder.appendingPathComponent(name)) }
save(hill.flatMap { [coded($0.x), coded($0.y), coded($0.z), 255] }, W, H, "MistHill.jpg", colour: true, quality: 0.80)
let dw = W / 2, dh = H / 2
save((0..<(dw * dh)).map { k in let x = k % dw * 2, y = k / dw * 2, v = (veil[y * W + x] + veil[y * W + x + 1] + veil[(y + 1) * W + x] + veil[(y + 1) * W + x + 1]) / 4; return byte((-log(1 - v) / 2.7).squareRoot()) }, dw, dh, "MistDepth.jpg", colour: false, quality: 0.80)
save((0..<(W * H)).flatMap { [byte(glass[$0].squareRoot()), byte(fall[$0].squareRoot()), byte(spill[$0].squareRoot()), 255] }, W, H, "MistLamps.png", colour: true, quality: nil)
save((0..<(dw * dh)).flatMap { k -> [UInt8] in let o = owner[(k / dw * 2) * W + k % dw * 2]; return [o.0, o.1, 0, 255] }, dw, dh, "MistOwners.png", colour: true, quality: nil)

// A tile of cloud: soft heaps, drawn out into wisps by a slow turning of the air (each point is looked up where the wind has it from).
let N = 512
func lattice(_ n: Int, _ s: UInt64) -> [Float] { var r = s &* 7919 &+ 13; return (0..<(n * n)).map { _ in r = r &* 6364136223846793005 &+ 1442695040888963407; return Float(r >> 40) / Float(1 << 24) } }
func sampled(_ l: [Float], _ n: Int, _ x: Float, _ y: Float) -> Float { let u = x * Float(n), v = y * Float(n), i = Int(floor(u)), j = Int(floor(v)), f = u - floor(u), g = v - floor(v)
    func w(_ t: Float) -> SIMD4<Float> { let a = 1 - t; return SIMD4(a * a * a, 3 * t * t * t - 6 * t * t + 4, 3 * a * a * a - 6 * a * a + 4, t * t * t) / 6 }; let p = w(f), q = w(g); var s: Float = 0
    for b in 0..<4 { for c in 0..<4 { s += p[c] * q[b] * l[(((j + b - 1) % n + n) % n) * n + ((i + c - 1) % n + n) % n] } }; return s }
let sizes = [3, 6, 12, 24, 48, 96], grids = sizes.enumerated().map { lattice($1, UInt64($0 + 3)) }, turnA = lattice(4, 91), turnB = lattice(4, 92), turnC = lattice(10, 93), turnD = lattice(10, 94)
var cloud = [Float](repeating: 0, count: N * N)
for y in 0..<N { for x in 0..<N { var u = Float(x) / Float(N), v = Float(y) / Float(N)
    let p = sampled(turnA, 4, u, v) - 0.5, q = sampled(turnB, 4, u, v) - 0.5; u += p * 0.34; v += q * 0.20; let r = sampled(turnC, 10, u, v) - 0.5, t = sampled(turnD, 10, u, v) - 0.5; u += r * 0.10; v += t * 0.05
    var s: Float = 0, m: Float = 0.5; for (k, g) in grids.enumerated() { s += m * (sampled(g, sizes[k], u, v) - 0.5); m *= 0.56 }; cloud[y * N + x] = s } }
func spread(_ t: [Float]) -> [Float] { let m = t.reduce(0, +) / Float(t.count), d = (t.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Float(t.count)).squareRoot(); return t.map { ($0 - m) / d } }
save(spread(cloud).map { byte(0.5 + $0 * 0.185) }, N, N, "MistCloud.jpg", colour: false, quality: 0.90)
// A tile of ripples: many small waves, most of them coming towards you, none quite like another.
var seed: UInt64 = 8283132104888605277; func next() -> Float { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Float(seed >> 40) / Float(1 << 24) }
var waves: [(Float, Float, Float, Float)] = []
for _ in 0..<150 { let k = 4 * pow(9, next()), way = (next() + next() + next() - 1.5) * 1.25; let kx = (k * sin(way)).rounded(), ky = (k * cos(way)).rounded(); if kx == 0 && ky == 0 { continue }; let l = hypot(kx, ky); waves.append((kx, ky, next() * 6.2832, ky / l * pow(l, -0.35) * (0.4 + next()))) }
var ripple = [Float](repeating: 0, count: N * N)
DispatchQueue.concurrentPerform(iterations: N) { y in var row = [Float](repeating: 0, count: N); for x in 0..<N { var s: Float = 0; for w in waves { s += w.3 * sin(6.28318 * (w.0 * Float(x) + w.1 * Float(y)) / Float(N) + w.2) }; row[x] = s }; ripple.withUnsafeBufferPointer { b in let to = UnsafeMutablePointer(mutating: b.baseAddress!); for x in 0..<N { to[y * N + x] = row[x] } } }
save(spread(ripple).map { byte(0.5 + $0 * 0.16) }, N, N, "MistRipple.jpg", colour: false, quality: 0.80)

// (With a third word: a look at what was found, over the hill by day.)
if words.count > 3 { var o = (0..<(W * H)).flatMap { k -> [UInt8] in let c = hill[k] * 0.55, f = plain[k]; return [coded(c.x * (1 - f) + 1.0 * f), coded(c.y * (1 - f) + 0.55 * f), coded(c.z * (1 - f) + 0.02 * f), 255] }
    for w in dropped { let x0 = Int(across(w.x0)), x1 = Int(across(w.x1)), y0 = Int(down(w.x0, w.y0)), y1 = Int(down(w.x1, w.y1)); for y in y0...y1 { for x in x0...x1 where y == y0 || y == y1 || x == x0 || x == x1 { let k = (y * W + x) * 4; o[k] = 255; o[k + 1] = 0; o[k + 2] = 90 } } }
    save(o, W, H, "../look/" + words[3], colour: true, quality: nil) }
