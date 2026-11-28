import SwiftUI

// MARK: - Karaoke scenes
//
// The five backgrounds drawn in code for a song with no music video
// (`KaraokeScene`; nothing licensed, research round2/research-fullscreen-
// footage.md part B). The owner approved the look from the round-two
// renders (round2/scenes/scenes.png); this is that drawing made exact for
// any size, seamless at its loop and cheap enough for a 4K TV every frame
// (round2/build-notes/scenes.md has the construction and the timings).
//
// Every scene is a pure function of time: the same `time` draws the same
// frame, so a paused song shows a still. Every motion turns a whole number
// of times in the scene's `period`, so the scene repeats exactly and shows
// no jump where it wraps. Nothing flashes: lights fade, slowly.

/// One karaoke scene at a moment, filling its frame.
struct KaraokeSceneView: View {
    let scene: KaraokeScene
    /// Seconds; any clock that stops when the song pauses.
    let time: Double
    /// Slows every motion to a near-still (`reduceMotionRate`).
    var reduceMotion = false
    /// Layouts that only change with the size (the skyline, the ridge).
    var cache: KaraokeSceneCache = .shared

    @Environment(\.displayScale) private var displayScale

    /// The frame rate the scenes are made for: their motion is slow, and
    /// 30 fps halves the cost of 60 with no visible difference.
    static let framesPerSecond: Double = 30
    /// How fast time runs under Reduce Motion.
    static let reduceMotionRate = 0.1

    /// Every scene moves, so it needs a frame clock while it is seen.
    static func moves(_ scene: KaraokeScene) -> Bool { true }

    /// Seconds after which the scene repeats exactly. The city's slowest
    /// layer of towers takes four minutes to pass once; the rest a minute.
    static func period(_ scene: KaraokeScene) -> Double {
        scene == .city ? 240 : 60
    }

    /// The time the scene is drawn at, Reduce Motion applied.
    static func sceneTime(_ time: Double, reduceMotion: Bool) -> Double {
        reduceMotion ? time * reduceMotionRate : time
    }

    /// Where in its loop the scene is, 0 up to 1.
    static func loopPhase(_ scene: KaraokeScene, time: Double, reduceMotion: Bool = false) -> Double {
        let p = sceneTime(time, reduceMotion: reduceMotion) / period(scene)
        guard p.isFinite else { return 0 }
        return p - p.rounded(.down)
    }

    var body: some View {
        let u = Self.loopPhase(scene, time: time, reduceMotion: reduceMotion)
        let cache = cache
        switch scene {
        case .city:
            Canvas(opaque: true) { c, size in KaraokeScenePainter.city(&c, size, u, cache) }
        case .rain:
            Canvas(opaque: true) { c, size in KaraokeScenePainter.rain(&c, size, u) }
        case .sea:
            Canvas(opaque: true) { c, size in KaraokeScenePainter.sea(&c, size, u) }
        case .highway:
            GeometryReader { geometry in
                ZStack {
                    Canvas(opaque: true) { c, size in KaraokeScenePainter.highwaySky(&c, size) }
                    soft(size: geometry.size, budget: KaraokeScenePainter.highwayGlowBudget) { c, canvas in
                        KaraokeScenePainter.highwayGlow(&c, canvas, u)
                    }
                    Canvas { c, size in KaraokeScenePainter.highwayLights(&c, size, u) }
                }
            }
        case .aurora:
            GeometryReader { geometry in
                ZStack {
                    Canvas(opaque: true) { c, size in KaraokeScenePainter.auroraSky(&c, size, u) }
                    soft(size: geometry.size, budget: KaraokeScenePainter.auroraGlowBudget) { c, canvas in
                        KaraokeScenePainter.auroraGlow(&c, canvas, u)
                    }
                    .blendMode(.screen)
                    Canvas { c, size in KaraokeScenePainter.auroraRidge(&c, size, cache) }
                }
                .compositingGroup()
            }
        }
    }

