// The welcome's recordings (the Mac's OnboardingWelcome, OnboardingKaraokeStage and OnboardingKaraokeNeon, 7cf6149),
// made from Lunalyr's own offscreen renders of invented songs: the album gradient wallpaper with the lyric layers over
// it, as the desktop draws them. Nothing is captured from a screen, no app runs, nothing plays, and the files have no
// audio track (Media Foundation's H.264 writer, tools/WallpaperTestMedia/Video.cs).
//
//   CompositionPreview -onboarding <folder> [-only welcome|karaokeStage|karaokeNeon]
//
// Writes Onboarding<Name>.mp4 (960 x 598, 30 fps, 8 s), its poster Onboarding<Name>.jpg (the frame the Mac's poster
// shows: the first, or for Stage the countdown into its line) and PNG stills of a few frames for review.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Night;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Karaoke.Tunes;
using Lunalyr.Core.Lyrics;
using Lunalyr.Render.Backgrounds;
using Lunalyr.Render.Scene;

namespace Lunalyr.Tools.CompositionPreview;

internal static class OnboardingRecordings
{
    public const int Width = 960, Height = 598, Fps = 30;

    /// <summary>Each recording's length, as the Mac's (8 s at most).</summary>
    public const double Seconds = 8;

    /// <summary>About the Mac's (0.5 to 0.7 MB for 8 s).</summary>
    private const int Bitrate = 600_000;

    /// <summary>A desktop of this many DIPs drawn into the recording's pixels: lyrics at a desktop's size, shrunk.</summary>
    private const float Scale = 0.75f;

    public static void Run(string output, IReadOnlyList<IRenderLayerFactory> factories, string? only)
    {
        Directory.CreateDirectory(output);
        using var stage = new Offscreen(Width, Height);
        Console.WriteLine($"Device: {stage.AdapterName}{(stage.IsWarp ? " (WARP)" : "")}");
        if (only is null or "welcome") Welcome(stage, factories, output);
        if (only is null or "karaokeStage") Karaoke(stage, factories, output, KaraokeLook.Stage, "OnboardingKaraokeStage", from: 15.9, poster: 1.9);
        if (only is null or "karaokeNeon") Karaoke(stage, factories, output, KaraokeLook.Neon, "OnboardingKaraokeNeon", from: 18.2, poster: 0);
    }

    // ---- The welcome: a montage of the app at work ----

    /// <summary>
    /// The Mac's montage (the chat screen, Fable, karaoke's Stage, Hinge) in Windows' layouts: Text messages, Fable,
    /// karaoke's Stage and Hinge, two seconds each, cross-fading.
    /// </summary>
    private static void Welcome(Offscreen stage, IReadOnlyList<IRenderLayerFactory> factories, string output)
    {
        var (karaoke, scoring) = KaraokeScene(KaraokeLook.Stage);
        (string Layout, SceneSnapshot Scene, double From, Scoring? Scoring)[] shots =
        [
            ("textMessages", Fixtures.English(), 18.6, null),
            ("fable", Fixtures.English(), 14.3, null),
            ("editorial", karaoke, 18.6, scoring),
            ("hinge", Fixtures.English(), 15.4, null),
        ];
        // Each shot has its two seconds, and runs on under the next one's fade in.
        var each = (int)(Seconds * Fps) / shots.Length;
        var fade = (int)Math.Round(0.3 * Fps);
        var frames = shots.Select(shot => RenderRun(stage, factories, shot.Layout, shot.Scene, shot.From, each + fade, shot.Scoring)).ToArray();
        byte[] Frame(int f)
        {
            int shot = f / each, within = f % each;
            var current = frames[shot][within];
            return shot == 0 || within >= fade ? current : Blend(frames[shot - 1][each + within], current, (within + 1) / (double)(fade + 1));
        }
        Write(output, "OnboardingWelcome", each * shots.Length, Frame, posterFrame: 0, stills: [0, 35, 59, 95, 119, 155, 179, 215, 239]);
    }

    // ---- Karaoke ----

