using Lunalyr.App.ChatScreen;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Platform.Desktop;
using Lunalyr.Shell;
using Lunalyr.Shell.ChatScreen;
using Lunalyr.Shell.Player;

namespace Lunalyr.App.Hosting;

// The chat screen's click-taking chrome (Mac Test Builds 180–191: ChatChromeController.start in AppDelegate): made on
// the UI thread once the controller exists, following the controller's chat screen state. Its commands go through the
// process's playback guard, as the desktop player's do.
internal sealed partial class AppHost
{
    private ChatChromeWindow? _chatChrome;
    private ChatFullScreenPart? _chatFullScreen;

    partial void StartChatScreen(AppController controller)
    {
        _tray.Post(() =>
        {
            if (_quitting || _chatChrome is not null) return;
            try
            {
                var commands = new PlayerCommands(() => _controller?.Monitor.Session,
                    () => _controller?.Monitor.Capabilities ?? PlayerCapabilities.None, PlaybackGuard.Process, Log);
                var chrome = new ChatChromeWindow(() => _controller ?? controller, commands, _tray.Post, Log)
                {
                    OnError = ex => ReportCrash(ex, "chat screen window procedure", fatal: false),
                    SidebarChosen = shown => _settings.Update(s => s with { ChatScreenSidebar = shown }),
                };
                controller.Chat.Changed += chrome.StateChanged;
                controller.RefreshChatScreen();
                var full = new ChatFullScreenPart(this, controller, chrome);
                chrome.Raise = full;
                chrome.Start();
                _chatChrome = chrome;
                _chatFullScreen = full;
                full.Start();
            }
            catch (Exception ex)
            {
                // The wallpaper carries on undocked, without the chrome.
                _log.Error("Couldn't start the chat screen.", ex);
            }
        });
    }

    partial void StopChatScreen()
    {
        // Stops come off the UI thread: the windows go on it, and the wallpaper's thread undocks at once.
        Render.Compositions.Stage.TextThreadDock.Set(null);
        if (_controller is { } controller && _chatChrome is { } chrome) controller.Chat.Changed -= chrome.StateChanged;
        _tray.Post(() =>
        {
            // The wallpaper's surface goes back under the desktop icons before the raised window closes.
            _chatFullScreen?.Stop();
            _chatFullScreen = null;
            _chatChrome?.Dispose();
            _chatChrome = null;
        });
    }

    // ---- Full screen (the Mac's ChatFullScreen and RaisedScreens, Test Builds 192–203: 12952a2, 1dace24) ------------
    //
    // A display showing the chat screen goes full screen by itself (the owner, 3 Dec), until it is left on purpose: its
    // wallpaper is raised into a topmost window over the display's whole bounds, taskbar included (RaisedScreenWindow),
    // and the chrome goes above it, laid out from the very top. Leaving: the header's button, or Esc once the chat has been
    // clicked. Windows' chat screen is on the main display only, so that is the one display raised.
    //
    // NOT RAISED YET: the wallpaper engine makes and owns its surface windows and can't yet draw one into a window it
    // didn't make (the same gap as Karaoke's full screen, AppHost.KaraokeScreen.cs). Until ChatScreenCanRaise and
    // AttachChatScreen are implemented beside the engine, nothing is raised, the header has no full-screen button, and the
    // chrome keeps clear of the taskbar as before. NOT VERIFIED LIVE.

    /// <summary>
    /// Sets <paramref name="can"/> when the engine can draw a display's wallpaper surface into a window it didn't make
    /// (<see cref="AttachChatScreen"/> works). Asked on the UI thread, whenever the chat screen's state changes.
    /// </summary>
    partial void ChatScreenCanRaise(ref bool can);

    /// <summary>
    /// Moves the wallpaper surface of <paramref name="monitor"/> into <paramref name="window"/> (a child filling its client
    /// area, the display's bounds in pixels), drawing on as before; disposing <paramref name="attachment"/> moves it back
    /// under the desktop icons. Left null: nothing is raised. UI thread, before the window shows.
    /// </summary>
    partial void AttachChatScreen(RaisedScreenWindow window, MonitorInfo monitor, ref IDisposable? attachment);

