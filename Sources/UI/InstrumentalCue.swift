import SwiftUI

/// One frame of an instrumental break, for the thinking orb (`ThinkingOrb`).
struct InstrumentalCue {
    /// Seconds since the break began.
    let elapsed: Double
    let opacity: Double
    /// 0...1 through the break, or nil when its end is not known.
    let progress: Double?
    /// Seeds the orb's starting phase, so each break begins in its own pose.
    var seed: UInt64 = 0x1D07_5EED
    /// The music, smoothed (`ThinkingOrb.AudioFollower`), or nil when
    /// audio capture is off: then the orb keeps its own idle motion.
    var audio: ThinkingOrb.Audio? = nil
    /// 0...1: the arrival's ease (smoothstep over `WallpaperMotion.interludeIn`).
    var entering: Double = 1
    /// 0...1: the leave as the next line comes (over `interludeOut`).
    var leaving: Double = 0
    /// How long the orb is up, from the break's start to the moment the
    /// next line's preview takes over (`cueEnd`); nil when the end is not known.
    var span: Double? = nil

    /// Seconds until the next line's preview takes over; nil when unknown.
    var remaining: Double? { span.map { max(0, $0 - elapsed) } }
}

extension VCVocalGap {
    func presence(at time: Double) -> Double {
        let enter = Easing.smoothstep((time - start) / 0.7)
        let leave = nextVocal >= 0 ? 1 - Easing.smoothstep((time - end + 0.65) / 0.65) : 1
        // A product, not the lesser: in a short break the two curves cross
        // part-way, and `min` turned the fade from rising to falling at once.
        return enter * leave
    }

    func instrumentalCue(at time: Double, previewLead: Double, audio: ThinkingOrb.Audio? = nil) -> InstrumentalCue? {
        let elapsed = time - start
        let fadeIn = Easing.smoothstep((elapsed - WallpaperMotion.interludeInDelay) / WallpaperMotion.interludeIn)
        let knownEnd = end > start
        let cueEnd = end - (nextVocal >= 0 ? min(previewLead, max(0, end - start - 0.85)) : 0)
        // Leaves almost as gently as it came, not in a quarter second.
        let fadeOut = knownEnd ? Easing.smoothstep((cueEnd - time) / WallpaperMotion.interludeOut) : 1
        // The fade-in times the fade-out (as `presence`): in a short break
        // the lesser of the two turned from rising to falling in one frame,
        // a blink at the peak.
        let opacity = fadeIn * fadeOut
        let progress = knownEnd ? min(1, max(0, elapsed / max(0.01, cueEnd - start))) : nil
        let seed = LyricPhraseTiming.timeSeed(start) ^ 0x1D07_5EED
        return opacity > 0 ? InstrumentalCue(elapsed: elapsed, opacity: opacity, progress: progress,
                                             seed: seed, audio: audio, entering: fadeIn,
                                             leaving: 1 - fadeOut, span: knownEnd ? cueEnd - start : nil) : nil
    }
}