    private static void Karaoke(Offscreen stage, IReadOnlyList<IRenderLayerFactory> factories, string output, KaraokeLook look, string name,
                                double from, double poster)
    {
        var (_, scoring) = KaraokeScene(look);
        var total = (int)(Seconds * Fps);
        var frames = RenderRun(stage, factories, "editorial", KaraokeScene(look, scoring).Scene, from, total, scoring);
        var posterFrame = (int)Math.Round(poster * Fps);
        Write(output, name, total, f => frames[f], posterFrame, stills: [posterFrame, 60, 120, 180, 230]);
    }

    /// <summary>Karaoke's verses with the score strip on: an invented singer following an invented tune.</summary>
    private static (SceneSnapshot Scene, Scoring Scoring) KaraokeScene(KaraokeLook look, Scoring? scoring = null)
    {
        var scene = ExtrasFixtures.KaraokeGap();
        scoring ??= new Scoring(Tune(scene));
        var overlay = new KaraokeOverlayState { Scoring = scoring, Night = new KaraokeNight(), StripShows = true };
        return (scene with
        {
            Karaoke = true,
            // The title in the top right corner, clear of the strip, as in the Mac's recordings.
            KaraokeOptions = KaraokeSceneOptions.Default with { Look = look, Scoring = true, Corner = KaraokeTitleCorner.TopTrailing },
            KaraokeOverlay = overlay,
            Palette = Fixtures.Night,
        }, scoring);
    }

    /// <summary>A note per sung word, rising and falling around A3–E4: the strip's notes ahead.</summary>
    private static IReadOnlyList<KaraokeTuneNote> Tune(SceneSnapshot scene)
    {
        int[] steps = [57, 59, 60, 62, 64, 62, 60, 59, 57, 55, 57, 60];
        var notes = new List<KaraokeTuneNote>();
        if (scene.Lyrics is not LyricResult.Synced synced) return notes;
        var i = 0;
        foreach (var line in synced.Lines)
            foreach (var word in line.Words)
                notes.Add(new KaraokeTuneNote(word.Start, word.End, steps[i++ % steps.Length]));
        return notes;
    }

    /// <summary>Scoring as the strip reads it: listening, the singer a little off and late around the tune.</summary>
    private sealed class Scoring(IReadOnlyList<KaraokeTuneNote> tune) : IKaraokeScoring
    {
        public KaraokeScoringStatus Status => KaraokeScoringStatus.Listening;
        public KaraokeLiveBoard Live { get; private set; } = KaraokeLiveBoard.Empty;
        public KaraokeSongResult? Result => null;
        public KaraokeRankingEntry? RankedEntry => null;
        public double? CardStart => null;
        public KaraokeRanking Ranking { get; } = new();
#pragma warning disable CS0067 // never raised: each frame sets the board before it draws
        public event EventHandler? Changed;
        public event EventHandler? LiveChanged;
#pragma warning restore CS0067

        public void At(double now)
        {
            var trail = new List<KaraokeLivePoint>();
            for (var t = now - KaraokeScoring.TrailSeconds; t <= now; t += 0.02)
            {
                var sung = tune.FirstOrDefault(n => t >= n.Start + 0.06 && t < n.End + 0.05);
                trail.Add(sung.End > 0
                    ? new KaraokeLivePoint(t, 0, sung.Midi + 0.25 * Math.Sin(t * 9) + 0.15 * Math.Sin(t * 2.3))
                    : new KaraokeLivePoint(t, null));
            }
            var last = trail[^1];
            var state = new KaraokeLiveState
            {
                Time = now, Voiced = last.Midi is not null, Midi = last.Midi, Cents = last.Cents, Level = last.Midi is null ? 0.02 : 0.3, Trail = trail,
            };
            Live = new KaraokeLiveBoard
            {
                Mics = [new KaraokeMicLive("mic", 0, "Mic 1", state)],
                Guide = [.. tune.Where(n => n.End > now - KaraokeScoring.TrailSeconds && n.Start < now + 6)],
            };
        }
    }

    // ---- Drawing and writing ----

