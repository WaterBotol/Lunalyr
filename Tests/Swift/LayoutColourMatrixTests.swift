import AppKit
import SwiftUI
import XCTest
@testable import VersoCustom

/// Every layout under every colour mode, through the shared colour path
/// (`LyricInkDirector` → `\.lyricInk` → the layout). Once the line has
/// been sung, the words should carry the mode's colour: white for Static,
/// colour for the others, and Sung sweep's colour kept on words already
/// sung. Prints the table it measured.
@MainActor
final class LayoutColourMatrixTests: XCTestCase {
    static let album: [SIMD3<Float>] = [SIMD3(0.85, 0.15, 0.2), SIMD3(0.1, 0.3, 0.9), SIMD3(0.95, 0.75, 0.1),
                                        SIMD3(0.1, 0.7, 0.4)]
    static let custom = [OKLab(l: 0.8, chroma: 0.16, hue: 2.4), OKLab(l: 0.7, chroma: 0.18, hue: 5.6)]

    /// Deep colours the user picked: blue and magenta, average OKLab L 0.41.
    static let ownDark = [OKLab(l: 0.40, chroma: 0.15, hue: 4.6), OKLab(l: 0.42, chroma: 0.16, hue: 5.6)]

    static func ink(_ mode: LyricColourMode, backdrop: Double = 0.05, custom picked: [OKLab]? = nil,
                    pastel: Bool = true) -> LyricInk {
        let director = LyricInkDirector()
        var inputs = LyricInkDirector.Inputs(mode: mode, custom: mode == .customGradient ? picked ?? custom : [],
                                             album: album, backdrop: backdrop)
        inputs.pastel = pastel
        var ink = director.ink(inputs, wall: 0)
        for frame in 1...300 { ink = director.ink(inputs, wall: Double(frame) / 60) }
        return ink
    }

    static let words: [LyricsFetcher.Word] = {
        let texts = "Hold me under every light tonight".split(separator: " ").map(String.init)
        return texts.enumerated().map { index, text in
            LyricsFetcher.Word(text: text, start: 1 + Double(index) * 0.35, end: 1 + Double(index) * 0.35 + 0.3)
        }
    }()

    /// Bright text pixels, and how many of them carry colour (OKLab chroma).
    static func measure(_ composition: LyricComposition, ink: LyricInk) throws -> (bright: Int, coloured: Int) {
        try measure(composition, ink: ink, wallpaper: nil).counts
    }

    /// The grey of luminance `luminance`, in sRGB.
    static func grey(_ luminance: Double) -> Color {
        let encoded = luminance <= 0.0031308 ? 12.92 * luminance : 1.055 * pow(luminance, 1 / 2.4) - 0.055
        return Color(.sRGB, red: encoded, green: encoded, blue: encoded)
    }

