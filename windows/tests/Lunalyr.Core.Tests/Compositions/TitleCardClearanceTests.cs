using Lunalyr.Core.Compositions;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Motion;

namespace Lunalyr.Core.Tests.Compositions;

/// <summary>
/// Translations at the foot of the lyric stage keep clear of the song's kept title card
/// (<see cref="OpeningTitle.StageFootInset(SizeD, SizeD, double, double, OpeningTitlePlacement, double)"/>,
/// <see cref="LineStack.FootLift"/>), and the translation slot at the screen's edge shows one translation per line, the
/// latest taking over (<see cref="EdgeTranslations"/>). Ported from the Mac's TitleCardClearanceTests.swift.
/// </summary>
public class TitleCardClearanceTests
{
    /// <summary>A 1280 × 720 desktop as the lyric stage lays it out (one pixel per point).</summary>
    private static readonly SizeD Layer = new(1280, 720);
    private static readonly ViewportMetrics Metrics = ViewportMetrics.For(Layer.Width, Layer.Height, 1);

    /// <summary>The shipped place and size (ShippedDefaults.TitlePlacement; the Mac's <c>Placement.standard</c>).</summary>
    private static readonly OpeningTitlePlacement Shipped =
        OpeningTitlePlacement.From(0.03317977241847826, 0.045021890096618396, 0.8931764417736521);

    private static (double X, double Y, double Width, double Height) StageBox
    {
        get
        {
            var stage = Metrics.Stage;
            return ((Layer.Width - stage.Width) / 2, (Layer.Height - stage.Height) / 2, stage.Width, stage.Height);
        }
    }

    private static double StageMaxY => StageBox.Y + StageBox.Height;
    private static double StageMidX => StageBox.X + StageBox.Width / 2;
    private static double StageMidY => StageBox.Y + StageBox.Height / 2;

    private static double Inset(OpeningTitlePlacement placement) =>
        OpeningTitle.StageFootInset(Layer, Metrics.Stage, Metrics.BaseSize, 1, placement, LineTranslations.Width);

    // ---- The card's claim on the stage's foot ----

    // Ported from TitleCardClearanceTests.swift: testTheStandardPlaceClaimsTheStagesFoot
    [Fact]
    public void TheStandardPlaceClaimsTheStagesFoot()
    {
        var box = OpeningTitle.Box(Layer.Width, Layer.Height, Metrics.BaseSize, 1, Shipped);
        var gap = Metrics.BaseSize * Shipped.Scale * OpeningTitle.GlowClearance;
        // The shipped place reaches into the stage.
        Assert.True(box.Y < StageMaxY);
        var claimed = Inset(Shipped);
        Assert.Equal(StageMaxY - box.Y + gap, claimed, 1e-6);
        // More than the edge translation's own margin.
        Assert.True(claimed > Metrics.BaseSize * 0.5);
        // A translation's foot at the inset sits above the card's top and its glow.
        Assert.True(StageMaxY - claimed <= box.Y - gap + 1e-6);
        // The place computed from the screen (installs from before the shipped place) does too.
        Assert.True(Inset(OpeningTitlePlacement.Standard) > 0);
    }

    // Ported from TitleCardClearanceTests.swift: testACardAtTheTopClaimsNothing
    [Fact]
    public void ACardAtTheTopClaimsNothing()
    {
        Assert.Equal(0, Inset(new OpeningTitlePlacement((0.03, 0.75), 1)));
        Assert.Equal(0, Inset(new OpeningTitlePlacement((0.5, 0.7), 0.6)));
    }

    // Ported from TitleCardClearanceTests.swift: testTheCardsBoxDecides
    [Fact]
    public void TheCardsBoxDecides()
    {
        var stage = Metrics.Stage;
        var span = stage.Width * LineTranslations.Width;
        double Claim(double x, double y, double width, double height) =>
            OpeningTitle.StageFootInset((x, y, width, height), Layer, stage, span, 10);
        var low = StageMaxY - 60;
        // Beside the translations' span, left and right.
        Assert.Equal(0, Claim(0, low, StageMidX - span / 2 - 1, 100));
        Assert.Equal(0, Claim(StageMidX + span / 2 + 1, low, 100, 100));
        // Just inside it.
        Assert.Equal(70, Claim(0, low, StageMidX - span / 2 + 1, 100), 1e-6);
        // Below the stage's foot: within the glow's reach, a little; beyond it, nothing.
        Assert.Equal(6, Claim(100, StageMaxY + 4, 300, 80), 1e-6);
        Assert.Equal(0, Claim(100, StageMaxY + 20, 300, 80));
        // In the middle of the stage's lower half: capped.
        Assert.Equal(stage.Height * OpeningTitle.FootShare, Claim(100, StageMidY + 1, 300, StageBox.Height / 2), 1e-6);
        // No card.
        Assert.Equal(0, Claim(0, 0, 0, 0));
    }

