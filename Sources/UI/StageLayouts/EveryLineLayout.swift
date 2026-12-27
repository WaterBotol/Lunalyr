import SwiftUI

/// Every Line: a new one of ours for each line of the song, sixteen in all, in one typeface. A verse goes from flat type to
/// type that stands in a room, the letters widen as the song builds; every line of a chorus is another loud one; a bridge
/// is quiet. The wallpaper is seen throughout ("dont cover up the wallpaper doe").
/// (The owner, 27 Dec 2026, on whether to stay at four layouts to a mix: more is much
/// better; and before that "not enough layouts are in each mix".)
enum EveryLineLayout: WeldedLayout {
    static let timing = LyricComposition.everyLine.posterTiming!
    nonisolated static let composition = LyricComposition.everyLine, one = true

    /// By what comes: what flies is flown to, what stands up gets up, what is as wide as the screen goes across it, and what is
    /// cut or printed is cut in. (Out of a flight the camera draws back.)
    static func join(_ old: LyricComposition, _ new: LyricComposition) -> WeldJoin {
        switch (old, new) {
        case (_, .dive): return .through
        case (.dive, _): return .back
        case (_, .squeeze), (_, .heavy), (_, .slant): return .across
        case (_, .rise), (_, .shadow), (_, .corner), (_, .bothWays): return .over
        case (_, .pour), (_, .shear), (_, .strobe), (_, .register): return .cut
        case (.pour, _), (.shear, _), (.strobe, _), (.register, _): return .cut
        default: return .up
        }
    }
}
