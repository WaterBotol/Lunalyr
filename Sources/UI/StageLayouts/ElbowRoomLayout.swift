import SwiftUI

/// Elbow Room: Swell, Squeeze, Dive and Rise as one. Letters that swell, stretch, stand up and come at you, all of them the
/// same black capitals: a verse is a block whose sung word takes the room, then a page its words rise out of; it is stretched
/// from side to side as the song builds; and a chorus flies through the letters.
/// (The owner, 27 Dec 2026: "like swell and stretch and dive and rise work together well".)
enum ElbowRoomLayout: WeldedLayout {
    static let timing = LyricComposition.elbowRoom.posterTiming!
    nonisolated static let composition = LyricComposition.elbowRoom, one = true

    static func join(_ old: LyricComposition, _ new: LyricComposition) -> WeldJoin {
        switch (old, new) {
        case (_, .dive): return .through
        case (.dive, .rise), (.dive, .swell): return .back
        case (_, .squeeze): return .across
        case (_, .rise): return .over
        default: return .up
        }
    }
}
