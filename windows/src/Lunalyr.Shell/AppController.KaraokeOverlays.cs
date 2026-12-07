// Karaoke's overlays in the controller (U6 and U7): what each scene carries for the score strip, the end card, the night
// stats and the Cheer pad's floats (KaraokeOverlayState). The live objects travel by reference: a frame reads scoring's
// newest board and the board's newest floats itself. The scene is published again only when something arrives that the
// render thread can't see coming: scoring's result or card time changing (its Changed, never its 33-a-second LiveChanged),
// or a float being sent. Wired by the host once scoring and the Cheer pad have started (UseKaraokeOverlays).

using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.ScoreScreen;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell;

public sealed partial class AppController
{
    private readonly Lock _overlayLock = new();
    private IKaraokeScoring? _overlayScoring;
    private KaraokeCheerBoard? _overlayCheers;
    private KaraokeNight? _overlayNight;
    private int _overlayRevision;

    /// <summary>
    /// Wires the overlays to scoring (<paramref name="scoring"/>: its status, live board, result and ranking) and to the
    /// Cheer pad's floats (<paramref name="cheers"/>), or out (nulls, before they are disposed). The host, after both start.
    /// </summary>
    public void UseKaraokeOverlays(IKaraokeScoring? scoring, KaraokeCheerBoard? cheers)
    {
        lock (_overlayLock)
        {
            if (_overlayScoring is { } oldScoring) oldScoring.Changed -= KaraokeOverlayArrived;
            if (_overlayCheers is { } oldCheers) oldCheers.Changed -= KaraokeFloatArrived;
            _overlayScoring = scoring;
            _overlayCheers = cheers;
            // Tonight's ranges, shared by every surface; a new night with new wiring.
            _overlayNight = scoring is null ? null : new KaraokeNight();
            if (scoring is not null) scoring.Changed += KaraokeOverlayArrived;
            if (cheers is not null) cheers.Changed += KaraokeFloatArrived;
        }
        RefreshKaraokeOverlay();
    }

    /// <summary>The overlays' state for <paramref name="settings"/>: nothing while Karaoke is off.</summary>
    private KaraokeOverlayState KaraokeOverlayFor(AppSettings settings)
    {
        IKaraokeScoring? scoring;
        KaraokeCheerBoard? cheers;
        KaraokeNight? night;
        lock (_overlayLock)
        {
            scoring = _overlayScoring;
            cheers = _overlayCheers;
            night = _overlayNight;
        }
        if (!settings.Karaoke || (scoring is null && cheers is null)) return KaraokeOverlayState.None;
        var scoringOn = KaraokeScoringService.Enabled(settings);
        return new KaraokeOverlayState
        {
            Scoring = scoringOn ? scoring : null,
            Night = scoringOn ? night : null,
            Cheers = cheers,
            StripShows = KaraokeStripLayout.StripShows(scoringOn, KaraokeMicEdits.Picks(settings).ToList()),
            Revision = Volatile.Read(ref _overlayRevision),
        };
    }

    private void RefreshKaraokeOverlay()
    {
        AppSettings settings;
        lock (_gate) settings = _settings;
        SetKaraokeOverlay(KaraokeOverlayFor(settings));
    }

    /// <summary>A result, a card time or a float arrived: the scene is published again so a frame is drawn. Any thread.</summary>
    private void KaraokeOverlayArrived(object? sender, EventArgs e)
    {
        Interlocked.Increment(ref _overlayRevision);
        RefreshKaraokeOverlay();
    }

    private void KaraokeFloatArrived() => KaraokeOverlayArrived(null, EventArgs.Empty);

    partial void KaraokeOverlaySettingsChanged(AppSettings old, AppSettings settings)
    {
        if (old.Karaoke == settings.Karaoke && old.KaraokeScoring == settings.KaraokeScoring
            && ReferenceEquals(old.KaraokeMicrophones, settings.KaraokeMicrophones)) return;
        SetKaraokeOverlay(KaraokeOverlayFor(settings));
    }
}
