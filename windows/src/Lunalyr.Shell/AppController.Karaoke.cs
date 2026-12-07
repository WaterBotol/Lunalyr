// Karaoke mode's seams in the controller (Mac Test Builds 180–191): every scene carries Karaoke's choices
// (KaraokeSceneOptions), the karaoke background's and overlays' state and the singer's live voice; and the parts of
// Karaoke that live in their own files hook in here through partial methods. Each hook is implemented (or not) in its
// own AppController.<Part>.cs file:
//   Chat screen (the wallpaper as a chat app)      ChatScreen…            AppController.ChatScreen.cs
//   Karaoke backgrounds (scenes, videos, dramas)   KaraokeBackground…     AppController.KaraokeBackground.cs
//   Stop after each song                           KaraokeSongEnd…        AppController.KaraokeSongEnd.cs
//   Scoring (microphones)                          KaraokeScoring…        AppController.KaraokeScoring.cs
//   Score overlays and the Cheer pad               KaraokeOverlay…        AppController.KaraokeOverlays.cs
// Settings hooks run after the new settings are in place, outside the controller's lock; track hooks as a track
// changes or its length becomes known; scene hooks each time a scene is handed to the renderer. Any thread.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell;

public sealed partial class AppController
{
    // Set by the parts above; every new scene starts with them (under _gate).
    private KaraokeBackdropState _karaokeBackdrop = KaraokeBackdropState.None;
    private KaraokeOverlayState _karaokeOverlay = KaraokeOverlayState.None;
    private IKaraokeLiveVoice? _karaokeVoice;

    /// <summary><paramref name="scene"/> with Karaoke's switch, choices and live parts as they are now. Under <see cref="_gate"/>.</summary>
    private SceneSnapshot WithKaraokeLocked(SceneSnapshot scene, AppSettings settings) => scene with
    {
        Karaoke = settings.Karaoke,
        KaraokeOptions = settings.KaraokeSceneOptions(),
        KaraokeBackdrop = _karaokeBackdrop,
        KaraokeOverlay = _karaokeOverlay,
        KaraokeVoice = _karaokeVoice,
    };

    /// <summary>
    /// The ways karaoke shows readings for surfaces whose styles show them <paramref name="styles"/>, worked out as other
    /// surfaces' readings (the Mac's <c>karaokeReadingDisplays</c>, 063c541): under the line while Karaoke's Readings ›
    /// romanises, even where Settings' readings are off.
    /// </summary>
    private static IReadOnlyList<RomanizationDisplay> KaraokeReadingDisplays(AppSettings settings, IReadOnlyList<RomanizationDisplay> styles) =>
        KaraokeText.ReadingDisplays(styles, settings.Karaoke, KaraokeChoices.ParseReadingsMode(settings.KaraokeReadings));

    /// <summary>Karaoke's switch or its Readings choice changed, so the readings worked out may need to change.</summary>
    private static bool KaraokeReadingsChanged(AppSettings old, AppSettings settings) =>
        old.Karaoke != settings.Karaoke || old.KaraokeReadings != settings.KaraokeReadings;

    /// <summary>The karaoke background's state for the layers (from AppController.KaraokeBackground.cs).</summary>
    public void SetKaraokeBackdrop(KaraokeBackdropState state) =>
        UpdateKaraokeScene(() => _karaokeBackdrop = state ?? KaraokeBackdropState.None);

    /// <summary>The karaoke overlays' state (from the score and cheer parts).</summary>
    public void SetKaraokeOverlay(KaraokeOverlayState state) =>
        UpdateKaraokeScene(() => _karaokeOverlay = state ?? KaraokeOverlayState.None);

    /// <summary>The singer's live voice while scoring listens, or null (from the scoring part).</summary>
    public void SetKaraokeVoice(IKaraokeLiveVoice? voice) => UpdateKaraokeScene(() => _karaokeVoice = voice);

    private void UpdateKaraokeScene(Action change)
    {
        lock (_gate)
        {
            if (_disposed) return;
            change();
            var next = WithKaraokeLocked(_scene, _settings);
            if (next == _scene) return;
            _scene = next;
        }
        PublishScene();
    }

    /// <summary>Hands every part its settings change (from <see cref="ApplySettings"/>).</summary>
    private void KaraokeSettingsChanged(AppSettings old, AppSettings settings)
    {
        ChatScreenSettingsChanged(old, settings);
        KaraokeBackgroundSettingsChanged(old, settings);
        KaraokeSongEndSettingsChanged(old, settings);
        KaraokeScoringSettingsChanged(old, settings);
        KaraokeOverlaySettingsChanged(old, settings);
    }

    /// <summary>A track is changing (null session: nothing plays).</summary>
    private void KaraokeTrackChanging(bool nothingPlaying)
    {
        ChatScreenTrackChanging(nothingPlaying);
        KaraokeBackgroundTrackChanging(nothingPlaying);
        KaraokeSongEndTrackChanging(nothingPlaying);
        KaraokeScoringTrackChanging(nothingPlaying);
    }

    /// <summary>The track's length is known, so it is a song.</summary>
    private void KaraokeSongKnown(MediaTrackInfo track, double duration)
    {
        ChatScreenSongKnown(track, duration);
        KaraokeBackgroundSongKnown(track, duration);
        KaraokeSongEndSongKnown(track, duration);
        KaraokeScoringSongKnown(track, duration);
    }

    /// <summary>A scene was handed to the renderer.</summary>
    private void KaraokeScenePublished(SceneSnapshot scene)
    {
        ChatScreenScenePublished(scene);
        KaraokeScoringScenePublished(scene);
        KaraokeOverlayScenePublished(scene);
    }

    // ---- Chat screen ----
    partial void ChatScreenSettingsChanged(AppSettings old, AppSettings settings);
    partial void ChatScreenTrackChanging(bool nothingPlaying);
    partial void ChatScreenSongKnown(MediaTrackInfo track, double duration);
    partial void ChatScreenScenePublished(SceneSnapshot scene);

    // ---- Karaoke backgrounds ----
    partial void KaraokeBackgroundSettingsChanged(AppSettings old, AppSettings settings);
    partial void KaraokeBackgroundTrackChanging(bool nothingPlaying);
    partial void KaraokeBackgroundSongKnown(MediaTrackInfo track, double duration);

    /// <summary>
    /// While Karaoke is on: the background layer id the karaoke background draws, or leave null for the wallpaper
    /// chosen before (My Wallpaper). Asked by <c>BackgroundLayerFor</c>; call <c>PublishLayers</c> when it changes.
    /// </summary>
    partial void KaraokeBackgroundLayer(AppSettings settings, ref string? layer);

    // ---- Stop after each song ----
    partial void KaraokeSongEndSettingsChanged(AppSettings old, AppSettings settings);
    partial void KaraokeSongEndTrackChanging(bool nothingPlaying);
    partial void KaraokeSongEndSongKnown(MediaTrackInfo track, double duration);

    // ---- Scoring ----
    partial void KaraokeScoringSettingsChanged(AppSettings old, AppSettings settings);
    partial void KaraokeScoringTrackChanging(bool nothingPlaying);
    partial void KaraokeScoringSongKnown(MediaTrackInfo track, double duration);
    partial void KaraokeScoringScenePublished(SceneSnapshot scene);

    // ---- Score overlays and the Cheer pad ----
    partial void KaraokeOverlaySettingsChanged(AppSettings old, AppSettings settings);
    partial void KaraokeOverlayScenePublished(SceneSnapshot scene);
}
