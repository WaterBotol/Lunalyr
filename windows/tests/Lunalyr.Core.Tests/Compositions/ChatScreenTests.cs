using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// The chat screen's layout, words and Recently played (the Mac's ChatScreenTests). Its Up next, search and Play next
/// tests have nothing to test on Windows (no queue or search: the owner, 7 Dec 2026); Recently played has its own.
/// </summary>
public class ChatScreenTests
{
    // Ported from ChatScreenTests.swift: testTheSeekBarsClock
    [Fact]
    public void TheSeekBarsClock()
    {
        Assert.Equal("0:00", ChatScreenLayout.Clock(0));
        Assert.Equal("1:48", ChatScreenLayout.Clock(108.9));
        Assert.Equal("3:52", ChatScreenLayout.Clock(232));
        Assert.Equal("0:00", ChatScreenLayout.Clock(-3));
        Assert.Equal("0:00", ChatScreenLayout.Clock(double.NaN));
    }

    // Ported from ChatScreenTests.swift: testAStandInCoverKeepsItsColoursForTheSameSong
    [Fact]
    public void AStandInCoverKeepsItsColoursForTheSameSong()
    {
        Assert.Equal(ChatScreenLayout.Hue("Slow Tide"), ChatScreenLayout.Hue("Slow Tide"));
        Assert.NotEqual(ChatScreenLayout.Hue("Slow Tide"), ChatScreenLayout.Hue("Glasshouse"));
        Assert.InRange(ChatScreenLayout.Hue(""), 0, 0.9999);
        // The Mac's seed (1469598103934665603: FNV-1a's offset basis less its last digit, kept so a song's colours match), unchanged by no bytes.
        Assert.Equal(43 / 360.0, ChatScreenLayout.Hue(""), 12);
        Assert.Equal("S", ChatScreenLayout.Initial("slow Tide"));
        Assert.Equal("♪", ChatScreenLayout.Initial(""));
    }

    /// <summary>Where the parts sit: the sidebar below the top inset down the left, the header across the rest of the top, the chat under it.</summary>
    // Ported from ChatScreenTests.swift: testTheChatScreensPartsTileTheDisplay
    [Fact]
    public void TheChatScreensPartsTileTheDisplay()
    {
        var wide = ChatScreenLayout.Layout(1512, 982, top: 33, sidebarShown: true);
        Assert.False(wide.Compact);
        Assert.Equal(new RectD(0, 33, ChatScreenLayout.SidebarWidth, 949), wide.Sidebar);
        Assert.Equal(new RectD(ChatScreenLayout.SidebarWidth, 33, 1512 - ChatScreenLayout.SidebarWidth, ChatScreenLayout.HeaderHeight), wide.Header);
        Assert.Equal(wide.Header.Y + wide.Header.Height, wide.Pane.Y);
        Assert.Equal(982, wide.Pane.Y + wide.Pane.Height);
        Assert.Equal(wide.Sidebar!.Value.X + wide.Sidebar.Value.Width, wide.Pane.X);
        var hidden = ChatScreenLayout.Layout(1512, 982, top: 33, sidebarShown: false);
        Assert.Null(hidden.Sidebar);
        Assert.Equal(0, hidden.Header.X);
        Assert.Equal(1512, hidden.Pane.Width);
        var narrow = ChatScreenLayout.Layout(800, 600, top: 0, sidebarShown: true);
        Assert.True(narrow.Compact);
        Assert.Equal(ChatScreenLayout.CompactSidebarWidth, narrow.Sidebar?.Width);
        var tiny = ChatScreenLayout.Layout(50, 40, top: 60, sidebarShown: true);
        Assert.True(tiny.Pane.Height >= 0);
        Assert.True(tiny.Header.Height >= 0);
        Assert.True(tiny.Pane.Width >= 0);
    }

    /// <summary>Windows' own: a taskbar along the foot ends the sidebar and the chat above it.</summary>
    [Fact]
    public void TheTaskbarEndsTheSidebarAndTheChatAboveIt()
    {
        var parts = ChatScreenLayout.Layout(1920, 1080, top: 0, sidebarShown: true, bottom: 48);
        Assert.Equal(1032, parts.Sidebar!.Value.Y + parts.Sidebar.Value.Height);
        Assert.Equal(1032, parts.Pane.Y + parts.Pane.Height);
        Assert.Equal(0, parts.Header.Y);
    }

