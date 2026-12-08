using Lunalyr.Core.Compositions;
using Lunalyr.Core.Floating;
using Lunalyr.Shell.ChatScreen;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// When the wallpaper is the chat screen, and its state (the Mac's ChatScreenTests: testUpNextIsReadWhileADisplayShows-
/// TheChatScreen becomes Windows' own, with Recently played in place of Up next). Settings live in memory only.
/// </summary>
public class ChatScreenStateTests
{
    private static readonly AppSettings TextMessages = new AppSettings { LyricComposition = "textMessages" }.Normalized();

    [Fact]
    public void TheChatScreenShowsWhereTheDesktopLyricsUseTextMessages()
    {
        Assert.True(ChatScreenState.Shows(TextMessages, null));
        Assert.True(ChatScreenState.Shows(TextMessages, "main"));
        Assert.False(ChatScreenState.Shows(new AppSettings { LyricComposition = "hinge" }.Normalized(), "main"));
        // Not in Karaoke mode, nor on a paused wallpaper, nor while the main display's lyrics float over the apps instead.
        Assert.False(ChatScreenState.Shows(TextMessages with { Karaoke = true }, "main"));
        Assert.False(ChatScreenState.Shows(TextMessages with { WallpaperPaused = true }, "main"));
        Assert.False(ChatScreenState.Shows(TextMessages.WithDisplayChoice("main", DisplayLyrics.Floating), "main"));
        Assert.True(ChatScreenState.Shows(TextMessages.WithDisplayChoice("main", DisplayLyrics.Both), "main"));
    }

    [Fact]
    public void ItsStateSaysWhenItChanges()
    {
        var state = new ChatScreenState();
        var changes = 0;
        state.Changed += () => changes++;
        Assert.False(state.Showing);
        Assert.True(state.SidebarShown);
        Assert.True(state.Update(true));
        Assert.False(state.Update(true));
        state.SidebarShown = false;
        state.SidebarShown = false;
        state.Play(new ChatSong("Kites", "Mara Quill"));
        state.Play(new ChatSong("Kites", "Mara Quill"));
        Assert.Equal(3, changes);
        Assert.True(state.Showing);
        Assert.False(state.SidebarShown);
    }

    [Fact]
    public void TheSidebarIsASavedSettingOnByDefault()
    {
        // Windows only: the Mac's custom.chatScreen.sidebar as settings.json's chatScreenSidebar.
        Assert.True(new AppSettings().ChatScreenSidebar);
        var hidden = new AppSettings { ChatScreenSidebar = false };
        Assert.Equal(["chatScreenSidebar"], AppSettings.ChangedKeys(new AppSettings(), hidden));
        var json = System.Text.Json.JsonSerializer.Serialize(hidden, AppSettingsJsonContext.Default.AppSettings);
        Assert.False(System.Text.Json.JsonSerializer.Deserialize(json, AppSettingsJsonContext.Default.AppSettings)!.Normalized().ChatScreenSidebar);
    }
}
