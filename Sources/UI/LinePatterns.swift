import SwiftUI

/// The line patterns: thin, faint white geometry added over the colour field
/// ("Line patterns", and part of Custom Mix), so it reads as light on it and
/// leaves the lyrics clear. They drift slowly and never react to the music;
/// the colour behind them does that.
enum BackgroundStyle: Int, CaseIterable, Identifiable {
    // (Stored by number: a new one goes at the end.)
    case ripples, contours, waveBands, bubbles, orbits, starfield, petals
    case flowField, constellation, hexGrid, moire, perspectiveGrid, fractalTree
    case lowPoly, spiralArms, diagonalRain, circuitry, crosshatch

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .ripples: return "Ripples"
        case .contours: return "Contours"
        case .waveBands: return "Wave Bands"
        case .bubbles: return "Bubbles"
        case .orbits: return "Orbits"
        case .starfield: return "Starfield"
        case .petals: return "Petals"
        case .flowField: return "Flow Field"
        case .constellation: return "Constellation"
        case .hexGrid: return "Hex Grid"
        case .moire: return "Moiré"
        case .perspectiveGrid: return "Perspective Grid"
        case .fractalTree: return "Fractal Tree"
        case .lowPoly: return "Low Poly"
        case .spiralArms: return "Spiral Arms"
        case .diagonalRain: return "Rain"
        case .circuitry: return "Circuitry"
        case .crosshatch: return "Crosshatch"
        }
    }

    /// Seconds between frames, at the least: some drift by a few points a
    /// second and the rest by thirty or so; only the rain falls.
    var slowest: Double {
        switch self {
        case .diagonalRain: return 0
        case .contours, .starfield, .flowField, .constellation, .hexGrid, .lowPoly, .crosshatch: return 1.0 / 20
        default: return 1.0 / 30
        }
    }

    /// The patterns that suit a song's energy (0...1): slow, round ones for a
    /// quiet song, angular, busy ones for a loud one.
    static func suiting(energy: Double) -> [BackgroundStyle] {
        if energy > 0.72 { return [.lowPoly, .spiralArms, .diagonalRain, .circuitry, .crosshatch] }
        if energy > 0.45 { return [.flowField, .constellation, .hexGrid, .moire, .perspectiveGrid, .fractalTree] }
        return [.ripples, .contours, .waveBands, .bubbles, .orbits, .starfield, .petals]
    }
}

/// One pattern over the whole wallpaper, or the strip of it over the menu bar.
struct LinePatternView: View {
    /// The song's: it always draws the same pattern.
    let seed: Int
    /// Seconds of drift, from `VisualClock`.
    let phase: Double
    var style: BackgroundStyle = .constellation
    /// Only the top `height` points of the pattern for a screen of `size`.
    var top: (height: CGFloat, size: CGSize)?

    var body: some View {
        Canvas { context, canvas in
            var sketch = LineSketch(context: context, size: top?.size ?? canvas, time: phase, seed: seed)
            sketch.draw(style)
        }
        .frame(height: top?.height)
        .frame(maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .blendMode(.plusLighter)
        .opacity(0.85)
    }
}

/// A pattern as it is drawn at one moment.
///
/// Lines that are alike and never cross go into one path: a grid of 300 is
/// then one stroke, not 300.
private struct LineSketch {
    var context: GraphicsContext
    let size: CGSize
    let time: Double
    let seed: Int

    private var width: Double { Double(size.width) }
    private var height: Double { Double(size.height) }
    private var middle: CGPoint { CGPoint(x: size.width / 2, y: size.height / 2) }

    mutating func draw(_ style: BackgroundStyle) {
        switch style {
        case .ripples: ripples()
        case .contours: contours()
        case .waveBands: waveBands()
        case .bubbles: bubbles()
        case .orbits: orbits()
        case .starfield: starfield()
        case .petals: petals()
        case .flowField: flowField()
        case .constellation: constellation()
        case .hexGrid: hexGrid()
        case .moire: moire()
        case .perspectiveGrid: perspectiveGrid()
        case .fractalTree: fractalTree()
        case .lowPoly: lowPoly()
        case .spiralArms: spiralArms()
        case .diagonalRain: diagonalRain()
        case .circuitry: circuitry()
        case .crosshatch: crosshatch()
        }
    }

