// The Book layout (the Mac's BookPageView, BookSheet, BookLineText, ColophonLine, BookTitle, HighlighterStroke,
// PencilNote, BookPaper, BookLight and BookLens in BookLayout.swift, and LyricLayerView's bookPage; Test Builds 192–203):
// Lunalyr's own code (git blame -w -M -C finds no line from the Verso import), ported as it is. The song set as prose on
// a page of a book, the camera on the line being sung: each word inks in just ahead of being sung and a highlighter goes
// over it as it is; the page leans back from the camera, which is held by hand, jumps from line to line across an
// endless wall of text and drifts over the prose in a break; a lens keeps only the line being sung sharp.
//
// Windows departures:
//  * Direct2D draws the sheet (type, highlighters, pencil, colophon) over white, in colours divided by the paper's, and a
//    pixel shader (Shaders/Book/page.hlsl) lays it over the paper through the lens, under the room's light: the sheet
//    multiplies the paper there, which lands each colour where the Mac's sheet laid over it does.
//  * A line's parts are each drawn at their place (the Mac sets a line as one run of text, its spaces kerned to them).
//  * A line's printed words are drawn once into a bitmap of their own, and the bitmap through the lean and the frame:
//    Direct2D sets glyphs afresh at every new scale, which the camera gives every line every frame.
//  * The highlighters of one line are drawn in a group under its type (the Mac's are multiplied over it): the type is
//    the same dark ink either way.
//  * Action words move by their whole-word pose at 60% of their strength (BookPageView.actionShare), as Text messages'
//    words do: travel, tilt, scale and fade, a turn drawn flat (its width narrowed), and no tint or glow on the dark ink.
//  * The song's opening title is drawn over the page by the shared stage's own card (LyricCompositionLayer.RenderOpening),
//    as the Mac draws it over every scene; the chapter heading (BookTitle) is the page's.
//  * While the page is drawn the layer covers the wallpaper (IWallpaperCover, the Mac's BookCoversWallpaper of d149288):
//    each surface, and the Settings picture, fades its background out under the paper's colour over 0.6 s, then leaves
//    it undrawn (paused) until Book stops drawing its page (plain lyrics, another layout, Karaoke, hidden lyrics).

using System.Globalization;
using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Compositions.Book;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Motion;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Lyrics.Timing;
using Lunalyr.Render.Scene;
using Vortice.Direct2D1;
using Vortice.DirectWrite;
using Vortice.Mathematics;
using Double3 = Lunalyr.Core.Colour.Double3;

namespace Lunalyr.Render.Compositions;

/// <summary>
/// The Book layer. Synced lyrics are drawn as the page; everything else the layouts share (plain lyrics, status text,
/// Karaoke mode, the floating title card's own window) is drawn by the shared stage underneath, as the Mac draws Book
/// only for a scene of synced lines.
/// </summary>
internal sealed class BookLayer : LyricCompositionLayer, IRenderLayer, IWallpaperCover
{
    /// <summary>The paper's colour (BookPaper.colour), the ink's (BookSheet.ink) and the pencil's (PencilNote.pencil).</summary>
    private static readonly Vector3 PaperColour = new(0.957f, 0.932f, 0.874f);
    private static readonly Vector3 InkColour = new(0.13f, 0.115f, 0.10f);
    private static readonly Vector3 PencilColour = new(0.33f, 0.33f, 0.36f);
    /// <summary>The ink's strength, and a backing vocal's (BookLineText).</summary>
    private const double Strength = 0.94, BackingStrength = 0.5;
    /// <summary>One tile of the paper's scan, in ems, and how strongly its grain shows (BookPaper).</summary>
    private const float Tile = 14, Grain = 0.22f;
    /// <summary>How long the shutter is open, and the longest smear in ems of the type on screen (BookLens).</summary>
    private const double Shutter = 1.0 / 60, Longest = 2.2;
    /// <summary>The colophon's roles, against the type's size (ColophonLine.roleSize).</summary>
    private const double RoleSize = 0.62;
    /// <summary>The steps a letter's strength is drawn in (each a brush).</summary>
    private const int Levels = 48;

    private readonly CategoryLogger _log;
    private readonly string? _paperPath;
    private readonly string? _fontFolder;
    private readonly BookCanvas _canvas = new();
    private BookFaces? _faces;
    private ID2D1DeviceContext? _dc;
    private IDWriteFactory? _dwrite;
    private ID2D1Factory1? _factory;
    private ID2D1SolidColorBrush? _brush;
    private ID2D1SolidColorBrush[] _inks = [];
    private ID2D1SolidColorBrush[] _pencils = [];
    private Vortice.Direct2D1.Effects.ColorMatrix? _flat;
    private Vector2 _size;
    private float _scale = 1;
    /// <summary>Action words move at this share of their strength on the page (the Mac's BookPageView.actionShare): the
    /// type is set close, and a word at full size runs into its neighbours.</summary>
    internal const double ActionShare = 0.6;

    private bool _shown;
    private bool _animating;
    private bool _logged;
    private bool _gpuFailed;

    public BookLayer(IWordBreaker breaker, Logger? logger, string? paperPath = null, string? fontFolder = null)
        : base(CompositionKind.Book, breaker, logger)
    {
        _log = (logger ?? Logger.Null).Render;
        _paperPath = paperPath;
        _fontFolder = fontFolder;
    }

    // ---- The layer ------------------------------------------------------------------------------------------------

    bool IRenderLayer.IsAnimating => _shown ? _animating : IsAnimating;

    void IRenderLayer.CreateResources(ID2D1DeviceContext dc, IDWriteFactory dwrite, Vector2 size, float scale)
    {
        CreateResources(dc, dwrite, size, scale);
        ReleaseBook();
        _dc = dc;
        _dwrite = dwrite;
        _size = size;
        _scale = scale > 0 && float.IsFinite(scale) ? scale : 1;
        _faces = new BookFaces(dwrite, _fontFolder);
        using (var factory = dc.Factory) _factory = factory.QueryInterface<ID2D1Factory1>();
        _brush = dc.CreateSolidColorBrush(new Color4(0, 0, 0, 1));
        _inks = Brushes(dc, Unpapered(InkColour));
        _pencils = Brushes(dc, Unpapered(PencilColour));
        _flat = new Vortice.Direct2D1.Effects.ColorMatrix(dc)
        {
            Matrix = new Matrix5x4(PaperColour.X, 0, 0, 0, 0, PaperColour.Y, 0, 0, 0, 0, PaperColour.Z, 0, 0, 0, 0, 1, 0, 0, 0, 0),
        };
        try
        {
            _canvas.Create(dc, Scan(_paperPath));
            _canvas.Resize(dc, (int)MathF.Ceiling(size.X), (int)MathF.Ceiling(size.Y));
            _gpuFailed = !_canvas.Ready;
        }
        catch (SharpGen.Runtime.SharpGenException exception)
        {
            _gpuFailed = true;
            _log.Warn("Book's page pass could not be set up; drawing the page flat.", exception);
        }
    }

    void IRenderLayer.Resize(Vector2 size, float scale)
    {
        Resize(size, scale);
        _size = size;
        _scale = scale > 0 && float.IsFinite(scale) ? scale : 1;
        if (_dc is null || _gpuFailed) return;
        try
        {
            _canvas.Resize(_dc, (int)MathF.Ceiling(size.X), (int)MathF.Ceiling(size.Y));
        }
        catch (SharpGen.Runtime.SharpGenException exception)
        {
            _gpuFailed = true;
            _log.Warn("Book's page pass could not be resized; drawing the page flat.", exception);
        }
    }

    void IRenderLayer.ReleaseResources()
    {
        ReleaseBook();
        ReleaseResources();
    }

    void IDisposable.Dispose()
    {
        ReleaseBook();
        ReleaseResources();
    }