    /// <summary>
    /// The windows that take the clicks cover exactly the parts the wallpaper draws: in pixels, top-down, from the
    /// display's own corner (the Mac turns them into AppKit's bottom-up screen coordinates).
    /// </summary>
    // Ported from ChatScreenTests.swift: testThePanelsSitOverThePartsTheWallpaperDraws
    [Fact]
    public void ThePanelsSitOverThePartsTheWallpaperDraws()
    {
        // A second display to the right of a 1512-pixel-wide one, at 150 %: 1280 × 720 points, a 32-point taskbar.
        const double scale = 1.5;
        var layout = ChatScreenLayout.Layout(1280, 720, top: 0, sidebarShown: true, bottom: 32);
        var sidebar = ChatScreenLayout.Pixels(layout.Sidebar!.Value, scale, 1512, 0);
        Assert.Equal((1512, 0, 1512 + 480, 1032), sidebar); // from the top down to the taskbar
        var header = ChatScreenLayout.Pixels(layout.Header, scale, 1512, 0);
        Assert.Equal(0, header.Top);
        Assert.Equal(sidebar.Right, header.Left);
        Assert.Equal(1512 + 1920, header.Right);
        Assert.Equal(144, header.Bottom - header.Top);
        // The chat the thread docks in starts where the header ends, on the wallpaper's own pixels.
        var pane = ChatScreenLayout.Pixels(layout.Pane, scale);
        Assert.Equal((header.Left - 1512, header.Bottom, 1920, 1032), pane);
    }

    // ---- Windows' own: Recently played in place of Up next ----

    private static ChatSong Song(string title, string artist) => new(title, artist);

    [Fact]
    public void RecentlyPlayedListsTheSongsBeforeTheOnePlayingNewestFirst()
    {
        var recent = new RecentlyPlayed();
        Assert.Empty(recent.Songs);
        Assert.True(recent.Play(Song("Copper Sky", "Ferro Vale")));
        Assert.Empty(recent.Songs); // the song playing is the open conversation, not on the list
        recent.Play(Song("Kites", "Mara Quill"));
        recent.Play(Song("Porch Light", "Juniper Hale"));
        Assert.Equal(["Kites", "Copper Sky"], recent.Songs.Select(s => s.Title));
        Assert.Equal("Porch Light", recent.Playing?.Title);
        Assert.False(recent.Play(Song("Porch Light", "Juniper Hale"))); // the same song again changes nothing
        // A song played again moves up rather than showing twice.
        recent.Play(Song("Copper Sky", "Ferro Vale"));
        Assert.Equal(["Porch Light", "Kites"], recent.Songs.Select(s => s.Title));
        recent.Play(Song("Slow Tide", "Mara Quill"));
        Assert.Equal(["Copper Sky", "Porch Light", "Kites"], recent.Songs.Select(s => s.Title));
    }

    [Fact]
    public void RecentlyPlayedKeepsTwentySongs()
    {
        var recent = new RecentlyPlayed();
        for (var i = 0; i < 30; i++) recent.Play(Song($"Song {i}", "Artist"));
        Assert.Equal(RecentlyPlayed.Capacity, recent.Songs.Count);
        Assert.Equal("Song 28", recent.Songs[0].Title);
        Assert.Equal("Song 9", recent.Songs[^1].Title);
    }

    [Fact]
    public void ASongsCoverGoesDownTheListWithItKeptSmall()
    {
        var recent = new RecentlyPlayed();
        recent.Play(Song("Kites", "Mara Quill"));
        var big = new CoverArt(600, 600, Enumerable.Repeat((byte)200, 600 * 600 * 4).ToArray());
        Assert.False(recent.Cover("Glasshouse", "Oteo Brandt", big)); // not the song playing
        Assert.True(recent.Cover("Kites", "Mara Quill", big));
        Assert.False(recent.Cover("Kites", "Mara Quill", big)); // the same cover again
        var kept = recent.Playing?.Cover;
        Assert.NotNull(kept);
        Assert.Equal(RecentlyPlayed.CoverSize, kept!.Width);
        Assert.Equal(200, kept.Pixels[0]);
        recent.Play(Song("Porch Light", "Juniper Hale"));
        Assert.Same(kept, recent.Songs[0].Cover);
        Assert.Null(recent.Playing?.Cover);
    }

    [Fact]
    public void AConversationsLastLineSaysWhenTheSongPlayed()
    {
        Assert.Equal("Mara Quill · before this", ChatScreenLayout.PlayedDetail("Mara Quill", 0));
        Assert.Equal("Oteo Brandt · 1 song before", ChatScreenLayout.PlayedDetail("Oteo Brandt", 1));
        Assert.Equal("Kit and the Lanterns · 2 songs before", ChatScreenLayout.PlayedDetail("Kit and the Lanterns", 2));
        Assert.Equal("before this", ChatScreenLayout.PlayedDetail("", 0));
        // The song playing: its line now, else its artist.
        Assert.Equal("Hold the porch light on · now", ChatScreenLayout.NowDetail("Hold the porch light on", "Juniper Hale"));
        Assert.Equal("Juniper Hale · now", ChatScreenLayout.NowDetail("", "Juniper Hale"));
    }

