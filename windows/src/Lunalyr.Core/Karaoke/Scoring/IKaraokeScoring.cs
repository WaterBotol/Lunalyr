// What the rest of Karaoke reads of scoring (the Mac's KaraokeScoringModel's published state, KaraokeScoringModel.swift,
// 2c4e346, 28b56be; Test Builds 180–191, Lunalyr's own lines): the status for the panel, the live board for the strip and
// voice-lit, and the song's result, ranking entry and card time for the end card. KaraokeScoringModel implements it.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>What scoring is doing (Mac <c>KaraokeScoringModel.Status</c>).</summary>
public enum KaraokeScoringStatusKind
{
    /// <summary>Scoring or Karaoke is off.</summary>
    Off,
    /// <summary>On, but no microphone is picked: nothing listens.</summary>
    NoMicrophone,
    /// <summary>On, but nothing to score right now (no timed lyrics, paused, or the song's singing is over).</summary>
    Waiting,
    /// <summary>Checking microphone access.</summary>
    Asking,
    /// <summary>At least one picked mic is open.</summary>
    Listening,
    /// <summary>Microphone access is off in Windows Settings.</summary>
    Denied,
    /// <summary>Every picked mic failed (each mic's own reason is on its live state).</summary>
    Failed,
}

/// <summary>Scoring's status, with the failure's message.</summary>
public readonly record struct KaraokeScoringStatus(KaraokeScoringStatusKind Kind, string? Message = null)
{
    public static KaraokeScoringStatus Off => new(KaraokeScoringStatusKind.Off);
    public static KaraokeScoringStatus NoMicrophone => new(KaraokeScoringStatusKind.NoMicrophone);
    public static KaraokeScoringStatus Waiting => new(KaraokeScoringStatusKind.Waiting);
    public static KaraokeScoringStatus Asking => new(KaraokeScoringStatusKind.Asking);
    public static KaraokeScoringStatus Listening => new(KaraokeScoringStatusKind.Listening);
    public static KaraokeScoringStatus Denied => new(KaraokeScoringStatusKind.Denied);
    public static KaraokeScoringStatus Failed(string message) => new(KaraokeScoringStatusKind.Failed, message);

    public bool IsFailure => Kind == KaraokeScoringStatusKind.Failed;

    /// <summary>A line for the tray panel's Scoring row (null: none).</summary>
    public string? Caption => Kind switch
    {
        KaraokeScoringStatusKind.NoMicrophone => "Pick at least one microphone to start scoring",
        KaraokeScoringStatusKind.Asking => "Waiting for microphone access…",
        KaraokeScoringStatusKind.Listening => "Listening",
        KaraokeScoringStatusKind.Denied => "Microphone access is off in Settings › Privacy & security › Microphone.",
        KaraokeScoringStatusKind.Failed => Message,
        _ => null,
    };
}

/// <summary>What the player says is playing, for the song's end and the ranking: the position is the player's own (no lyric offset).</summary>
public readonly record struct KaraokeNowPlaying(string Title, string Artist, double Duration, double Position, bool IsStream = false);

/// <summary>Scoring's published state. Thread-safe; every property is cheap to read each frame.</summary>
public interface IKaraokeScoring
{
    KaraokeScoringStatus Status { get; }

    /// <summary>
    /// Every picked mic's live state and the one note window they share, replaced about 33 times a second while singing
    /// (the newest board; read it per frame rather than waiting for <see cref="LiveChanged"/>).
    /// </summary>
    KaraokeLiveBoard Live { get; }

    /// <summary>The song's result once the singing is over (null until then, and when no mic sang).</summary>
    KaraokeSongResult? Result { get; }

    /// <summary>The ranking entry the result made, for "New #N!" (<c>Ranking.Rank(entry.Id)</c>).</summary>
    KaraokeRankingEntry? RankedEntry { get; }

    /// <summary>
    /// The song time the end card comes in at: the last line gone, or, when the song stops at its end first,
    /// 1.6 s (<c>EndCardSettle</c>) before that moment (song time stands still there).
    /// </summary>
    double? CardStart { get; }

    /// <summary>The 30-day ranking each result is added to.</summary>
    KaraokeRanking Ranking { get; }

    /// <summary>The status, result, ranked entry or card time changed. Any thread.</summary>
    event EventHandler? Changed;

    /// <summary>A new live board went out. Any thread.</summary>
    event EventHandler? LiveChanged;
}
