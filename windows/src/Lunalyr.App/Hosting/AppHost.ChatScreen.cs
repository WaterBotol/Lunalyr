using Lunalyr.App.ChatScreen;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Core.Playback;
using Lunalyr.Shell;
using Lunalyr.Shell.Player;

namespace Lunalyr.App.Hosting;

// The chat screen's click-taking chrome (Mac Test Builds 180–191: ChatChromeController.start in AppDelegate): made on
// the UI thread once the controller exists, following the controller's chat screen state. Its commands go through the
// process's playback guard, as the desktop player's do.
internal sealed partial class AppHost
{
    private ChatChromeWindow? _chatChrome;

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
                chrome.Start();
                _chatChrome = chrome;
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
            _chatChrome?.Dispose();
            _chatChrome = null;
        });
    }
}
