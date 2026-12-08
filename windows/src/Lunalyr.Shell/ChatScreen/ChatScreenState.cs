// The chat screen's state (the Mac's ChatScreenState and ChatScreen.shows in ChatScreen.swift, Test Builds 180–191):
// Lunalyr's own code, ported. Windows lists Recently played in place of the Mac's Up next (the owner, 7 Dec 2026).

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Floating;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.ChatScreen;

/// <summary>
/// Whether the wallpaper is the chat screen, whether its sidebar shows, and the songs its sidebar lists. Any thread;
/// <see cref="Changed"/> is raised on the thread that made the change.
/// </summary>
public sealed class ChatScreenState
{
    private readonly object _gate = new();
    private bool _showing;
    private bool _sidebarShown = true;

    /// <summary>The songs Lunalyr showed this session, the one playing apart.</summary>
    public RecentlyPlayed Recent { get; } = new();

    /// <summary>Raised when it starts or stops showing, the sidebar is shown or hidden, or the songs change.</summary>
    public event Action? Changed;

    /// <summary>Whether the main display's wallpaper is the chat screen.</summary>
    public bool Showing
    {
        get { lock (_gate) return _showing; }
    }

    /// <summary>
    /// Whether the sidebar is shown (its hide button; the Mac's <c>custom.chatScreen.sidebar</c>, default on): follows
    /// <see cref="AppSettings.ChatScreenSidebar"/> (AppController.RefreshChatScreen); the chrome saves a choice there.
    /// </summary>
    public bool SidebarShown
    {
        get { lock (_gate) return _sidebarShown; }
        set
        {
            lock (_gate)
            {
                if (_sidebarShown == value) return;
                _sidebarShown = value;
            }
            Changed?.Invoke();
        }
    }

    /// <summary>Sets whether it shows; true when that changed.</summary>
    public bool Update(bool showing)
    {
        lock (_gate)
        {
            if (_showing == showing) return false;
            _showing = showing;
        }
        Changed?.Invoke();
        return true;
    }

    /// <summary>The song playing is <paramref name="song"/> (the one before goes down the list).</summary>
    public void Play(ChatSong song)
    {
        if (Recent.Play(song)) Changed?.Invoke();
    }

    /// <summary>The song playing has its cover.</summary>
    public void Cover(string title, string artist, Core.Colour.CoverArt? cover)
    {
        if (Recent.Cover(title, artist, cover)) Changed?.Invoke();
    }

    /// <summary>
    /// Whether the wallpaper on <paramref name="main"/> (the main display's key; null while displays aren't known) is
    /// the chat screen (the Mac's <c>ChatScreen.shows(display:)</c>): its lyrics are on the desktop in the Text messages
    /// layout, outside Karaoke mode, and (Windows' own) the wallpaper isn't paused: a paused wallpaper draws no chat.
    /// </summary>
    public static bool Shows(AppSettings settings, string? main)
    {
        ArgumentNullException.ThrowIfNull(settings);
        if (settings.Karaoke || settings.WallpaperPaused) return false;
        if (main is null)
            return settings.Surface == LyricsSurface.Desktop && settings.LyricComposition == CompositionKind.TextMessages.Id();
        return settings.DisplayChoice(main).OnDesktop()
               && settings.LookFor(main, LyricsSurface.Desktop, main).LyricComposition == CompositionKind.TextMessages.Id();
    }
}
