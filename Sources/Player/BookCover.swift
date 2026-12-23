import simd
import SwiftUI

// MARK: - The desktop player as a book (`PlayerStyle.book`)
//
// The front board of a shut book: plain bookcloth in the album's own colour,
// the album's cover let into it, square and whole, fine lines of foil round
// that and the board, and a pattern pressed into the cloth, one for each of
// five moods (`BookAtmosphere`). Kept quiet: the owner found full designs too much.

/// What the album's colours make of the cloth.
enum BookAtmosphere: String, CaseIterable {
    /// Reds, oranges, yellows: rays.
    case ember
    /// Blues: orbits.
    case night
    /// Greens: leaves.
    case grove
    /// Pinks and purples: a quilted lattice.
    case rose
    /// Greys: fine ribs.
    case noir

    init(_ palette: ArtworkPalette) {
        guard palette.fromArtwork else { self = .noir; return }
        switch palette.accent.hsb.hue * 360 {
        case 60..<165: self = .grove
        case 165..<262: self = .night
        case 262..<342: self = .rose
        default: self = .ember
        }
    }
}

/// Draws a board.
struct BookCover {
    static let size = CGSize(width: DesktopPlayerView.width, height: DesktopPlayerView.height), scale = 2
    static let middle = CGPoint(x: 212, y: 180)

    let atmosphere: BookAtmosphere
    var cloth, foil: ArtworkPalette.RGB

    init(palette: ArtworkPalette) {
        atmosphere = BookAtmosphere(palette)
        let hsb = palette.accent.hsb
        if atmosphere == .noir {
            cloth = .init(0.150, 0.152, 0.165); foil = .init(0.87, 0.88, 0.91)
        } else {
            cloth = .hsb(hsb.hue, max(0.46, min(0.72, hsb.saturation * 0.95)), 0.34)
            // The same light to every hue: a yellow cloth is no brighter than a blue one.
            cloth = ArtworkPalette.guarded(cloth, contrast: 9.5)
            let cool = atmosphere == .night
            foil = ArtworkPalette.RGB(cool ? 0.90 : 0.96, cool ? 0.89 : 0.82, cool ? 0.86 : 0.60).mixed(with: .hsb(hsb.hue, 0.24, 1), 0.25)
        }
    }

    // MARK: Drawing

    /// The foil: white where it is stamped.
    private struct Stamp {
        let g: CGContext
        init?() {
            guard let g = CGContext(data: nil, width: Int(size.width) * scale, height: Int(size.height) * scale, bitsPerComponent: 8, bytesPerRow: Int(size.width) * scale,
                                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
            g.translateBy(x: 0, y: size.height * CGFloat(scale)); g.scaleBy(x: CGFloat(scale), y: -CGFloat(scale))
            g.setLineCap(.round); g.setLineJoin(.round)
            self.g = g
            tone(1)
        }
        func tone(_ v: CGFloat) { g.setFillColor(gray: v, alpha: 1); g.setStrokeColor(gray: v, alpha: 1) }
        func line(_ p: CGPath, _ w: CGFloat) { g.addPath(p); g.setLineWidth(w); g.strokePath() }
        func fill(_ p: CGPath) { g.addPath(p); g.fillPath() }
        func ring(_ c: CGPoint, _ r: CGFloat, _ w: CGFloat) { g.setLineWidth(w); g.strokeEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
        func dot(_ c: CGPoint, _ r: CGFloat) { g.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)) }
        func segment(_ a: CGPoint, _ b: CGPoint, _ w: CGFloat) { g.setLineWidth(w); g.strokeLineSegments(between: [a, b]) }
        func bytes<T>(_ f: (UnsafePointer<UInt8>) -> T) -> T? { g.data.map { f(UnsafePointer($0.assumingMemoryBound(to: UInt8.self))) } }
    }

