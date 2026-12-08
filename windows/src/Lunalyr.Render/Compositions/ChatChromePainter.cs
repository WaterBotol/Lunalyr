// The chat screen's sidebar and header (the Mac's ChatChrome, ChatSidebar, ChatHeader, ChatRow, ChatCover and ChatSeekBar
// in ChatScreenView.swift, Test Builds 180–191): Lunalyr's own code, ported as it is, with Windows' Recently played in
// place of Up next and no search box (the owner, 7 Dec 2026). Drawn with Direct2D into the windows over the wallpaper's
// sidebar and header, and offscreen for tests.

using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;

namespace Lunalyr.Render.Compositions;

/// <summary>What the chat screen's chrome shows, read once per drawing.</summary>
public sealed record ChatChromeView
{
    /// <summary>The song playing (its cover the full one), or null: nothing playing.</summary>
    public ChatSong? Playing { get; init; }

    /// <summary>The song's line now, for its conversation's last line.</summary>
    public string? Line { get; init; }

    public bool IsPlaying { get; init; }

    /// <summary>Where the seek bar is, seconds (the dragged point while it is dragged).</summary>
    public double Position { get; init; }

    /// <summary>The song's length, seconds; 0 for a stream or an unknown length (no seek bar).</summary>
    public double Duration { get; init; }

    /// <summary>The player takes commands (the buttons and seek bar are dimmed otherwise).</summary>
    public bool CanControl { get; init; } = true;

    /// <summary>Recently played, newest first.</summary>
    public IReadOnlyList<ChatSong> Recent { get; init; } = [];

    public bool SidebarShown { get; init; } = true;

    /// <summary>
    /// The header's full-screen button: null hides it (nothing can be raised), true while the display is full screen
    /// (Exit Full Screen), false while it isn't (Full Screen).
    /// </summary>
    public bool? FullScreen { get; init; }

    /// <summary>The seek bar shows: a song with a length.</summary>
    public bool Seeks => Playing is not null && Duration > 0;

    /// <summary>The header has an artist line.</summary>
    public bool HasArtist => !string.IsNullOrEmpty(Playing?.Artist);
}

/// <summary>
/// Draws the chat screen's sidebar and header on one device context, in points scaled to pixels, dark (the Mac's
/// <c>.colorScheme(.dark)</c>): white type on white 0.05 panels. Covers are made into bitmaps once each.
/// </summary>
public sealed class ChatChromePainter : IDisposable
{
    private const string TextFamily = "Segoe UI Variable Text", GlyphFamily = "Segoe Fluent Icons";

    // Segoe Fluent Icons for the Mac's SF Symbols: sidebar.left (DockLeft), backward.fill, play.fill, pause.fill, forward.fill.
    // …and arrow.up.left.and.arrow.down.right (FullScreen), arrow.down.right.and.arrow.up.left (BackToWindow).
    private const string FullScreenGlyph = "", ExitFullScreenGlyph = "";
    private const string SidebarGlyph = "", PreviousGlyph = "", PlayGlyph = "", PauseGlyph = "", NextGlyph = "";

    private readonly ID2D1DeviceContext _dc;
    private readonly IDWriteFactory _dwrite;
    private readonly ID2D1Factory _factory;
    private readonly ID2D1SolidColorBrush _brush;
    private readonly Dictionary<(float Size, FontWeight Weight, bool Glyph), IDWriteTextFormat> _formats = [];
    private readonly Dictionary<CoverArt, (ID2D1Bitmap1 Bitmap, int Used)> _covers = new(ReferenceEqualityComparer.Instance);
    private IDWriteTypography? _tabular;
    private int _drawing;

    public ChatChromePainter(ID2D1DeviceContext dc, IDWriteFactory dwrite)
    {
        _dc = dc;
        _dwrite = dwrite;
        _factory = dc.Factory;
        _brush = dc.CreateSolidColorBrush(new Color4(1, 1, 1, 1));
    }

    /// <summary>The whole chrome on a display laid out as <paramref name="parts"/>, as the wallpaper and its windows show it together.</summary>
    public void Draw(ChatChromeView view, in ChatScreenParts parts, float scale)
    {
        if (parts.Sidebar is { } side) DrawSidebar(view, side, parts.Compact, scale);
        DrawHeader(view, parts.Header, scale);
    }

