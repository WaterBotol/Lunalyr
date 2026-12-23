import ImageIO
import simd
import SwiftUI

// MARK: - The desk Book's own player lies on
//
// Five dark wooden desks seen from above, one for each atmosphere
// (`BookAtmosphere`): path traced pictures, without the book, made with
// docs/book-desk (see its README). The book is drawn over them live, seen by
// the same eye and lit by the same lamps, candles and window, whose places
// and colours are here.

struct BookDesk: Equatable {
    /// What the pictures show, in the shut book's points, the book in the middle.
    static let area = CGSize(width: 2600, height: 1500)
    /// The eye, over the middle of the shut book and the desk.
    static let eye = SIMD3(420.0, 800.0, 2040.0)

    private struct Lamp { var at: SIMD3<Double>, light: SIMD3<Double> }

    let atmosphere: BookAtmosphere

    private var lamps: [Lamp] {
        // A sphere's light: its radiance by its radius squared.
        func lamp(_ x: Double, _ y: Double, _ z: Double, _ r: Double, _ c: SIMD3<Double>, _ power: Double) -> Lamp { Lamp(at: SIMD3(x, y, z), light: c * power * r * r) }
        let flame = SIMD3(1.0, 0.50, 0.20)
        switch atmosphere {
        case .ember: return [lamp(-565, -300, 470, 30, SIMD3(1, 0.70, 0.40), 250), lamp(441.5, 90, 150, 7, flame, 300)]
        case .noir: return [lamp(-565, -300, 470, 30, SIMD3(1, 0.80, 0.58), 270)]
        case .night: return [lamp(620, -300, 200, 130, SIMD3(1, 0.80, 0.56), 5)]
        case .grove: return [lamp(1.5, -430, 160, 7, flame, 420)]
        case .rose: return [lamp(-418.5, -330, 160, 8, flame, 620), lamp(-608.8, -210, 150, 7, flame, 560), lamp(721.7, 120, 160, 8, flame, 620)]
        }
    }

    /// The window: where it is, and its light.
    private var window: (from: SIMD3<Double>, light: SIMD3<Double>) {
        let k = 0.35 / .pi
        switch atmosphere {
        case .grove: return (normalize(SIMD3(-1700, -2500, 2500)), SIMD3(1, 0.87, 0.70) * 24 * k)
        case .rose: return (normalize(SIMD3(2100, -2500, 2500)), SIMD3(0.86, 0.66, 0.84) * 6 * k)
        case .night: return (normalize(SIMD3(2100, -2500, 2500)), SIMD3(0.56, 0.70, 1) * 7 * k)
        case .ember, .noir: return (normalize(SIMD3(2100, -2500, 2500)), SIMD3(0.42, 0.62, 1) * 4.6 * k)
        }
    }

    private var room: SIMD3<Double> { atmosphere == .grove ? SIMD3(0.27, 0.31, 0.32) : SIMD3(0.075, 0.09, 0.135) }

    /// The light, as `WLDesk` reads it.
    var floats: [Float] {
        let (from, light) = window
        var out: [Double] = [atmosphere == .grove ? 1 : 0, from.x, from.y, from.z, light.x, light.y, light.z, room.x, room.y, room.z]
        for i in 0..<3 {
            let lamp = i < lamps.count ? lamps[i] : Lamp(at: SIMD3(0, 0, 5000), light: .zero)
            out += [lamp.at.x, lamp.at.y, lamp.at.z, lamp.light.x, lamp.light.y, lamp.light.z]
        }
        return (out + [0, 0]).map(Float.init)
    }

    // MARK: Its picture

    @MainActor private static var last: (atmosphere: BookAtmosphere, picture: CGImage)?

    /// Its picture, if it has been read.
    @MainActor
    var known: CGImage? { Self.last.flatMap { $0.atmosphere == atmosphere ? $0.picture : nil } }

    /// The desk's picture; decoded now if it was not asked for before.
    @MainActor
    var picture: CGImage? {
        if let last = Self.last, last.atmosphere == atmosphere { return last.picture }
        guard let picture = Self.read(atmosphere) else { return nil }
        Self.last = (atmosphere, picture)
        return picture
    }

    /// Decodes the picture off the main thread, for when the book shuts.
    @MainActor
    func prepare() async {
        let atmosphere = self.atmosphere
        guard Self.last?.atmosphere != atmosphere else { return }
        guard let picture = await Task.detached(priority: .utility, operation: { Self.read(atmosphere) }).value else { return }
        Self.last = (atmosphere, picture)
    }

    /// No page and no player: the picture's memory goes.
    @MainActor
    static func forget() { last = nil }

    private nonisolated static func read(_ atmosphere: BookAtmosphere) -> CGImage? {
        guard let url = Bundle.main.url(forResource: "BookDesk-\(atmosphere.rawValue)", withExtension: "heic"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }
}

/// The desk under a book lying as `pose` has it.
struct BookDeskPicture: View {
    let picture: CGImage?
    let pose: BookPose
    let stage: CGSize

    var body: some View {
        if let picture {
            // A stage wider than the picture has a larger desk.
            let place = pose.desk, wide = max(1, stage.width / BookDesk.area.width, stage.height / BookDesk.area.height)
            Image(decorative: picture, scale: 1).resizable().interpolation(.high)
                .frame(width: BookDesk.area.width * place.scale * wide, height: BookDesk.area.height * place.scale * wide)
                .position(x: stage.width / 2 + place.middle.x, y: stage.height / 2 + place.middle.y)
                .frame(width: stage.width, height: stage.height)
        } else {
            Color(red: 0.05, green: 0.04, blue: 0.04)
        }
    }
}