    /// A soft layer (a glow under one blur) drawn small and stretched over
    /// `size`, as the colour field is: a blur at native 4K is the costly part.
    private func soft(size: CGSize, budget: Double,
                      _ draw: @escaping (inout GraphicsContext, CGSize) -> Void) -> some View {
        let small = ColourFieldBudget.canvas(points: size, scale: displayScale, budget: budget)
        return Canvas { c, canvas in draw(&c, canvas) }
            .frame(width: small.size.width, height: small.size.height)
            .drawingGroup()
            .scaleEffect(x: small.stretch.width, y: small.stretch.height)
            .frame(width: size.width, height: size.height)
    }
}

/// What the scenes keep between frames: layouts that depend only on the
/// size, built once per size. Shared, so every frame (and every renderer)
/// finds them; it holds the last few sizes only.
final class KaraokeSceneCache: @unchecked Sendable {
    static let shared = KaraokeSceneCache()

    /// One layer of towers, laid out twice side by side so a single fill
    /// shifted by up to one tile covers the screen.
    struct TowerLayer {
        var towers: Path
        var warm: Path
        var cool: Path
        /// Windows that fade slowly in and out, in tile coordinates.
        var fading: [(rect: CGRect, warm: Bool, seed: Int)]
        /// The width after which the layer repeats.
        var tile: CGFloat
    }

    private let lock = NSLock()
    private var cities: [(CGSize, [TowerLayer])] = []
    private var ridges: [(CGSize, Path)] = []
    private static let keep = 3

    init() {}

    func city(_ size: CGSize) -> [TowerLayer] {
        lock.lock(); defer { lock.unlock() }
        if let hit = cities.first(where: { $0.0 == size }) { return hit.1 }
        let layers = (0..<3).map { KaraokeScenePainter.towerLayer($0, size: size) }
        cities.insert((size, layers), at: 0)
        if cities.count > Self.keep { cities.removeLast() }
        return layers
    }

    func ridge(_ size: CGSize) -> Path {
        lock.lock(); defer { lock.unlock() }
        if let hit = ridges.first(where: { $0.0 == size }) { return hit.1 }
        let path = KaraokeScenePainter.ridge(size: size)
        ridges.insert((size, path), at: 0)
        if ridges.count > Self.keep { ridges.removeLast() }
        return path
    }
}