    // MARK: The pen

    /// Value noise, 0...1, the same for the same numbers in every launch
    /// (`Hasher` is seeded anew in each).
    private static func noise(_ a: Int, _ b: Int, _ c: Int) -> Double {
        var x = UInt64(bitPattern: Int64(a &* 73_856_093) ^ Int64(b &* 19_349_663) ^ Int64(c &* 83_492_791))
        x ^= x >> 33
        x = x &* 0xff51_afd7_ed55_8ccd
        x ^= x >> 33
        x = x &* 0xc4ce_b9fe_1a85_ec53
        x ^= x >> 33
        return Double(x % 10_000) / 10_000
    }

    /// This song's `index`th value of the kind `salt`.
    private func noise(_ index: Int, _ salt: Int) -> Double { Self.noise(index, seed, salt) }

    private func stroke(_ path: Path, _ opacity: Double, _ lineWidth: CGFloat) {
        context.stroke(path, with: .color(.white.opacity(opacity)), lineWidth: lineWidth)
    }

    private func fill(_ path: Path, _ opacity: Double) {
        context.fill(path, with: .color(.white.opacity(opacity)))
    }

    private func circle(_ centre: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
    }

    private func around(_ centre: CGPoint, _ angle: Double, _ radius: Double) -> CGPoint {
        CGPoint(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius)
    }

    /// A curve through `y(x)` across the screen.
    private func curve(from start: Double, to end: Double, every step: Double, _ y: (Double) -> Double) -> Path {
        var points: [CGPoint] = []
        points.reserveCapacity(Int((end - start) / step) + 2)
        for x in stride(from: start, through: end, by: step) { points.append(CGPoint(x: x, y: y(x))) }
        return Path { $0.addLines(points) }
    }

    /// Parallel lines right across the screen at `angle`, `spacing` apart,
    /// each moved off its place by `sway`.
    private func hatching(angle: Double, spacing: Double, reach: Double, sway: (Double) -> Double = { _ in 0 }) -> Path {
        let along = CGVector(dx: cos(angle), dy: sin(angle)), half = reach / 2
        return Path { path in
            for offset in stride(from: -half, to: half, by: spacing) {
                let place = offset + sway(offset)
                let x = middle.x - along.dy * place, y = middle.y + along.dx * place
                path.move(to: CGPoint(x: x - along.dx * half, y: y - along.dy * half))
                path.addLine(to: CGPoint(x: x + along.dx * half, y: y + along.dy * half))
            }
        }
    }

    // MARK: Quiet

    /// Rings spreading from three places.
    private func ripples() {
        let furthest = max(width, height) * 0.8
        for source in 0..<3 {
            let centre = CGPoint(x: (0.2 + noise(source, 1) * 0.6) * width, y: (0.2 + noise(source, 2) * 0.6) * height)
            let spread = time * (20 + Double(source) * 7)
            for ring in 0..<14 {
                let radius = (spread + Double(ring) * furthest / 14).truncatingRemainder(dividingBy: furthest)
                let opacity = (1 - radius / furthest) * 0.13
                if opacity > 0.004, radius > 1 { stroke(circle(centre, radius), opacity, 1) }
            }
        }
    }

    /// The lines of a map, warped by a drifting field.
    private func contours() {
        let levels = 22, step = height / Double(levels)
        for level in 0...levels {
            let drift = Double(level) * 0.35 + noise(level, 3) * 6
            stroke(curve(from: -20, to: width + 20, every: 14) { x in
                let long: Double = sin(x * 0.006 + drift + time * 0.22), short: Double = 0.5 * cos(x * 0.013 - drift * 0.7 + time * 0.16)
                let field: Double = long + short
                return Double(level) * step + field * step * 0.75
            }, 0.07, 0.9)
        }
    }

