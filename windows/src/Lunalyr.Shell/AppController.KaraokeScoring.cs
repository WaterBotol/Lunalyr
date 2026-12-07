// Karaoke scoring's hooks in the controller (Mac Test Builds 180–191: KaraokeScoringModel fed from the lyric clock).
// The scoring service reads the playing song from here (KaraokeScoringSong) and hears of every change that could open
// or close the microphones; the model goes on each scene as the singer's live voice while Scoring and Karaoke are on.

using Lunalyr.Core.Karaoke;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell;

public sealed partial class AppController
{
    private volatile KaraokeScoringService? _karaokeScoring;

    /// <summary>Wires the scoring service in (the host, at start-up), or out (null, before it is disposed).</summary>
    public void UseKaraokeScoring(KaraokeScoringService? service)
    {
        _karaokeScoring = service;
        AppSettings settings;
        lock (_gate) settings = _settings;
        SetKaraokeVoice(VoiceFor(settings));
    }

    /// <summary>The song playing now, for scoring: its id, timed lines, lyric time and the player's track. Any thread.</summary>
    public KaraokeSongNow KaraokeScoringSong()
    {
        LyricQuery? query;
        LyricResult? shown;
        lock (_gate)
        {
            query = _query;
            shown = _shown;
        }
        if (query is null) return KaraokeSongNow.None;
        var lines = shown is LyricResult.Synced synced ? synced.Lines : [];
        var (time, playing) = ReadClock();
        var (position, _) = ReadSongPosition();
        var player = new KaraokeNowPlaying(query.Title, query.Artist, query.Duration, double.IsNaN(position) ? double.NaN : position,
                                           IsStream: !(query.Duration > 0));
        return new KaraokeSongNow(query.RecordingKey, lines, double.IsNaN(time) ? null : time, playing, player);
    }

    /// <summary>Karaoke paused the song just before its end (Stop after each song): scoring's singing is over.</summary>
    public void KaraokeScoringSongReachedEnd() => _karaokeScoring?.SongReachedEnd();

    private IKaraokeLiveVoice? VoiceFor(AppSettings settings) =>
        _karaokeScoring is { } service && KaraokeScoringService.Enabled(settings) ? service.Model : null;

    partial void KaraokeScoringSettingsChanged(AppSettings old, AppSettings settings)
    {
        _karaokeScoring?.SettingsChanged(old, settings);
        if (KaraokeScoringService.Enabled(old) != KaraokeScoringService.Enabled(settings)) SetKaraokeVoice(VoiceFor(settings));
    }

    partial void KaraokeScoringTrackChanging(bool nothingPlaying) => _karaokeScoring?.SongChanged();

    partial void KaraokeScoringSongKnown(MediaTrackInfo track, double duration) => _karaokeScoring?.SongChanged();
}
