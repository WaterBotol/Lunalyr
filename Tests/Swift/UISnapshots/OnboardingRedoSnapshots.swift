import SwiftUI
@testable import VersoCustom

/// The onboarding redo's three design directions (prototypes, not the
/// shipping flow): Welcome, Look and Karaoke for each, in onboarding's own
/// window (640 x 540, see-through title bar). The karaoke pictures are the
/// real `KaraokeStage` over the karaoke renders' synthetic backdrop. Views:
/// Sources/UI/Onboarding/OnboardingRedoPrototypes.swift.
///
///   Scripts/render-ui.sh <absolute outdir> onboarding-redo/
@MainActor
extension UISnapshotCatalogue {
    static var onboardingRedo: [UISnapshotCase] {
        func redo<V: View>(_ name: String, _ note: String, looks: [UISnapshotRenderer.Look] = [.light, .dark],
                           _ view: @escaping @MainActor () -> V) -> UISnapshotCase {
            UISnapshotCase("onboarding-redo/\(name)", note: note, chrome: .onboardingWindow,
                           size: .frame(LunalyrDesign.Layout.onboarding), looks: looks, player: .playing,
                           view: { _ in view() })
        }
        return [
            redo("A-1-welcome", "A System: the sidebar of steps, the Sung sweep desktop, two rows") { RedoA.Welcome() },
            redo("A-2-look", "A System: wallpaper, layout (Text messages chosen), typeface, music videos") { RedoA.Look() },
            redo("A-3-karaoke", "A System: the Stage look on a TV, five rows") {
                RedoA.Karaoke(stage: redoStage(CGSize(width: 168, height: 94.5)))
            },
            redo("B-1-welcome", "B Editorial: full-bleed Sung sweep band, New York title") { RedoB.Welcome() },
            redo("B-2-look", "B Editorial: the chat screen band, typographic lists") { RedoB.Look() },
            redo("B-3-karaoke", "B Editorial: the Stage look full-bleed, three numbered columns") {
                RedoB.Karaoke(stage: redoStage(CGSize(width: 640, height: 250)))
            },
            redo("C-1-welcome", "C Stage: the lyric on a dark stage, title below", looks: [.dark]) { RedoC.Welcome() },
            redo("C-2-look", "C Stage: the preview, tabs and a filmstrip of layouts", looks: [.dark]) { RedoC.Look() },
            redo("C-3-karaoke", "C Stage: the Stage look edge to edge, three facts", looks: [.dark]) {
                RedoC.Karaoke(stage: redoStage(CGSize(width: 640, height: 300)))
            },
        ]
    }

    /// The real karaoke stage (Stage look, the English sample mid-line) drawn
    /// at 1.5 times `size` and scaled down to it.
    static func redoStage(_ size: CGSize, look: KaraokeLook = .stage) -> AnyView {
        typealias K = KaraokeLyricsRenders
        let scale: CGFloat = 1.5
        let native = CGSize(width: size.width * scale, height: size.height * scale)
        let time = K.wordTime(K.english, line: 0, word: 2, share: 0.6)
        return AnyView(
            K.tv(K.stage(K.english, at: time, look: look).frame(width: native.width, height: native.height),
                 at: time, size: native)
                .scaleEffect(1 / scale)
                .frame(width: size.width, height: size.height)
        )
    }
}