    /// <summary>The sidebar, its top-left corner at <paramref name="at"/>'s (points).</summary>
    public void DrawSidebar(ChatChromeView view, RectD at, bool compact, float scale)
    {
        Begin(at, scale);
        double w = at.Width, h = at.Height;
        _dc.PushAxisAlignedClip(new Vortice.RawRectF(0, 0, (float)w, (float)h), AntialiasMode.Aliased);
        try
        {
            Panel(w, h);
            var hide = ChatChromeGeometry.HideButton(w, compact);
            Glyph(SidebarGlyph, hide, 1);
            if (compact)
            {
                for (var i = 0; i < view.Recent.Count; i++)
                {
                    var r = ChatChromeGeometry.CompactCoverAt(w, i);
                    if (r.Y > h) break;
                    Cover(view.Recent[i], r);
                }
            }
            else
            {
                // The title, centred on the hide button's row.
                Text("Recently played", ChatChromeGeometry.SidebarTitleSize, FontWeight.Bold, 1,
                    ChatChromeGeometry.SidebarPadding, hide.MidY, hide.X - ChatChromeGeometry.SidebarPadding - 8);
                var row = 0;
                if (view.Playing is { } playing)
                    Row(ChatChromeGeometry.Row(w, row++), playing, ChatScreenLayout.NowDetail(view.Line, playing.Artist), selected: true);
                for (var i = 0; i < view.Recent.Count; i++)
                {
                    var r = ChatChromeGeometry.Row(w, row++);
                    if (r.Y > h) break;
                    Row(r, view.Recent[i], ChatScreenLayout.PlayedDetail(view.Recent[i].Artist, i), selected: false);
                }
                if (view.Recent.Count == 0)
                {
                    var below = ChatChromeGeometry.Row(w, row).Y + 10;
                    Text(view.Playing is null ? "Nothing playing" : "No songs before this one yet", ChatChromeGeometry.RowDetailSize,
                        FontWeight.Normal, 0.5, ChatChromeGeometry.SidebarPadding, below + 8, w - 2 * ChatChromeGeometry.SidebarPadding);
                }
            }
            // The divider down its trailing edge.
            Rect(new RectD(w - 1, 0, 1, h), 1, ChatChromeGeometry.DividerOpacity);
        }
        finally
        {
            _dc.PopAxisAlignedClip();
            End();
        }
    }

    /// <summary>The header, its top-left corner at <paramref name="at"/>'s (points).</summary>
    public void DrawHeader(ChatChromeView view, RectD at, float scale)
    {
        Begin(at, scale);
        double w = at.Width, h = at.Height;
        _dc.PushAxisAlignedClip(new Vortice.RawRectF(0, 0, (float)w, (float)h), AntialiasMode.Aliased);
        try
        {
            Panel(w, h);
            var hidden = !view.SidebarShown;
            if (hidden) Glyph(SidebarGlyph, ChatChromeGeometry.ShowButton(h), 1);
            var cover = ChatChromeGeometry.Cover(h, hidden);
            Cover(view.Playing ?? new ChatSong("", ""), cover, ring: view.Playing is not null);

            var full = view.FullScreen is not null;
            var controls = ChatChromeGeometry.Control(w, h, ChatChromePart.Previous, full);
            var left = ChatChromeGeometry.TextLeft(h, hidden);
            var room = Math.Max(0, controls.X - 12 - left);
            var rows = ChatChromeGeometry.TextRows(h, view.HasArtist, view.Seeks);
            Text(view.Playing?.Title is { Length: > 0 } title ? title : "Nothing playing", ChatChromeGeometry.HeaderTitleSize,
                FontWeight.SemiBold, 1, left, rows.Title + ChatChromeGeometry.HeaderTitleSize * 0.625, room);
            if (view.HasArtist)
                Text(view.Playing!.Artist, ChatChromeGeometry.HeaderArtistSize, FontWeight.Normal, 0.6, left,
                    rows.Artist + ChatChromeGeometry.HeaderArtistSize * 0.625, room);
            if (view.Seeks) SeekBar(view, h, hidden);

            var dim = view.CanControl ? 1 : 0.4;
            Glyph(PreviousGlyph, controls, dim);
            Glyph(view.IsPlaying ? PauseGlyph : PlayGlyph, ChatChromeGeometry.Control(w, h, ChatChromePart.PlayPause, full), dim);
            Glyph(NextGlyph, ChatChromeGeometry.Control(w, h, ChatChromePart.Next, full), dim);
            // Not dimmed with the player's buttons: it is the chat screen's own.
            if (view.FullScreen is { } raised)
                Glyph(raised ? ExitFullScreenGlyph : FullScreenGlyph, ChatChromeGeometry.FullScreenButton(w, h), 1);
            // The divider along its foot.
            Rect(new RectD(0, h - 1, w, 1), 1, ChatChromeGeometry.DividerOpacity);
        }
        finally
        {
            _dc.PopAxisAlignedClip();
            End();
        }
    }