    private static func on(_ c: CGPoint, _ r: CGFloat, _ a: CGFloat) -> CGPoint { CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a)) }

    /// Where the album's cover is let in: whole, and square.
    static let window = CGRect(x: middle.x - 130, y: middle.y - 130, width: 260, height: 260)

    /// The line round the board, its corners cut away in a curve.
    private static func frame(_ inset: CGFloat, _ corner: CGFloat) -> CGPath {
        let r = CGRect(x: 19 + inset, y: 9 + inset, width: size.width - 26 - 2 * inset, height: size.height - 18 - 2 * inset), p = CGMutablePath()
        p.move(to: CGPoint(x: r.minX + corner, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - corner, y: r.minY))
        p.addArc(center: CGPoint(x: r.maxX, y: r.minY), radius: corner, startAngle: .pi, endAngle: .pi / 2, clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - corner))
        p.addArc(center: CGPoint(x: r.maxX, y: r.maxY), radius: corner, startAngle: -.pi / 2, endAngle: .pi, clockwise: true)
        p.addLine(to: CGPoint(x: r.minX + corner, y: r.maxY))
        p.addArc(center: CGPoint(x: r.minX, y: r.maxY), radius: corner, startAngle: 0, endAngle: -.pi / 2, clockwise: true)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + corner))
        p.addArc(center: CGPoint(x: r.minX, y: r.minY), radius: corner, startAngle: .pi / 2, endAngle: 0, clockwise: true)
        p.closeSubpath()
        return p
    }

    /// Pressed into the cloth without foil, inside the line: felt more than seen.
    private func press(_ blind: Stamp) {
        let c = Self.middle, g = blind.g
        g.saveGState()
        g.addPath(Self.frame(7, 13)); g.clip()
        switch atmosphere {
        case .ember:
            for i in 0..<48 { let a = (CGFloat(i) + 0.5) / 48 * 2 * .pi; blind.segment(Self.on(c, 146, a), Self.on(c, 520, a), 2.4) }
        case .night:
            for i in 0..<24 { blind.ring(c, 150 + CGFloat(i) * 15, 2.2) }
        case .grove:
            for row in 0..<24 { for column in 0..<14 {
                let at = CGPoint(x: 34 + CGFloat(column) * 28 + (row % 2 == 0 ? 0 : 14), y: 24 + CGFloat(row) * 24)
                for side in [-1.0, 1.0] as [CGFloat] {
                    let p = CGMutablePath(), tip = CGPoint(x: at.x + side * 11, y: at.y - 13)
                    p.move(to: at); p.addQuadCurve(to: tip, control: CGPoint(x: at.x + side * 11, y: at.y)); p.addQuadCurve(to: at, control: CGPoint(x: at.x, y: at.y - 13)); blind.fill(p)
                }
            } }
        case .rose:
            for i in -24..<40 {
                let x = CGFloat(i) * 26
                blind.segment(CGPoint(x: x, y: 0), CGPoint(x: x + 560, y: 560), 2); blind.segment(CGPoint(x: x, y: 560), CGPoint(x: x + 560, y: 0), 2)
            }
        case .noir:
            for i in 0..<48 { blind.segment(CGPoint(x: 32 + CGFloat(i) * 8, y: 0), CGPoint(x: 32 + CGFloat(i) * 8, y: 560), 2.4) }
        }
        g.restoreGState()
        // Plain cloth round the cover.
        blind.tone(0); g.fill(Self.window.insetBy(dx: -15, dy: -15))
    }

    private func stamp(_ foil: Stamp) {
        foil.line(Self.frame(0, 15), 1.5); foil.line(Self.frame(4.5, 15), 0.6)
        foil.g.setLineWidth(0.9); foil.g.stroke(Self.window.insetBy(dx: -7, dy: -7))
        foil.g.setLineWidth(3); foil.g.stroke(Self.window)
    }

    // MARK: The board

    /// The weave of the cloth, the same on every book (0.5 is no change).
    private static let weave: [Float] = {
        let w = Int(size.width) * scale, h = Int(size.height) * scale
        func noise(_ a: Int, _ b: Int) -> Float { var x = UInt32(truncatingIfNeeded: a &* 73856093 ^ b &* 19349663); x ^= x >> 13; x = x &* 0x5bd1e995; x ^= x >> 15; return Float(x & 0xFFFF) / 65535 }
        var out = [Float](repeating: 0.5, count: w * h)
        for y in 0..<h { for x in 0..<w {
            // Threads a point and a half wide, some thicker than others.
            let over = (x / 3 + y / 3) % 2 == 0, thread = over ? noise(x / 3, y / 61 + 1000) : noise(x / 61, y / 3 + 5000)
            let round = over ? Float(x % 3) : Float(y % 3)
            out[y * w + x] = 0.5 + (over ? 0.12 : -0.10) + (thread - 0.5) * 0.36 + (1 - round) * 0.10 + (noise(x, y) - 0.5) * 0.10
        } }
        return out
    }()

    /// The board as a picture, lit from over its top left corner.
    func picture(artwork: NSImage?) -> CGImage? {
        let w = Int(Self.size.width) * Self.scale, h = Int(Self.size.height) * Self.scale, k = CGFloat(Self.scale)
        guard let foilStamp = Stamp(), let blind = Stamp(), let hole = Stamp(), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let art = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
              let out = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let to = out.data?.assumingMemoryBound(to: UInt8.self), let from = art.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        stamp(foilStamp); press(blind)
        let cover = artwork?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        if let cover {
            hole.g.fill(Self.window)
            foilStamp.tone(0); foilStamp.g.fill(Self.window)
            let box = Self.window, side = max(box.width, box.height) * k, wide = CGFloat(cover.width), high = CGFloat(cover.height), fit = side / min(wide, high)
            art.interpolationQuality = .high
            art.draw(cover, in: CGRect(x: box.midX * k - wide * fit / 2, y: CGFloat(h) - box.midY * k - high * fit / 2, width: wide * fit, height: high * fit))
        } else {
            // No cover: a crescent in its place.
            let c = Self.middle; foilStamp.dot(c, 40); foilStamp.tone(0); foilStamp.dot(CGPoint(x: c.x + 17, y: c.y - 9), 34); foilStamp.tone(1)
        }
        let cloth = SIMD3<Float>(Float(self.cloth.red), Float(self.cloth.green), Float(self.cloth.blue))
        let foil = SIMD3<Float>(Float(self.foil.red), Float(self.foil.green), Float(self.foil.blue)), weave = Self.weave
        // The groove it hinges on.
        let columns = (0..<w).map { x -> Float in
            let px = Float(x) / 2, groove = (px - 8) / 3.4, lip = (px - 14) / 2.2
            return 1 - 0.42 * exp(-groove * groove) + 0.16 * exp(-lip * lip)
        }
        foilStamp.bytes { f in hole.bytes { a in blind.bytes { b in
            weave.withUnsafeBufferPointer { cloths in
                for y in 0..<h { for x in 0..<w {
                    let i = y * w + x, m = Float(f[i]) / 255, inside = Float(a[i]) / 255, thread = cloths[i] - 0.5
                    var c: SIMD3<Float> = cloth * (1 + 0.95 * thread) * (1 - 0.13 * Float(b[i]) / 255)
                    let gilt: SIMD3<Float> = foil * (1 + 0.16 * thread)
                    c = simd_mix(c, gilt, SIMD3(repeating: m))
                    if inside > 0 {
                        let p = SIMD3<Float>(Float(from[i * 4]), Float(from[i * 4 + 1]), Float(from[i * 4 + 2])) * ((1 + 0.20 * thread) / 255)
                        c = simd_mix(c, p, SIMD3(repeating: inside))
                    }
                    // Pressed in: a dark lip above and to the left, a light one below.
                    if x > 1, y > 1, x < w - 2, y < h - 2 {
                        let a0 = i - 2 * w - 2, a1 = i + 2 * w + 2
                        let after: Float = Float(f[a1]) + 1.6 * Float(a[a1]) + 1.1 * Float(b[a1])
                        let before: Float = Float(f[a0]) + 1.6 * Float(a[a0]) + 1.1 * Float(b[a0])
                        c *= 1 - max(-0.32, min(0.42, (after - before) / 255 * 0.26))
                    }
                    c *= columns[x] * (1 + 0.22 * exp(-min(min(Float(x), Float(w - 1 - x)), min(Float(y), Float(h - 1 - y))) / 3.2))
                    // The light: across the cloth, a little less of it on the
                    // cover, and in the foil a bright band where it answers it.
                    let u = Float(x) / Float(w), v = Float(y) / Float(h), far = (u * 0.75 + v) / 1.75
                    c *= inside > 0.5 ? 1.02 - 0.10 * far : 1.10 - 0.42 * far
                    let glint = u * 0.8 + v * 0.5 - 0.42
                    c *= 1 + m * (0.55 * exp(-glint * glint * 11) - 0.10)
                    c = simd_clamp(c, SIMD3(repeating: 0), SIMD3(repeating: 1)) * 255 + 0.5
                    to[i * 4] = UInt8(c.x); to[i * 4 + 1] = UInt8(c.y); to[i * 4 + 2] = UInt8(c.z); to[i * 4 + 3] = 255
                } }
            }
        } } }
        return out.makeImage()
    }
}