    /// <summary><paramref name="count"/> frames of a layout over the album gradient from <paramref name="from"/> s, at 30 fps.</summary>
    private static List<byte[]> RenderRun(Offscreen stage, IReadOnlyList<IRenderLayerFactory> factories, string layout, SceneSnapshot scene,
                                          double from, int count, Scoring? scoring)
    {
        var factory = factories.First(f => f.Id == layout);
        using var gradient = new GradientLayerFactory().Create();
        using var lyrics = factory.Create();
        IRenderLayer[] layers = [gradient, lyrics];
        foreach (var layer in layers) layer.CreateResources(stage.Dc, stage.DWrite, new Vector2(Width, Height), Scale);
        // Three seconds before, as the desktop would have drawn them, so the first frame is mid-song.
        for (var t = Math.Max(0, from - 3); t < from; t += 1.0 / Fps)
        {
            scoring?.At(t);
            stage.Render(layers, scene, t, 10 + t, Scale);
        }
        var frames = new List<byte[]>(count);
        for (var f = 0; f < count; f++)
        {
            var t = from + f / (double)Fps;
            scoring?.At(t);
            stage.Render(layers, scene, t, 10 + t, Scale);
            frames.Add(stage.Pixels());
        }
        return frames;
    }

    private static byte[] Blend(byte[] a, byte[] b, double share)
    {
        var mixed = new byte[a.Length];
        var k = (int)Math.Round(share * 256);
        for (var i = 0; i < a.Length; i++) mixed[i] = (byte)((a[i] * (256 - k) + b[i] * k) >> 8);
        return mixed;
    }

    private static unsafe void Write(string output, string name, int frames, Func<int, byte[]> frame, int posterFrame, int[] stills)
    {
        var video = Path.Combine(Path.GetFullPath(output), name + ".mp4");
        Video.WriteFrames(video, Width, Height, Fps, frames, Bitrate, (data, f) =>
        {
            var pixels = frame(f);
            for (var i = 3; i < pixels.Length; i += 4) pixels[i] = 255;
            new ReadOnlySpan<byte>(pixels).CopyTo(new Span<byte>(data, pixels.Length));
        });
        Jpeg.Save(Path.Combine(output, name + ".jpg"), frame(posterFrame), Width, Height);
        foreach (var still in stills.Where(s => s < frames))
            Png.Save(Path.Combine(output, "stills", $"{name}-{still:000}.png"), frame(still), Width, Height);
        Console.WriteLine($"{video}: {new FileInfo(video).Length:N0} bytes");
    }
}

/// <summary>A JPEG poster through Windows' own encoder (quality 0.85).</summary>
internal static class Jpeg
{
    public static void Save(string path, byte[] bgra, int width, int height)
    {
        var task = SaveAsync(Path.GetFullPath(path), bgra, width, height);
        task.GetAwaiter().GetResult();
    }

    private static async Task SaveAsync(string path, byte[] bgra, int width, int height)
    {
        if (File.Exists(path)) File.Delete(path);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var folder = await Windows.Storage.StorageFolder.GetFolderFromPathAsync(Path.GetDirectoryName(path));
        var file = await folder.CreateFileAsync(Path.GetFileName(path));
        using var stream = await file.OpenAsync(Windows.Storage.FileAccessMode.ReadWrite);
        var options = new Windows.Graphics.Imaging.BitmapPropertySet
        {
            ["ImageQuality"] = new Windows.Graphics.Imaging.BitmapTypedValue(0.85f, Windows.Foundation.PropertyType.Single),
        };
        var encoder = await Windows.Graphics.Imaging.BitmapEncoder.CreateAsync(Windows.Graphics.Imaging.BitmapEncoder.JpegEncoderId, stream, options);
        encoder.SetPixelData(Windows.Graphics.Imaging.BitmapPixelFormat.Bgra8, Windows.Graphics.Imaging.BitmapAlphaMode.Ignore,
            (uint)width, (uint)height, 96, 96, bgra);
        await encoder.FlushAsync();
    }
}