    /// <summary>The main display's full screen: the choices, the raised window, and the header's button. UI thread.</summary>
    private sealed class ChatFullScreenPart(AppHost host, AppController controller, ChatChromeWindow chrome) : IChatScreenRaise
    {
        // The displays left on purpose are kept in the settings (chatScreenFullScreenLeft, the Mac's ChatFullScreen.OffKey).
        private readonly ChatFullScreen _choices = new(
            load: () => host._settings.Current.ChatScreenFullScreenLeft,
            save: off => host._settings.Update(s => s with { ChatScreenFullScreenLeft = off }));
        private RaisedScreenWindow? _window;
        private IDisposable? _attachment;
        private string? _raisedKey;
        private bool _stopped;

        public void Start()
        {
            controller.Chat.Changed += OnChanged;
            controller.StatusChanged += OnStatusChanged;
            _choices.Changed += OnChanged;
            Follow();
        }

        public void Stop()
        {
            _stopped = true;
            controller.Chat.Changed -= OnChanged;
            controller.StatusChanged -= OnStatusChanged;
            _choices.Changed -= OnChanged;
            Lower();
        }

        private bool CanRaise
        {
            get
            {
                var can = false;
                host.ChatScreenCanRaise(ref can);
                return can;
            }
        }

        /// <summary>The main display's key, while the chat screen shows there and it can be raised; else null.</summary>
        private string? Showing() =>
            controller.Chat.Showing && controller.DisplayKeys is [var main, ..] && CanRaise ? main : null;

        public bool? Button => Showing() is { } key ? _choices.Raised.Contains(key) : null;

        public bool Raised => _attachment is not null;

        public void Toggle()
        {
            if (Showing() is { } key) _choices.Toggle(key);
        }

        // Changes arrive on any thread; the window is made and moved on the UI thread.
        private void OnChanged() => host._tray.Post(Follow);

        private void OnStatusChanged(object? sender, EventArgs e)
        {
            // The displays came or went: the main display may be another.
            if (controller.Chat.Showing || Raised) host._tray.Post(Follow);
        }

        private void OnLeave(object? sender, EventArgs e)
        {
            if (_raisedKey is { } key) _choices.Leave(key);
        }

        /// <summary>The choices follow the displays showing the chat screen; the window follows the choices.</summary>
        private void Follow()
        {
            if (_stopped) return;
            var key = Showing();
            _choices.Update(key is null ? [] : [key]);
            var display = key is not null && _choices.Raised.Contains(key) ? FloatingDisplays().FirstOrDefault(d => d.Key == key) : null;
            if (display is null)
            {
                Lower();
                Tell();
                return;
            }
            if (_window?.Monitor is { } shown && _raisedKey == key && shown.Handle == display.Monitor.Handle
                && shown.Bounds == display.Monitor.Bounds)
            {
                Tell();
                return;
            }
            Lower();
            try
            {
                _window = new RaisedScreenWindow("Lunalyr chat screen, full screen");
                _window.Leave += OnLeave;
                _window.Restacked += OnRestacked;
                IDisposable? attachment = null;
                host.AttachChatScreen(_window, display.Monitor, ref attachment);
                if (attachment is null) Lower();
                else
                {
                    _attachment = attachment;
                    _raisedKey = key;
                    _window.Show(display.Monitor);
                    host._log.Info($"Chat screen: full screen on {display.Name}.");
                }
            }
            catch (InvalidOperationException ex)
            {
                host._log.Warn("Chat screen: the full-screen window couldn't be made.", ex);
                Lower();
            }
            // The chrome goes above the window, laid out from the very top, its button saying Exit Full Screen.
            Tell();
        }

        private void OnRestacked(object? sender, EventArgs e) => chrome.Restack();

        /// <summary>Back under the desktop icons: the surface first, then the window (closing it would close the surface).</summary>
        private void Lower()
        {
            var was = _attachment is not null;
            try
            {
                _attachment?.Dispose();
            }
            finally
            {
                _attachment = null;
                _raisedKey = null;
                if (_window is { } window)
                {
                    window.Leave -= OnLeave;
                    window.Restacked -= OnRestacked;
                    window.Dispose();
                    _window = null;
                }
            }
            if (was) host._log.Info("Chat screen: out of full screen.");
        }

        private (bool? Button, bool Raised)? _told;

        /// <summary>The chrome lays out and draws again when its button or the raise changed.</summary>
        private void Tell()
        {
            var now = (Button, Raised);
            if (_told == now) return;
            _told = now;
            chrome.StateChanged();
        }
    }
}