    private func waveBands() {
        let bands = 9
        for band in 0..<bands {
            let base = height * (Double(band) + 0.5) / Double(bands), swell = height * (0.03 + noise(band, 4) * 0.05)
            let frequency = 0.004 + noise(band, 5) * 0.005, turn = time * (0.25 + noise(band, 6) * 0.3) + Double(band)
            stroke(curve(from: 0, to: width, every: 10) { base + swell * sin($0 * frequency + turn) }, 0.10, 1.2)
        }
    }

    private func bubbles() {
        let travel = height + 200
        for bubble in 0..<34 {
            let radius = 5 + noise(bubble, 8) * 34
            let risen = (noise(bubble, 10) * travel + time * (14 + noise(bubble, 9) * 26)).truncatingRemainder(dividingBy: travel)
            let centre = CGPoint(x: noise(bubble, 7) * width + sin(time * 0.5 + Double(bubble)) * 12, y: height + 100 - risen)
            stroke(circle(centre, radius), 0.10, 1)
        }
    }

    private func orbits() {
        let furthest = min(width, height) * 0.72
        for ring in 0..<12 {
            let across = furthest * (0.15 + Double(ring) / 12 * 0.85), tall = across * (0.45 + noise(ring, 11) * 0.5)
            let turn = CGAffineTransform(translationX: middle.x, y: middle.y)
                .rotated(by: time * (0.05 + Double(ring) * 0.012) + noise(ring, 12) * 6)
            let ellipse = Path(ellipseIn: CGRect(x: -across, y: -tall, width: across * 2, height: tall * 2))
            stroke(ellipse.applying(turn), 0.09, 1)
        }
    }

    /// Three depths of stars, the near ones drifting faster.
    private func starfield() {
        for star in 0..<130 {
            let depth = Double(star % 3 + 1)
            let x = (noise(star, 13) * width + time * (4 + depth * 5)).truncatingRemainder(dividingBy: width)
            let twinkle = 0.5 + 0.5 * sin(time * 1.1 + Double(star))
            fill(circle(CGPoint(x: x, y: noise(star, 14) * height), (0.7 + noise(star, 15) * 1.8) * depth * 0.6), 0.10 + 0.18 * twinkle)
        }
    }

    private func petals() {
        let petals = 7 + Int(Self.noise(seed, 1, 16) * 6), spread = 0.36
        for layer in 0..<3 {
            let radius = min(width, height) * 0.42 * (1 - Double(layer) * 0.26), spin = time * (0.05 + Double(layer) * 0.03)
            for petal in 0..<petals {
                let angle = Double(petal) / Double(petals) * 2 * .pi + spin
                stroke(Path { path in
                    path.move(to: middle)
                    path.addQuadCurve(to: around(middle, angle, radius), control: around(middle, angle - spread, radius * 0.6))
                    path.addQuadCurve(to: middle, control: around(middle, angle + spread, radius * 0.6))
                }, 0.07, 0.9)
            }
        }
    }

    // MARK: Middling

    /// Threads following a slowly turning field.
    private func flowField() {
        for thread in 0..<34 {
            var x = noise(thread, 7) * width, y = noise(thread, 8) * height
            var points = [CGPoint(x: x, y: y)]
            for _ in 0..<46 {
                let one: Double = sin(x * 0.0035 + time * 0.10), two: Double = cos(y * 0.0042 - time * 0.08), three: Double = sin((x + y) * 0.0022 + time * 0.05)
                let bearing: Double = one + two + three
                x += cos(bearing * .pi) * 17
                y += sin(bearing * .pi) * 17
                points.append(CGPoint(x: x, y: y))
            }
            stroke(Path { $0.addLines(points) }, 0.05 + noise(thread, 11) * 0.07, 1.1)
        }
    }

