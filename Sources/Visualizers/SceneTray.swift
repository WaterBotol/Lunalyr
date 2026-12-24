import simd

/// Where Marbles' marbles lie on their drum: big ones first, then smaller
/// ones where there is room, none touching. The same every time.
enum SceneTray {
    static let radius: Float = 4.3
    /// How many of each: the kick's, the snare's and the voice's, the hats'.
    static let counts = [34, 130, 240]
    static let all = 34 + 130 + 240
    private static let sizes: [ClosedRange<Float>] = [0.33...0.46, 0.17...0.25, 0.075...0.125]

    /// Across, away, size, and kind plus its own place in that kind's part
    /// of the sound; furthest first, so the near ones are drawn over them.
    static let homes: [SIMD4<Float>] = {
        var seed: UInt64 = 20_261_224, placed: [SIMD4<Float>] = []
        func next() -> Float { seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407; return Float(seed >> 40) / Float(1 << 24) }
        for (kind, count) in counts.enumerated() {
            var found = 0, tries = 0
            while found < count, tries < 16_000 {
                tries += 1
                let size = sizes[kind].lowerBound + (sizes[kind].upperBound - sizes[kind].lowerBound) * next(), a = next() * 2 * .pi, r = (radius - size - 0.12) * next().squareRoot(), x = cos(a) * r, z = sin(a) * r
                guard !placed.contains(where: { let dx = $0.x - x, dz = $0.y - z, apart = $0.z + size + 0.02; return dx * dx + dz * dz < apart * apart }) else { continue }
                placed.append(SIMD4(x, z, size, Float(kind) + 0.98 * next()))
                found += 1
            }
        }
        placed.sort { $0.y < $1.y }
        while placed.count < all { placed.append(.zero) }
        return placed
    }()
}
