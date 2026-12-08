// The chat screen drawn offscreen (ChatChromePainter, and the Text messages layer docked): the Mac's ChatScreenTests'
// drawing test, with its pixel checks, and Windows' own for the docked wallpaper.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class ChatScreenRenderTests : IDisposable
{
    private readonly List<Offscreen> _surfaces = [];

    public void Dispose()
    {
        foreach (var surface in _surfaces) surface.Dispose();
    }

    private Offscreen Surface(int width, int height)
    {
        var surface = new Offscreen(width, height);
        _surfaces.Add(surface);
        return surface;
    }

    private static Vector3 Colour(byte[] pixels, int width, int x, int y)
    {
        var i = (y * width + x) * 4;
        return new Vector3(pixels[i + 2], pixels[i + 1], pixels[i]) / 255f;
    }

    /// <summary>Draws the whole chrome for a display the surface's size, as a layer would.</summary>
    private sealed class ChromeProbe(ChatChromeView view, bool sidebarShown) : IRenderLayer
    {
        private ChatChromePainter? _painter;
        public bool IsAnimating => false;
        public void CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale) { }
        public void Resize(Vector2 size, float scale) { }
        public void ReleaseResources()
        {
            _painter?.Dispose();
            _painter = null;
        }
        public void Dispose() => ReleaseResources();
        public void Render(in FrameContext context)
        {
            _painter ??= new ChatChromePainter(context.Dc, context.DWrite);
            var parts = ChatScreenLayout.Layout(context.Size.X / context.Scale, context.Size.Y / context.Scale, 0, sidebarShown);
            _painter.Draw(view, parts, context.Scale);
        }
    }

    private static readonly ChatChromeView Playing = new()
    {
        Playing = new ChatSong("Porch Light", "Juniper Hale"), Line = "Hold the porch light on", IsPlaying = true,
        Position = 108.9, Duration = 232,
        Recent = [new ChatSong("Kites", "Mara Quill"), new ChatSong("Copper Sky", "Ferro Vale")],
    };

    /// <summary>The chrome draws at a desk size and folds its sidebar to covers when narrow.</summary>
    // Ported from ChatScreenTests.swift: testTheChromeDrawsWideAndNarrow
    [Theory]
    [InlineData(1280, 800, false)]
    [InlineData(700, 480, true)]
    public void TheChromeDrawsWideAndNarrow(int width, int height, bool compact)
    {
        Assert.Equal(compact, width < ChatScreenLayout.CompactWidth);
        var surface = Surface(width, height);
        using var probe = new ChromeProbe(Playing, sidebarShown: true);
        surface.Render(probe, new SceneSnapshot(), 0, 0, 1, new Vector4(1, 0, 0, 1));
        var pixels = surface.Pixels();
        // The sidebar's panel (white 0.05) runs down the left edge.
        Assert.InRange(Colour(pixels, width, 10, height - 20).X, 0.02f, 0.08f);
        // The header's divider sits at its foot, right of the sidebar.
        var right = (int)(compact ? ChatScreenLayout.CompactSidebarWidth : ChatScreenLayout.SidebarWidth) + 40;
        Assert.True(Colour(pixels, width, right, (int)ChatScreenLayout.HeaderHeight - 1).X > 0.08f);
        // The chat is left to the wallpaper: nothing drawn there.
        Assert.True(Colour(pixels, width, right + 100, height - 40).X > 0.9f, "the chat area is the wallpaper's");
    }

    /// <summary>Windows' own: the header's words, cover and buttons, and the sidebar's rows, are drawn.</summary>
    [Fact]
    public void TheHeaderAndSidebarShowTheSongAndRecentlyPlayed()
    {
        const int width = 1280, height = 800;
        var surface = Surface(width, height);
        using var probe = new ChromeProbe(Playing, sidebarShown: true);
        surface.Render(probe, new SceneSnapshot(), 0, 0, 1, new Vector4(1, 0, 0, 1));
        var pixels = surface.Pixels();
        int Bright(RectD r)
        {
            var count = 0;
            for (var y = (int)r.Y; y < (int)(r.Y + r.Height); y++)
                for (var x = (int)r.X; x < (int)(r.X + r.Width); x++)
                {
                    var c = Colour(pixels, width, x, y);
                    if (c.X > 0.7f && c.Y > 0.7f && c.Z > 0.7f) count++;
                }
            return count;
        }
        var header = ChatScreenLayout.Layout(width, height, 0, true).Header;
        RectD Offset(RectD r) => r with { X = r.X + header.X, Y = r.Y + header.Y };
        var h = header.Height;
        Assert.True(Bright(Offset(ChatChromeGeometry.Control(header.Width, h, ChatChromePart.PlayPause))) > 10, "the pause button");
        var track = Offset(ChatChromeGeometry.SeekTrack(h, false, artist: true));
        // The bar's sung part, white, to 108.9 of 232 seconds; the rest faint.
        Assert.True(Colour(pixels, width, (int)(track.X + track.Width * 0.3), (int)track.MidY).X > 0.9f);
        Assert.True(Colour(pixels, width, (int)(track.X + track.Width * 0.8), (int)track.MidY).X < 0.4f);
        // The song playing's row, highlighted, and a row for each recent song.
        for (var row = 0; row < 3; row++)
            Assert.True(Bright(ChatChromeGeometry.Row(ChatScreenLayout.SidebarWidth, row) with { X = 80 }) > 20, $"row {row}");
        Assert.True(Bright(ChatChromeGeometry.Row(ChatScreenLayout.SidebarWidth, 3) with { X = 80 }) == 0, "no fourth row");
    }

    /// <summary>
    /// Windows' own (the Mac's ChatHeader, Test Builds 192–203): the full-screen button ends the header's row only when a
    /// display can be raised, its arrows out (Full Screen) or in (Exit Full Screen), and the player's buttons make room.
    /// </summary>
    [Fact]
    public void TheFullScreenButtonShowsOnlyWhenTheDisplayCanBeRaised()
    {
        const int width = 1280, height = 800;
        var header = ChatScreenLayout.Layout(width, height, 0, true).Header;
        var button = ChatChromeGeometry.FullScreenButton(header.Width, header.Height);
        var square = button with { X = button.X + header.X, Y = button.Y + header.Y };
        byte[] Drawn(bool? full)
        {
            var surface = Surface(width, height);
            using var probe = new ChromeProbe(Playing with { FullScreen = full }, sidebarShown: true);
            surface.Render(probe, new SceneSnapshot(), 0, 0, 1, new Vector4(1, 0, 0, 1));
            return surface.Pixels();
        }
        int Bright(byte[] pixels, RectD r)
        {
            var count = 0;
            for (var y = (int)r.Y; y < (int)(r.Y + r.Height); y++)
                for (var x = (int)r.X; x < (int)(r.X + r.Width); x++)
                {
                    var c = Colour(pixels, width, x, y);
                    if (c.X > 0.7f && c.Y > 0.7f && c.Z > 0.7f) count++;
                }
            return count;
        }
        var none = Drawn(null);
        var enter = Drawn(false);
        var leave = Drawn(true);
        Assert.True(Bright(enter, square) > 10, "Full Screen");
        Assert.True(Bright(leave, square) > 10, "Exit Full Screen");
        Assert.NotEqual(enter, leave);
        // Without it the next button ends the row, in its square; with it the next button moves over.
        Assert.NotEqual(none, enter);
        var next = ChatChromeGeometry.Control(header.Width, header.Height, ChatChromePart.Next, fullScreen: true);
        Assert.Equal(square.X - ChatChromeGeometry.HeaderGap, next.X + header.X + next.Width);
        Assert.True(Bright(enter, next with { X = next.X + header.X, Y = next.Y + header.Y }) > 10, "the next button moves over");
    }

    // ---- The wallpaper docked ----

    private static List<LyricWord> Words(string text, double start, double step = 0.3) =>
        [.. text.Split(' ').Select((part, i) => new LyricWord(part, start + i * step, start + i * step + step * 0.85))];

    private static LyricLine Line(IReadOnlyList<LyricWord> words) => new()
    {
        Start = words[0].Start, End = words[^1].End, Text = string.Join(" ", words.Select(word => word.Text)), Words = words, WordTimed = true,
    };

    /// <summary>One frame of <paramref name="layer"/> on the main display (where the chat screen docks), on black.</summary>
    private static byte[] RenderMain(Offscreen surface, IRenderLayer layer, SceneSnapshot scene, double time)
    {
        var dc = surface.Dc;
        dc.Target = surface.Target;
        dc.BeginDraw();
        dc.Transform = Matrix3x2.Identity;
        dc.Clear(new Color4(0, 0, 0, 1));
        layer.Render(new FrameContext
        {
            Dc = dc, DWrite = surface.DWrite, D2DFactory = surface.Factory, Size = new Vector2(surface.Width, surface.Height), Scale = 1,
            WallSeconds = 100 + time, SongSeconds = time, IsPlaying = true, Scene = scene, DeltaSeconds = 1 / 60.0, IsMainDisplay = true,
        });
        dc.EndDraw().CheckError();
        dc.Target = null;
        return surface.Pixels();
    }

    /// <summary>
    /// Windows' own: on the main display the Text messages layer draws the chat screen's panels and docks its thread in
    /// the chat, moving with it as the sidebar is hidden (the Mac's wallpaper laid out by NowPlayingView).
    /// </summary>
    [Fact]
    public void TheThreadDocksInTheChatAndMovesWithTheSidebar()
    {
        const int width = 1280, height = 720;
        var surface = Surface(width, height);
        ChatDock? dock = new ChatDock(SidebarShown: true);
        using var layer = new TextMessagesLayer(SimpleWordBreaker.Instance, null, () => dock);
        layer.CreateResources(surface.Dc, surface.DWrite, new Vector2(width, height), 1);
        LyricLine[] lines = [Line(Words("are you coming home tonight", 1)), Line(Words("leave the porch light on", 4))];
        var scene = new SceneSnapshot
        {
            Title = "Porch Light", Lyrics = new LyricResult.Synced(lines, new LyricProvenance("Word-by-word", "Test")),
            Style = LyricStyle.Default with { Interludes = false },
        };
        static bool Grey(Vector3 c) => c.X > 0.07f && c.X < 0.22f && MathF.Abs(c.X - c.Y) < 0.015f && MathF.Abs(c.Y - c.Z) < 0.015f;
        (int Left, int Top) Bubbles(byte[] pixels, int fromX, int fromY)
        {
            int left = width, top = height;
            for (var y = fromY; y < height; y++)
                for (var x = fromX; x < width; x++)
                    if (Grey(Colour(pixels, width, x, y))) { left = Math.Min(left, x); top = Math.Min(top, y); }
            return (left, top);
        }
        byte[] Frame(double time)
        {
            byte[] pixels = [];
            for (var t = time - 1; t <= time; t += 0.1) pixels = RenderMain(surface, layer, scene, t);
            return pixels;
        }
        var shown = Frame(6);
        // The panels: the sidebar and header in white 0.05.
        Assert.InRange(Colour(shown, width, 10, height - 20).X, 0.02f, 0.08f);
        Assert.InRange(Colour(shown, width, 700, 40).X, 0.02f, 0.08f);
        var side = (int)ChatScreenLayout.SidebarWidth;
        var header = (int)ChatScreenLayout.HeaderHeight;
        var docked = Bubbles(shown, side + 2, header + 2);
        Assert.True(docked.Left < width, "the singer's bubbles in the chat");
        Assert.True(docked.Left > side, $"{docked.Left}: right of the sidebar");
        Assert.True(docked.Top > header, $"{docked.Top}: under the header");
        // The sidebar hidden: the chat is the whole width, and the thread moves over with it.
        dock = new ChatDock(SidebarShown: false);
        var hidden = Frame(6.2);
        var moved = Bubbles(hidden, 0, header + 2);
        Assert.True(moved.Left < docked.Left - side / 2, $"{moved.Left} vs {docked.Left}: the thread follows the chat");
        // Undocked, no panels.
        dock = null;
        var plain = Frame(6.4);
        Assert.True(Colour(plain, width, 10, height - 20).X < 0.02f);
    }
}
