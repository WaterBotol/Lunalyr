namespace Lunalyr.Core.Karaoke.Tunes;

/// <summary>What learning while listening is doing (the Mac's <c>KaraokeTuneLearner.Status</c>).</summary>
public enum KaraokeTuneLearnerStatus
{
    Off,
    /// <summary>On, with nothing to learn from right now (or from this part).</summary>
    Waiting,
    /// <summary>The PC's audio can't be listened to yet (kept from the Mac; Windows' capture asks for nothing).</summary>
    NotPermitted,
    /// <summary>The song plays, but nothing has come through for a while.</summary>
    Unheard,
    Listening,
    /// <summary>This song was heard often enough.</summary>
    Known,
    /// <summary>The vocal remover can't run on this PC (Windows: there is no other way of hearing the vocal).</summary>
    Unavailable,
}

/// <summary>What is known of the song being scored (the Mac's <c>KaraokeScoringModel.GuideStatus</c>).</summary>
public readonly record struct KaraokeGuideStatus(KaraokeGuideKind Kind, bool AlsoLearned = false)
{
    public static KaraokeGuideStatus None => new(KaraokeGuideKind.None);
    public static KaraokeGuideStatus Chart => new(KaraokeGuideKind.Chart);
    public static KaraokeGuideStatus Learned => new(KaraokeGuideKind.Learned);

    /// <summary>The chart's timing doesn't fit this version; <paramref name="learned"/>: a learned tune is used instead.</summary>
    public static KaraokeGuideStatus ChartDoesNotFit(bool learned) => new(KaraokeGuideKind.ChartDoesNotFit, learned);
}

public enum KaraokeGuideKind
{
    None,
    Chart,
    Learned,
    ChartDoesNotFit,
}

/// <summary>
/// Karaoke Controls › Song Melodies: its words (the Mac's KaraokeMelodiesCopy, KaraokeMelodiesSection.swift, 2388a67,
/// ab4f605, f013f64, 9caf4d5). Windows words where the Mac names its own things: "this PC", Windows' music apps,
/// Energy saver, and no macOS privacy pane. Windows learns no tune while listening, so the caption doesn't say it does.
/// </summary>
public static class KaraokeMelodiesCopy
{
    public const string Title = "Song Melodies";
    public const string Caption = "The pitch strip shows the notes ahead for songs it knows. It saves notes, never sound, on this PC.";
    public const string Learn = "Learn tunes while I listen";
    public static readonly string LearnCaption = $"Also learns songs you just play in Apple Music or Spotify, with Karaoke off too. It hears only that app, and stops once it knows a song, after about {KaraokeTune.MostTakes} plays. Uses a little more power; pauses while Energy saver is on.";
    public const string Add = "Add UltraStar Charts…";
    public const string AddHelp = "Choose UltraStar .txt files, or a folder of them. Each is matched to songs by its title and artist.";
    public const string AddForSong = "Add for This Song…";
    public const string AddForSongHelp = "Choose the chart for the song playing now, even if its title is spelled another way";
    /// <summary>Add for This Song with nothing playing.</summary>
    public const string PlayFirst = "Play the song first, then add its chart.";
    public const string Find = "Find Charts on USDB";
    public const string FindHelp = "Opens USDB, a community library of UltraStar charts, in your browser. It needs a free account.";
    public const string Site = "https://usdb.animux.de/";
    public const string Clear = "Clear…";
    public const string ClearButton = "Clear Melodies";
    public const string ClearTitle = "Clear every song melody?";
    /// <summary>The Mac's "The learned melodies and the added charts…": Windows learns none, so only the charts.</summary>
    public const string ClearMessage = "The added charts are removed from this PC. Your original chart files stay where they are.";

    /// <summary>"12 learned, 3 charts".</summary>
    public static string? Count(int learned, int charts)
    {
        var parts = new[] { learned > 0 ? $"{learned} learned" : null, charts > 0 ? $"{charts} chart{(charts == 1 ? "" : "s")}" : null };
        var text = string.Join(", ", parts.OfType<string>());
        return text.Length == 0 ? null : text;
    }

    /// <summary>What learning while listening is doing.</summary>
    public static string? Learning(KaraokeTuneLearnerStatus status) => status switch
    {
        KaraokeTuneLearnerStatus.NotPermitted => "Lunalyr can’t hear your music yet.",
        KaraokeTuneLearnerStatus.Unheard => "Nothing is coming through from your music app. Check that it plays through this PC’s speakers or headphones.",
        KaraokeTuneLearnerStatus.Listening => "Learning this song now.",
        KaraokeTuneLearnerStatus.Known => "This song is already learned.",
        KaraokeTuneLearnerStatus.Unavailable => "This PC can’t take the vocal out of songs, so tunes aren’t learned while you listen.",
        _ => null,
    };

    /// <summary>What is known of the song being scored.</summary>
    public static string? Status(KaraokeGuideStatus status) => status.Kind switch
    {
        KaraokeGuideKind.Chart => "This song: notes from your UltraStar chart.",
        KaraokeGuideKind.Learned => "This song: notes learned from an earlier play.",
        KaraokeGuideKind.ChartDoesNotFit => "This song: your chart’s timing doesn’t fit this version, so it isn’t used."
                                            + (status.AlsoLearned ? " The notes learned from an earlier play are." : ""),
        _ => null,
    };

    /// <summary>What adding charts did.</summary>
    public static string Added(int added, IReadOnlyList<string> problems)
    {
        ArgumentNullException.ThrowIfNull(problems);
        var text = added == 1 ? "1 chart added." : $"{added} charts added.";
        if (problems.Count == 0)
        {
            return text;
        }
        var shown = string.Join("; ", problems.Take(3));
        var more = problems.Count > 3 ? $"; and {problems.Count - 3} more" : "";
        return (added > 0 ? text + " Not added: " : "Not added: ") + shown + more + ".";
    }
}
