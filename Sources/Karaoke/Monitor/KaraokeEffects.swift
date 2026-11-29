import AVFoundation
import Foundation

// MARK: - Karaoke: hearing the mics through this Mac, with echo and reverb
//
// Each picked mic can be heard through the Mac's output (headphones, or
// speakers away from the mics), with its own volume, echo and reverb, as a
// karaoke room's mixer does. Off by default ("Hear mics through this Mac"),
// and every slider starts at Off. The settings are saved in
// `KaraokeOptions`; the audio is `KaraokeMonitor` (KaraokeMonitor.swift).
// These are the pure parts: the settings, the presets, the mapping from the
// sliders to the audio units' parameters, and when a mic is heard.
// Design: work/karaoke-mode-renders/round2/score-notes/round2c/README.md.

/// A mic's effects preset, chosen in Karaoke Controls.
enum KaraokeEffectPreset: String, Codable, CaseIterable, Identifiable {
    case none, hall, room, stadium

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "None"
        case .hall: return "Hall"
        case .room: return "Room"
        case .stadium: return "Stadium"
        }
    }

    /// The Echo and Reverb (0…1) choosing the preset sets. A slider moved
    /// afterwards keeps its own value, and the preset stays chosen.
    var echo: Double {
        switch self {
        case .none: return 0
        case .room: return 0.10
        case .hall: return 0.20
        case .stadium: return 0.30
        }
    }

    var reverb: Double {
        switch self {
        case .none: return 0
        case .room: return 0.25
        case .hall: return 0.35
        case .stadium: return 0.50
        }
    }

    /// The reverb's room (`AVAudioUnitReverb.loadFactoryPreset`). None keeps
    /// a medium room for a Reverb slider moved by hand.
    var room: AVAudioUnitReverbPreset {
        switch self {
        case .none, .room: return .mediumRoom
        case .hall: return .largeHall
        case .stadium: return .cathedral
        }
    }
}

/// One mic's monitoring settings, each 0…1. A mic with nothing saved is
/// heard at `fresh` (70 %, no effects), so turning Hear mics on plays it
/// at once (the owner's choice, 30 Nov).
struct KaraokeMicEffects: Codable, Equatable {
    var volume = 0.0
    var echo = 0.0
    var reverb = 0.0
    var preset = KaraokeEffectPreset.none

    static let off = KaraokeMicEffects()
    /// A mic that has no settings of its own yet.
    static let fresh = KaraokeMicEffects(volume: 0.7)

    init(volume: Double = 0, echo: Double = 0, reverb: Double = 0, preset: KaraokeEffectPreset = .none) {
        self.volume = Self.unit(volume)
        self.echo = Self.unit(echo)
        self.reverb = Self.unit(reverb)
        self.preset = preset
    }

    /// The preset chosen: it sets Echo and Reverb; Volume is kept.
    func choosing(_ preset: KaraokeEffectPreset) -> KaraokeMicEffects {
        KaraokeMicEffects(volume: volume, echo: preset.echo, reverb: preset.reverb, preset: preset)
    }

    /// Clamped to 0…1; anything not a number is 0.
    static func unit(_ value: Double) -> Double { value.isFinite ? min(max(value, 0), 1) : 0 }

    // Saved by hand: a missing or unreadable field reads as Off, an unknown
    // preset as None, so a newer or damaged save never loses the others.
    private enum CodingKeys: String, CodingKey { case volume, echo, reverb, preset }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(volume: (try? values.decodeIfPresent(Double.self, forKey: .volume)) ?? 0,
                  echo: (try? values.decodeIfPresent(Double.self, forKey: .echo)) ?? 0,
                  reverb: (try? values.decodeIfPresent(Double.self, forKey: .reverb)) ?? 0,
                  preset: ((try? values.decodeIfPresent(String.self, forKey: .preset)) ?? nil)
                      .flatMap(KaraokeEffectPreset.init(rawValue:)) ?? .none)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(volume, forKey: .volume)
        try values.encode(echo, forKey: .echo)
        try values.encode(reverb, forKey: .reverb)
        try values.encode(preset.rawValue, forKey: .preset)
    }
}