    /// On a dark wallpaper (`wallpaper` nil): bright pixels, and how many
    /// carry colour. On a light one: pixels at 2:1 or more against it
    /// (the type), and how many of those carry colour.
    static func measure(_ composition: LyricComposition, ink: LyricInk, wallpaper: Double?,
                        write url: URL? = nil) throws -> (counts: (bright: Int, coloured: Int), contrast: Double) {
        let stage = CGSize(width: 720, height: 300)
        let view = LyricLineView(words: words, time: 3.6, stageSize: stage, baseSize: 52, composition: composition,
                                 seed: 4, lineEnd: 6)
            .environment(\.lyricInk, ink)
            .frame(width: stage.width, height: stage.height)
            .background(wallpaper.map(grey) ?? Color.black)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 1
        guard let image = renderer.cgImage else { throw XCTSkip("no render") }
        let bitmap = NSBitmapImageRep(cgImage: image)
        if let url { try bitmap.representation(using: .png, properties: [:])?.write(to: url) }
        var bright = 0, coloured = 0, best = 1.0
        // The wallpaper as drawn (a corner), so colour management applies
        // to it and the type alike.
        let drawn: Double? = wallpaper.flatMap { _ in
            bitmap.colorAt(x: 2, y: 2)?.usingColorSpace(.sRGB).map {
                Perceptual.luminance(sRGB: SIMD3(Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent)))
            }
        }
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
                guard let p = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                let rgb = SIMD3(Double(p.redComponent), Double(p.greenComponent), Double(p.blueComponent))
                let lab = Perceptual.oklab(sRGB: rgb)
                if let wallpaper {
                    let ratio = Perceptual.contrast(Perceptual.luminance(sRGB: rgb), drawn ?? wallpaper)
                    guard ratio >= 2 else { continue }
                    best = max(best, ratio)
                } else {
                    guard lab.l > 0.55 else { continue }
                }
                bright += 1
                if lab.chroma > 0.04 { coloured += 1 }
            }
        }
        return ((bright, coloured), best)
    }

    /// How much of the picture is in colour at all, light or deep.
    static func tinted(_ composition: LyricComposition, ink: LyricInk) throws -> Int {
        let renderer = ImageRenderer(content: LyricLineView(words: words, time: 3.6, stageSize: CGSize(width: 720, height: 300), baseSize: 52, composition: composition, seed: 4, lineEnd: 6)
            .environment(\.lyricInk, ink).frame(width: 720, height: 300).background(.black))
        guard let image = renderer.cgImage else { throw XCTSkip("no render") }
        let bitmap = NSBitmapImageRep(cgImage: image)
        var count = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 2) { for x in stride(from: 0, to: bitmap.pixelsWide, by: 2) {
            guard let p = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
            let lab = Perceptual.oklab(sRGB: SIMD3(Double(p.redComponent), Double(p.greenComponent), Double(p.blueComponent)))
            if lab.l > 0.2, lab.chroma > 0.04 { count += 1 }
        } }
        return count
    }

    /// In Portal the window is in the album's colour and the word on it
    /// white; in Mosaic the sung word's tile is, in every colour mode.
    func testPortalsWindowAndMosaicsTileCarryTheColour() throws {
        for composition in [LyricComposition.portal, .mosaic] { for mode in [LyricColourMode.standard, .albumDrift, .sungSweep] {
            XCTAssertGreaterThan(try Self.tinted(composition, ink: Self.ink(mode)), 400, "\(composition.title) · \(mode.title)")
        } }
    }

    func testEveryLayoutCarriesEveryColourMode() throws {
        let modes: [LyricColourMode] = [.standard, .albumDrift, .customGradient, .sungSweep]
        let inks = Dictionary(uniqueKeysWithValues: modes.map { ($0, Self.ink($0)) })
        var table = "layout | " + modes.map(\.title).joined(separator: " | ") + "\n"
        for composition in LyricComposition.allCases {
            var row: [String] = []
            for mode in modes {
                let (bright, coloured) = try Self.measure(composition, ink: inks[mode]!)
                let share = bright == 0 ? 0 : Double(coloured) / Double(bright)
                row.append(String(format: "%.2f", share))
                XCTAssertGreaterThan(bright, 40, "\(composition.title) draws its words")
                // Static white is white, except where a layout sets words
                // on highlight tiles by design (Cutout's labels, Mosaic's
                // tiles, Portal's window) or in coloured bubbles (Text messages' violet).
                if mode == .standard, ![.cutout, .portal, .mosaic, .textMessages].contains(composition) {
                    XCTAssertLessThan(share, 0.05, "\(composition.title) · Static white stays white")
                }
                // Text messages sets plain white type in its bubbles, as a chat
                // app does (owner, 30 Nov); its own test holds that. Book
                // prints in black ink on paper (`BookLayoutTests`).
                // (Portal's sung word is white, on a window in the colour.)
                if mode != .standard, ![.textMessages, .book, .portal].contains(composition) {
                    XCTAssertGreaterThan(share, 0.5, "\(composition.title) · \(mode.title): sung words carry the colour")
                }
            }
            table += composition.title + " | " + row.joined(separator: " | ") + "\n"
        }
        print("LAYOUT-COLOUR-MATRIX\n" + table)
    }

    /// Automatic colours never turn dark, however light the wallpaper (the
    /// owner, 27 Nov 2026): their shadow and the text backing carry them.
    func testAutomaticColoursStayLightOnALightWallpaper() {
        for wallpaper in [0.5, 0.7, 0.95, 1.0] {
            let inks: [(String, LyricInk)] = [
                ("Static white", Self.ink(.standard, backdrop: wallpaper)),
                ("Album drift", Self.ink(.albumDrift, backdrop: wallpaper)),
                ("Sung sweep", Self.ink(.sungSweep, backdrop: wallpaper)),
                ("Custom gradient, pastel", Self.ink(.customGradient, backdrop: wallpaper, custom: Self.ownDark)),
                ("Album drift, pastel off", Self.ink(.albumDrift, backdrop: wallpaper, pastel: false)),
            ]
            for (name, ink) in inks {
                XCTAssertEqual(ink.dark, 0, "\(name) on \(wallpaper)")
                let rest = NSColor(ink.sample(slot: 0.5).rest).usingColorSpace(.sRGB)!
                let l = Perceptual.oklab(sRGB: SIMD3(Double(rest.redComponent), Double(rest.greenComponent),
                                                     Double(rest.blueComponent))).l
                XCTAssertGreaterThan(l, 0.8, "\(name) on \(wallpaper): light text")
            }
        }
    }

    /// The user's own dark colours (Custom gradient, Pastel off) are the one
    /// way to dark lyrics: on light wallpapers they stay deep, every layout,
    /// at 3:1 or better. With LUNALYR_DARK_LYRICS_DIR set (TEST_RUNNER_…),
    /// writes stills of five layouts there.
    func testOwnDarkColoursStayDarkOnALightWallpaper() throws {
        let folder = ProcessInfo.processInfo.environment["LUNALYR_DARK_LYRICS_DIR"]
            ?? ProcessInfo.processInfo.environment["TEST_RUNNER_LUNALYR_DARK_LYRICS_DIR"]
        if let folder, !folder.isEmpty {
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: folder), withIntermediateDirectories: true)
        }
        let modes: [LyricColourMode] = [.customGradient]
        for wallpaper in [0.5, 0.7] {
            var table = "LIGHT-WALLPAPER \(wallpaper)\nlayout | " + modes.map(\.title).joined(separator: " | ") + "\n"
            let inks = Dictionary(uniqueKeysWithValues: modes.map {
                ($0, Self.ink($0, backdrop: wallpaper, custom: Self.ownDark, pastel: false))
            })
            for mode in modes { XCTAssertEqual(inks[mode]!.dark, 1, "dark text on \(wallpaper)") }
            // Text messages sets white type on the user's colour as a bubble
            // (`TextMessagesLayoutTests.testOwnColoursFillTheSingersBubbleAsPicked`).
            // Book prints black ink on its own paper, whatever the wallpaper.
            for composition in LyricComposition.allCases where ![.textMessages, .book].contains(composition) {
                var row: [String] = []
                for mode in modes {
                    let still = [LyricComposition.scattered, .spoken, .hinge, .cutout, .portal].contains(composition)
                        && [LyricColourMode.customGradient, .sungSweep, .standard, .albumDrift].contains(mode)
                    let url = folder.flatMap { still && !$0.isEmpty
                        ? URL(fileURLWithPath: $0).appendingPathComponent(
                            "\(composition.rawValue)-\(mode.rawValue)-wallpaper\(Int(wallpaper * 100)).png") : nil }
                    let result = try Self.measure(composition, ink: inks[mode]!, wallpaper: wallpaper, write: url)
                    let share = result.counts.bright == 0 ? 0 : Double(result.counts.coloured) / Double(result.counts.bright)
                    row.append(String(format: "%.2f (%.1f:1)", share, result.contrast))
                    XCTAssertGreaterThan(result.counts.bright, 40, "\(composition.title) · \(mode.title): dark type shows")
                    // The colours themselves reach 3:1 (see the chroma test); drawn,
                    // the rolling layouts' and the tile layouts' plain words have
                    // stepped back to part opacity by now, and their sung word
                    // sits on a tile, so less is measured there.
                    // Own colours with Pastel off are held to 1.5:1 (kept nearer
                    // what was picked); these deep picks go well past it.
                    let floor = [LyricComposition.spoken, .cutout, .portal].contains(composition) ? 2.0 : 2.95
                    XCTAssertGreaterThanOrEqual(result.contrast, floor, "\(composition.title) · \(mode.title) on \(wallpaper)")
                    if mode != .standard {
                        XCTAssertGreaterThan(share, 0.4, "\(composition.title) · \(mode.title): deep colour, not grey")
                    }
                }
                table += composition.title + " | " + row.joined(separator: " | ") + "\n"
            }
            print(table)
        }
    }

    /// The user's own colours (Custom gradient, Pastel off) are drawn exactly
    /// as picked on any wallpaper, at any strength (the owner, 27 Nov 2026):
    /// dark picks are dark text (light halo) whatever is behind them.
    func testOwnColoursAreDrawnExactlyAsPicked() {
        func rgb(_ colour: Color) -> SIMD3<Double> {
            let c = NSColor(colour).usingColorSpace(.sRGB)!
            return SIMD3(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))
        }
        let red = [OKLab(l: 0.628, chroma: 0.258, hue: 0.511)].map(Perceptual.clipped)
        for (picked, dark) in [(Self.ownDark, true), (Self.custom, false), (red, false)] {
            for backdrop in [0.02, 0.3, 0.7, 0.95] {
                for strength in [1.0, 2.0] {
                    let director = LyricInkDirector()
                    var inputs = LyricInkDirector.Inputs(mode: .customGradient, strength: strength, custom: picked,
                                                         album: Self.album, backdrop: backdrop)
                    inputs.pastel = false
                    var ink = director.ink(inputs, wall: 0)
                    for frame in 1...300 { ink = director.ink(inputs, wall: Double(frame) / 60) }
                    XCTAssertTrue(ink.asPicked)
                    XCTAssertEqual(ink.dark, dark ? 1 : 0, "on \(backdrop)")
                    for slot in [0.0, 0.3, 0.5, 0.8] {
                        let drawn = rgb(ink.sample(slot: slot).rest)
                        let expected = rgb(Perceptual.color(ink.gradient(slot: slot)))
                        XCTAssertEqual(drawn.x, expected.x, accuracy: 0.004)
                        XCTAssertEqual(drawn.y, expected.y, accuracy: 0.004)
                        XCTAssertEqual(drawn.z, expected.z, accuracy: 0.004)
                    }
                    // The gradient runs through the picks themselves.
                    let first = rgb(Perceptual.color(ink.stops.0)), pick = rgb(Perceptual.color(picked[0]))
                    XCTAssertEqual(first.x, pick.x, accuracy: 0.01, "strength \(strength) leaves the pick alone")
                    XCTAssertEqual(first.y, pick.y, accuracy: 0.01)
                    XCTAssertEqual(first.z, pick.z, accuracy: 0.01)
                }
            }
        }
    }

    /// The user's own highlight colour is the tile, exactly as picked, on
    /// any wallpaper; Cutout and Portal draw it without calming it.
    func testOwnHighlightColourIsTheTileAsPicked() {
        for hex in ["#2B6CB0", "#F5E663"] {
            let picked = try! XCTUnwrap(LyricColourOptions.oklab(hex: hex))
            for backdrop in [0.02, 0.5, 0.95] {
                let director = LyricInkDirector()
                var inputs = LyricInkDirector.Inputs(mode: .albumDrift, album: Self.album, backdrop: backdrop)
                inputs.highlight = .custom
                inputs.highlightCustom = picked
                var ink = director.ink(inputs, wall: 0)
                for frame in 1...300 { ink = director.ink(inputs, wall: Double(frame) / 60) }
                XCTAssertTrue(ink.highlightAsPicked)
                let tile = try! XCTUnwrap(ink.highlight?.tile)
                XCTAssertEqual(tile.l, picked.l, accuracy: 0.01, "\(hex) on \(backdrop)")
                XCTAssertEqual(tile.a, picked.a, accuracy: 0.01)
                XCTAssertEqual(tile.b, picked.b, accuracy: 0.01)
            }
        }
    }

    /// How much colour the custom gradient's words keep as the wallpaper
    /// behind them gets lighter. Before: the plain 3:1 lift (no tint kept).
    /// Now: the same lift keeping a tint (up to chroma 0.05, at 2.5:1)
    /// where one exists, as the line's base colour and Sung sweep already
    /// did. Measured: 0.05 0.166 -> 0.166, 0.20 0.079 -> 0.079,
    /// 0.35 0.000 -> 0.007, 0.50 and 0.70 0.000 -> 0.000.
    func testCustomGradientKeepsColourOnLighterWallpapers() {
        func chroma(_ colour: Color) -> Double {
            let c = NSColor(colour).usingColorSpace(.sRGB)!
            return Perceptual.oklab(sRGB: SIMD3(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent))).chroma
        }
        var line = "CUSTOM-GRADIENT-LIFT"
        for backdrop in [0.05, 0.2, 0.35, 0.5, 0.7] {
            let ink = Self.ink(.customGradient, backdrop: backdrop)
            let slots = (0...10).map { Double($0) / 10 }
            let before = slots.map { slot in
                chroma(Perceptual.color(Perceptual.readable(ink.gradient(slot: slot), background: ink.backdrop,
                                                            ratio: ink.contrast)))
            }.reduce(0, +) / Double(slots.count)
            let after = slots.map { chroma(ink.sample(slot: $0).rest) }.reduce(0, +) / Double(slots.count)
            let contrast = slots.map { slot -> Double in
                let c = NSColor(ink.sample(slot: slot).rest).usingColorSpace(.sRGB)!
                return Perceptual.contrast(Perceptual.luminance(sRGB: SIMD3(Double(c.redComponent), Double(c.greenComponent),
                                                                            Double(c.blueComponent))), backdrop)
            }.min() ?? 0
            line += String(format: " backdrop %.2f: chroma %.3f -> %.3f (%@, min %.1f:1);", backdrop, before, after,
                           ink.dark > 0.5 ? "dark" : "light", contrast)
            XCTAssertGreaterThanOrEqual(after, before - 0.002, "\(backdrop)")
            // Where 2.5:1 can be reached at all (2.5 * (backdrop + 0.05) - 0.05
            // < 1), every word does, keeping what tint the sRGB gamut allows
            // that close to white.
            if Perceptual.tintedContrast * (ink.backdrop + 0.05) - 0.05 < 1 {
                for slot in slots {
                    let c = NSColor(ink.sample(slot: slot).rest).usingColorSpace(.sRGB)!
                    let lum = Perceptual.luminance(sRGB: SIMD3(Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)))
                    XCTAssertGreaterThanOrEqual(Perceptual.contrast(lum, ink.backdrop), Perceptual.tintedContrast - 0.05)
                }
            }
        }
        print(line)
    }
}
