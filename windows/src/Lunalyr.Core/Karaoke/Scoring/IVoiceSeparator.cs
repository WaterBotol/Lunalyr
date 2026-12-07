// What takes the lead vocal out of the song's mix for Karaoke scoring's Melody (the Mac's KaraokeVoiceSeparator,
// KaraokeMelody.swift, Test Builds 180–191, where Apple's AUSoundIsolation fills it). On Windows the owner chose SCNet
// (7 Dec 2026, "Port it anyway"): its implementation lives in Core/Karaoke/Separation (PK-F) and is handed to scoring by
// AppHost.KaraokeScoring.cs. Without one, Melody is left out and Pitch is judged by Key fit alone, as the Mac does when
// its isolation is unavailable. Tests use a stand-in.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>Isolates the lead voice from a piece of the song's mono mix.</summary>
public interface IVoiceSeparator
{
    /// <summary>
    /// The lead voice of <paramref name="mix"/> (mono samples at <paramref name="sampleRate"/>): as many samples as
    /// came in, sample k the voice of input sample k. May be called on a background thread, one piece at a time; a
    /// piece is a few seconds long (<c>KaraokeMelody.SeparatorPieceSeconds</c>). Returning an empty array (a
    /// failure) leaves that piece out.
    /// </summary>
    float[] Separate(ReadOnlySpan<float> mix, int sampleRate);
}