/// What a mic's sliders set on its audio units: input → gain (a mixer's
/// volume) → `AVAudioUnitDelay` (echo) → `AVAudioUnitReverb` → the main
/// mixer → the Mac's output.
struct KaraokeEffectParameters: Equatable {
    /// The echo's repeat (s): a slap-back long enough to hear as an echo,
    /// short enough to stay with the words.
    static let echoTime = 0.28
    /// Feedback (%) at full Echo: each repeat at 40 %, fading in about four.
    static let echoFeedbackAtFull: Float = 40
    /// Wet share (%) at full Echo and full Reverb. `wetDryMix` crossfades,
    /// so 100 % would leave no dry voice: at most half and half, the voice
    /// always at least as loud as its effect.
    static let echoMixAtFull: Float = 50
    static let reverbMixAtFull: Float = 50
    /// The repeats are darkened, as a karaoke echo's are (Hz).
    static let echoLowPass: Float = 6_000
    /// Volume's taper: gain = volume², so the slider's middle is −12 dB and
    /// its top the mic as it is (0 dB). Never louder than the mic.
    static let volumeExponent = 2.0

    /// The gain mixer's `outputVolume` (0…1).
    var gain: Float
    var delayTime: Double
    var delayFeedback: Float
    var delayMix: Float
    var delayLowPass: Float
    /// No echo: the delay is bypassed (no colouring, no cost).
    var delayBypass: Bool
    var reverbRoom: AVAudioUnitReverbPreset
    var reverbMix: Float
    var reverbBypass: Bool

    init(_ effects: KaraokeMicEffects) {
        let volume = KaraokeMicEffects.unit(effects.volume)
        let echo = KaraokeMicEffects.unit(effects.echo)
        let reverb = KaraokeMicEffects.unit(effects.reverb)
        gain = Float(pow(volume, Self.volumeExponent))
        delayTime = Self.echoTime
        delayFeedback = Float(echo) * Self.echoFeedbackAtFull
        delayMix = Float(echo) * Self.echoMixAtFull
        delayLowPass = Self.echoLowPass
        delayBypass = echo <= 0
        reverbRoom = effects.preset.room
        reverbMix = Float(reverb) * Self.reverbMixAtFull
        reverbBypass = reverb <= 0
    }
}

/// When the mics are heard.
enum KaraokeMonitorRule {
    /// The picks heard through the Mac: none unless Hear mics and Karaoke
    /// are both on; then each pick whose Volume is above Off (a mic at Off
    /// isn't opened just to play silence), in pick order. Scoring plays no
    /// part: the mics can be heard with Scoring off.
    static func heard(hearMics: Bool, karaoke: Bool, picks: [KaraokeMicPick],
                      effects: [String: KaraokeMicEffects]) -> [KaraokeMicPick] {
        guard hearMics, karaoke else { return [] }
        return KaraokeMicPick.unique(picks).filter { (effects[$0.id] ?? .fresh).volume > 0 }
    }
}

/// A live input level for the meters: 16 segments over −60…0 dBFS, green,
/// then amber from −12 dB, red from −3 dB.
enum KaraokeLevelMeter {
    static let segments = 16
    static let floor = -60.0
    static let amberFrom = -12.0
    static let redFrom = -3.0

    enum Colour: Equatable { case green, amber, red }

    /// The level in dBFS of an RMS amplitude (0…1), at least `floor`.
    static func decibels(rms: Double) -> Double {
        guard rms.isFinite, rms > 0 else { return floor }
        return max(floor, min(0, 20 * log10(rms)))
    }

    /// How many segments are lit for an RMS amplitude.
    static func lit(rms: Double) -> Int {
        let share = (decibels(rms: rms) - floor) / -floor
        return Int((share * Double(segments)).rounded())
    }

    /// The colour of the 0-based segment `index`, by the level at its top.
    static func colour(index: Int) -> Colour {
        let top = floor + Double(index + 1) / Double(segments) * -floor
        if top > redFrom { return .red }
        if top > amberFrom { return .amber }
        return .green
    }
}