    private void ReleaseBook()
    {
        DropLayouts();
        _canvas.Release();
        _flat?.Dispose();
        _flat = null;
        foreach (var brush in _inks) brush.Dispose();
        foreach (var brush in _pencils) brush.Dispose();
        _inks = [];
        _pencils = [];
        _brush?.Dispose();
        _brush = null;
        _factory?.Dispose();
        _factory = null;
        _faces?.Dispose();
        _faces = null;
        _page = null;
        _pageKey = default;
        _stops = null;
        _dc = null;
        _dwrite = null;
    }

    void IRenderLayer.Render(in FrameContext frame)
    {
        _shown = Shown(frame) is not null;
        if (!_shown)
        {
            Render(frame);
            return;
        }
        var dc = frame.Dc;
        var saved = dc.Transform;
        try
        {
            DrawBook(frame);
            _animating = frame.IsPlaying;
        }
        catch (Exception exception) when (exception is not OutOfMemoryException)
        {
            if (!_logged) _log.Error("The Book layer could not draw its page", exception);
            _logged = true;
        }
        finally
        {
            dc.Transform = saved;
        }
        // The song's opening title over the page, as over every other layout (the Mac draws it over the scene, Book's
        // page or not).
        if (RenderOpening(frame)) _animating = true;
    }

    /// <summary>
    /// The page covers the whole surface while Book draws it: the wallpaper under it is paused and hidden, the paper's
    /// colour in its place (the Mac's BookCoversWallpaper, d149288).
    /// </summary>
    Vector4? IWallpaperCover.Covers(in FrameContext frame) =>
        Shown(frame) is null ? null : new Vector4(PaperColour, 1);

    /// <summary>The synced lines Book draws as its page, or null when the shared stage draws the scene.</summary>
    private IReadOnlyList<LyricLine>? Shown(in FrameContext frame)
    {
        var scene = frame.Scene;
        if (_faces is null || scene.Karaoke || scene.Style.FloatingTitleOnly || !double.IsFinite(frame.SongSeconds)) return null;
        if (scene.Lyrics is not LyricResult.Synced { Lines.Count: > 0 } synced) return null;
        foreach (var line in synced.Lines)
            if (BookPage.Sung(line)) return synced.Lines;
        return null;
    }

    // ---- The scene, as a page --------------------------------------------------------------------------------------

    private BookPage? _page;
    private (IReadOnlyList<LyricLine>? Lines, object? Readings, string? Title, bool Prose, ReadingPlacement Placement, bool Credits) _pageKey;
    private Dictionary<int, BookReading.Line> _readings = [];
    private Dictionary<int, string> _translations = [];
    private (BookPage? Page, SizeD View, BookCamera.Framing Framing) _stopsKey;
    private List<BookCamera.Stop>? _stops;
    private IReadOnlyList<Vector3>? _pastelsKey;
    private IReadOnlyList<OkLab> _pastels = BookHighlight.Palette;

    /// <summary>The page for the scene, set once a song (its typesetting measures every word), as the Mac's cache keeps it.</summary>
    private BookPage PageFor(SceneSnapshot scene, IReadOnlyList<LyricLine> lines, bool prose)
    {
        var placement = scene.Style.Readings;
        var credited = scene.Style.Credits;
        if (_page is not null && ReferenceEquals(_pageKey.Lines, lines) && ReferenceEquals(_pageKey.Readings, scene.WordReadings)
            && _pageKey.Title == scene.Title && _pageKey.Prose == prose && _pageKey.Placement == placement && _pageKey.Credits == credited)
            return _page;
        // Readings in place of the lyric are set into the prose instead of it.
        var song = placement == ReadingPlacement.Instead ? Replaced(lines, scene.WordReadings) : lines;
        var glue = new Dictionary<int, IReadOnlyList<bool>>();
        for (var row = 0; row < song.Count; row++)
            if (song[row].WordTimed && song[row].Words.Count > 0) glue[row] = KeptGlue(song[row]);
        var credits = credited
            ? CreditCues.Cues(lines, scene.Title, scene.Artist, EstimatedWords.Distributor(Breaker)).Select(cue => cue.Text).ToList()
            : [];
        // A duet's singers each keep their own highlighter, by the lines' parts.
        _page = BookPage.Compose(song, _faces!, Fingerprint(lines), glue, scene.Title, prose, credits: credits,
                                 voices: BookHighlight.VoicesOf(lines));
        _pageKey = (lines, scene.WordReadings, scene.Title, prose, placement, credited);
        _readings = placement == ReadingPlacement.Below ? BookReading.Lines(lines, scene.WordReadings) : [];
        _translations = [];
        if (scene.Style.Translations)
            for (var row = 0; row < lines.Count; row++)
                if (LineTranslations.Of(lines[row]) is { } text && text.Trim().Length > 0) _translations[row] = text.Trim();
        _stops = null;
        DropLayouts();
        return _page;
    }

    /// <summary>A line's glue as Book indexes its words: the ones with text.</summary>
    private static IReadOnlyList<bool> KeptGlue(LyricLine line)
    {
        var glue = LyricRuns.Glue(line, line.Words);
        var kept = new List<bool>(line.Words.Count);
        for (var index = 0; index < line.Words.Count && index < glue.Count; index++)
            if (BookText.TrimSpaces(line.Words[index].Text).Length > 0) kept.Add(glue[index]);
        return kept;
    }

    /// <summary>The lines with their readings in place of their words (Readings: Instead), timed as the readings are.</summary>
    private static List<LyricLine> Replaced(IReadOnlyList<LyricLine> lines, IReadOnlyDictionary<int, IReadOnlyList<LyricWord>> readings)
    {
        var song = new List<LyricLine>(lines.Count);
        for (var row = 0; row < lines.Count; row++)
        {
            var line = lines[row];
            if (!readings.TryGetValue(row, out var words) || words.Count == 0)
            {
                song.Add(line);
                continue;
            }
            var text = string.Join(" ", words.Select(word => word.Text.Trim()).Where(word => word.Length > 0));
            var timed = words.All(word => double.IsFinite(word.Start) && word.End > word.Start);
            song.Add(timed ? line with { Text = text, Words = words.ToList(), WordTimed = true } : line with { Text = text, Words = [], WordTimed = false });
        }
        return song;
    }

    /// <summary>The song's own seed: the same page for the same song every time (the Mac's scene fingerprint).</summary>
    private static long Fingerprint(IReadOnlyList<LyricLine> lines)
    {
        var hash = 14695981039346656037UL;
        foreach (var line in lines)
        {
            foreach (var c in line.Text) hash = (hash ^ c) * 1099511628211UL;
            hash = (hash ^ (ulong)BitConverter.DoubleToInt64Bits(line.Start)) * 1099511628211UL;
        }
        return (long)(hash >> 1);
    }

    private IReadOnlyList<OkLab> Pastels(Palette palette)
    {
        if (ReferenceEquals(palette.ArtworkStops, _pastelsKey)) return _pastels;
        _pastelsKey = palette.ArtworkStops;
        _pastels = BookHighlight.Pastels(palette.ArtworkStops.Select(stop => new Double3(stop.X, stop.Y, stop.Z)).ToList());
        return _pastels;
    }

    // ---- One frame ---------------------------------------------------------------------------------------------------

    /// <summary>Everything the camera works out for a frame, in pixels of the frame.</summary>
    private readonly record struct Shot(BookPage Page, double Time, Vector2 Stage, double Em, BookCamera Camera, double Zoom,
                                        Matrix3x2 Frame, PointD Origin, BookLean Lean, BookCamera.Framing Framing, BookLook Look);

