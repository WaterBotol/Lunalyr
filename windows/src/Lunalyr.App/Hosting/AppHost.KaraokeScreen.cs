// Karaoke full screen in the host (the Mac's KaraokeScreen.start, karaokeChanged and update, KaraokeScreen.swift, Test
// Builds 186 and 189; behaviour re-implemented, the rules are Lunalyr.Shell's KaraokeScreen). Turning Karaoke on picks the
// display it was turned on from (the one under the pointer, as the tray was clicked there); turning it off lets "Off on
// purpose" go. With Karaoke on and a connected display chosen, that display's wallpaper is raised into a topmost window
// over its whole bounds (KaraokeScreenWindow); Esc there leaves full screen.
//
// NOT RAISED YET: the wallpaper engine makes and owns its surface windows and can't yet draw one into a window it didn't
// make, so until it can (AttachKaraokeScreen, below, implemented beside the engine) no window is shown, which would
// cover the TV with an empty black window, and the tray's Full screen row is hidden (FindKaraokeFullScreen leaves it
// null). The choices are still followed and remembered. NOT VERIFIED LIVE.
//
// Also here, since this is the karaoke part that starts after the music video: the drama compilations' reel, checked
// with YouTube's oEmbed through the music video's own client (only when YouTube's player exists; none otherwise).

using Lunalyr.App.Extras;
using Lunalyr.App.Interop;
using Lunalyr.Platform.Desktop;
using Lunalyr.Platform.Settings;
using Lunalyr.Shell;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.App.Hosting;

internal sealed partial class AppHost
{
    private KaraokeFullScreenPart? _karaokeScreen;

    partial void StartKaraokeScreen(AppController controller)
    {
        // Karaoke's "Music video" and "K-dramas" backgrounds: the reel checks each compilation once with oEmbed.
        controller.UseKaraokeDramas(_youTubeHost is not null ? _musicVideoHttp : null);
        var part = new KaraokeFullScreenPart(this, controller);
        _karaokeScreen = part;
        part.Start();
    }

    partial void StopKaraokeScreen()
    {
        _karaokeScreen?.Stop();
        _karaokeScreen = null;
    }

    partial void FindKaraokeFullScreen(ref IKaraokeFullScreen? screen)
    {
        // Hidden while nothing can be raised: a Full screen row that changes nothing would mislead.
        if (_karaokeScreen is { CanRaise: true } part) screen = part;
    }

    /// <summary>Sets <paramref name="can"/> when the engine can draw a display's wallpaper into a window it didn't make.</summary>
    partial void KaraokeScreenCanRaise(ref bool can);

    /// <summary>
    /// Moves the wallpaper surface of <paramref name="monitor"/> (and YouTube's player, when it plays there) into
    /// <paramref name="window"/>, filling it; disposing <paramref name="attachment"/> puts them back under the desktop icons.
    /// Left null: nothing is raised. UI thread.
    /// </summary>
    partial void AttachKaraokeScreen(KaraokeScreenWindow window, MonitorInfo monitor, ref IDisposable? attachment);

    /// <summary>The Full screen row and the window it raises. Its state is read and changed on the UI thread.</summary>
    private sealed class KaraokeFullScreenPart(AppHost host, AppController controller) : IKaraokeFullScreen
    {
        private readonly object _gate = new();
        private KaraokeScreenWindow? _window;
        private IDisposable? _attachment;
        private KaraokeDisplay? _raised;
        private bool _stopped;

        public event EventHandler? Changed;

        public bool CanRaise
        {
            get
            {
                var can = false;
                host.KaraokeScreenCanRaise(ref can);
                return can;
            }
        }

        public void Start()
        {
            host._settings.Changed += OnSettingsChanged;
            // The displays coming or going reach the controller, which tells its status then.
            controller.StatusChanged += OnStatusChanged;
            // Karaoke left on from the last session keeps its display; only turning it on picks one.
            host._tray.Post(Update);
        }

