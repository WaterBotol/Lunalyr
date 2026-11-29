// Karaoke follows AirPlay (the Mac's KaraokePlayerSwap, TB179): every settings change is handed to the swap on the UI
// thread, in order, and what it asks for (Player and karaokePlayerBefore, and the how-to) follows there, as a change of
// its own. Never from inside a Changed handler: listeners after this one would see the follow-up first and the older
// change last.

using Lunalyr.Shell.Extras;

namespace Lunalyr.App.Hosting;

internal sealed partial class AppHost
{
    private KaraokePlayerSwap? _karaokeSwap;

    /// <summary>Starts the swap from the settings as they are now: what they say at launch changes nothing.</summary>
    private void StartKaraokeSwap()
    {
        _karaokeSwap = new KaraokePlayerSwap(_settings.Current);
        _settings.Changed += (_, e) =>
        {
            var settings = e.NewValue;
            _tray.Post(() =>
            {
                if (_quitting || _karaokeSwap is not { } swap) return;
                var step = swap.Observe(settings);
                if (step.Update is { } update) _settings.Update(update);
                if (step.ShowGuide) ShowKaraokeGuide();
            });
        };
    }

    /// <summary>
    /// The Karaoke how-to: when Karaoke is turned on (unless "Don't show this again"), Settings' "How to Sing Along…" and
    /// the tray's while Karaoke is on. UI thread.
    /// </summary>
    internal void ShowKaraokeGuide()
    {
        if (_quitting || _app is null) return;
        _log.Info("Showing the Karaoke how-to.");
        _app.ShowKaraokeGuide();
    }
}
