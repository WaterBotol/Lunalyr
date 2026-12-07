using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// Sung sweep in the stage layouts (the Mac's Test Build 177): a word's sung colour wipes across it as it is sung, over
/// its grey, instead of the whole word switching at its onset. The sung colour was white until the Mac's f4bad58 and is
/// two close, soft cover colours since: "sung" pixels are light ones with some of the cover's colour in them.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class SungSweepStageRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private static readonly Vector4 Background = Fixtures.Night.Base;
    private static readonly IWordBreaker Breaker = IcuWordBreaker.TryCreate() ?? (IWordBreaker)SimpleWordBreaker.Instance;

    public void Dispose() => _stage.Dispose();

    public static readonly TheoryData<string> Stages = new() { "torque", "fable", "hinge" };

    /// <summary>Sung pixels (light, with colour), and grey ones inside a grey letter (their neighbours to the right and below grey too).</summary>
    private (int Sung, int Grey) Frame(string id, double time, bool actions = false)
    {
        using var layer = StageFactories.All(Breaker, Logger.Null).Single(f => f.Id == id).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        var style = LyricStyle.Default with { ColourMode = LyricColourMode.SungSweep, WordSymbols = false, ActionWords = actions };
        var scene = actions ? Fixtures.Actions(style) : Fixtures.English(style);
        for (var t = Math.Max(0, time - 1.5); t < time; t += 0.1) _stage.Render(layer, scene, t, 100 + t, 1, Background);
        _stage.Render(layer, scene, time, 100 + time, 1, Background);
        var pixels = _stage.Pixels();
        OkLab Lab(int i) => Perceptual.ToOkLab(new Double3(pixels[i + 2] / 255.0, pixels[i + 1] / 255.0, pixels[i] / 255.0));
        // The grey's level, nearly without hue: since the sung colour is the cover's (the Mac's f4bad58), the word's glow
        // is too, and it tints the grey letters faintly (OKLab chroma about 0.03).
        bool Grey(int i)
        {
            var lab = Lab(i);
            return lab.L is >= 0.45 and <= 0.74 && lab.Chroma < 0.05;
        }
        bool Sung(int i)
        {
            var lab = Lab(i);
            return lab.L > 0.75 && lab.Chroma > 0.03;
        }
        int sung = 0, grey = 0;
        for (var y = 0; y < Height - 1; y++)
        for (var x = 0; x < Width - 1; x++)
        {
            var i = (y * Width + x) * 4;
            if (Sung(i)) sung++;
            else if (Grey(i) && Grey(i + 4) && Grey(i + Width * 4)) grey++;
        }
        return (sung, grey);
    }

    // "dreaming" is sung from 10.84 s to 11.22 s. A quarter of the way through it is mostly grey; three quarters of the
    // way, the sung colour has wiped most of the way across it, and some grey is still left at its trailing end: part
    // sung, mid-word. (It used to switch whole at its onset.)
    [Theory]
    [MemberData(nameof(Stages))]
    public void A_stage_word_is_part_sung_mid_word(string id)
    {
        var early = Frame(id, 10.935);
        var late = Frame(id, 11.125);
        Assert.True(late.Sung > early.Sung + 300, $"{id}: {early} then {late} (sung, grey)");
        Assert.True(late.Grey < early.Grey - 300, $"{id}: {early} then {late} (sung, grey)");
        Assert.True(late.Grey > 150, $"{id}: {late} (sung, grey): no grey left mid-word");
    }

    // Portal's pill and Mosaic's bar (the Mac's 8249b92: their text sweeps from 0.4 to full, and Portal's trail and
    // Mosaic's stack keep their settled colours): drawn in Sung sweep through the first two lines, every word on and
    // off its card, with their extra layers, the frame changing as the words are sung. A smoke test: it only shows these
    // paths run.
    [Theory]
    [InlineData("portal")]
    [InlineData("mosaic")]
    public void Cards_draw_their_sweep_through_the_lines(string id)
    {
        var sink = new Sink();
        using var layer = StageFactories.All(Breaker, new Logger(LogLevel.Warn, sink)).Single(f => f.Id == id).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        var style = LyricStyle.Default with { ColourMode = LyricColourMode.SungSweep, WordSymbols = false, ActionWords = false };
        var scene = Fixtures.English(style);
        byte[]? before = null;
        var changed = 0;
        for (var t = 9.0; t < 16.8; t += 0.05)
        {
            _stage.Render(layer, scene, t, 100 + t, 1, Background);
            var pixels = _stage.Pixels();
            if (before is not null && !pixels.AsSpan().SequenceEqual(before)) changed++;
            before = pixels;
        }
        Assert.True(changed > 100, $"{id}: {changed} frames changed");
        Assert.Empty(sink.Entries);
    }

    private sealed class Sink : ILogSink
    {
        public List<string> Entries { get; } = [];
        public void Write(in LogEntry entry) => Entries.Add(entry.ToString() ?? "");
    }

    /// <summary>
    /// Action words, a third of the way through being sung (each is sung for 1.2 s). Actions that tint their word (Frost,
    /// Dark) are left out: their colour cue takes the white off the white.
    /// </summary>
    public static readonly TheoryData<string, WordAction> Acting = new()
    {
        { "torque", WordAction.Spin }, { "torque", WordAction.Shake }, { "torque", WordAction.Hop },
        { "fable", WordAction.Spin }, { "fable", WordAction.Float }, { "hinge", WordAction.Spin }, { "hinge", WordAction.Dip },
    };

    // While an action moves a word's letters (a spin turning it in depth among them), the sung colour still wipes across
    // it: part sung, part grey, a third of the way through.
    [Theory]
    [MemberData(nameof(Acting))]
    public void An_action_word_is_part_sung_while_it_acts(string id, WordAction action)
    {
        var onset = 10.0 + 4 * WordAccents.AllActions.ToList().IndexOf(action) + 0.8;
        // Measured from just after the word before has handed over (Torque and Fable show a word that is no longer live at
        // 0.86 of its sung colour, the Mac's settled colour), when this word's wipe has only begun.
        var start = Frame(id, onset + 0.17, actions: true);
        var mid = Frame(id, onset + 0.4, actions: true);
        Assert.True(mid.Sung > start.Sung + 100, $"{id} {action}: {start} then {mid} (sung, grey)");
        Assert.True(mid.Grey > 100, $"{id} {action}: {mid} (sung, grey): no grey left a third of the way through");
    }
}
