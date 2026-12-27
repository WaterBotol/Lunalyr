import SwiftUI

/// Fresh Paint: Shear, Register, Pour and Both Ways as one. Wood letters off a printing press, on paint from the song's
/// first moment to its last, a colour for each part (`PosterBase`): a verse turns them over and prints them, they are cut into bands
/// as the song builds, and in a chorus more paint runs down over them. One line gives way to the next along the cut.
/// (The owner, 27 Dec 2026: "shear and register and pour and both ways as well".)
enum FreshPaintLayout: WeldedLayout {
    static let timing = LyricComposition.freshPaint.posterTiming!
    nonisolated static let composition = LyricComposition.freshPaint, one = false

    static func join(_ old: LyricComposition, _ new: LyricComposition) -> WeldJoin { .cut }
}
