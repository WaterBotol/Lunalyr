import SwiftUI

/// How far an action takes a word past its own ends, in ems: a layout that
/// sets words side by side (Scattered, Echo) leaves that much beside it. The
/// letters' own motion is asked, so the room follows any change to it.
struct LivelyRoom: Equatable {
    var before: CGFloat = 0, after: CGFloat = 0
    static let none = LivelyRoom()
    /// No action takes more than this from the line, on either side.
    static let most = 0.6
    /// A sung word swells by itself too, over most of its own gap.
    static let swell = 0.07

    private struct Key: Hashable { let action: WordAction; let count: Int; let hold: Int; let strength: Int; let backwards: Bool; let symbol: Bool }
    @MainActor private static var known: [Key: LivelyRoom] = [:]

    @MainActor
    static func beside(_ accent: WordAccent?, label: String, hold: Double, strength: Double) -> LivelyRoom {
        guard let accent, let action = accent.action else { return .none }
        let amount = strength * accent.share * (accent.gentle ? LivelyAction.gentleShare : 1)
        let key = Key(action: action, count: min(12, max(1, label.filter { !$0.isWhitespace }.count)), hold: Int((min(2.5, max(0.2, hold)) * 10).rounded()),
                      strength: Int((min(1, max(0, amount)) * 20).rounded()), backwards: accent.rightToLeft, symbol: accent.symbol != nil)
        guard key.strength > 0 else { return .none }
        if let room = known[key] { return room }
        let room = measure(action, count: key.count, hold: Double(key.hold) / 10, amount: Double(key.strength) / 20, rightToLeft: key.backwards, symbol: key.symbol)
        known[key] = room
        return room
    }

    static func measure(_ action: WordAction, count: Int, hold: Double, amount: Double, rightToLeft: Bool, symbol: Bool = false) -> LivelyRoom {
        // Free's letters fly over whatever is there, and are gone; Hide goes down.
        guard action != .free, action != .hide else { return .none }
        let wide = 0.56, half = wide * Double(count) / 2
        let letters = (0..<count).map { k in
            LetterPlace(x: (Double(k) + 0.5) * wide - half, width: wide, along: count > 1 ? Double(k) / Double(count - 1) : 0.5,
                        index: rightToLeft ? count - 1 - k : k)
        }
        let D = LivelyAction.duration(action, hold: hold), A = LivelyAction.intensity(amount: amount, hold: hold)
        // Its symbol grows with it, about the middle of the two.
        let mark = symbol ? Double(WordSymbolMark.gap + WordSymbolMark.scale) / 2 : 0
        var left = 0.0, right = 0.0
        for step in 1..<40 {
            let t = D * Double(step) / 40
            let whole = LivelyPose.make(action, t: t, duration: D, intensity: A, hold: hold, rightToLeft: rightToLeft, lettersMove: action.movesLetters)
            // (No two words fall alike: three of the ways it may go.)
            let poses = [11, 4_409, 8_807].flatMap { seed in
                LivelyLetters.poses(action, t: t, duration: D, intensity: A, hold: hold, steady: A, letters: letters, seed: seed, rightToLeft: rightToLeft)
            }
            for (letter, pose) in zip(letters + letters + letters, poses) where pose.opacity > 0.05 {
                let turn = abs(pose.turn) * .pi / 180
                // (A turned letter is as wide as it is tall, at most.)
                let reach = letter.width / 2 * abs(pose.sx) * cos(min(turn, .pi / 2)) + 0.32 * sin(min(turn, .pi / 2))
                let at = letter.x + pose.dx
                left = max(left, -(at - reach) * whole.sx - whole.dx - half + mark * (whole.sx - 1))
                right = max(right, (at + reach) * whole.sx + whole.dx - half + mark * (whole.sx - 1))
            }
        }
        func kept(_ x: Double) -> CGFloat { CGFloat(min(most, max(0, x) + swell)) }
        return LivelyRoom(before: kept(left), after: kept(right))
    }
}