    private func constellation() {
        let count = 26, furthest = min(width, height) * 0.62, link = furthest * 0.42
        let stars = (0..<count).map { star -> CGPoint in
            let angle = Double(star) / Double(count) * 2 * .pi + (noise(star, 3) - 0.5) * 0.5 + time * 0.02
            let breath = 1 + sin(time * 0.3 + Double(star)) * 0.03
            return around(middle, angle, furthest * (0.28 + noise(star, 4) * 0.78) * breath)
        }
        for (index, star) in stars.enumerated() {
            for other in stars[(index + 1)...] {
                let distance = hypot(star.x - other.x, star.y - other.y)
                if distance < link { stroke(Path { $0.addLines([star, other]) }, 0.16 * (1 - distance / link), 0.8) }
            }
        }
        for (index, star) in stars.enumerated() { fill(circle(star, 1.4 + noise(index, 9) * 2.2), 0.32) }
    }

    private func hexGrid() {
        let radius = 46.0, across = radius * 1.5, down = radius * 3.0.squareRoot()
        let drift = sin(time * 0.12) * 18
        let corners = (0..<6).map { around(.zero, Double($0) * .pi / 3, radius) }
        for column in -1..<(Int(width / across) + 3) {
            for row in -1..<(Int(height / down) + 3) {
                let centre = CGPoint(x: Double(column) * across + drift, y: Double(row) * down + (column % 2 == 0 ? 0 : down / 2))
                let pulse = 0.5 + 0.5 * sin(time * 0.5 + Double(column) * 0.4 + Double(row) * 0.3)
                stroke(Path { path in
                    path.addLines(corners.map { CGPoint(x: centre.x + $0.x, y: centre.y + $0.y) })
                    path.closeSubpath()
                }, 0.04 + 0.05 * pulse, 0.8)
            }
        }
    }

    /// Two grids of lines at slightly different angles, whose crossings make
    /// bands that drift.
    private func moire() {
        for layer in 0..<2 {
            let turn = time * (layer == 0 ? 0.03 : -0.045) + Double(layer) * 0.12 + Self.noise(layer, seed, 17)
            stroke(hatching(angle: turn, spacing: 15 + Double(layer) * 2.5, reach: max(width, height) * 1.5), 0.045, 0.7)
        }
    }

    private func perspectiveGrid() {
        let horizon = height * 0.42, vanishing = CGPoint(x: width / 2, y: horizon)
        for line in -14...14 {
            let foot = CGPoint(x: width / 2 + Double(line) * width * 0.14, y: height + 40)
            stroke(Path { $0.addLines([foot, vanishing]) }, 0.06, 0.8)
        }
        // Coming towards you, bunched up at the horizon.
        for row in 0..<18 {
            let near = (Double(row) / 18 + time * 0.05).truncatingRemainder(dividingBy: 1)
            let y = horizon + pow(near, 2.4) * (height - horizon + 60)
            stroke(Path { $0.addLines([CGPoint(x: 0, y: y), CGPoint(x: width, y: y)]) }, 0.05 + 0.07 * near, 0.9)
        }
    }

    /// A tree swaying, each generation of branches one path.
    private func fractalTree() {
        let depths = 9, spread = 0.38 + Self.noise(seed, 1, 2) * 0.18
        let sways = (0...depths).map { sin(time * 0.32 + Double($0) * 0.9 + noise($0, 5) * 6) * 0.06 }
        var generations = [Path](repeating: Path(), count: depths + 1)
        func branch(from origin: CGPoint, angle: Double, length: Double, depth: Int) {
            guard depth > 0, length > 2.5 else { return }
            let bearing = angle + sways[depth], end = around(origin, bearing, length)
            generations[depth].addLines([origin, end])
            branch(from: end, angle: bearing - spread, length: length * 0.73, depth: depth - 1)
            branch(from: end, angle: bearing + spread, length: length * 0.73, depth: depth - 1)
        }
        branch(from: CGPoint(x: width / 2, y: height * 1.02), angle: -.pi / 2, length: height * 0.23, depth: depths)
        for depth in 1...depths {
            let thick = Double(depth) / Double(depths)
            stroke(generations[depth], 0.05 + thick * 0.10, 0.5 + thick * 2)
        }
    }

