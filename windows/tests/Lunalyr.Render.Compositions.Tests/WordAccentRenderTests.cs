using System.Numerics;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Core.Motion;
using Lunalyr.Platform.Readings;
using Lunalyr.Render.Compositions.Stage;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

/// <summary>
/// Word symbols and action words (the Mac's ad5a6a6 and cba108f) in every layout that draws them: the symbol shows
/// once its word is sung, an action moves its word only while it runs, and both switched off change nothing.
/// </summary>
[Collection(GpuCollection.Name)]
public sealed class WordAccentRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private static readonly Vector4 Background = Fixtures.Night.Base;
    private static readonly IWordBreaker Breaker = IcuWordBreaker.TryCreate() ?? (IWordBreaker)SimpleWordBreaker.Instance;

    public void Dispose() => _stage.Dispose();

    public static readonly TheoryData<string> Layouts = new() { "scattered", "constellation", "echo", "spoken", "cascade", "hinge", "torque", "fable" };

    private static IRenderLayerFactory Factory(string id) => id switch
    {
        "scattered" => new ScatteredFactory(Breaker),
        "constellation" => new ConstellationFactory(Breaker),
        "echo" => new EchoFactory(Breaker),
        "spoken" => new SpokenFactory(Breaker),
        "cascade" => new CascadeFactory(Breaker),
        "hinge" => new HingeFactory(Breaker),
        "torque" => new TorqueFactory(Breaker),
        _ => new FableFactory(Breaker),
    };

    private byte[] Frame(string id, bool symbols, bool actions, double time)
    {
        using var layer = Factory(id).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        var scene = Fixtures.Accents(LyricStyle.Default with { WordSymbols = symbols, ActionWords = actions });
        // Walk up to the moment, so the line is set and its entrances have landed.
        for (var t = Math.Max(0, time - 1.5); t < time; t += 0.25) _stage.Render(layer, scene, t, 100 + t, 1, Background);
        _stage.Render(layer, scene, time, 100 + time, 1, Background);
        return _stage.Pixels();
    }

    private static int Differing(byte[] a, byte[] b)
    {
        var count = 0;
        for (var i = 0; i < a.Length; i += 4)
            if (Math.Abs(a[i] - b[i]) + Math.Abs(a[i + 1] - b[i + 1]) + Math.Abs(a[i + 2] - b[i + 2]) > 24) count++;
        return count;
    }

    [Theory]
    [MemberData(nameof(Layouts))]
    public void A_symbol_shows_beside_its_word_once_sung(string id)
    {
        // "Frozen hearts under the sun": "sun" is sung at 20.0 s and its symbol is in by 20.3 s. What changes over that
        // time, with symbols and without: the sun symbol is the difference (the room for it is kept either way).
        var on = Differing(Frame(id, symbols: true, actions: false, 20.35), Frame(id, symbols: true, actions: false, 19.95));
        var off = Differing(Frame(id, symbols: false, actions: false, 20.35), Frame(id, symbols: false, actions: false, 19.95));
        Assert.True(on > off + 8, $"{id}: {on} pixels changed with symbols, {off} without");
    }

    [Theory]
    [MemberData(nameof(Layouts))]
    public void An_action_moves_its_word_only_while_it_runs(string id)
    {
        // "spin" is sung at 12.25 s for 0.4 s, so it turns for 1.75 s (the Mac's lively spin): at rest at 14.0 s, as
        // "Falling" (now an action word too) begins.
        var turning = Differing(Frame(id, false, true, 12.6), Frame(id, false, false, 12.6));
        Assert.True(turning > 100, $"{id}: the spin changed {turning} pixels");
        var done = Differing(Frame(id, false, true, 14.0), Frame(id, false, false, 14.0));
        Assert.True(done < 20, $"{id}: {done} pixels still differ after the spin");
    }

    // The actions fixture: one line per action, in the order of WordAction, and only its last word moves (a candidate's
    // word, such as Hide's, through the fixture's lists, which take the candidates' words too).
    [Fact]
    public void The_actions_fixture_moves_each_action_on_its_own_line()
    {
        var scene = Fixtures.Actions();
        var lines = ((LyricResult.Synced)scene.Lyrics!).Lines;
        Assert.Equal(WordAccents.AllActions.Count, lines.Count);
        Assert.Equal(Fixtures.WithCandidates(WordAccentLists.Defaults), scene.Style.WordLists);
        for (var k = 0; k < lines.Count; k++)
        {
            var plan = WordAccents.Plan([.. lines[k].Words.Select(word => word.Text)], false, true, scene.Style.WordLists);
            Assert.Equal([null, null, WordAccents.AllActions[k]], plan.Select(accent => accent.Action));
        }
    }

    private byte[] ActionFrame(string id, bool actions, double time, LyricColourMode? colour = null)
    {
        using var layer = Factory(id).Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        var style = LyricStyle.Default with { WordSymbols = false, ActionWords = actions };
        var scene = Fixtures.Actions(colour is { } mode ? style with { ColourMode = mode } : style);
        for (var t = Math.Max(0, time - 1.5); t < time; t += 0.25) _stage.Render(layer, scene, t, 100 + t, 1, Background);
        _stage.Render(layer, scene, time, 100 + time, 1, Background);
        return _stage.Pixels();
    }

    /// <summary>The seven actions of 23 Nov 2026, each with a moment inside its motion (seconds after the word's onset).</summary>
    public static readonly TheoryData<string, WordAction, double> Added = new()
    {
        { "scattered", WordAction.Sunlight, 0.6 }, { "scattered", WordAction.Moonlight, 0.6 }, { "scattered", WordAction.Rush, 0.25 },
        { "scattered", WordAction.Glitch, 0.3 }, { "scattered", WordAction.Sparkle, 0.5 }, { "scattered", WordAction.Free, 0.8 },
        { "scattered", WordAction.Stretch, 0.8 },
        { "hinge", WordAction.Sunlight, 0.6 }, { "hinge", WordAction.Glitch, 0.3 }, { "hinge", WordAction.Free, 0.8 },
        { "torque", WordAction.Rush, 0.25 }, { "torque", WordAction.Sparkle, 0.5 }, { "torque", WordAction.Stretch, 0.8 },
    };

    // Each new action is drawn while it runs (its letters, light and particles), and leaves nothing once it is over.
    [Theory]
    [MemberData(nameof(Added))]
    public void A_new_action_moves_its_word_only_while_it_runs(string id, WordAction action, double moment)
    {
        var k = WordAccents.AllActions.ToList().IndexOf(action);
        var onset = 10.0 + 4 * k + 0.8;
        var moving = Differing(ActionFrame(id, true, onset + moment), ActionFrame(id, false, onset + moment));
        Assert.True(moving > 100, $"{id} {action}: {moving} pixels changed at +{moment} s");
        var after = onset + LivelyAction.Duration(action, 1.2) + 0.2;
        var done = Differing(ActionFrame(id, true, after), ActionFrame(id, false, after));
        Assert.True(done < 20, $"{id} {action}: {done} pixels still differ once it is over");
    }

    /// <summary>Actions redrawn since (the Mac's a512435: Dark's rectangular ink and vignette), with a moment inside each.</summary>
    public static readonly TheoryData<string, WordAction, double> Redrawn = new()
    {
        { "scattered", WordAction.Dark, 0.6 }, { "hinge", WordAction.Dark, 0.6 }, { "torque", WordAction.Dark, 1.0 },
    };

    // A redrawn action (its ink and its blurred vignette) is drawn while it runs and leaves nothing once it is over.
    [Theory]
    [MemberData(nameof(Redrawn))]
    public void A_redrawn_action_draws_only_while_it_runs(string id, WordAction action, double moment) =>
        A_new_action_moves_its_word_only_while_it_runs(id, action, moment);

    // Freeze's pale coat shows (it was drawn with no opacity, so nothing of it showed). Mid-frost the letters are tinted
    // blue and the coat, with its cold glint, lays a pale ice colour over them: in Torque the frozen word has many pale
    // pixels (bright in blue and red) inside its letters, the plain word (lavender in this palette) none. Without the coat
    // it had none either. Only pixels inside a pale area count: Frost's crystals are pale too, but thin lines, and Torque
    // now draws them round its sung word, which it lost before (see An_action_word_in_Torque_draws_its_effects_once_sung).
    [Fact]
    public void Freezes_pale_coat_shows()
    {
        var onset = 10.0 + 4 * WordAccents.AllActions.ToList().IndexOf(WordAction.Frost) + 0.8;
        var frozen = PaleInside(ActionFrame("torque", true, onset + 1.2));
        var plain = PaleInside(ActionFrame("torque", false, onset + 1.2));
        Assert.True(frozen > plain + 1000, $"{frozen} pale pixels inside letters mid-frost, {plain} in the plain word");
    }

    /// <summary>Actions that draw round their word, in Album drift and in Sung sweep.</summary>
    public static readonly TheoryData<LyricColourMode, WordAction> DrawnRound = new()
    {
        { LyricColourMode.AlbumDrift, WordAction.Dark }, { LyricColourMode.AlbumDrift, WordAction.Hide },
        { LyricColourMode.AlbumDrift, WordAction.Frost },
        { LyricColourMode.SungSweep, WordAction.Dark }, { LyricColourMode.SungSweep, WordAction.Hide },
        { LyricColourMode.SungSweep, WordAction.Frost },
    };

    // Torque drew an action's effects round its word (Dark's ink, Hide's hole, Frost's crystals) only with the word's rest
    // colour, so once the word was sung (wholly its sung colour: the live word in Album drift, a word that has ended in
    // Sung sweep) they were gone. They are drawn once whichever colour the word is in: 0.3 s after the word ends, its
    // action still running, Dark's ink and Hide's hole darken far more pixels than the plain word's shadow does, and
    // Frost's crystals far more thin pale lines.
    [Theory]
    [MemberData(nameof(DrawnRound))]
    public void An_action_word_in_Torque_draws_its_effects_once_sung(LyricColourMode colour, WordAction action)
    {
        var onset = 10.0 + 4 * WordAccents.AllActions.ToList().IndexOf(action) + 0.8;
        var time = onset + 1.5;
        Assert.True(time < onset + LivelyAction.Duration(action, 1.2), "still running");
        Func<byte[], int> measure = action == WordAction.Frost ? PaleLines : Darkened;
        var acting = measure(ActionFrame("torque", true, time, colour));
        var plain = measure(ActionFrame("torque", false, time, colour));
        Assert.True(acting > plain + 400, $"{colour} {action}: {acting} with the action, {plain} without");
    }

    /// <summary>The pixels (BGRA) darker than the night background (67 in all): an action's ink and its vignette, or a hole.</summary>
    private static int Darkened(byte[] pixels)
    {
        var count = 0;
        for (var i = 0; i < pixels.Length; i += 4)
            if (pixels[i] + pixels[i + 1] + pixels[i + 2] < 61) count++;
        return count;
    }

    /// <summary>The pale pixels (<see cref="IsPale"/>) not inside a pale area: thin pale lines, such as frost crystals.</summary>
    private static int PaleLines(byte[] pixels)
    {
        var pale = 0;
        for (var i = 0; i < pixels.Length; i += 4)
            if (IsPale(pixels, i)) pale++;
        return pale - PaleInside(pixels);
    }

    /// <summary>The candidate Hide (the Mac's a512435), listed in the fixture's own lists, with a moment mid-fall.</summary>
    public static readonly TheoryData<string, WordAction, double> Candidate = new()
    {
        { "scattered", WordAction.Hide, 0.5 }, { "hinge", WordAction.Hide, 0.5 },
    };

    // A candidate moves its word (here a listed one) while it runs and leaves nothing once it is over.
    [Theory]
    [MemberData(nameof(Candidate))]
    public void A_candidate_action_moves_its_word_only_while_it_runs(string id, WordAction action, double moment) =>
        A_new_action_moves_its_word_only_while_it_runs(id, action, moment);

    // Hide: a second after its onset the word is down in its hole, cut off at the hole's near rim, so it is not seen at
    // all (in Scattered it would still be on screen, 1.75 ems lower, were it not cut).
    [Fact]
    public void A_hidden_word_is_cut_off_at_its_hole()
    {
        var onset = 10.0 + 4 * WordAccents.AllActions.ToList().IndexOf(WordAction.Hide) + 0.8;
        var hidden = Lit(ActionFrame("scattered", true, onset + 1.0));
        var plain = Lit(ActionFrame("scattered", false, onset + 1.0));
        Assert.True(hidden < plain * 0.7, $"{hidden} lit pixels with the word hidden, {plain} with it in place");
    }

    /// <summary>The pixels (BGRA) lit: brighter than mid-grey on the whole.</summary>
    private static int Lit(byte[] pixels)
    {
        var count = 0;
        for (var i = 0; i < pixels.Length; i += 4)
            if (pixels[i] + pixels[i + 1] + pixels[i + 2] > 384) count++;
        return count;
    }

    /// <summary>Whether the pixel (BGRA) at <paramref name="i"/> is bright in both blue and red: white, or a pale ice colour.</summary>
    private static bool IsPale(byte[] pixels, int i) => pixels[i] > 200 && pixels[i + 2] > 185;

    /// <summary>
    /// The pale pixels (<see cref="IsPale"/>) inside a pale area: those whose neighbours two pixels away on every side are
    /// pale too. A filled letter has many; a thin line (a frost crystal's arm) next to none.
    /// </summary>
    private static int PaleInside(byte[] pixels)
    {
        var count = 0;
        for (var y = 2; y < Height - 2; y++)
        for (var x = 2; x < Width - 2; x++)
        {
            var i = (y * Width + x) * 4;
            if (IsPale(pixels, i) && IsPale(pixels, i - 8) && IsPale(pixels, i + 8) && IsPale(pixels, i - Width * 8)
                && IsPale(pixels, i + Width * 8)) count++;
        }
        return count;
    }
}