/// The drawing itself. `u` is the phase in the scene's loop, 0 up to 1;
/// every size is a share of the height (or the width, for drifts across).
enum KaraokeScenePainter {
    /// The same scatter the approved renders were drawn with.
    static func hash(_ i: Int, _ k: Double = 1) -> Double {
        let v = sin(Double(i) * 12.9898 * k + 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    static func frac(_ x: Double) -> Double { x - x.rounded(.down) }

    static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let k = min(1, max(0, (x - a) / (b - a)))
        return k * k * (3 - 2 * k)
    }

    /// An angle turning `turns` whole times per loop.
    static func angle(_ u: Double, _ turns: Int) -> Double { 2 * .pi * Double(turns) * u }

    static func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

    static func vertical(_ colours: [Color], from y0: CGFloat, to y1: CGFloat) -> GraphicsContext.Shading {
        .linearGradient(Gradient(colors: colours), startPoint: CGPoint(x: 0, y: y0), endPoint: CGPoint(x: 0, y: y1))
    }

    // MARK: City at night

    static let cityShades = [0.16, 0.10, 0.04]
    static let cityCounts = [14, 10, 7]
    /// Whole passes of each layer per loop (240 s): 240, 120 and 60 s each.
    static let cityTurns = [1, 2, 4]
    static let warmWindow = rgb(1, 0.82, 0.5)
    static let coolWindow = rgb(0.6, 0.8, 1)

    static func towerLayer(_ layer: Int, size: CGSize) -> KaraokeSceneCache.TowerLayer {
        let w = Double(size.width), h = Double(size.height)
        let count = cityCounts[layer]
        let bw = w / Double(count - 2)
        let tile = bw * Double(count)
        var towers = Path(), warm = Path(), cool = Path()
        var fading: [(rect: CGRect, warm: Bool, seed: Int)] = []
        for copy in 0..<2 {
            for i in 0..<count {
                let bh = h * (0.25 + 0.35 * hash(i + layer * 31) + 0.1 * Double(layer))
                let rect = CGRect(x: Double(copy) * tile + Double(i) * bw, y: h - bh,
                                  width: bw * (0.7 + 0.25 * hash(i, 3)), height: bh)
                towers.addRect(rect)
                let win = h * 0.012 * Double(3 - layer)
                var row = 0
                var y = rect.minY + win * 2
                while y < h - win * 2 {
                    var col = 0
                    var x0 = rect.minX + win
                    while x0 < rect.maxX - win * 2 {
                        let lit = hash(i * 97 + row * 13 + col + layer * 1000, 1.3)
                        if lit > 0.55 {
                            let isWarm = hash(row + col * 7 + i, 2.1) > 0.3
                            let r = CGRect(x: x0, y: y, width: win, height: win * 1.3)
                            if lit > 0.995 {
                                if copy == 0 { fading.append((r, isWarm, i * 31 + row * 7 + col)) }
                            } else if isWarm {
                                warm.addRect(r)
                            } else {
                                cool.addRect(r)
                            }
                        }
                        x0 += win * 2.2; col += 1
                    }
                    y += win * 2.6; row += 1
                }
            }
        }
        return .init(towers: towers, warm: warm, cool: cool, fading: fading, tile: CGFloat(tile))
    }

    static func city(_ c: inout GraphicsContext, _ size: CGSize, _ u: Double, _ cache: KaraokeSceneCache) {
        let w = size.width, h = size.height
        c.fill(Path(CGRect(origin: .zero, size: size)),
               with: vertical([rgb(0.03, 0.04, 0.12), rgb(0.12, 0.07, 0.22), rgb(0.35, 0.16, 0.25)], from: 0, to: h))
        // Three layers of towers, the nearer ones darker, taller, faster.
        for (layer, tiles) in cache.city(size).enumerated() {
            let shade = cityShades[layer]
            let lights = 0.35 + 0.25 * Double(layer)
            var l = c
            l.translateBy(x: -tiles.tile * CGFloat(frac(Double(cityTurns[layer]) * u)), y: 0)
            l.fill(tiles.towers, with: .color(rgb(shade * 0.8, shade * 0.8, shade * 1.4)))
            l.fill(tiles.warm, with: .color(warmWindow.opacity(lights)))
            l.fill(tiles.cool, with: .color(coolWindow.opacity(lights)))
            // A few windows dim and come back, over a minute or so.
            for f in tiles.fading {
                let k = 0.5 + 0.5 * cos(angle(u, 3 + f.seed % 4) + Double(f.seed))
                let colour = (f.warm ? warmWindow : coolWindow).opacity(lights * (0.2 + 0.8 * k))
                for copy in 0..<2 {
                    l.fill(Path(f.rect.offsetBy(dx: tiles.tile * CGFloat(copy), dy: 0)), with: .color(colour))
                }
            }
        }
        // Out-of-focus street lights in front, drifting left.
        let colours = [rgb(1, 0.7, 0.35), rgb(1, 0.35, 0.5), rgb(0.4, 0.7, 1)]
        let margin = h * 0.09
        for i in 0..<26 {
            let turns = 7 + Int(5 * hash(i, 2))
            let x = CGFloat(frac(hash(i) - Double(turns) * u)) * (w + 2 * margin) - margin
            let y = h * (0.55 + 0.4 * hash(i, 5))
            let r = h * (0.03 + 0.05 * hash(i, 7))
            let col = colours[i % 3]
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                   with: .radialGradient(Gradient(colors: [col.opacity(0.55), col.opacity(0.35), .clear]),
                                         center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
        }
    }

    // MARK: Rain on glass

    /// A disc of radius `r` seen through a blur of `sigma`, as a radial
    /// gradient: the blur of the renders without a full-screen blur pass.
    static func softDisc(_ colour: Color, opacity: Double, r: Double, sigma: Double) -> (Gradient, CGFloat) {
        let reach = r + 2.6 * sigma
        let s = sigma * 2.0.squareRoot()
        let stops = (0...10).map { k -> Gradient.Stop in
            let p = Double(k) / 10
            let d = p * reach
            let v = 0.5 * (erf((r - d) / s) + erf((r + d) / s))
            return .init(color: colour.opacity(opacity * v), location: p)
        }
        return (Gradient(stops: stops), CGFloat(reach))
    }

    static func rain(_ c: inout GraphicsContext, _ size: CGSize, _ u: Double) {
        let w = size.width, h = size.height
        c.fill(Path(CGRect(origin: .zero, size: size)),
               with: vertical([rgb(0.05, 0.08, 0.14), rgb(0.08, 0.12, 0.2)], from: 0, to: h))
        // A street's lights, blurred, seen through a wet window.
        let colours = [rgb(1, 0.55, 0.2), rgb(0.2, 0.8, 0.9), rgb(1, 0.25, 0.45), rgb(1, 0.9, 0.6)]
        for i in 0..<40 {
            let x = w * hash(i) + w * 0.02 * sin(angle(u, 2) + Double(i))
            let y = h * (0.2 + 0.7 * hash(i, 3))
            let r = h * (0.04 + 0.08 * hash(i, 4))
            let pulse = 0.6 + 0.4 * sin(angle(u, 5 + Int(9 * hash(i, 6))) + Double(i))
            let (gradient, reach) = softDisc(colours[i % 4], opacity: 0.5 * pulse, r: r, sigma: h * 0.016)
            c.fill(Path(ellipseIn: CGRect(x: x - reach, y: y - reach, width: 2 * reach, height: 2 * reach)),
                   with: .radialGradient(gradient, center: CGPoint(x: x, y: y), startRadius: 0, endRadius: reach))
        }
        // Drops resting on the glass, and a few running down.
        for i in 0..<160 {
            let x = w * hash(i, 11)
            let r = h * (0.002 + 0.006 * hash(i, 23))
            let runs = hash(i, 13) > 0.85
            let y: CGFloat
            if runs {
                let turns = 8 + Int(16 * hash(i, 17))
                // From above the top until the streak has left the foot.
                y = -2 * r + CGFloat(frac(hash(i, 19) + Double(turns) * u)) * (h * 1.08 + 4 * r)
                c.fill(Path(roundedRect: CGRect(x: x - r * 0.4, y: y - h * 0.08, width: r * 0.8, height: h * 0.08),
                            cornerRadius: r * 0.4), with: .color(.white.opacity(0.10)))
            } else {
                y = h * hash(i, 19)
            }
            c.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r * 1.2, width: 2 * r, height: 2.4 * r)),
                   with: .radialGradient(Gradient(colors: [.white.opacity(0.05), .white.opacity(0.35)]),
                                         center: CGPoint(x: x - r * 0.3, y: y - r * 0.4), startRadius: 0, endRadius: r * 1.3))
        }
    }

    // MARK: Sunset sea

    static func sea(_ c: inout GraphicsContext, _ size: CGSize, _ u: Double) {
        let w = size.width, h = size.height
        let horizon = h * 0.55
        c.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)),
               with: vertical([rgb(0.18, 0.15, 0.4), rgb(0.85, 0.35, 0.35), rgb(1, 0.7, 0.35)], from: 0, to: horizon))
        let sun = CGPoint(x: w * 0.62, y: horizon - h * 0.06 + h * 0.01 * sin(angle(u, 1)))
        c.fill(Path(ellipseIn: CGRect(x: sun.x - h * 0.3, y: sun.y - h * 0.3, width: h * 0.6, height: h * 0.6)),
               with: .radialGradient(Gradient(colors: [rgb(1, 0.95, 0.8), rgb(1, 0.7, 0.4).opacity(0.5), .clear]),
                                     center: sun, startRadius: 0, endRadius: h * 0.3))
        c.fill(Path(ellipseIn: CGRect(x: sun.x - h * 0.07, y: sun.y - h * 0.07, width: h * 0.14, height: h * 0.14)),
               with: .color(rgb(1, 0.96, 0.86)))
        c.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
               with: vertical([rgb(0.55, 0.3, 0.35), rgb(0.08, 0.08, 0.2)], from: horizon, to: h))
        // Glints on the swell, gathered under the sun, each fading in and out.
        let glintColour = rgb(1, 0.85, 0.6)
        for i in 0..<240 {
            let depth = hash(i, 3)
            let glint = max(0, sin(angle(u, 14 + Int(19 * hash(i, 7))) + Double(i) * 1.7))
            let alpha = 0.7 * glint * (1 - depth * 0.6)
            guard alpha > 0.004 else { continue }
            let y = horizon + (h - horizon) * pow(depth, 1.6)
            let spread = w * (0.04 + 0.5 * depth)
            let x = sun.x + spread * (hash(i, 5) * 2 - 1) + w * 0.02 * sin(angle(u, 7) + Double(i))
            let len = w * (0.01 + 0.04 * depth)
            c.fill(Path(CGRect(x: x - len / 2, y: y, width: len, height: h * 0.003 * (1 + depth))),
                   with: .color(glintColour.opacity(alpha)))
        }
    }

    // MARK: Aurora

    /// The glow is drawn at a quarter of a megapixel and stretched.
    static let auroraGlowBudget = 250_000.0

    static func auroraSky(_ c: inout GraphicsContext, _ size: CGSize, _ u: Double) {
        let w = size.width, h = size.height
        c.fill(Path(CGRect(origin: .zero, size: size)),
               with: vertical([rgb(0.01, 0.02, 0.08), rgb(0.03, 0.08, 0.16)], from: 0, to: h))
        for i in 0..<220 {
            let twinkle = 0.5 + 0.5 * sin(angle(u, 10 + Int(19 * hash(i, 3))) + Double(i))
            let r = h * (0.0011 + 0.003 * hash(i, 5))
            c.fill(Path(ellipseIn: CGRect(x: w * hash(i), y: h * 0.7 * hash(i, 2), width: r, height: r)),
                   with: .color(.white.opacity(0.3 + 0.6 * twinkle)))
        }
    }

    static func auroraGlow(_ c: inout GraphicsContext, _ size: CGSize, _ u: Double) {
        let w = size.width, h = size.height
        c.addFilter(.blur(radius: h * 0.025))
        let colours = [rgb(0.2, 1, 0.6), rgb(0.3, 0.8, 1), rgb(0.8, 0.4, 1)]
        for band in 0..<3 {
            var path = Path()
            let base = h * (0.22 + 0.1 * Double(band))
            let steps = 60
            for s in 0...steps {
                let x = w * Double(s) / Double(steps)
                let y = base + h * 0.08 * sin(Double(s) * 0.18 + angle(u, 3) + Double(band) * 1.9)
                    + h * 0.03 * sin(Double(s) * 0.5 - angle(u, 6))
                if s == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            c.stroke(path, with: .color(colours[band].opacity(0.55)), lineWidth: h * (0.09 - 0.02 * Double(band)))
            c.stroke(path, with: .color(colours[band].opacity(0.35)), lineWidth: h * 0.22)
        }
    }

    static func ridge(size: CGSize) -> Path {
        let w = size.width, h = size.height
        var ridge = Path()
        ridge.move(to: CGPoint(x: 0, y: h))
        for s in 0...40 {
            let x = w * Double(s) / 40
            ridge.addLine(to: CGPoint(x: x, y: h * (0.66 + 0.12 * hash(s, 9) + 0.06 * sin(Double(s) * 0.7))))
        }
        ridge.addLine(to: CGPoint(x: w, y: h))
        ridge.closeSubpath()
        return ridge
    }

    static func auroraRidge(_ c: inout GraphicsContext, _ size: CGSize, _ cache: KaraokeSceneCache) {
        c.fill(cache.ridge(size), with: .color(rgb(0.01, 0.02, 0.05)))
    }

    // MARK: Highway

    /// One car's long-exposure trail.
    struct Trail {
        var path: Path
        var white: Bool
        /// Fades in out of the vanishing point.
        var fade: Double
        /// How near its front end is, 0 at the vanishing point to 1.
        var near: Double
    }

    static let highwayWhite = rgb(1, 0.95, 0.85)
    static let highwayRed = rgb(1, 0.18, 0.15)

    /// Eight lanes of ten cars: white coming towards us on the right, red
    /// going away on the left.
    static func trails(_ size: CGSize, _ u: Double) -> [Trail] {
        let w = size.width, h = size.height
        let vanish = CGPoint(x: w * 0.5, y: h * 0.42)
        func at(_ spread: Double, _ k: Double) -> CGPoint {
            CGPoint(x: vanish.x + spread * w * 0.75 * k, y: vanish.y + (h - vanish.y) * k * 1.1)
        }
        var trails: [Trail] = []
        trails.reserveCapacity(80)
        for lane in 0..<8 {
            let spread = (Double(lane) - 3.5) / 3.5
            let towards = lane >= 4
            for car in 0..<10 {
                let start = hash(lane * 17 + car, 3)
                let phase = towards ? frac(start + 11 * u) : frac(start + 7 * u)
                let a = pow(phase, 2.2), b = pow(min(1, phase + 0.18), 2.2)
                var path = Path()
                path.move(to: at(spread, a))
                path.addLine(to: at(spread, b))
                // Out of the vanishing point gently; off the foot of the screen.
                trails.append(Trail(path: path, white: towards, fade: smoothstep(0, 0.12, phase), near: b))
            }
        }
        return trails
    }

    /// The glow around the trails: one blur over all of them, drawn small.
    static let highwayGlowBudget = 250_000.0

    static func highwayGlow(_ c: inout GraphicsContext, _ size: CGSize, _ u: Double) {
        let h = size.height
        c.addFilter(.blur(radius: h * 0.016))
        for trail in trails(size, u) {
            let colour = trail.white ? highwayWhite : highwayRed
            c.stroke(trail.path, with: .color(colour.opacity(0.5 * trail.fade)),
                     style: StrokeStyle(lineWidth: h * (0.0074 + 0.0333 * trail.near), lineCap: .round))
        }
    }

    static func highwaySky(_ c: inout GraphicsContext, _ size: CGSize) {
        c.fill(Path(CGRect(origin: .zero, size: size)),
               with: vertical([rgb(0.02, 0.03, 0.09), rgb(0.1, 0.05, 0.16)], from: 0, to: size.height))
    }

    static func highwayLights(_ c: inout GraphicsContext, _ size: CGSize, _ u: Double) {
        let w = size.width, h = size.height
        for trail in trails(size, u) {
            let colour = trail.white ? highwayWhite : highwayRed
            c.stroke(trail.path, with: .color(colour.opacity(0.85 * trail.fade)),
                     lineWidth: h * (0.00185 + 0.0111 * trail.near))
        }
        // Lamp posts' glow passing overhead.
        let vanish = CGPoint(x: w * 0.5, y: h * 0.42)
        let lamp = rgb(1, 0.75, 0.4)
        for i in 0..<6 {
            let k = frac(Double(i) / 6 + 6 * u)
            let p = CGPoint(x: vanish.x + (i % 2 == 0 ? -1 : 1) * w * 0.9 * k * k, y: vanish.y - h * 0.5 * k * k)
            let r = h * 0.02 + h * 0.15 * k * k
            c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                   with: .radialGradient(Gradient(colors: [lamp.opacity(0.7 * smoothstep(0, 0.1, k)), .clear]),
                                         center: p, startRadius: 0, endRadius: r))
        }
    }
}