    // MARK: Lively

    private func lowPoly() {
        let columns = 9, rows = 6, cell = CGSize(width: width / Double(columns), height: height / Double(rows))
        func corner(_ i: Int, _ j: Int) -> CGPoint {
            let x = (Self.noise(i, j, seed) - 0.5) * 0.68 + sin(time * 0.15 + Double(i) * 0.6 + Double(j) * 0.45) * 0.16
            let y = (Self.noise(i, j, seed &+ 977) - 0.5) * 0.68 + cos(time * 0.12 + Double(i) * 0.4 + Double(j) * 0.7) * 0.16
            return CGPoint(x: (Double(i) + x) * cell.width, y: (Double(j) + y) * cell.height)
        }
        for j in -1...rows {
            for i in -1...columns {
                let a = corner(i, j), b = corner(i + 1, j), c = corner(i, j + 1), d = corner(i + 1, j + 1)
                for (half, triangle) in [[a, b, c], [b, d, c]].enumerated() {
                    let path = Path { $0.addLines(triangle); $0.closeSubpath() }
                    fill(path, 0.015 + Self.noise(i, j, seed &+ 31 &+ half) * 0.075)
                    stroke(path, 0.045, 0.6)
                }
            }
        }
    }

    private func spiralArms() {
        let furthest = min(width, height) * 0.75, arms = 4 + Int(Self.noise(seed, 2, 18) * 4)
        for arm in 0..<arms {
            let turn = Double(arm) / Double(arms) * 2 * .pi + time * 0.09
            let points = stride(from: 0.2, to: 5.6, by: 0.12).map { along -> CGPoint in
                around(middle, along * 1.5 + turn, furthest * (along / 5.6) * (along / 5.6))
            }
            stroke(Path { $0.addLines(points) }, 0.09, 1.2)
        }
    }

    private func diagonalRain() {
        let slant = CGVector(dx: sin(-0.42), dy: cos(-0.42)), travel = height + 260
        for drop in 0..<70 {
            let length = 30 + noise(drop, 19) * 90
            let fallen = (noise(drop, 22) * travel + time * (90 + noise(drop, 20) * 190)).truncatingRemainder(dividingBy: travel)
            let head = CGPoint(x: noise(drop, 21) * width * 1.3 - width * 0.15, y: fallen - 130)
            let tail = CGPoint(x: head.x + slant.dx * length, y: head.y + slant.dy * length)
            stroke(Path { $0.addLines([head, tail]) }, 0.06 + noise(drop, 23) * 0.09, 1)
        }
    }

    /// Right-angled traces with pads where they turn.
    private func circuitry() {
        let drift = sin(time * 0.09) * 26
        for trace in 0..<26 {
            var point = CGPoint(x: noise(trace, 24) * width + drift, y: noise(trace, 25) * height)
            var level = noise(trace, 26) > 0.5
            var points = [point]
            for step in 0..<7 {
                let run = (28 + Self.noise(trace, step, seed) * 90) * (Self.noise(trace, step, seed &+ 5) > 0.5 ? 1 : -1)
                if level { point.x += run } else { point.y += run }
                level.toggle()
                points.append(point)
                if step % 3 == 2 { fill(circle(point, 2.4), 0.22) }
            }
            stroke(Path { $0.addLines(points) }, 0.09, 1)
        }
    }

    private func crosshatch() {
        for layer in 0..<3 {
            let turn = Double(layer) * (.pi / 3) + time * 0.02 + Self.noise(layer, seed, 27)
            stroke(hatching(angle: turn, spacing: 34 + Double(layer) * 12, reach: max(width, height) * 1.6) { offset in
                sin(offset * 0.01 + time * 0.4 + Double(layer)) * 7
            }, 0.05, 0.8)
        }
    }
}
