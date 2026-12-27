import SwiftUI
import XCTest
@testable import VersoCustom

/// The desktop player's three cards.
@MainActor
final class PlayerStyleTests: XCTestCase {
    private func bitmap(_ style: PlayerStyle, _ state: SleeveState, artwork: NSImage? = nil, backdrop: SleeveBackdrop? = nil) throws -> NSBitmapImageRep {
        var fixture = SleeveFixture(state: state, backdrop: backdrop.map { AnyView(SleeveWallpaper(kind: $0, lyric: false)) })
        fixture.preview.style = style
        if let artwork { fixture.preview.now?.artwork = artwork }
        let view = fixture.player
        let renderer = ImageRenderer(content: ZStack { if let backdrop { SleeveWallpaper(kind: backdrop, lyric: false) }; view }
            .frame(width: 780, height: 780).coordinateSpace(name: PlayerPreview.space).environment(\.colorScheme, .dark))
        return NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage))
    }

    func testTheChoiceIsKeptAndStartsFramed() throws {
        let name = "LunalyrTests.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let options = DesktopOptions(defaults: defaults)
        XCTAssertEqual(options.playerStyle, .framed)
        options.playerStyle = .book
        XCTAssertEqual(DesktopOptions(defaults: defaults).playerStyle, .book)
        options.playerStyle = nil
        XCTAssertNil(DesktopOptions(defaults: defaults).playerStyle)
        defaults.set("something else", forKey: DesktopOptions.Keys.playerStyle)
        XCTAssertNil(DesktopOptions(defaults: defaults).playerStyle)
    }

    /// Book's own style over Book, unless another was chosen.
    func testBookIsBooksDefault() {
        for layout in LyricComposition.allCases + [nil] {
            XCTAssertEqual(PlayerStyle.shown(chosen: nil, layout: layout), layout == .book ? .book : .framed)
            for style in PlayerStyle.allCases { XCTAssertEqual(PlayerStyle.shown(chosen: style, layout: layout), style) }
        }
    }

    /// The same card in every style: clicks on it are the player's, clicks
    /// beside it the desktop's.
    func testEveryStyleIsTheSameCard() throws {
        var fixture = SleeveFixture(state: .rest); let size = CGSize(width: 780, height: 780)
        for style in PlayerStyle.allCases {
            fixture.preview.style = style
            let mask = try XCTUnwrap(ControlHitMask.render(fixture.player.environment(\.playerMaskRender, true), size: size))
            for y in [-268.0, 0, 268] { XCTAssertTrue(mask.contains(CGPoint(x: 390, y: 390 + y)), "\(style) \(y)") }
            for y in [-294.0, 294] { XCTAssertFalse(mask.contains(CGPoint(x: 390, y: 390 + y)), "\(style) \(y)") }
        }
    }

    /// White type at 7:1 on the ground under the song, whatever the album's
    /// colour, in every style.
    func testTypeReadsInEveryStyle() throws {
        for style in PlayerStyle.allCases { for hue in stride(from: 0.0, to: 360, by: 60) {
            let art = NSImage(size: CGSize(width: 64, height: 64), flipped: false) { NSColor(hue: hue / 360, saturation: 0.9, brightness: 0.95, alpha: 1).setFill(); $0.fill(); return true }
            let picture = try bitmap(style, .rest, artwork: art), scale = CGFloat(picture.pixelsWide) / 780
            // Between the song and the controls, and beside them.
            let over = style == .framed ? 171.0 : 157
            for (x, y) in [(530.0, 240.0), (340, 240), (390, 190), (300, over), (480, over)] {
                var light = 0.0
                for dy in 0..<6 { for dx in 0..<6 {
                    let c = try XCTUnwrap(picture.colorAt(x: Int(x * scale) + dx, y: Int((390 + y) * scale) + dy)?.usingColorSpace(.sRGB))
                    light += ArtworkPalette.RGB(c.redComponent, c.greenComponent, c.blueComponent).luminance / 36
                } }
                XCTAssertGreaterThan(1.05 / (light + 0.05), 7, "\(style) hue \(hue) at \(x) \(y)")
            }
        } }
    }

    /// The framed cover and the song under it do not touch.
    func testTheFramedCoverLeavesRoomForTheSong() {
        let song: CGFloat = 50, row = ScrubRow.height + PlayerTransportRowHeight.value
        let under = DesktopPlayerView.height - DesktopPlayerView.padding + PlayerStyle.framed.foot - row - PlayerStyle.framed.songGap - PlayerStyle.framed.controlsGap - song
        XCTAssertGreaterThanOrEqual(under - DesktopPlayerView.padding - PlayerStyle.framedCover, 6)
    }

    /// A swipe brings the next song in the style it will have.
    func testTheNextCardIsDrawnInItsStyle() async throws {
        let faces = PlayerFaces.shared, art = try XCTUnwrap(PlayerPreviewScene.covers["q3"])
        defer { faces.forget() }
        let song = PlayerFaces.Song(title: "The Evening Knows", artist: "Lunar Tides")
        var seen: [Data] = []
        for style in PlayerStyle.allCases {
            await faces.prepare([song], scale: 1, look: PlayerLook(), style: style) { _ in art }
            let picture = try XCTUnwrap(faces.face(song.key)).picture, data = try XCTUnwrap(picture.dataProvider?.data as Data?)
            XCTAssertEqual(picture.height, Int(DesktopPlayerView.height))
            XCTAssertFalse(seen.contains(data), "\(style)")
            seen.append(data)
        }
    }
}
