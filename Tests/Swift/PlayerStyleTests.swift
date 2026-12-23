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

    func testTheChoiceIsKeptAndStartsAsTheStandardCard() throws {
        let name = "LunalyrTests.\(UUID().uuidString)", defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let options = DesktopOptions(defaults: defaults)
        XCTAssertEqual(options.playerStyle, .standard)
        options.playerStyle = .glass
        XCTAssertEqual(DesktopOptions(defaults: defaults).playerStyle, .glass)
        defaults.set("something else", forKey: DesktopOptions.Keys.playerStyle)
        XCTAssertEqual(DesktopOptions(defaults: defaults).playerStyle, .standard)
    }

    /// Search and the queue have the same room in every style, and the
    /// glass is small without them.
    func testEveryStyleHasRoomForTheLists() {
        for style in PlayerStyle.allCases { XCTAssertEqual(style.height(open: true), DesktopPlayerView.height) }
        XCTAssertEqual(PlayerStyle.standard.height(open: false), DesktopPlayerView.height)
        XCTAssertLessThan(PlayerStyle.glass.height(open: false), DesktopPlayerView.height / 2)
    }

    /// Clicks beside the glass reach the desktop; all of the card is the player's.
    func testTheClicksFollowTheCard() throws {
        var fixture = SleeveFixture(state: .rest); let size = CGSize(width: 780, height: 780)
        for style in PlayerStyle.allCases {
            fixture.preview.style = style
            let mask = try XCTUnwrap(ControlHitMask.render(fixture.player.environment(\.playerMaskRender, true), size: size))
            let half = style.height(open: false) / 2
            for y in [-half + 12, 0, half - 12] { XCTAssertTrue(mask.contains(CGPoint(x: 390, y: 390 + y)), "\(style) \(y)") }
            for y in [-half - 14, half + 14] { XCTAssertFalse(mask.contains(CGPoint(x: 390, y: 390 + y)), "\(style) \(y)") }
        }
    }

    /// White type at 7:1 on the book's cloth, whatever the album's colour.
    func testTypeReadsOnEveryCloth() throws {
        for hue in stride(from: 0.0, to: 360, by: 30) {
            let art = NSImage(size: CGSize(width: 64, height: 64), flipped: false) { NSColor(hue: hue / 360, saturation: 0.9, brightness: 0.95, alpha: 1).setFill(); $0.fill(); return true }
            let board = NSBitmapImageRep(cgImage: try XCTUnwrap(BookCover(palette: .of(art)).picture(artwork: art)))
            // Where the song, the bar and the controls are.
            for y in stride(from: 380, through: 530, by: 25) { for x in stride(from: 60, through: 350, by: 58) {
                var light = 0.0
                for dy in 0..<6 { for dx in 0..<6 {
                    let c = try XCTUnwrap(board.colorAt(x: x * 2 + dx, y: y * 2 + dy))
                    light += ArtworkPalette.RGB(c.redComponent, c.greenComponent, c.blueComponent).luminance / 36
                } }
                XCTAssertGreaterThan(1.05 / (light + 0.05), 7, "hue \(hue) at \(x) \(y)")
            } }
        }
    }

    /// And on glass over the brightest wallpaper.
    func testTypeReadsOnGlassOverABrightWallpaper() throws {
        let picture = try bitmap(.glass, .nothing, backdrop: .light), scale = picture.pixelsWide / 780
        for x in stride(from: 330, through: 570, by: 40) {
            let c = try XCTUnwrap(picture.colorAt(x: x * scale, y: (390 + 112) * scale)?.usingColorSpace(.sRGB))
            XCTAssertGreaterThan(ArtworkPalette.RGB(c.redComponent, c.greenComponent, c.blueComponent).contrastWithWhite, 7, "\(x)")
        }
    }

    /// A swipe brings the next song in the card it will have.
    func testTheNextCardIsDrawnInItsStyle() async throws {
        let faces = PlayerFaces.shared, art = try XCTUnwrap(PlayerPreviewScene.covers["q3"])
        defer { faces.forget() }
        let song = PlayerFaces.Song(title: "The Evening Knows", artist: "Lunar Tides")
        var seen: [CGImage] = []
        for style in PlayerStyle.allCases {
            await faces.prepare([song], scale: 1, look: PlayerLook(), style: style) { _ in art }
            let face = try XCTUnwrap(faces.face(song.key))
            XCTAssertEqual(face.picture.height, Int(style.height(open: false)))
            XCTAssertFalse(seen.contains { $0 === face.picture })
            seen.append(face.picture)
        }
    }
}