    private void DrawBook(in FrameContext frame)
    {
        var dc = frame.Dc;
        var scene = frame.Scene;
        var lines = Shown(frame)!;
        var time = frame.SongSeconds;
        var reduce = scene.ReduceMotion;
        var stage = new Vector2(Math.Max(1, _size.X), Math.Max(1, _size.Y));
        var framing = BookCamera.Automatic(new SizeD(stage.X / _scale, stage.Y / _scale));
        var page = PageFor(scene, lines, framing == BookCamera.Framing.CloseUp);
        PlanActions(scene, lines);
        _actionStrength = scene.Style.ActionWords ? scene.Style.ActionStrength : 0;
        _reduceMotion = reduce;
        var look = new BookLook { Pastels = Pastels(scene.Palette) };
        // The user's lyric size (the Mac's lyricScale, 0.7–1.5).
        var user = Math.Clamp(scene.Style.SizeFraction / ViewportMetrics.NeutralSizeFraction, 0.7, 1.5);
        if (!double.IsFinite(user)) user = 1;
        var em = BookCamera.TypeSize(new SizeD(stage.X, stage.Y), framing, user, page.Metrics.Column);
        var view = new SizeD(stage.X / em, stage.Y / em);
        if (_stops is null || !ReferenceEquals(_stopsKey.Page, page) || _stopsKey.View != view || _stopsKey.Framing != framing)
        {
            _stops = BookCamera.Stops(page, view, framing);
            _stopsKey = (page, view, framing);
        }
        // The type is set at one size and the camera's zoom, the hand and the roll move the whole picture at once, so no
        // word ever shifts against its neighbours.
        var camera = BookCamera.At(time, page, view, framing, drift: false, roams: !reduce, stops: _stops);
        var hand = reduce || framing == BookCamera.Framing.Paragraph ? new BookCamera.Hand(0, 0, 1, 0) : BookCamera.HandAt(time, look.Shake);
        var zoom = camera.Zoom * hand.Zoom;
        var scale = em * zoom;
        var handShift = new Vector2((float)(-hand.X * scale), (float)(-hand.Y * scale));
        // The camera's travel while the shutter is open, smeared along as a photograph of a fast pan smears it.
        var before = BookCamera.At(time - Shutter, page, view, framing, drift: false, roams: !reduce, stops: _stops);
        var travel = new Vector2((float)((camera.Centre.X - before.Centre.X) * scale), (float)((camera.Centre.Y - before.Centre.Y) * scale));
        var length = travel.Length();
        var longest = (float)(Longest * scale);
        var motion = reduce || framing == BookCamera.Framing.Paragraph || length < 0.5f * _scale ? Vector2.Zero
            : travel * Math.Min(1, longest / length);
        var tilt = framing == BookCamera.Framing.Paragraph ? 0 : look.Tilt;
        var pivot = stage.Y * BookCamera.FocusHeight;
        // The line in focus on screen: where the lean puts it, then the zoom and the hand.
        var lean = new BookLean(pivot, stage.X / 2, tilt, stage.Y * 1.3);
        var hunt = reduce ? 0 : 0.05 * BookCamera.Wander(time * 0.21, 10);
        var unleaned = pivot + (camera.Focus + hunt - camera.Centre.Y) * em;
        var focusY = pivot + (unleaned + lean.Shift(unleaned) - pivot) * zoom + handShift.Y;
        // The sheet is drawn on whole pixels, every line moved by the same whole number of them, and the rest of the
        // camera's travel moves the whole picture at once.
        var raw = new PointD(stage.X / 2 - camera.Centre.X * em, pivot - camera.Centre.Y * em);
        var nudge = new PointD(raw.X - Math.Round(raw.X), raw.Y - Math.Round(raw.Y));
        var about = new Vector2(stage.X / 2, (float)pivot);
        var transform = Matrix3x2.CreateTranslation(-about) * Matrix3x2.CreateScale((float)zoom)
            * Matrix3x2.CreateTranslation(handShift + new Vector2((float)(nudge.X * zoom), (float)(nudge.Y * zoom)))
            * Matrix3x2.CreateRotation((float)((camera.Roll + hand.Roll) * Math.PI / 180)) * Matrix3x2.CreateTranslation(about);
        var origin = new PointD(raw.X - nudge.X, raw.Y - nudge.Y);
        var shot = new Shot(page, time, stage, em, camera, zoom, transform, origin, lean, framing, look);

        var sheet = _gpuFailed ? null : _canvas.Sheet;
        var previous = dc.Target;
        if (sheet is null)
        {
            // No page pass: the sheet drawn straight, multiplied by flat paper.
            using var flat = dc.CreateBitmap(new SizeI((int)stage.X, (int)stage.Y), IntPtr.Zero, 0,
                new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.B8G8R8A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                      96, 96, BitmapOptions.Target));
            DrawSheet(dc, flat, previous, shot);
            _flat!.SetInput(0, flat, true);
            dc.Transform = Matrix3x2.Identity;
            dc.DrawImage(_flat.Output, InterpolationMode.NearestNeighbor, CompositeMode.SourceOver);
            _flat.SetInput(0, null, true);
            previous?.Dispose();
            return;
        }
        DrawSheet(dc, sheet, previous, shot);
        previous?.Dispose();
        // The page pass reads what Direct2D drew.
        dc.Flush(out _, out _);
        var softness = framing == BookCamera.Framing.Paragraph ? 0 : look.Softness;
        Matrix3x2.Invert(transform, out var inverse);
        var drift = reduce ? 0 : 0.03 * Math.Sin(2 * Math.PI * time / 53);
        var constants = new BookPageConstants
        {
            InverseX = new Vector4(inverse.M11, inverse.M21, inverse.M31, 0),
            InverseY = new Vector4(inverse.M12, inverse.M22, inverse.M32, 0),
            Origin = new Vector2((float)origin.X, (float)origin.Y),
            Em = (float)em,
            Tile = Tile,
            Grain = _canvas.ScanSize.X > 0 ? Grain : 0,
            FocusY = (float)focusY,
            Band = (float)(look.FocusBand * scale),
            Far = (float)softness,
            Near = (float)(softness * look.Near),
            Softest = (float)(look.Softest * scale),
            Motion = motion,
            Stage = stage,
            PixelScale = _scale,
            Drift = (float)drift,
            ScanSize = _canvas.ScanSize,
            Sharp = softness <= 0 && motion == Vector2.Zero ? 1 : 0,
        };
        _canvas.Draw(constants);
        dc.Transform = Matrix3x2.Identity;
        var rect = new Vortice.RawRectF(0, 0, _canvas.Width, _canvas.Height);
        dc.DrawBitmap(_canvas.Frame, rect, 1, InterpolationMode.NearestNeighbor, null, null);
    }

    /// <summary>Draws the sheet into <paramref name="target"/>, then hands the context back to <paramref name="previous"/>.</summary>
    private void DrawSheet(ID2D1DeviceContext dc, ID2D1Image target, ID2D1Image? previous, in Shot shot)
    {
        var mode = dc.TextAntialiasMode;
        try
        {
            dc.Target = target;
            _sheetTarget = target;
            dc.Transform = Matrix3x2.Identity;
            dc.Clear(new Color4(1, 1, 1, 1));
            dc.TextAntialiasMode = Vortice.Direct2D1.TextAntialiasMode.Grayscale;
            SheetContents(dc, shot);
        }
        finally
        {
            _sheetTarget = null;
            dc.Transform = Matrix3x2.Identity;
            dc.TextAntialiasMode = mode;
            dc.Target = previous;
        }
    }

    // ---- The sheet (BookSheet) -----------------------------------------------------------------------------------

    private readonly List<int> _visible = [];
    private readonly HashSet<int> _rows = [];

    private void SheetContents(ID2D1DeviceContext dc, in Shot shot)
    {
        var page = shot.Page;
        var camera = shot.Camera;
        var em = shot.Em;
        var time = shot.Time;
        var family = _faces!.Family(page.Metrics.Language);
        EnsureLayouts(family, em, page.Metrics.Language);
        // Lines on screen at the zoom, with room for the lean, the hand and the roll.
        var seen = em * Math.Max(shot.Zoom, 0.05);
        var reach = shot.Stage.Y / seen + 1.5;
        var across = shot.Stage.X / seen * 0.62 + 1.5;
        var column = page.Metrics.Column;
        bool InView(double x, double baseline) =>
            Math.Abs(baseline - camera.Centre.Y) < reach * 0.95
            && (page.Wall is null || (x < camera.Centre.X + across && x + column > camera.Centre.X - across));
        StartBaking(page);
        _visible.Clear();
        _rows.Clear();
        for (var number = 0; number < page.Lines.Count; number++)
        {
            if (!InView(page.Lines[number].X, page.Lines[number].Baseline)) continue;
            _visible.Add(number);
            foreach (var part in page.Lines[number].Parts)
                if (part.Lyric is { } lyric) _rows.Add(lyric.Row);
        }
        var mode = shot.Framing == BookCamera.Framing.Paragraph ? BookHighlight.Mode.Word : BookHighlight.Mode.Line;

        if (page.Title is { } title) DrawTitle(dc, shot, title);
        // The rest of the wall around them.
        if (page.Wall is { } wall)
        {
            var rect = new RectD(camera.Centre.X - across, camera.Centre.Y - reach, 2 * across, 2 * reach);
            foreach (var cell in wall.Cells(rect))
            {
                if (wall.Kept.Contains(cell) || wall.Cleared.Contains(cell)) continue;
                var x = wall.Left(cell.X);
                var baseline = wall.Baseline(cell.Y);
                if (InView(x, baseline)) DrawProse(dc, shot, (cell.X, cell.Y), x, baseline, null);
            }
        }
        // The highlighters, under the type of their lines.
        foreach (var row in _rows.Order())
            foreach (var stroke in BookHighlight.Strokes(page, row, time, mode))
                DrawStroke(dc, shot, stroke, mode);
        foreach (var number in _visible) DrawLine(dc, shot, number, page.Lines[number]);
        DrawTranslations(dc, shot);
        DrawReadings(dc, shot);
        if (page.Credits is { } colophon && Math.Abs(colophon.Top - camera.Centre.Y) < reach + 20) DrawColophon(dc, shot, colophon);
        EvictBaked();
    }

    /// <summary>Where page height <paramref name="y"/> (ems) is on the stage, before the camera's frame.</summary>
    private static double ScreenY(in Shot shot, double y) => shot.Origin.Y + y * shot.Em;

    /// <summary>The lean of the page at stage height <paramref name="y"/>, then the camera's frame (the Mac's Leaning).</summary>
    private static Matrix3x2 Leaning(in Shot shot, double y)
    {
        var scale = (float)shot.Lean.Scale(y);
        var anchor = new Vector2((float)shot.Lean.CentreX, (float)y);
        return Matrix3x2.CreateTranslation(-anchor) * Matrix3x2.CreateScale(scale)
            * Matrix3x2.CreateTranslation(anchor + new Vector2(0, (float)shot.Lean.Shift(y))) * shot.Frame;
    }

    /// <summary>A line of the page: its prose printed (baked), its lyrics inking in as they come.</summary>
    private void DrawLine(ID2D1DeviceContext dc, in Shot shot, int number, BookPage.Line line)
    {
        var page = shot.Page;
        DrawProse(dc, shot, (int.MinValue, number), line.X, line.Baseline, line);
        var baseline = ScreenY(shot, line.Baseline);
        dc.Transform = Leaning(shot, baseline);
        var left = shot.Origin.X + line.X * shot.Em;
        foreach (var part in line.Parts)
        {
            if (part.Lyric is null) continue;
            var x = left + part.X * shot.Em;
            var backing = part.Lyric is { Backing: true };
            var strength = backing ? BackingStrength : Strength;
            if (part.Lyric is not { } lyric || page.PlaceOf(lyric.Row) is not { } place)
            {
                DrawPart(dc, part.Text, backing, x, baseline, Ink(strength));
                continue;
            }
            // How far the word is inked in.
            var inked = BookInk.Progress(lyric, place, shot.Time);
            if (inked <= 0) continue;
            if (inked >= 1)
            {
                var pose = backing ? LivelyPose.Identity : ActionPoseOf(lyric, shot.Time);
                if (pose.IsIdentity) DrawPart(dc, part.Text, backing, x, baseline, Ink(strength));
                else DrawActing(dc, shot, part, x, baseline, strength, pose);
                continue;
            }
            DrawInking(dc, part.Text, backing, x, baseline, strength, inked, BookInk.FadeOf(lyric.Row, lyric.Index));
        }
    }

    private void DrawPart(ID2D1DeviceContext dc, string text, bool italic, double x, double baseline, ID2D1Brush brush)
    {
        if (text.Length == 0) return;
        var (layout, top) = PartLayout(text, italic);
        dc.DrawTextLayout(new Vector2((float)x, (float)(baseline - top)), layout, brush, DrawTextOptions.None);
    }

    // ---- Action words (BookSheet's acting words, LyricLayerView's bookPage actions) -----------------------------------

    private Dictionary<int, Dictionary<int, RunAccent>> _actions = [];
    private (IReadOnlyList<LyricLine>? Lines, WordAccentLists? Lists, bool Actions, bool Symbols, bool Instead, object? Readings) _actionsKey;
    private double _actionStrength;
    private bool _reduceMotion;

    /// <summary>The song's action words as Book numbers them, worked out again only when the song or the lists change.</summary>
    private void PlanActions(SceneSnapshot scene, IReadOnlyList<LyricLine> lines)
    {
        var style = scene.Style;
        var instead = style.Readings == ReadingPlacement.Instead;
        var readings = instead ? scene.WordReadings : null;
        var (seen, lists, actions, symbols, wasInstead, seenReadings) = _actionsKey;
        if (ReferenceEquals(seen, lines) && Equals(lists, style.WordLists) && actions == style.ActionWords && symbols == style.WordSymbols
            && wasInstead == instead && ReferenceEquals(seenReadings, readings))
            return;
        _actionsKey = (lines, style.WordLists, style.ActionWords, style.WordSymbols, instead, readings);
        _actions = style.ActionWords
            ? ActionsOf(lines, style.WordLists, style.WordSymbols, ActionRepeats.Of(lines, style.WordLists, Breaker, style.BackingVocals),
                        instead ? scene.WordReadings : null)
            : [];
    }

    /// <summary>
    /// Each word-timed line's action words, by line and by word as Book numbers a line's words (its words with text,
    /// <see cref="BookPage.TimedWords"/>): a run's action goes to its first drawn word, at <see cref="ActionShare"/> of
    /// its share. None for a line whose readings are set in its place (a romanisation is not English).
    /// </summary>
    internal static Dictionary<int, Dictionary<int, RunAccent>> ActionsOf(IReadOnlyList<LyricLine> lines, WordAccentLists lists,
                                                                         bool symbols, IReadOnlySet<int> gentle,
                                                                         IReadOnlyDictionary<int, IReadOnlyList<LyricWord>>? replaced)
    {
        var actions = new Dictionary<int, Dictionary<int, RunAccent>>();
        for (var row = 0; row < lines.Count; row++)
        {
            var line = lines[row];
            if (!line.WordTimed || line.Words.Count == 0 || replaced?.ContainsKey(row) == true) continue;
            // Planned on the words Book sets, with the glue it sets them by, so a word's index is Book's number for it.
            var words = BookPage.TimedWords(line);
            var glue = KeptGlue(line);
            if (glue.Count != words.Count) continue;
            var ranges = LyricRuns.Ranges(glue, words.Count);
            var texts = LyricRuns.Labels(words, glue);
            if (texts.Count != ranges.Count) continue;
            var plan = WordAccents.Plan(texts, symbols, true, lists, gentle.Contains(row));
            Dictionary<int, RunAccent>? byWord = null;
            for (var run = 0; run < ranges.Count; run++)
            {
                if (plan[run].Action is null) continue;
                // The run's first drawn word takes it (as WordAccentPlan keys a run's accent).
                var (start, end) = ranges[run];
                var lead = start;
                for (var i = start; i < end; i++)
                {
                    if (!LyricRuns.IsVisible(words[i].Text)) continue;
                    lead = i;
                    break;
                }
                (byWord ??= [])[lead] = plan[run] with { Share = plan[run].Share * ActionShare };
            }
            if (byWord is not null) actions[row] = byWord;
        }
        return actions;
    }

    /// <summary>The whole-word pose of <paramref name="lyric"/>'s action at <paramref name="time"/> (identity for none).</summary>
    private LivelyPose ActionPoseOf(BookPage.Lyric lyric, double time) =>
        _actionStrength > 0 && _actions.TryGetValue(lyric.Row, out var row) && row.TryGetValue(lyric.Index, out var accent)
            ? LivelyWord.Pose(accent, time - lyric.Start, lyric.End - lyric.Start, _actionStrength, _reduceMotion)
            : LivelyPose.Identity;

    /// <summary>An action word in motion, drawn on its own over its place through the line's lean (the context's
    /// transform): its scale about its anchor, a turn drawn flat, then its tilt and travel in ems of the type.</summary>
    private void DrawActing(ID2D1DeviceContext dc, in Shot shot, BookPage.Part part, double x, double baseline, double strength,
                            in LivelyPose pose)
    {
        var (layout, top) = PartLayout(part.Text, false);
        var height = layout.Metrics.Height;
        var boxTop = baseline - top;
        var centre = new Vector2((float)(x + part.Width * shot.Em / 2), (float)(boxTop + height / 2));
        var anchor = new Vector2(centre.X, (float)(boxTop + height * pose.AnchorY));
        var turn = Math.Max(0.02, Math.Abs(Math.Cos(pose.ShownTurn * Math.PI / 180)));
        var leaning = dc.Transform;
        dc.Transform = Matrix3x2.CreateTranslation(-anchor) * Matrix3x2.CreateScale((float)(pose.Sx * turn), (float)pose.Sy)
            * Matrix3x2.CreateTranslation(anchor) * LivelyWord.Frame(pose, shot.Em, centre) * leaning;
        DrawPart(dc, part.Text, false, x, baseline, Ink(strength * pose.Opacity));
        dc.Transform = leaning;
    }

    /// <summary>A word inking in: a letter at a time, each in its own strength, the way <paramref name="fade"/> has it, and
    /// across its height for a word coming in from the top or the bottom.</summary>
    private void DrawInking(ID2D1DeviceContext dc, string text, bool italic, double x, double baseline, double strength, double inked,
                            BookInk.Fade fade)
    {
        var (shape, top) = PartLayout(text, italic);
        using var layout = _dwrite!.CreateTextLayout(text, italic ? _italic! : _upright!, 100_000, (float)(_layoutEm * 4));
        var starts = StringInfo.ParseCombiningCharacters(text);
        for (var index = 0; index < starts.Length; index++)
        {
            var end = index + 1 < starts.Length ? starts[index + 1] : text.Length;
            var brush = Ink(strength * BookInk.Letter(index, starts.Length, inked, fade));
            layout.SetDrawingEffect(brush, new TextRange((uint)starts[index], (uint)(end - starts[index])));
        }
        var at = new Vector2((float)x, (float)(baseline - top));
        if (!fade.Vertical())
        {
            dc.DrawTextLayout(at, layout, Ink(0), DrawTextOptions.None);
            return;
        }
        // Across the height: the mask's stops, from the top or the bottom of the type's box.
        var (solid, clear) = BookInk.Sweep(inked);
        var height = shape.Metrics.Height;
        var from = fade == BookInk.Fade.FromTop ? at : at + new Vector2(0, height);
        var to = fade == BookInk.Fade.FromTop ? at + new Vector2(0, height) : at;
        using var stops = dc.CreateGradientStopCollection(
        [
            new GradientStop { Position = (float)solid, Color = new Color4(1, 1, 1, 1) },
            new GradientStop { Position = (float)Math.Max(clear, solid + 0.001), Color = new Color4(1, 1, 1, 0) },
        ]);
        using var mask = dc.CreateLinearGradientBrush(new LinearGradientBrushProperties(from, to), stops);
        dc.PushLayer(new LayerParameters1
        {
            ContentBounds = new Vortice.RawRectF(-1e7f, -1e7f, 1e7f, 1e7f), MaskTransform = Matrix3x2.Identity, Opacity = 1, OpacityBrush = mask,
        }, null!);
        dc.DrawTextLayout(at, layout, Ink(0), DrawTextOptions.None);
        dc.PopLayer();
    }

    /// <summary>The song's title, set as a chapter opening (BookTitle).</summary>
    private void DrawTitle(ID2D1DeviceContext dc, in Shot shot, string title)
    {
        var page = shot.Page;
        var em = shot.Em;
        var width = (float)(page.Metrics.Column * em);
        dc.Transform = Leaning(shot, ScreenY(shot, page.TitleBaseline));
        var y = ScreenY(shot, page.TitleBaseline - 1.9);
        var left = (float)shot.Origin.X;
        var locale = page.Metrics.Language.Locale();
        var family = _faces!.Family(page.Metrics.Language);
        if (page.Chapter is { } chapter)
        {
            using var format = _faces.Format(family, FontStyle.Normal, (float)(em * 0.8), locale);
            using var layout = _dwrite!.CreateTextLayout(chapter, format, width, (float)(em * 4));
            using (var spaced = layout.QueryInterface<IDWriteTextLayout1>())
                spaced.SetCharacterSpacing(0, (float)(em * 0.2), 0, new TextRange(0, (uint)chapter.Length));
            layout.TextAlignment = TextAlignment.Center;
            dc.DrawTextLayout(new Vector2(left, (float)y), layout, Ink(0.75), DrawTextOptions.None);
            y += layout.Metrics.Height + em * 0.5;
        }
        using (var format = _faces.Format(family, FontStyle.Italic, (float)(em * 1.45), locale))
        using (var layout = _dwrite!.CreateTextLayout(title, format, width, (float)(em * 20)))
        {
            layout.TextAlignment = TextAlignment.Center;
            layout.WordWrapping = WordWrapping.Wrap;
            dc.DrawTextLayout(new Vector2(left, (float)y), layout, Ink(1), DrawTextOptions.None);
            y += layout.Metrics.Height + em * 0.5 + em * 0.35;
        }
        var rule = (float)(em * 1.6);
        var thick = (float)Math.Max(_scale, em * 0.04);
        dc.FillRectangle(new Vortice.RawRectF(left + width / 2 - rule / 2, (float)y, left + width / 2 + rule / 2, (float)y + thick), Ink(0.5));
    }

    // ---- The highlighter (HighlighterStroke) ------------------------------------------------------------------------

    private void DrawStroke(ID2D1DeviceContext dc, in Shot shot, BookHighlight.Stroke stroke, BookHighlight.Mode mode)
    {
        var page = shot.Page;
        if (stroke.Line < 0 || stroke.Line >= page.Lines.Count || _brush is null || _factory is null) return;
        var line = page.Lines[stroke.Line];
        var mark = page.Marks.TryGetValue(stroke.Row, out var found) ? found : new BookHighlight.Mark(0);
        var pastels = shot.Look.Pastels.Count > 0 ? shot.Look.Pastels : new[] { BookHighlight.Yellow };
        var duet = BookHighlight.Duet(pastels);
        var slot = mark.Voice is { } voice ? (voice == BookVoice.Duet ? duet.Second : duet.First) : mark.Colour;
        var pen = pastels[slot % pastels.Count];
        var kind = mode == BookHighlight.Mode.Word ? BookHighlight.Kind.Band : mark.Kind;
        // Sung together: the second pass in the other singer's colour.
        Vector3? second = mark.Voice == BookVoice.Both ? Colour(pastels[duet.Second % pastels.Count]) : null;
        var colour = Colour(BookHighlight.Ink(pen, kind));
        var twice = mark.Double && (mode == BookHighlight.Mode.Line || second is not null);
        var baseline = ScreenY(shot, line.Baseline);
        dc.Transform = Leaning(shot, baseline);
        var origin = new PointD(shot.Origin.X + line.X * shot.Em, shot.Origin.Y);
        var em = shot.Em;
        var edge = (float)Math.Max(_scale, em * 0.045);
        // One group, faded as a whole.
        dc.PushLayer(new LayerParameters1
        {
            ContentBounds = new Vortice.RawRectF(-1e7f, -1e7f, 1e7f, 1e7f), MaskTransform = Matrix3x2.Identity, Opacity = (float)(0.9 * stroke.Opacity),
        }, null!);
        try
        {
            if (kind == BookHighlight.Kind.Underline)
            {
                // A pen: darker, the same colour family, thin and a little uneven.
                using var path = Path(stroke, em, origin, 0.13, 0.2);
                Fill(dc, path, colour, 0.85);
                return;
            }
            var top = kind == BookHighlight.Kind.Low ? -0.4 : -0.8;
            // Sung together: the top half in one singer's pen, the bottom in the other's, meeting along the middle.
            using (var path = Path(stroke, em, origin, top, second is null ? 0.22 : -0.27))
            {
                Fill(dc, path, colour, 1);
                // The edges carry a little more ink.
                Edge(dc, path, colour, 0.55, edge);
            }
            if (second is { } other)
            {
                using var lower = Path(Again(stroke, stroke.From), em, origin, -0.29, 0.22);
                Fill(dc, lower, other, 1);
                Edge(dc, lower, other, 0.55, edge);
            }
            else if (twice)
            {
                // The second pass, a touch lower and starting later.
                using var again = Path(Again(stroke), em, origin, top + 0.14, 0.3);
                Fill(dc, again, colour, 0.5);
            }
        }
        finally
        {
            dc.PopLayer();
        }
    }

    private void Fill(ID2D1DeviceContext dc, ID2D1Geometry path, Vector3 colour, double opacity)
    {
        _brush!.Color = Paint(colour, opacity);
        dc.FillGeometry(path, _brush);
    }

    private void Edge(ID2D1DeviceContext dc, ID2D1Geometry path, Vector3 colour, double opacity, float width)
    {
        _brush!.Color = Paint(colour, opacity);
        dc.DrawGeometry(path, _brush, width);
    }

    /// <summary>A second pass over <paramref name="stroke"/>: its own wobble, starting a little later.</summary>
    private static BookHighlight.Stroke Again(BookHighlight.Stroke stroke, double? from = null) =>
        stroke with { Seed = unchecked(stroke.Seed + 77), From = from ?? Math.Min(stroke.To, stroke.From + 0.25) };

    /// <summary>The pen's band from <paramref name="bandTop"/> to <paramref name="bandBottom"/> ems about the baseline: a chisel
    /// tip's flat band with slightly uneven edges, a hand that rises or falls a little along the line.</summary>
    private ID2D1PathGeometry Path(BookHighlight.Stroke stroke, double scale, PointD origin, double bandTop, double bandBottom)
    {
        var random = new BookRandom(stroke.Seed);
        var slope = (random.Unit() - 0.5) * 0.012;
        var lift = (random.Unit() - 0.5) * 0.08;
        Span<double> phases = stackalloc double[4];
        for (var i = 0; i < 4; i++) phases[i] = random.Unit() * 2 * Math.PI;
        var top = stroke.Baseline + bandTop + lift;
        var bottom = stroke.Baseline + bandBottom + lift;
        var length = Math.Max(0.001, stroke.To - stroke.From);
        double Wobble(double x, int side, ReadOnlySpan<double> turns)
        {
            var u = x - stroke.From;
            return slope * u + 0.022 * Math.Sin(u * 1.7 + turns[side]) + 0.012 * Math.Sin(u * 5.3 + turns[side + 2]);
        }
        Vector2 Point(double x, double y) => new((float)(origin.X + x * scale), (float)(origin.Y + y * scale));
        // The chisel tip is cut at a slant; the start is a little rounder.
        var slant = Math.Min(0.16, length * 0.4);
        var steps = Math.Max(2, (int)(length * 3));
        var path = _factory!.CreatePathGeometry();
        using var sink = path.Open();
        sink.BeginFigure(Point(stroke.From + slant, top + Wobble(stroke.From, 0, phases)), FigureBegin.Filled);
        for (var i = 1; i <= steps; i++)
        {
            var x = stroke.From + slant + (length - slant) * i / steps;
            sink.AddLine(Point(x, top + Wobble(x, 0, phases)));
        }
        var tipBottom = stroke.To - (stroke.Finished ? slant * 0.3 : 0) + (stroke.Finished ? 0 : -slant * 0.1);
        sink.AddQuadraticBezier(new QuadraticBezierSegment
        {
            Point1 = Point(stroke.To + 0.03, (top + bottom) / 2 + Wobble(stroke.To, 1, phases)),
            Point2 = Point(tipBottom - slant, bottom + Wobble(stroke.To, 1, phases)),
        });
        for (var i = steps; i >= 0; i--)
        {
            var x = stroke.From + (tipBottom - slant - stroke.From) * i / steps;
            sink.AddLine(Point(x, bottom + Wobble(x, 1, phases)));
        }
        sink.AddQuadraticBezier(new QuadraticBezierSegment
        {
            Point1 = Point(stroke.From - 0.05, (top + bottom) / 2),
            Point2 = Point(stroke.From + slant, top + Wobble(stroke.From, 0, phases)),
        });
        sink.EndFigure(FigureEnd.Closed);
        sink.Close();
        return path;
    }

    // ---- The pencil (PencilNote) and the colophon (ColophonLine) -------------------------------------------------------

    /// <summary>Each translation, pencilled small between the lines above its lyric, soaking in as the line begins.</summary>
    private void DrawTranslations(ID2D1DeviceContext dc, in Shot shot)
    {
        var page = shot.Page;
        foreach (var (row, text) in _translations)
        {
            if (page.PlaceOf(row) is not { Lines.Count: > 0 } place || !_visible.Contains(place.Lines[0]) || shot.Time < place.Start - 0.2) continue;
            var first = page.Lines[place.Lines[0]];
            var x = first.X + (first.Parts.FirstOrDefault(part => part.Lyric?.Row == row) is { } lyric ? lyric.X : 0);
            var reveal = Math.Clamp((shot.Time - place.Start + 0.2) / (BookInk.Soak * 1.5), 0, 1);
            DrawPencil(dc, shot, text, reveal, x + 0.1, first.Baseline - 1.36, 0.38, -1.2);
        }
    }

    /// <summary>The readings of the lyrics in view, written in word by word as the camera arrives, a little ahead of the
    /// singing.</summary>
    private void DrawReadings(ID2D1DeviceContext dc, in Shot shot)
    {
        var page = shot.Page;
        foreach (var row in _rows.Order())
        {
            if (!_readings.TryGetValue(row, out var reading) || page.PlaceOf(row) is not { } place
                || shot.Time < place.Start - BookCamera.Lead) continue;
            var notes = BookReading.Notes(reading, row, page, _faces!.PencilWidth);
            for (var index = 0; index < notes.Count; index++)
            {
                var from = place.Start - BookCamera.Lead + 0.2 + 0.08 * index;
                var reveal = Math.Clamp((shot.Time - from) / BookInk.Soak, 0, 1);
                if (reveal <= 0) continue;
                // The text's top: the pencil's ascent above its baseline.
                DrawPencil(dc, shot, notes[index].Text, reveal, notes[index].X, notes[index].Baseline - BookReading.Size * 1.28, BookReading.Size, -0.5);
            }
        }
    }

    /// <summary>A note pencilled at <paramref name="x"/>, its top at <paramref name="y"/> (ems), written in a letter at a time,
    /// <paramref name="size"/> of the type and slanted <paramref name="slant"/> degrees about its leading edge.</summary>
    private void DrawPencil(ID2D1DeviceContext dc, in Shot shot, string text, double reveal, double x, double y, double size, double slant)
    {
        if (text.Length == 0 || reveal <= 0) return;
        var top = ScreenY(shot, y);
        using var format = _faces!.Format(_faces.Pencil, FontStyle.Normal, (float)(shot.Em * size), "en-us");
        using var layout = _dwrite!.CreateTextLayout(text, format, 100_000, (float)(shot.Em * size * 4));
        var starts = StringInfo.ParseCombiningCharacters(text);
        for (var index = 0; index < starts.Length; index++)
        {
            var end = index + 1 < starts.Length ? starts[index + 1] : text.Length;
            var strength = 0.78 * (reveal >= 1 ? 1 : BookInk.Letter(index, starts.Length, reveal));
            layout.SetDrawingEffect(Pencil(strength), new TextRange((uint)starts[index], (uint)(end - starts[index])));
        }
        var left = new Vector2((float)(shot.Origin.X + x * shot.Em), (float)top);
        var height = layout.Metrics.Height;
        // Slanted about its leading edge's middle.
        var pivot = left + new Vector2(0, height / 2);
        dc.Transform = Matrix3x2.CreateRotation((float)(slant * Math.PI / 180), pivot) * Leaning(shot, top);
        dc.DrawTextLayout(left, layout, Pencil(0), DrawTextOptions.None);
    }

    /// <summary>The colophon: the asterism, each role in letter-spaced small capitals and its names, each inked in from its time.</summary>
    private void DrawColophon(ID2D1DeviceContext dc, in Shot shot, BookPage.Colophon colophon)
    {
        var time = shot.Time;
        double Reveal(double start) => Math.Clamp((time - start) / (BookInk.Soak * 1.6), 0, 1);
        DrawColophonLine(dc, shot, colophon, "⁂", false, colophon.Top + 0.3, Reveal(colophon.Start));
        foreach (var credit in colophon.Credits)
        {
            if (credit.Role is { } role) DrawColophonLine(dc, shot, colophon, role, true, credit.RoleBaseline, Reveal(credit.Start));
            DrawColophonLine(dc, shot, colophon, credit.Names, false, credit.Baseline, Reveal(credit.Start + (credit.Role is null ? 0 : 0.25)));
        }
    }

    private void DrawColophonLine(ID2D1DeviceContext dc, in Shot shot, BookPage.Colophon colophon, string text, bool small, double baseline,
                                  double reveal)
    {
        if (reveal <= 0) return;
        var page = shot.Page;
        var language = page.Metrics.Language;
        var shown = small && language.Spaced() ? text.ToUpperInvariant() : text;
        var size = shot.Em * (small ? RoleSize : 1);
        using var format = _faces!.Format(_faces.Family(language), FontStyle.Normal, (float)size, language.Locale());
        using var layout = _dwrite!.CreateTextLayout(shown, format, 100_000, (float)(size * 4));
        if (small)
        {
            using var spaced = layout.QueryInterface<IDWriteTextLayout1>();
            spaced.SetCharacterSpacing(0, (float)(shot.Em * 0.14), 0, new TextRange(0, (uint)shown.Length));
        }
        var strength = small ? 0.62 : 0.9;
        var starts = StringInfo.ParseCombiningCharacters(shown);
        for (var index = 0; index < starts.Length; index++)
        {
            var end = index + 1 < starts.Length ? starts[index + 1] : shown.Length;
            layout.SetDrawingEffect(Ink(strength * BookInk.Letter(index, starts.Length, reveal)),
                                    new TextRange((uint)starts[index], (uint)(end - starts[index])));
        }
        var y = ScreenY(shot, baseline);
        dc.Transform = Leaning(shot, y);
        var metrics = layout.LineMetrics;
        var top = metrics.Length > 0 ? metrics[0].Baseline : (float)(size * 0.8);
        var centre = shot.Origin.X + colophon.Centre * shot.Em;
        dc.DrawTextLayout(new Vector2((float)(centre - layout.Metrics.WidthIncludingTrailingWhitespace / 2), (float)(y - top)), layout,
                          Ink(0), DrawTextOptions.None);
    }

    // ---- Type ---------------------------------------------------------------------------------------------------------

    private string? _layoutFamily;
    private double _layoutEm;
    private BookLanguage _layoutLanguage;
    private IDWriteTextFormat? _upright;
    private IDWriteTextFormat? _italic;
    private readonly Dictionary<(string Text, bool Italic), (IDWriteTextLayout Layout, float Top)> _parts = [];
    /// <summary>How many laid-out parts are kept before they are dropped and set again (the camera roams far).</summary>
    private const int Kept = 6000;

    /// <summary>The formats the page's type is drawn in at <paramref name="em"/> pixels an em; set again when either changes.</summary>
    private void EnsureLayouts(string family, double em, BookLanguage language)
    {
        if (family == _layoutFamily && em == _layoutEm && language == _layoutLanguage && _upright is not null) return;
        DropLayouts();
        _layoutFamily = family;
        _layoutEm = em;
        _layoutLanguage = language;
        _upright = _faces!.Format(family, FontStyle.Normal, (float)em, language.Locale());
        _italic = _faces.Format(family, FontStyle.Italic, (float)em, language.Locale());
    }

    private void DropLayouts()
    {
        DropBaked();
        foreach (var (layout, _) in _parts.Values) layout.Dispose();
        _parts.Clear();
        _upright?.Dispose();
        _upright = null;
        _italic?.Dispose();
        _italic = null;
        _layoutFamily = null;
    }

    /// <summary>A part of a line set on its own, and its baseline below the layout's top.</summary>
    private (IDWriteTextLayout Layout, float Top) PartLayout(string text, bool italic)
    {
        if (_parts.TryGetValue((text, italic), out var known)) return known;
        if (_parts.Count > Kept)
        {
            foreach (var (layout, _) in _parts.Values) layout.Dispose();
            _parts.Clear();
        }
        var made = _dwrite!.CreateTextLayout(text, italic ? _italic! : _upright!, 100_000, (float)(_layoutEm * 4));
        var entry = (made, Baseline(made));
        _parts[(text, italic)] = entry;
        return entry;
    }

    private static float Baseline(IDWriteTextLayout layout)
    {
        var metrics = layout.LineMetrics;
        return metrics.Length > 0 ? metrics[0].Baseline : 0;
    }

    // ---- The prose, baked ---------------------------------------------------------------------------------------------
    //
    // Direct2D sets glyphs again whenever they are drawn at a new scale, and the camera's zoom, its hand and the page's
    // lean give every line a new one every frame: a screen of prose set afresh each frame is tens of milliseconds. So a
    // line's printed words are drawn once at the type's size, on whole pixels, into a mask of their own (coverage only, a
    // byte a pixel), and the ink is filled through the mask under the line's lean and the camera's frame (as the Mac's lines
    // are one picture each, scaled and moved whole). Lyric words, the highlighters and the pencil are drawn live.

    private sealed class Baked(ID2D1Bitmap1 bitmap, float left, float top) : IDisposable
    {
        public ID2D1Bitmap1 Bitmap { get; } = bitmap;
        /// <summary>The bitmap's top left from the line's left edge and baseline, in pixels.</summary>
        public float Left { get; } = left;
        public float Top { get; } = top;
        public long Bytes { get; } = (long)bitmap.PixelSize.Width * bitmap.PixelSize.Height;
        public long Used { get; set; }
        public void Dispose() => Bitmap.Dispose();
    }

    /// <summary>Lines baked: page lines under (int.MinValue, number), the wall's under their cell. Null: nothing printed.</summary>
    private readonly Dictionary<(int X, int Y), Baked?> _baked = [];
    private readonly List<(int X, int Y)> _stale = [];
    private BookPage? _bakedPage;
    private long _bakeFrame;
    private ID2D1Image? _sheetTarget;
    private long _bakedBytes;
    /// <summary>Lines not drawn for this many frames are let go; past this many bytes, every line not drawn this frame.</summary>
    private const int BakedIdle = 30;
    private const long BakedBudget = 48L << 20;

    private void StartBaking(BookPage page)
    {
        _bakeFrame++;
        if (ReferenceEquals(_bakedPage, page)) return;
        DropBaked();
        _bakedPage = page;
    }

    /// <summary>The printed words of the line at <paramref name="x"/>, <paramref name="lineBaseline"/> (ems), baked once:
    /// <paramref name="line"/>, or the wall's at the cell <paramref name="key"/> when it is null.</summary>
    private void DrawProse(ID2D1DeviceContext dc, in Shot shot, (int X, int Y) key, double x, double lineBaseline,
                           BookPage.Line? line)
    {
        var left = shot.Origin.X + x * shot.Em;
        var baseline = ScreenY(shot, lineBaseline);
        if (!_baked.TryGetValue(key, out var baked))
        {
            baked = Bake(dc, line ?? shot.Page.Wall!.Line(new BookWall.Cell(key.X, key.Y)), left, baseline, shot.Em);
            _baked[key] = baked;
        }
        if (baked is null) return;
        baked.Used = _bakeFrame;
        dc.Transform = Leaning(shot, baseline);
        var size = baked.Bitmap.PixelSize;
        var at = new Vector2((float)(left + baked.Left), (float)(baseline + baked.Top));
        // An opacity mask is filled with aliased edges (its own edges are clear, the type's are in the mask).
        var antialias = dc.AntialiasMode;
        dc.AntialiasMode = AntialiasMode.Aliased;
        dc.FillOpacityMask(baked.Bitmap, Ink(Strength), new Vortice.RawRectF(at.X, at.Y, at.X + size.Width, at.Y + size.Height), null);
        dc.AntialiasMode = antialias;
    }

    /// <summary>Draws a line's printed words into a bitmap of their own (null when it has none), at the same fraction of a
    /// pixel as the line is drawn at.</summary>
    private Baked? Bake(ID2D1DeviceContext dc, BookPage.Line line, double left, double baseline, double em)
    {
        double right = 0, above = 0, below = 0;
        var any = false;
        foreach (var part in line.Parts)
        {
            if (part.Lyric is not null || part.Text.Length == 0) continue;
            var (layout, top) = PartLayout(part.Text, false);
            var metrics = layout.Metrics;
            right = Math.Max(right, part.X * em + metrics.WidthIncludingTrailingWhitespace);
            above = Math.Max(above, top);
            below = Math.Max(below, metrics.Height - top);
            any = true;
        }
        if (!any || _sheetTarget is null) return null;
        // Room for overhangs past the layouts' boxes (upright type: a little).
        var pad = 2 + Math.Ceiling(em * 0.08);
        var x0 = Math.Floor(left) - pad;
        var y0 = Math.Floor(baseline - above) - pad;
        var width = (int)Math.Min(16384, Math.Ceiling(left + right + pad - x0));
        var height = (int)Math.Min(16384, Math.Ceiling(baseline + below + pad - y0));
        if (width <= 0 || height <= 0) return null;
        var bitmap = dc.CreateBitmap(new SizeI(width, height), IntPtr.Zero, 0,
            new BitmapProperties1(new Vortice.DCommon.PixelFormat(Vortice.DXGI.Format.A8_UNorm, Vortice.DCommon.AlphaMode.Premultiplied),
                                  96, 96, BitmapOptions.Target));
        try
        {
            dc.Target = bitmap;
            dc.Transform = Matrix3x2.Identity;
            dc.Clear(new Color4(0, 0, 0, 0));
            foreach (var part in line.Parts)
                if (part.Lyric is null) DrawPart(dc, part.Text, false, left - x0 + part.X * em, baseline - y0, Ink(1));
        }
        finally
        {
            dc.Target = _sheetTarget;
        }
        var baked = new Baked(bitmap, (float)(x0 - left), (float)(y0 - baseline));
        _bakedBytes += baked.Bytes;
        return baked;
    }

    /// <summary>Lets go of baked lines not drawn for a while, and of every line out of view once they take too much.</summary>
    private void EvictBaked()
    {
        var over = _bakedBytes > BakedBudget;
        if (!over && _bakeFrame % 15 != 0) return;
        _stale.Clear();
        foreach (var (key, baked) in _baked)
        {
            var idle = baked is null ? _baked.Count > 1024 : _bakeFrame - baked.Used > (over ? 0 : BakedIdle);
            if (idle) _stale.Add(key);
        }
        foreach (var key in _stale)
        {
            if (_baked[key] is { } baked)
            {
                _bakedBytes -= baked.Bytes;
                baked.Dispose();
            }
            _baked.Remove(key);
        }
    }

    private void DropBaked()
    {
        foreach (var baked in _baked.Values) baked?.Dispose();
        _baked.Clear();
        _bakedBytes = 0;
        _bakedPage = null;
    }

    // ---- Colours ------------------------------------------------------------------------------------------------------

    /// <summary>The ink at <paramref name="opacity"/> (in steps), divided by the paper's colour.</summary>
    private ID2D1SolidColorBrush Ink(double opacity) => _inks[Level(opacity)];

    private ID2D1SolidColorBrush Pencil(double opacity) => _pencils[Level(opacity)];

    private static int Level(double opacity) => double.IsNaN(opacity) ? 0 : (int)Math.Round(Math.Clamp(opacity, 0, 1) * Levels);

    private static ID2D1SolidColorBrush[] Brushes(ID2D1DeviceContext dc, Vector3 colour)
    {
        var brushes = new ID2D1SolidColorBrush[Levels + 1];
        for (var level = 0; level <= Levels; level++)
            brushes[level] = dc.CreateSolidColorBrush(new Color4(colour.X, colour.Y, colour.Z, level / (float)Levels));
        return brushes;
    }

    /// <summary>A colour as the sheet draws it: over white, divided by the paper's, so the page pass's multiply by the paper
    /// puts it back.</summary>
    private static Vector3 Unpapered(Vector3 colour) =>
        Vector3.Min(Vector3.One, new Vector3(colour.X / PaperColour.X, colour.Y / PaperColour.Y, colour.Z / PaperColour.Z));

    private static Color4 Paint(Vector3 colour, double opacity)
    {
        var shown = Unpapered(colour);
        return new Color4(shown.X, shown.Y, shown.Z, (float)Math.Clamp(opacity, 0, 1));
    }

    private static Vector3 Colour(OkLab lab)
    {
        var rgb = Perceptual.Srgb(Perceptual.Clipped(lab));
        return new Vector3((float)Math.Clamp(rgb.X, 0, 1), (float)Math.Clamp(rgb.Y, 0, 1), (float)Math.Clamp(rgb.Z, 0, 1));
    }

    // ---- The paper's scan -----------------------------------------------------------------------------------------------

    private static readonly Dictionary<string, CoverArt?> Scans = [];
    private static readonly Lock ScansGate = new();

    /// <summary>The paper's scan (Assets/Book/BookPaper.jpg next to Lunalyr.exe, or <paramref name="path"/>), decoded once;
    /// null when it is missing (the paper then has no grain).</summary>
    private static CoverArt? Scan(string? path)
    {
        path ??= System.IO.Path.Combine(AppContext.BaseDirectory, "Assets", "Book", "BookPaper.jpg");
        lock (ScansGate)
        {
            if (Scans.TryGetValue(path, out var known)) return known;
            CoverArt? scan = null;
            try
            {
                if (File.Exists(path)) scan = Platform.Imaging.ArtworkDecoder.DecodeCover(File.ReadAllBytes(path), 2048);
            }
            catch (IOException)
            {
                scan = null;
            }
            catch (UnauthorizedAccessException)
            {
                scan = null;
            }
            Scans[path] = scan;
            return scan;
        }
    }
}
