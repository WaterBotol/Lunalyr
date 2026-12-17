import AppKit
import SwiftUI
@testable import VersoCustom

// MARK: - Leaving Karaoke's full screen, and its backgrounds without scenes
//
// The owner has one display (a 13-inch MacBook Air, 1470 × 956 pt), so the
// full-screen frames are that size: the capsule at its real proportion over
// the karaoke screen; the fallback to the owner's wallpaper (a system desktop
// picture stands in for theirs, and the cover's colours for one that can't be
// read); and the Background choices, scenes gone. Invented lyrics; nothing
// plays.

extension UISnapshotCatalogue {
    static var karaokeExit: [UISnapshotCase] {
        let screen = UISnapshotCase.Size.frame(KaraokeExitFixture.air)
        return [
            UISnapshotCase("karaoke-exit/capsule", note: "The pointer moved on the full-screen display: the way out at its top centre",
                           chrome: .plain, size: screen, looks: [.dark],
                           view: { _ in KaraokeExitFixture.capsuleOverKaraoke() }),
            UISnapshotCase("karaoke-exit/capsule-close", note: "The capsule at 1:1, over the lyrics' backdrop",
                           chrome: .plain, size: .frame(CGSize(width: 520, height: 80)), looks: [.dark],
                           view: { _ in KaraokeExitFixture.capsuleClose() }),
            UISnapshotCase("karaoke-exit/fallback-wallpaper", note: "No music video, no dramas: the owner's wallpaper behind the lyrics (Sonoma stands in)",
                           chrome: .plain, size: screen, looks: [.dark],
                           view: { _ in KaraokeExitFixture.fallback(picture: KaraokeExitFixture.sonoma) }),
            UISnapshotCase("karaoke-exit/fallback-unreadable", note: "A desktop picture that can't be read: the cover's colours, never black",
                           chrome: .plain, size: screen, looks: [.dark],
                           view: { _ in KaraokeExitFixture.fallback(picture: nil) }),
            UISnapshotCase("karaoke-exit/background-choices", note: "Background › in the menu-bar panel and in Karaoke Controls: no scenes",
                           chrome: .plain, size: .fitting(width: 620), looks: [.dark, .light],
                           view: { scene in KaraokeExitFixture.backgroundChoices(KaraokeOptions(defaults: scene.defaults)) }),
        ]
    }
}

@MainActor
enum KaraokeExitFixture {
    static let air = CGSize(width: 1470, height: 956)

    private static func line(_ text: String, _ start: Double, _ end: Double) -> LyricsFetcher.Line {
        let tokens = text.split(separator: " ").map(String.init)
        let step = (end - start) / Double(tokens.count)
        let words = tokens.enumerated().map { index, token in
            LyricsFetcher.Word(text: token, start: start + Double(index) * step, end: start + Double(index + 1) * step - 0.02)
        }
        return LyricsFetcher.Line(start: start, end: end + 0.3, text: text, words: words, isInstrumental: false,
                                  wordTimed: true)
    }

    /// Two invented lines.
    static let lines = [line("Paper lanterns drifting on the tide", 10, 14),
                        line("Every colour softer in the night", 14.4, 18.4)]

    private static let font: (CGFloat) -> CTFont = { KaraokeFont.face(size: $0, hero: true) }
    private static let readingFont: (CGFloat) -> CTFont = { KaraokeFont.face(size: $0, hero: false) }

    static func lyrics(at time: Double) -> some View {
        KaraokeStage(lines: lines, readings: [:], schedule: KaraokeSchedule(lines: lines), time: time, look: .stage,
                     scrollColours: nil, reduceMotion: false, font: font, readingFont: readingFont, cache: KaraokeTextCache())
    }

    static func capsule() -> some View {
        KaraokeExitCapsuleContent(exit: {}, controls: {}, end: {})
    }

    static func capsuleOverKaraoke() -> some View {
        ZStack(alignment: .top) {
            KaraokeLyricsRenders.backdrop(40)
            lyrics(at: 12.6)
            capsule().padding(.top, 18)
        }
        .frame(width: air.width, height: air.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    static func capsuleClose() -> some View {
        ZStack {
            KaraokeLyricsRenders.backdrop(40)
            capsule()
        }
        .frame(width: 520, height: 80)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    /// A system desktop picture, read now (the view reads its own on a task).
    static let sonoma: NSImage? = {
        let url = URL(fileURLWithPath: "/System/Library/Desktop Pictures/Sonoma.heic")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: 3000]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: CGSize(width: image.width, height: image.height))
    }()

    static func fallback(picture: NSImage?) -> some View {
        let cover = AlbumWallpaperPalette(grid: ColorExtractor.fallbackHSBPalette)
        let shade = WallpaperShade.scrimAtStage(strength: 1)
        return ZStack {
            KaraokeDesktopPicture(url: nil, standIn: cover.gradient, picture: picture)
            // The wallpaper's scrim, as strong as at the lyrics.
            LinearGradient(colors: [.clear, .black.opacity(shade)], startPoint: .center, endPoint: .bottom)
            lyrics(at: 12.6)
        }
        .frame(width: air.width, height: air.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }

    static func backgroundChoices(_ options: KaraokeOptions) -> some View {
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Menu-bar panel › Background").font(.headline)
                MenuLook(items: MenuBarKaraokeSection.backgroundItems(options).map { (item: MenuPanelMenuItem) -> MenuRow? in
                    if item.id.hasPrefix(MenuPanelMenuItem.separatorPrefix) { return nil }
                    return MenuRow(title: item.title, checked: item.checked)
                })
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Karaoke Controls › Background").font(.headline)
                MenuLook(items: KaraokeBackgroundChoice.all.map { (choice: KaraokeBackgroundChoice) -> MenuRow? in
                    MenuRow(title: choice.title(options), checked: choice == KaraokeBackgroundChoice.current(options))
                })
            }
        }
        .padding(24)
        .background(Color.studio(.window))
    }

    struct MenuRow {
        let title: String
        let checked: Bool
    }

    /// A menu as macOS draws one: a checkmark column, separators (nil).
    private struct MenuLook: View {
        let items: [MenuRow?]

        var body: some View {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    if let item {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold))
                                .opacity(item.checked ? 1 : 0).frame(width: 14)
                            Text(item.title).font(.system(size: 13))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 4)
                    } else {
                        Divider().padding(.vertical, 5).padding(.horizontal, 10)
                    }
                }
            }
            .padding(.vertical, 5)
            .frame(width: 260, alignment: .leading)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        }
    }
}
