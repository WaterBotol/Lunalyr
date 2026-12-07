// The seam between karaoke scoring (which listens to the picked microphones) and the lyrics that light with the singer's
// voice (the Mac's KaraokeVoiceLit.swift, 063c541, which reads the scoring model's live board). Scoring implements it;
// the karaoke stage reads it each frame through SceneSnapshot.KaraokeVoice. Reading never opens a microphone.

namespace Lunalyr.Core.Karaoke;

/// <summary>One point of a singer's pitch: song seconds and fractional MIDI note.</summary>
public readonly record struct KaraokeVoicePoint(double Time, double Midi);

/// <summary>
/// The loudest picked mic's voice as last heard (the Mac's <c>KaraokeLiveBoard</c> as voice-lit reads it).
/// </summary>
/// <param name="Time">The song time of the newest sample (s).</param>
/// <param name="Rms">That sample's RMS level, 0–1.</param>
/// <param name="Vibrato">Vibrato depth, 0–1.</param>
/// <param name="VibratoRate">Vibrato rate (Hz).</param>
/// <param name="Trail">Recent pitch, oldest first (absolute fractional MIDI).</param>
public sealed record KaraokeVoiceSample(double Time, double Rms, double Vibrato, double VibratoRate, IReadOnlyList<KaraokeVoicePoint> Trail);

/// <summary>Where the karaoke stage reads the singer's voice. Thread-safe; cheap to read every frame.</summary>
public interface IKaraokeLiveVoice
{
    /// <summary>The newest sample, or null while no mic listens (scoring off, no pick, between songs).</summary>
    KaraokeVoiceSample? Latest { get; }
}