    // ---- A line with its translation under it ----

    // Ported from TitleCardClearanceTests.swift: testALineRisesOnlyAsFarAsItsFootReachesTheCard
    [Fact]
    public void ALineRisesOnlyAsFarAsItsFootReachesTheCard()
    {
        // Clear of it already, or nothing to keep clear of: where it was.
        Assert.Equal(0, LineStack.FootLift(200, 80, 500));
        Assert.Equal(0, LineStack.FootLift(480, 0, 500));
        // Reaching 30 into it: up by 30.
        Assert.Equal(30, LineStack.FootLift(400, 80, 500), 1e-9);
        // Fitted to the stage less the clearance: up by half the clearance, top at the stage's top.
        Assert.Equal(40, LineStack.FootLift(420, 80, 500), 1e-9);
        // Too tall to rise without leaving the stage: never past its top.
        Assert.Equal(0, LineStack.FootLift(500, 80, 500));
    }

    private static readonly LineFit Fit = new(new SizeD(1200, 420), 1, 1);

    private static double[] Offsets(params StackedLine[] items)
    {
        var offsets = new double[items.Length];
        LineStack.Offsets(items, 500, 10, offsets);
        return offsets;
    }

    // Ported from TitleCardClearanceTests.swift: testTheStackLiftsTheLineAndAHeldLineStaysAboveIt
    [Fact]
    public void TheStackLiftsTheLineAndAHeldLineStaysAboveIt()
    {
        var clear = new StackedLine(new SizeD(1000, 400), true, Fit, 1, null, 80);
        var held = new StackedLine(new SizeD(1000, 50), true, Fit, 1, 1);
        var placed = Offsets(held, clear);
        Assert.Equal(-30, placed[1], 1e-9);
        // The held line keeps to the top of the stage, above the lifted line.
        Assert.Equal(-250 + 50 * (1 - LineStack.HeldShrink) / 2, placed[0], 1e-9);
        // Without the clearance, the same line stays centred.
        Assert.Equal([0.0], Offsets(new StackedLine(new SizeD(1000, 400), true, Fit, 1, null)));
    }

    // Ported from TitleCardClearanceTests.swift: testAHeldLineSetsOffFromWhereItWasLifted
    [Fact]
    public void AHeldLineSetsOffFromWhereItWasLifted()
    {
        static StackedLine Lifted(double? held) => new(new SizeD(1000, 400), true, Fit, 1, held, 80);
        var next = new StackedLine(new SizeD(1000, 100), true, Fit, 1, null);
        var current = Offsets(Lifted(null))[0];
        Assert.Equal(-30, current, 1e-9);
        // Held, before it has moved (and its Reduce Motion twin left in place).
        Assert.Equal(current, Offsets(Lifted(0), next)[0], 1e-9);
        // Part-way, between there and where a held line goes.
        var there = Offsets(Lifted(1), next)[0];
        var half = Offsets(Lifted(0.5), next)[0];
        Assert.True(there < current);
        Assert.True(half < current);
        Assert.True(half > -250);
    }

    // ---- The translation slot at the screen's edge ----

    private static EdgeTranslation Item(int row, double opacity, bool top = false) => new(row, top, opacity);

    private static EdgeTranslation[] Slot(params EdgeTranslation[] items)
    {
        var shown = new EdgeTranslation[items.Length];
        return shown[..EdgeTranslations.Slot(items, shown)];
    }

    // Ported from TitleCardClearanceTests.swift: testOneTranslationPerLine
    [Fact]
    public void OneTranslationPerLine()
    {
        // A held line drawn twice under Reduce Motion hands up its translation twice: the slot shows it once.
        var shown = Slot(Item(3, 0.6), Item(3, 0.6), Item(3, 0.2));
        Assert.Equal([3], shown.Select(item => item.Row));
        Assert.Equal(0.6, shown[0].Opacity, 1e-9);
    }