    [Fact]
    public void TheChromesButtonsAndSeekBarTakeTheirClicks()
    {
        const double width = 1192, height = ChatScreenLayout.HeaderHeight;
        foreach (var part in new[] { ChatChromePart.Previous, ChatChromePart.PlayPause, ChatChromePart.Next })
        {
            var r = ChatChromeGeometry.Control(width, height, part);
            Assert.Equal(part, ChatChromeGeometry.HeaderHit(width, height, false, true, true, r.MidX, r.MidY));
        }
        var next = ChatChromeGeometry.Control(width, height, ChatChromePart.Next);
        Assert.Equal(width - ChatChromeGeometry.HeaderPadding, next.X + next.Width);
        var track = ChatChromeGeometry.SeekTrack(height, false, artist: true);
        Assert.Equal(ChatChromePart.Seek, ChatChromeGeometry.HeaderHit(width, height, false, true, true, track.MidX, track.MidY));
        Assert.Equal(0.5, ChatChromeGeometry.SeekShare(track, track.MidX), 6);
        Assert.Equal(1, ChatChromeGeometry.SeekShare(track, track.X + track.Width + 40));
        // No seek bar for a stream: the same point is nothing.
        Assert.Equal(ChatChromePart.None, ChatChromeGeometry.HeaderHit(width, height, false, true, false, track.MidX, track.MidY));
        // The show button only while the sidebar is hidden; the cover moves over for it.
        var show = ChatChromeGeometry.ShowButton(height);
        Assert.Equal(ChatChromePart.ShowSidebar, ChatChromeGeometry.HeaderHit(width, height, true, true, true, show.MidX, show.MidY));
        Assert.Equal(ChatChromePart.None, ChatChromeGeometry.HeaderHit(width, height, false, true, true, show.MidX, show.MidY));
        Assert.True(ChatChromeGeometry.Cover(height, true).X > show.X + show.Width);
        var hide = ChatChromeGeometry.HideButton(ChatScreenLayout.SidebarWidth, compact: false);
        Assert.Equal(ChatChromePart.HideSidebar, ChatChromeGeometry.SidebarHit(ChatScreenLayout.SidebarWidth, false, hide.MidX, hide.MidY));
        Assert.Equal(ChatChromePart.None, ChatChromeGeometry.SidebarHit(ChatScreenLayout.SidebarWidth, false, 40, 300));
    }

    // Ported from ChatScreenTests.swift: testAFullScreenChatStartsAtTheTop
    /// <summary>Full screen, the chat is laid out from the very top: no menu bar's (taskbar's) room.</summary>
    [Fact]
    public void AFullScreenChatStartsAtTheTop()
    {
        const double width = 1728, height = 1117;
        var windowed = ChatScreenLayout.Layout(width, height, top: 33, sidebarShown: true);
        var full = ChatScreenLayout.Layout(width, height, top: 0, sidebarShown: true);
        Assert.Equal(0, full.Header.Y);
        Assert.Equal(0, full.Sidebar?.Y);
        Assert.Equal(height, full.Sidebar?.Height);
        Assert.Equal(windowed.Pane.Height + 33, full.Pane.Height);
    }

    // Windows' own (the Mac's ChatHeader, Test Builds 192–203: its HStack ends with the full-screen button, 14 pt after
    // the player's buttons): the button sits at the trailing padding and takes its click, and the player's buttons make
    // room for it.
    [Fact]
    public void TheFullScreenButtonEndsTheHeader()
    {
        const double width = 1192, height = ChatScreenLayout.HeaderHeight;
        var button = ChatChromeGeometry.FullScreenButton(width, height);
        Assert.Equal(width - ChatChromeGeometry.HeaderPadding, button.X + button.Width);
        Assert.Equal(ChatChromePart.FullScreen,
            ChatChromeGeometry.HeaderHit(width, height, false, true, true, button.MidX, button.MidY, fullScreen: true));
        // Without the button (nothing can be raised) the same point is the next button.
        Assert.Equal(ChatChromePart.Next, ChatChromeGeometry.HeaderHit(width, height, false, true, true, button.MidX, button.MidY));
        var next = ChatChromeGeometry.Control(width, height, ChatChromePart.Next, fullScreen: true);
        Assert.Equal(button.X - ChatChromeGeometry.HeaderGap, next.X + next.Width);
        foreach (var part in new[] { ChatChromePart.Previous, ChatChromePart.PlayPause, ChatChromePart.Next })
        {
            var r = ChatChromeGeometry.Control(width, height, part, fullScreen: true);
            Assert.Equal(part, ChatChromeGeometry.HeaderHit(width, height, false, true, true, r.MidX, r.MidY, fullScreen: true));
        }
    }
}