    // ---- Parts ------------------------------------------------------------------------------------------------------

    private void Panel(double w, double h) =>
        Rect(new RectD(0, 0, w, h), ChatChromeGeometry.PanelWhite, 1);

    /// <summary>A conversation row (the Mac's <c>ChatRow</c>): its cover, its title and its last line.</summary>
    private void Row(RectD row, ChatSong song, string detail, bool selected)
    {
        if (selected) Rect(row, 1, 0.1);
        var cover = new RectD(row.X + ChatChromeGeometry.RowPadding, row.MidY - ChatChromeGeometry.RowCover / 2,
            ChatChromeGeometry.RowCover, ChatChromeGeometry.RowCover);
        Cover(song, cover);
        var left = cover.X + cover.Width + ChatChromeGeometry.RowGap;
        var room = Math.Max(0, row.X + row.Width - ChatChromeGeometry.RowPadding - left);
        // Two lines, 3 pt apart, centred on the row.
        double title = ChatChromeGeometry.RowTitleSize * 1.25, sub = ChatChromeGeometry.RowDetailSize * 1.25;
        var top = row.MidY - (title + 3 + sub) / 2;
        Text(song.Title, ChatChromeGeometry.RowTitleSize, selected ? FontWeight.SemiBold : FontWeight.Normal, 1, left, top + title / 2, room);
        Text(detail, ChatChromeGeometry.RowDetailSize, FontWeight.Normal, 0.6, left, top + title + 3 + sub / 2, room);
    }

    /// <summary>
    /// A song's square cover (the Mac's <c>ChatCover</c>): its artwork, else a gradient picked from its title with its
    /// first letter; ringed in white for the song playing.
    /// </summary>
    private void Cover(ChatSong song, RectD r, bool ring = false)
    {
        var corner = (float)ChatScreenLayout.CoverCorner(r.Width);
        var box = new Vortice.RawRectF((float)r.X, (float)r.Y, (float)(r.X + r.Width), (float)(r.Y + r.Height));
        var shape = new RoundedRectangle(box, corner, corner);
        if (song.Cover is { } art && Bitmap(art) is { } bitmap)
        {
            using var clip = _factory.CreateRoundedRectangleGeometry(shape);
            var parameters = new LayerParameters1
            {
                ContentBounds = box, GeometricMask = clip, MaskAntialiasMode = AntialiasMode.PerPrimitive,
                MaskTransform = Matrix3x2.Identity, Opacity = 1, LayerOptions = LayerOptions1.None,
            };
            _dc.PushLayer(ref parameters, null);
            try
            {
                var fill = Math.Max(r.Width / art.Width, r.Height / art.Height);
                double iw = art.Width * fill, ih = art.Height * fill;
                var x = r.X + (r.Width - iw) / 2;
                var y = r.Y + (r.Height - ih) / 2;
                _dc.DrawBitmap(bitmap, new Vortice.RawRectF((float)x, (float)y, (float)(x + iw), (float)(y + ih)), 1,
                    BitmapInterpolationMode.Linear, null);
            }
            finally
            {
                _dc.PopLayer();
            }
        }
        else
        {
            var hue = ChatScreenLayout.Hue(song.Title);
            var stops = new[]
            {
                new GradientStop(0, Hsb(hue, 0.55, 0.8)),
                new GradientStop(1, Hsb((hue + 0.1) % 1, 0.6, 0.38)),
            };
            using var collection = _dc.CreateGradientStopCollection(stops);
            using var gradient = _dc.CreateLinearGradientBrush(
                new LinearGradientBrushProperties(new Vector2(box.Left, box.Top), new Vector2(box.Right, box.Bottom)), collection);
            _dc.FillRoundedRectangle(shape, gradient);
            Text(ChatScreenLayout.Initial(song.Title), r.Width * 0.4, FontWeight.SemiBold, 0.9, r.X, r.MidY, r.Width, centred: true);
        }
        if (ring)
        {
            var line = Math.Max(1.5, r.Width * 0.035);
            var pad = r.Width * 0.08 - line / 2;
            var radius = corner * 1.4f - (float)(line / 2);
            _brush.Color = new Color4(1, 1, 1, 0.9f);
            _dc.DrawRoundedRectangle(new RoundedRectangle(
                new Vortice.RawRectF((float)(r.X - pad), (float)(r.Y - pad), (float)(r.X + r.Width + pad), (float)(r.Y + r.Height + pad)),
                radius, radius), _brush, (float)line);
        }
    }