    // Ported from TitleCardClearanceTests.swift: testTheLatestLineTakesTheSlotOver
    [Fact]
    public void TheLatestLineTakesTheSlotOver()
    {
        var arriving = Slot(Item(2, 1), Item(3, 0.3));
        Assert.Equal([2, 3], arriving.Select(item => item.Row));
        Assert.Equal(0.7, arriving[0].Opacity, 1e-9);
        Assert.Equal(0.3, arriving[1].Opacity, 1e-9);
        Assert.Equal([3], Slot(Item(2, 1), Item(3, 1)).Select(item => item.Row));
        // Three lines: the oldest gives way to either later one.
        var three = Slot(Item(1, 1), Item(2, 0.9), Item(3, 0.2));
        Assert.Equal([2, 3], three.Select(item => item.Row));
        Assert.Equal(0.8, three[0].Opacity, 1e-9);
        // A later line's translation still on its way in does not lift an earlier one.
        Assert.Equal(0.4, Slot(Item(2, 0.4), Item(3, 0.1))[0].Opacity, 1e-9);
    }

    // Ported from TitleCardClearanceTests.swift: testEachEdgeIsItsOwnSlot
    [Fact]
    public void EachEdgeIsItsOwnSlot()
    {
        var shown = Slot(Item(2, 1, top: true), Item(3, 1));
        Assert.Equal([2, 3], shown.Select(item => item.Row));
        Assert.Equal([1.0, 1.0], shown.Select(item => item.Opacity));
    }

    // Ported from TitleCardClearanceTests.swift: testATranslationsStrengthFollowsItsLineAndTheHandOver
    [Fact]
    public void ATranslationsStrengthFollowsItsLineAndTheHandOver()
    {
        Assert.Equal(0.8, EdgeTranslations.Presence(0.8, 1, 0), 1e-9);
        Assert.Equal(0.5, EdgeTranslations.Presence(1, 0.5, 0), 1e-9);
        Assert.Equal(0.75, EdgeTranslations.Presence(1, 1, 0.25), 1e-9);
        Assert.Equal(0, EdgeTranslations.Presence(1, 1, 1));
    }

    /// <summary>The Mac's <c>LyricHighlightRenderTests.spaced</c>: a word-timed line, its words a step apart, a held word
    /// lasting as long as given.</summary>
    private static LyricLine Spaced(string text, double start, double step, Dictionary<string, double>? held = null)
    {
        var time = start;
        var words = new List<LyricWord>();
        foreach (var word in text.Split(' '))
        {
            var hold = held is not null && held.TryGetValue(word, out var h) ? h : (double?)null;
            words.Add(new LyricWord(word, time, time + (hold ?? step * 0.85)));
            time += hold is { } length ? Math.Max(step, length + 0.1) : step;
        }
        return new LyricLine { Start = words[0].Start, End = words[^1].End, Text = text, Words = words, WordTimed = true };
    }

    // Ported from TitleCardClearanceTests.swift: testAHeldLineHandsTheSlotOn
    [Fact]
    public void AHeldLineHandsTheSlotOn()
    {
        // A held line's translation gives the slot up as the next line arrives, whether or not that line has a
        // translation of its own.
        List<LyricLine> lines =
        [
            Spaced("Hold me close until the morning light", 30, 0.4, new() { ["light"] = 2.2 }),
            Spaced("Never let me go", 33.8, 0.45),
        ];
        // The fixture's last note rings on into the next line.
        Assert.True(LyricPhraseTiming.IsHeld(0, lines));
        var rules = new StageRules(RollsWordTimed: false);
        double Handover(double time) => LineFlow.EdgeHandover(0, lines, time, row => LineFlow.HandOver(row, lines, rules));
        Assert.Equal(0, Handover(33.7));
        Assert.True(Handover(34.0) > 0);
        Assert.Equal(1, Handover(35.5), 1e-3);
        // Nothing after the last line, and an instrumental break takes nothing over.
        Assert.Equal(0, LineFlow.EdgeHandover(1, lines, 40, _ => 50));
        var withBreak = lines.ToList();
        withBreak[1] = withBreak[1] with { IsInstrumental = true };
        Assert.Equal(0, LineFlow.EdgeHandover(0, withBreak, 35, _ => 50));
    }
}
