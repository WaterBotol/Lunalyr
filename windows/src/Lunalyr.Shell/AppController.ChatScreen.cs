// The chat screen's side of the controller (Mac Test Builds 180–191: ChatScreenState's refresh in ChatScreen.swift):
// whether the main display's wallpaper is the chat screen, and the songs its sidebar lists as Recently played.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.NowPlaying;
using Lunalyr.Render.Scene;
using Lunalyr.Shell.ChatScreen;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell;

public sealed partial class AppController
{
    /// <summary>The chat screen: whether it shows, its sidebar, and Recently played.</summary>
    public ChatScreenState Chat { get; } = new();

    /// <summary>Works out again whether the chat screen shows (settings, Karaoke mode or the displays changed), and its sidebar.</summary>
    public void RefreshChatScreen()
    {
        AppSettings settings;
        string? main;
        lock (_gate)
        {
            if (_disposed) return;
            settings = _settings;
            main = _displays.Count > 0 ? _displays[0].Key : null;
        }
        Chat.SidebarShown = settings.ChatScreenSidebar;
        Chat.Update(ChatScreenState.Shows(settings, main));
    }

    partial void ChatScreenSettingsChanged(AppSettings old, AppSettings settings) => RefreshChatScreen();

    // Every song Lunalyr shows goes on the list, so it is there when the chat screen comes up.
    partial void ChatScreenSongKnown(MediaTrackInfo track, double duration)
    {
        if (!string.IsNullOrWhiteSpace(track.Title)) Chat.Play(new ChatSong(track.Title, track.Artist ?? ""));
    }

    // The song's cover, once the scene has it.
    partial void ChatScreenScenePublished(SceneSnapshot scene)
    {
        if (scene.Cover is { } cover && scene.Title is { } title) Chat.Cover(title, scene.Artist ?? "", cover);
    }
}