    /// <summary>The seek bar under the song's name (the Mac's <c>ChatSeekBar</c>): the clock, the track and the length.</summary>
    private void SeekBar(ChatChromeView view, double height, bool hidden)
    {
        var track = ChatChromeGeometry.SeekTrack(height, hidden, view.HasArtist);
        var share = Math.Clamp(view.Position / view.Duration, 0, 1);
        if (!double.IsFinite(share)) share = 0;
        var mid = track.MidY;
        var dim = view.CanControl ? 1 : 0.6;
        // The clock right-aligned in its column, the length after the track.
        Text(ChatScreenLayout.Clock(view.Position), ChatChromeGeometry.ClockSize, FontWeight.Normal, 0.6 * dim,
            track.X - ChatChromeGeometry.ClockGap - ChatChromeGeometry.ClockColumn, mid, ChatChromeGeometry.ClockColumn, trailing: true, tabular: true);
        Text(ChatScreenLayout.Clock(view.Duration), ChatChromeGeometry.ClockSize, FontWeight.Normal, 0.6 * dim,
            track.X + track.Width + ChatChromeGeometry.ClockGap, mid, ChatChromeGeometry.ClockColumn, tabular: true);
        var t = (float)ChatChromeGeometry.SeekThickness;
        var bar = new Vortice.RawRectF((float)track.X, (float)(mid - t / 2), (float)(track.X + track.Width), (float)(mid + t / 2));
        _brush.Color = new Color4(1, 1, 1, (float)(0.2 * dim));
        _dc.FillRoundedRectangle(new RoundedRectangle(bar, t / 2, t / 2), _brush);
        var x = (float)(track.X + track.Width * share);
        _brush.Color = new Color4(1, 1, 1, (float)dim);
        if (x > bar.Left) _dc.FillRoundedRectangle(new RoundedRectangle(new Vortice.RawRectF(bar.Left, bar.Top, x, bar.Bottom), t / 2, t / 2), _brush);
        var knob = (float)ChatChromeGeometry.SeekKnob / 2;
        _dc.FillEllipse(new Ellipse(new Vector2(x, (float)mid), knob, knob), _brush);
    }

    // ---- Drawing ----------------------------------------------------------------------------------------------------

    private Matrix3x2 _saved;

    private void Begin(RectD at, float scale)
    {
        _drawing++;
        _saved = _dc.Transform;
        _dc.Transform = Matrix3x2.CreateScale(scale) * Matrix3x2.CreateTranslation((float)(at.X * scale), (float)(at.Y * scale)) * _saved;
    }

    private void End()
    {
        _dc.Transform = _saved;
        // Covers not drawn for a while go.
        if (_drawing % 60 != 0) return;
        foreach (var (key, entry) in _covers.ToArray())
            if (entry.Used < _drawing - 60)
            {
                entry.Bitmap.Dispose();
                _covers.Remove(key);
            }
    }

    private void Rect(RectD r, double white, double opacity)
    {
        _brush.Color = new Color4((float)white, (float)white, (float)white, (float)opacity);
        _dc.FillRectangle(new Vortice.RawRectF((float)r.X, (float)r.Y, (float)(r.X + r.Width), (float)(r.Y + r.Height)), _brush);
    }