        public void Stop()
        {
            lock (_gate) _stopped = true;
            host._settings.Changed -= OnSettingsChanged;
            controller.StatusChanged -= OnStatusChanged;
            host._tray.Post(Lower);
        }

        public IReadOnlyList<KaraokeDisplay> Displays() => [.. FloatingDisplays().Select(d => new KaraokeDisplay(d.Key, d.Name))];

        public KaraokeDisplay? Raised
        {
            get
            {
                lock (_gate) return _raised;
            }
        }

        public void Choose(string? displayId) => host._settings.Update(s => KaraokeScreen.Choose(s, displayId));

        private void OnSettingsChanged(object? sender, SettingsChangedEventArgs<AppSettings> e)
        {
            var (old, now) = (e.OldValue, e.NewValue);
            if (old.Karaoke != now.Karaoke)
            {
                // Not inside this handler: the other listeners must see this change before the one it makes.
                host._tray.Post(() =>
                {
                    var from = PointerDisplay();
                    var displays = Displays();
                    host._settings.Update(s => KaraokeScreen.KaraokeTurned(s, from, displays) ?? s);
                    Update();
                });
                return;
            }
            if (old.KaraokeScreen != now.KaraokeScreen || old.KaraokeScreenDeclined != now.KaraokeScreenDeclined) host._tray.Post(Update);
        }

        private void OnStatusChanged(object? sender, EventArgs e)
        {
            if (host._settings.Current.Karaoke || Raised is not null) host._tray.Post(Update);
        }

        /// <summary>The display under the pointer (as its key), or null.</summary>
        private static string? PointerDisplay()
        {
            if (!Win32.GetCursorPos(out var cursor)) return null;
            var monitor = ExtrasNative.MonitorFromPoint(cursor, ExtrasNative.MONITOR_DEFAULTTONEAREST);
            return FloatingDisplays().FirstOrDefault(d => d.Monitor.Handle == monitor)?.Key;
        }

        /// <summary>The display to raise now, raised (or none). UI thread.</summary>
        private void Update()
        {
            lock (_gate)
            {
                if (_stopped) return;
            }
            var settings = host._settings.Current;
            var choices = FloatingDisplays();
            var displays = choices.Select(d => new KaraokeDisplay(d.Key, d.Name)).ToList();
            var id = KaraokeScreen.Raised(settings.Karaoke, settings.KaraokeScreen, displays);
            var choice = id is null ? null : choices.FirstOrDefault(d => d.Key == id);
            if (choice is null || !CanRaise)
            {
                Lower();
                return;
            }
            if (_window?.Monitor is { } shown && shown.Handle == choice.Monitor.Handle && shown.Bounds == choice.Monitor.Bounds) return;
            Lower();
            try
            {
                _window = new KaraokeScreenWindow();
                _window.Leave += OnLeave;
                IDisposable? attachment = null;
                host.AttachKaraokeScreen(_window, choice.Monitor, ref attachment);
                if (attachment is null)
                {
                    Lower();
                    return;
                }
                _attachment = attachment;
                _window.Show(choice.Monitor);
                host._log.Info($"Karaoke: full screen on {choice.Name}.");
                SetRaised(new KaraokeDisplay(choice.Key, choice.Name));
            }
            catch (InvalidOperationException ex)
            {
                host._log.Warn("Karaoke: the full-screen window couldn't be made.", ex);
            }
        }

        private void OnLeave(object? sender, EventArgs e) => Choose(null);

        /// <summary>Back under the desktop icons. UI thread.</summary>
        private void Lower()
        {
            _attachment?.Dispose();
            _attachment = null;
            if (_window is { } window)
            {
                window.Leave -= OnLeave;
                window.Dispose();
                _window = null;
            }
            SetRaised(null);
        }

        private void SetRaised(KaraokeDisplay? display)
        {
            lock (_gate)
            {
                if (_raised == display) return;
                _raised = display;
            }
            Changed?.Invoke(this, EventArgs.Empty);
        }
    }
}
