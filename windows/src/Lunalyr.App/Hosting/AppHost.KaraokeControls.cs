// Karaoke Controls, Hear mics and the Cheer pad in the host (U7, Mac Test Builds 180–191). Started after scoring (they
// read its model, levels and ranking), stopped before it. Hear mics and the Cheer pad play through the PC only while this
// run may make sound (KaraokeAudioAllowed: not under --demo or --no-playback, nor while PlaybackGuard blocks); otherwise
// they get Core's silent chain and player. The overlays on every karaoke surface (the score strip, end card, night
// stats and the Cheer pad's floats) are wired to the controller here too.

using Lunalyr.App.Karaoke;
using Lunalyr.Platform.Audio;
using Lunalyr.Platform.Settings;
using Lunalyr.Shell;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;
using Microsoft.UI.Windowing;

namespace Lunalyr.App.Hosting;

internal sealed partial class AppHost
{
    private KaraokeMonitorService? _karaokeMonitor;
    private KaraokeCheerService? _karaokeCheer;
    private KaraokeCheerOutput? _cheerOutput;
    private KaraokeControlsWindow? _karaokeControls;
    private EventHandler<SettingsChangedEventArgs<AppSettings>>? _karaokeMonitorFollows;

    partial void StartKaraokeControls(AppController controller)
    {
        var scoring = _karaokeScoring;
        var monitor = new KaraokeMonitorService(() => _settings.Current,
            KaraokeAudio.Chains(() => KaraokeAudioAllowed, _ => new KaraokeMonitorOutput(() => KaraokeAudioAllowed, Log)),
            scoring?.Levels, Log);
        var output = new KaraokeCheerOutput(() => KaraokeAudioAllowed, Log);
        var cheer = new KaraokeCheerService(() => _settings.Current, KaraokeAudio.Players(() => KaraokeAudioAllowed, () => output), scoring?.Model);
        _karaokeMonitorFollows = (_, e) => monitor.SettingsChanged(e.OldValue, e.NewValue);
        _settings.Changed += _karaokeMonitorFollows;
        _karaokeMonitor = monitor;
        _karaokeCheer = cheer;
        _cheerOutput = output;
        // Scoring doesn't hear the singers back as the song while Hear mics really plays them.
        scoring?.UseHearMics(() => monitor.Audible);
        controller.UseKaraokeOverlays(scoring?.Model, cheer.Board);
        monitor.Start();
        if (!KaraokeAudioAllowed) _log.Info("Karaoke: Hear mics and the Cheer pad's sounds stay silent in this run (--demo or --no-playback).");
    }

    partial void StopKaraokeControls()
    {
        if (_karaokeControls is { } window)
        {
            _karaokeControls = null;
            _uiDispatcher?.TryEnqueue(window.Close);
        }
        _controller?.UseKaraokeOverlays(null, null);
        if (_karaokeMonitorFollows is { } follows) _settings.Changed -= follows;
        _karaokeMonitorFollows = null;
        _karaokeScoring?.UseHearMics(() => false);
        _karaokeMonitor?.Dispose();
        _karaokeMonitor = null;
        _karaokeCheer?.Dispose();
        _karaokeCheer = null;
        _cheerOutput?.Dispose();
        _cheerOutput = null;
    }

    partial void HaveKaraokeControls(ref bool has) => has = true;

    partial void ShowKaraokeControlsWindow(ref bool shown)
    {
        try
        {
            if (_karaokeControls is not { IsOpen: true })
            {
                var controller = _controller;
                _karaokeControls = new KaraokeControlsWindow(this, new KaraokeControlsSources
                {
                    Settings = _settings,
                    Song = () => controller?.KaraokeScoringSong() ?? KaraokeSongNow.None,
                    Scoring = _karaokeScoring,
                    Monitor = _karaokeMonitor,
                    Cheer = _karaokeCheer,
                    Melodies = KaraokeMelodies.For(_karaokeScoring, () => controller?.KaraokeScoringSong() ?? KaraokeSongNow.None,
                                                   Lunalyr.App.Tray.ShellUrlLauncher.Instance),
                    Devices = _microphones,
                    Screen = KaraokeFullScreen,
                    Bounds = DisplayBounds,
                });
            }
            _karaokeControls.Open(QuietWindows);
            shown = true;
        }
        catch (Exception ex)
        {
            // The window not opening must not take Lunalyr down; Karaoke works without it.
            ReportCrash(ex, "Karaoke Controls window", fatal: false);
        }
    }

    /// <summary>
    /// A display's whole bounds on the desktop, matched by its DisplayArea id (the full-screen part's display ids are
    /// assumed to be those; null when none matches, so the window stays where it is). UI thread.
    /// </summary>
    private static KaraokeRect? DisplayBounds(Lunalyr.Shell.Karaoke.KaraokeDisplay display)
    {
        var areas = DisplayArea.FindAll();
        for (var i = 0; i < areas.Count; i++)
        {
            var area = areas[i];
            if (area.DisplayId.Value.ToString(System.Globalization.CultureInfo.InvariantCulture) != display.Id) continue;
            var r = area.OuterBounds;
            return new KaraokeRect(r.X, r.Y, r.Width, r.Height);
        }
        return null;
    }
}