    /// <summary>An icon button's symbol, centred in its square.</summary>
    private void Glyph(string glyph, RectD r, double opacity) =>
        Text(glyph, ChatChromeGeometry.IconSize, FontWeight.Normal, opacity, r.X, r.MidY, r.Width, centred: true, glyph: true);

    /// <summary>
    /// One line of white type at <paramref name="opacity"/>, from <paramref name="x"/> (or centred or ending in a box
    /// <paramref name="width"/> wide), its line box centred on <paramref name="midY"/>, cut short with an ellipsis.
    /// </summary>
    private void Text(string text, double size, FontWeight weight, double opacity, double x, double midY, double width,
        bool centred = false, bool trailing = false, bool tabular = false, bool glyph = false)
    {
        if (string.IsNullOrEmpty(text) || width <= 0) return;
        var format = Format((float)size, weight, glyph);
        using var layout = _dwrite.CreateTextLayout(text, format, (float)width, (float)(size * 2));
        layout.WordWrapping = WordWrapping.NoWrap;
        layout.TextAlignment = centred ? TextAlignment.Center : trailing ? TextAlignment.Trailing : TextAlignment.Leading;
        if (!glyph)
        {
            using var sign = _dwrite.CreateEllipsisTrimmingSign(layout);
            layout.SetTrimming(new Trimming { Granularity = TrimmingGranularity.Character }, sign);
        }
        if (tabular)
        {
            _tabular ??= Tabular();
            layout.SetTypography(_tabular, new TextRange(0, (uint)text.Length));
        }
        var height = layout.Metrics.Height;
        _brush.Color = new Color4(1, 1, 1, (float)Math.Clamp(opacity, 0, 1));
        _dc.DrawTextLayout(new Vector2((float)x, (float)(midY - height / 2)), layout, _brush, DrawTextOptions.EnableColorFont);
    }

    private IDWriteTextFormat Format(float size, FontWeight weight, bool glyph)
    {
        if (_formats.TryGetValue((size, weight, glyph), out var format)) return format;
        format = _dwrite.CreateTextFormat(glyph ? GlyphFamily : TextFamily, null, weight, Vortice.DirectWrite.FontStyle.Normal,
            FontStretch.Normal, size, "");
        _formats[(size, weight, glyph)] = format;
        return format;
    }

    private IDWriteTypography Tabular()
    {
        var typography = _dwrite.CreateTypography();
        typography.AddFontFeature(new FontFeature { NameTag = FontFeatureTag.TabularFigures, Parameter = 1 });
        return typography;
    }

    private unsafe ID2D1Bitmap1? Bitmap(CoverArt art)
    {
        if (_covers.TryGetValue(art, out var found))
        {
            _covers[art] = found with { Used = _drawing };
            return found.Bitmap;
        }
        ID2D1Bitmap1 bitmap;
        fixed (byte* pixels = art.Pixels)
        {
            bitmap = _dc.CreateBitmap(new SizeI(art.Width, art.Height), (IntPtr)pixels, (uint)(art.Width * 4),
                new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                    96, 96, BitmapOptions.None));
        }
        _covers[art] = (bitmap, _drawing);
        return bitmap;
    }

    /// <summary>SwiftUI's <c>Color(hue:saturation:brightness:)</c>, opaque.</summary>
    internal static Color4 Hsb(double hue, double saturation, double brightness)
    {
        var h = (hue % 1 + 1) % 1 * 6;
        var i = (int)Math.Floor(h);
        var f = h - i;
        double p = brightness * (1 - saturation), q = brightness * (1 - saturation * f), t = brightness * (1 - saturation * (1 - f));
        var (r, g, b) = i switch
        {
            0 => (brightness, t, p),
            1 => (q, brightness, p),
            2 => (p, brightness, t),
            3 => (p, q, brightness),
            4 => (t, p, brightness),
            _ => (brightness, p, q),
        };
        return new Color4((float)r, (float)g, (float)b, 1);
    }

    public void Dispose()
    {
        foreach (var (bitmap, _) in _covers.Values) bitmap.Dispose();
        _covers.Clear();
        foreach (var format in _formats.Values) format.Dispose();
        _formats.Clear();
        _tabular?.Dispose();
        _tabular = null;
        _brush.Dispose();
    }
}
