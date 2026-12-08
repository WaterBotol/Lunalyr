// The Mac's KaraokeLyricsRound3Tests.swift (Test Build 191's 063c541), ported case for case where they test duet
// colours, the readings choice, translations, the rows' spacing, the sub-lines' arrival, voice-lit's maths and karaoke's
// type. The drawing cases are in Lunalyr.Render.Compositions.Tests' KaraokeLyricsRound3RenderTests; the choices being
// remembered are Lunalyr.Shell.Tests' KaraokeOptionsTests.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using static Lunalyr.Core.Tests.Compositions.KaraokeLooksTests;

namespace Lunalyr.Core.Tests.Compositions;

public sealed class KaraokeLyricsRound3Tests
{
    // ---- Duet colours ----

    private static LyricLine[] DuetSong =>
    [
        Line("one two", 4, 6), Line("three four", 7, 9) with { Part = LyricPart.Duet },
        Line("five six", 10, 12) with { Part = LyricPart.Both }, Line("seven eight", 13, 15) with { Part = LyricPart.Main },
    ];

    [Fact]
    public void DuetAndBothLinesTakeTheDuetColourAndMainLinesKeepTheLooks()
    {
        var lines = DuetSong;
        var schedule = KaraokeSchedule.Build(lines);
        var colours = KaraokeDuet.Colours(lines, schedule, KaraokeDuetParts.FromLyrics, KaraokeRgb.Coral);
        // The owner chose plain coral for lines both sing.
        Assert.Equal([1, 2], colours.Keys.Order());
        Assert.Equal(KaraokeRgb.Coral, colours[1]);
        Assert.Empty(KaraokeDuet.Colours(lines, schedule, KaraokeDuetParts.Off, KaraokeRgb.Coral));
    }

    [Fact]
    public void AlternateLinesGivesTheBottomRowTheDuetColour()
    {
        LyricLine[] lines =
        [
            Line("one", 4, 6), Line("two", 7, 9), Line("three", 10, 12),
            new() { Start = 12.5, End = 20, Text = "", IsInstrumental = true },
            Line("four", 20, 22), Line("five", 23, 25),
        ];
        var schedule = KaraokeSchedule.Build(lines);
        var red = new KaraokeRgb(1, 0, 0);
        // Each verse starts on the main part.
        Assert.Equal([1, 5], KaraokeDuet.Colours(lines, schedule, KaraokeDuetParts.AlternateLines, red).Keys.Order());
        // Lyrics without parts are sung in one colour by default.
        Assert.Empty(KaraokeDuet.Colours(lines, schedule, KaraokeDuetParts.FromLyrics, red));
    }

    [Fact]
    public void APickedDuetColourIsKeptExactly()
    {
        var picked = new KaraokeRgb(0.2, 0.8, 0.4).Clamped();
        Assert.Equal((0.2, 0.8, 0.4), (picked.Red, picked.Green, picked.Blue));
        Assert.Equal(new KaraokeRgb(1.0, 0.43, 0.36), KaraokeRgb.Coral);
    }

    // ---- Readings choice ----

    [Fact]
    public void ReadingsFollowSettingsUntilPickedAndKeepReplacing()
    {
        Assert.Equal(KaraokeReadingsMode.Off, KaraokeChoices.Effective(null, settingsShowReadings: false));
        Assert.Equal(KaraokeReadingsMode.Romanisation, KaraokeChoices.Effective(null, settingsShowReadings: true));
        Assert.Equal(KaraokeReadingsMode.Translation, KaraokeChoices.Effective(KaraokeReadingsMode.Translation, settingsShowReadings: true));
        // Romaji even with Settings' off.
        Assert.Equal(RomanizationDisplay.Below, KaraokeText.DisplayFor(RomanizationDisplay.Off, KaraokeReadingsMode.Both));
        Assert.Equal(RomanizationDisplay.Off, KaraokeText.DisplayFor(RomanizationDisplay.Below, KaraokeReadingsMode.Translation));
        // In place of the line, as today.
        Assert.Equal(RomanizationDisplay.Replace, KaraokeText.DisplayFor(RomanizationDisplay.Replace, KaraokeReadingsMode.Off));
        Assert.Equal([RomanizationDisplay.Below, RomanizationDisplay.Below],
                     KaraokeText.ReadingDisplays([RomanizationDisplay.Off, RomanizationDisplay.Below], karaoke: true, KaraokeReadingsMode.Romanisation));
        Assert.Empty(KaraokeText.ReadingDisplays([RomanizationDisplay.Off], karaoke: false, KaraokeReadingsMode.Both));
        Assert.True(KaraokeReadingsMode.Both.Romanises() && KaraokeReadingsMode.Both.Translates());
        Assert.False(KaraokeReadingsMode.Translation.Romanises());
    }

    [Fact]
    public void TranslationsComeFromTheSourceAndOnlyOnStageAndNeon()
    {
        // The Mac falls back on a translation made on the Mac; Windows has no translator, so a line the source left
        // untranslated has none.
        LyricLine[] lines = [Line("夜空", 1, 2) with { Translation = " Night sky " }, Line("星", 3, 4)];
        Assert.Equal("Night sky", KaraokeText.TranslationFor(lines[0], KaraokeReadingsMode.Both, KaraokeLook.Stage));
        Assert.Null(KaraokeText.TranslationFor(lines[1], KaraokeReadingsMode.Both, KaraokeLook.Stage));
        Assert.Equal("Night sky", KaraokeText.TranslationFor(lines[0], KaraokeReadingsMode.Translation, KaraokeLook.Neon));
        Assert.Null(KaraokeText.TranslationFor(lines[0], KaraokeReadingsMode.Romanisation, KaraokeLook.Stage));
        // Band shows romaji only.
        Assert.Null(KaraokeText.TranslationFor(lines[0], KaraokeReadingsMode.Both, KaraokeLook.Band));
        Assert.Null(KaraokeText.TranslationFor(lines[0], KaraokeReadingsMode.Both, KaraokeLook.Scroll));
    }

    // ---- Stack spacing (the features README §1) ----

    private static (double Pitch, double Top, double Bottom) Rows(bool reading, bool translation, bool backing)
    {
        var plan = new KaraokeStackPlan(new Dictionary<int, KaraokeStack> { [0] = new(reading, translation, backing) }, reading || translation || backing);
        var (top, bottom) = plan.Baselines(1080, 92, 0);
        return (plan.Pitch, top, bottom);
    }

    /// <summary>The features README's table, with its drops (0.62, 0.46).</summary>
    private static double FeaturesPitch(bool reading, bool translation, bool backing) =>
        new KaraokeStackPlan(new Dictionary<int, KaraokeStack> { [0] = new(reading, translation, backing, readingDrop: 0.62, translationGap: 0.46) }, true).Pitch;

    [Fact]
    public void RowsPartByTheSongsDeepestStack()
    {
        Assert.Equal(1.85, FeaturesPitch(true, false, false), 6);
        Assert.Equal(2.24, FeaturesPitch(true, false, true), 6);
        Assert.Equal(2.08, FeaturesPitch(true, true, false), 6);
        Assert.Equal(2.73, FeaturesPitch(true, true, true), 6);
        // With the rounded faces' drops (0.64, 0.48), at 1080p.
        var romaji = Rows(true, false, false);
        Assert.Equal(1.85, romaji.Pitch, 6);
        Assert.Equal(759.1, romaji.Top, 0.5);
        Assert.Equal(929.3, romaji.Bottom, 0.5);
        var backed = Rows(true, false, true);
        Assert.Equal(2.26, backed.Pitch, 6);
        Assert.Equal(670.8, backed.Top, 0.5);
        Assert.Equal(878.7, backed.Bottom, 0.5);
        Assert.Equal(2.12, Rows(true, true, false).Pitch, 6);
        var deepest = Rows(true, true, true);
        Assert.Equal(2.77, deepest.Pitch, 6);
        Assert.Equal(577.0, deepest.Top, 0.5);
        Assert.Equal(831.8, deepest.Bottom, 0.5);
        // A song with nothing under its lines sits as before: 1.42 apart, 8.5 % up from the foot.
        var plain = Rows(false, false, false);
        Assert.Equal((1080 - 1080 * 0.085 - 92 * 1.42, 1080 - 1080 * 0.085), (plain.Top, plain.Bottom));
    }

    [Fact]
    public void TheBackingLineClearsTheNextRowsCapitals()
    {
        foreach (var (reading, translation) in new[] { (true, false), (false, true), (true, true), (false, false) })
        {
            var stack = new KaraokeStack(reading, translation, backing: true);
            var plan = new KaraokeStackPlan(new Dictionary<int, KaraokeStack> { [0] = stack }, true);
            // The next row's capitals and edge reach 0.84 type above its baseline.
            Assert.True(plan.Pitch - stack.Depth >= 0.84, $"{reading} {translation}");
        }
    }

    [Fact]
    public void TheSpacingIsTheSongsNotTheLinesOnScreen()
    {
        LyricLine[] lines = [Line("夜空", 1, 2, ["夜空"]), Line("星", 3, 4, ["星"]), Line("月 (月)", 30, 32, ["月", "(月)"])];
        var schedule = KaraokeSchedule.Build(lines);
        var plan = KaraokeStackPlan.For(schedule, row => row == 0, _ => false);
        // The backing line later in the song is counted from the start (where backing hangs under its line: Scroll).
        Assert.Equal(new KaraokeStack(false, false, true).Depth, plan.Depth, 6);
        // Stage sets backing words on their own lane (KaraokeBackingLane), so the deepest stack is the first line's reading,
        // counted at the song's end too (the Mac's db72d4b change to this test).
        var laned = KaraokeStackPlan.For(schedule, row => row == 0, _ => false, lane: true);
        Assert.Equal(new KaraokeStack(true, false, false).Depth, laned.Depth, 6);
    }

    [Fact]
    public void TheReadingRowLeavesOutTheBackingWords()
    {
        var lead = Line("遠い (揺れて)", 1, 3, ["遠い", "(揺れて)"]);
        IReadOnlyList<LyricWord> readings =
            [new("tōi", lead.Words[0].Start, lead.Words[0].End), new("(yurete)", lead.Words[1].Start, lead.Words[1].End)];
        var backing = KaraokeSchedule.Build([lead]).Backing[0];
        Assert.Equal("tōi", KaraokeSubLines.Reading(readings, backing, backing.Lead.Text)?.Text);
        // A reading written whole over the line is kept.
        Assert.Single(KaraokeSubLines.LeadReadings([new LyricWord("tōi yurete", 1, 3)], backing));
    }

    // ---- Readings motion (round2e e) ----

    [Fact]
    public void TheReadingsComeInAfterTheirLineAndRiseUnlessReduced()
    {
        var schedule = KaraokeSchedule.Build([Line("one two", 4, 6)]);
        var entry = schedule.Lines[0];
        var mid = entry.Appear + 0.09;
        Assert.True(KaraokeSubLines.Presence(entry, 0, mid, false) > KaraokeSubLines.Presence(entry, 1, mid, false));
        Assert.True(KaraokeSubLines.Presence(entry, 1, mid, false) > KaraokeSubLines.Presence(entry, 2, mid, false));
        Assert.True(KaraokeSubLines.Drop(entry, 1, mid, false) > 0);
        Assert.Equal(1, KaraokeSubLines.Presence(entry, 2, entry.Appear + 0.31, false), 9);
        Assert.Equal(0, KaraokeSubLines.Drop(entry, 2, entry.Appear + 0.31, false), 9);
        Assert.Equal(entry.Presence(mid), KaraokeSubLines.Presence(entry, 2, mid, true));
        Assert.Equal(0, KaraokeSubLines.Drop(entry, 2, mid, true));
        Assert.True(KaraokeSubLines.Drop(entry, 1, entry.Appear - 0.01, false) <= KaraokeSubLines.Rise + 1e-9);
        // The stagger's tail still counts as movement.
        Assert.True(schedule.Moves(entry.Appear + KaraokeSchedule.ArriveSpan + 0.1, KaraokeLook.Stage));
    }

    // ---- Voice-lit maths (the features README §3, round2e g) ----

    [Fact]
    public void TheLevelMapsFromMinusFortyToMinusTenDecibels()
    {
        Assert.Equal(0, KaraokeVoiceLight.LevelOf(Math.Pow(10, -40.0 / 20)), 9);
        Assert.Equal(1, KaraokeVoiceLight.LevelOf(Math.Pow(10, -10.0 / 20)), 9);
        Assert.Equal(0.5, KaraokeVoiceLight.LevelOf(Math.Pow(10, -25.0 / 20)), 9);
        Assert.Equal(0, KaraokeVoiceLight.LevelOf(0));
        Assert.Equal(1, KaraokeVoiceLight.LevelOf(1));
    }

    [Fact]
    public void TheGlowFollowsTheTable()
    {
        // Quiet, medium, loud: opacity 34 %, 54 %, 77 %; blur 8, 11, 14 px on 92 px type.
        foreach (var (level, opacity, blur) in new[] { (0.2, 0.336, 8.1), (0.55, 0.539, 11.0), (0.95, 0.771, 14.3) })
        {
            Assert.Equal(opacity, KaraokeVoiceLight.GlowOpacity(level), 3);
            Assert.True(Math.Abs(KaraokeVoiceLight.GlowRadius(level) * 92 - blur) <= 0.1);
        }
    }

    [Fact]
    public void TheLevelRisesOnTheAttackAndFallsOnTheRelease()
    {
        var follower = new KaraokeLevelFollower();
        follower.Step(0.12, 0);
        Assert.Equal(0.12, follower.LevelAt(2), 6);
        follower.Step(0.95, 2);
        // The storyboard's 0.32 / 0.78 / 0.94 at +20 / +100 / +250 ms.
        Assert.True(Math.Abs(follower.LevelAt(2.02) - 0.32) <= 0.05);
        Assert.True(Math.Abs(follower.LevelAt(2.10) - 0.78) <= 0.05);
        Assert.True(Math.Abs(follower.LevelAt(2.25) - 0.94) <= 0.02);
        var peak = follower.LevelAt(2.45);
        follower.Step(0.20, 2.45);
        // A new sample never jumps.
        Assert.Equal(peak, follower.LevelAt(2.45), 9);
        // τ = 250 ms.
        Assert.Equal(0.20 + (peak - 0.20) * Math.Exp(-1), follower.LevelAt(2.70), 9);
        // The same samples always give the same frame.
        var twin = new KaraokeLevelFollower();
        twin.Step(0.12, 0);
        twin.Step(0.95, 2);
        twin.Step(0.2, 2.45);
        Assert.Equal(follower.LevelAt(2.6), twin.LevelAt(2.6));
    }

    private static (double Start, double End)[] Words(LyricLine line) => [.. line.Words.Select(w => (w.Start, w.End))];

    // Ported from KaraokeLyricsRound3Tests.swift: testTheWordBeingSungLightsAndItsGlowFades
    [Fact]
    public void TheWordBeingSungLightsAndItsGlowFades()
    {
        var words = Words(Line("one two three", 4, 7));
        var voice = new KaraokeVoiceLight(0.8);
        // Nothing before the first word.
        Assert.Empty(voice.LitWords(words, 3.9));
        var lit = voice.LitWords(words, 5.5);
        Assert.Equal(1, lit[^1].Index);
        Assert.Equal(0.8, lit[^1].Strength, 9);
        // The glow fades on the release.
        Assert.Equal(0.8 * Math.Exp(-1), voice.LitWords(words, words[2].End + 0.25)[^1].Strength, 6);
        // Gaps light nothing.
        Assert.Empty(voice.LitWords(words, words[2].End + 2));
        Assert.Empty(new KaraokeVoiceLight(0).LitWords(words, 5.5));
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testGlowsComeInAndGoWithoutAStep
    [Fact]
    public void GlowsComeInAndGoWithoutAStep()
    {
        // No word's glow snaps on or off as the next begins.
        var words = Words(Line("one two three", 4, 7));
        var voice = new KaraokeVoiceLight(1);
        var last = new Dictionary<int, double>();
        var largest = 0.0;
        for (var frame = 0; frame < 300; frame++)
        {
            var now = voice.LitWords(words, 3.9 + frame / 60.0).ToDictionary(l => l.Index, l => l.Strength);
            for (var word = 0; word < 3; word++)
                largest = Math.Max(largest, Math.Abs(now.GetValueOrDefault(word) - last.GetValueOrDefault(word)));
            last = now;
        }
        // Over at least a few frames, each way.
        Assert.True(largest < 0.25, $"{largest}");
        // And its opacity comes from nothing (Windows' own: the Mac multiplies it in as it draws).
        Assert.Equal(0, KaraokeVoiceLight.SoftGlowOpacity(0));
        Assert.Equal(KaraokeVoiceLight.GlowOpacity(0.5), KaraokeVoiceLight.SoftGlowOpacity(0.5), 9);
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testTheWipeRunsSmoothlyThroughOverlappingWords
    [Fact]
    public void TheWipeRunsSmoothlyThroughOverlappingWords()
    {
        // Words timed over each other: the wipe never leaps or goes back. The Mac sets "alpha bravo" in its font; here
        // the two words' spans stand in for it: five letters 0.6 of the size wide each, a space of 0.25 between.
        var line = Line("alpha bravo", 1, 3);
        line = line with { Words = [line.Words[0] with { End = 2.6 }, line.Words[1] with { Start = 2.0, End = 3 }] };
        const double size = 92, word = 5 * 0.6 * size, space = 0.25 * size;
        KaraokeWordSpan[] spans =
        [
            new(line.Words[0].Start, line.Words[0].End, 0, word),
            new(line.Words[1].Start, line.Words[1].End, word + space, 2 * word + space),
        ];
        var width = spans[1].Right;
        double last = KaraokeWipe.X(spans, 1.001, size), largest = 0;
        for (var frame = 1; frame < 119; frame++)
        {
            var now = KaraokeWipe.X(spans, 1.001 + frame / 60.0, size);
            Assert.True(now >= last, $"{frame}: {now} < {last}");
            largest = Math.Max(largest, now - last);
            last = now;
        }
        Assert.True(largest < width * 0.1, $"{largest}");
    }

    [Fact]
    public void VibratoIsReadFromTheNoteBeingHeld()
    {
        var (depth, rate) = KaraokeVoiceLight.HeldVibrato(voiced: true, eventTime: 10, extent: 30, rate: 6, time: 10.4);
        Assert.Equal(0.5, depth, 9);
        Assert.Equal(6, rate);
        // Long gone; not voiced.
        Assert.Equal(0, KaraokeVoiceLight.HeldVibrato(true, 10, 30, 6, 13).Depth);
        Assert.Equal(0, KaraokeVoiceLight.HeldVibrato(false, 10, 30, 6, 10.4).Depth);
        // The meter reads scoring's sample through the follower.
        var meter = new KaraokeVoiceMeter();
        var sample = new KaraokeVoiceSample(10, Math.Pow(10, -10.0 / 20), 0.5, 6);
        var light = meter.Light(new Voice(sample), 11, motion: true)!;
        Assert.Equal(1, light.Level, 6);
        Assert.Equal((0.5, 6.0), (light.Vibrato, light.VibratoRate));
        Assert.Null(meter.Light(new Voice(null), 11, motion: true));
    }

    private sealed class Voice(KaraokeVoiceSample? latest) : IKaraokeLiveVoice
    {
        public KaraokeVoiceSample? Latest => latest;
    }

    // ---- Type tokens ----

    [Fact]
    public void KaraokeTypeIsTheOwnersOptionA()
    {
        // No outline.
        Assert.Equal(0, KaraokeType.Edge);
        Assert.Equal(0.65, KaraokeType.ShadowOpacity);
        Assert.Equal(0.07, KaraokeType.ShadowRadius);
        Assert.Equal(0.04, KaraokeType.ShadowDrop);
        Assert.Equal(0.085, KaraokeType.Size.Stage);
        Assert.Equal(0.5, KaraokeType.Share.Reading);
        Assert.Equal(0.4, KaraokeType.Share.Translation);
        // Heavy and Bold (the Mac's translation is Semibold; the bundled family has none, so it is Bold too).
        Assert.Equal(800, KaraokeType.FaceFor(KaraokeType.Role.Lyric, KaraokeType.Script.Latin).Weight);
        Assert.Equal(700, KaraokeType.FaceFor(KaraokeType.Role.Reading, KaraokeType.Script.Latin).Weight);
        Assert.Equal(700, KaraokeType.FaceFor(KaraokeType.Role.Translation, KaraokeType.Script.Latin).Weight);
        Assert.Equal(KaraokeType.RoundedFamily, KaraokeType.FaceFor(KaraokeType.Role.Lyric, KaraokeType.Script.Japanese).Family);
    }

    [Fact]
    public void TheSongsLanguageComesFirstInTheCascade()
    {
        Assert.Equal(KaraokeType.Script.Japanese, KaraokeType.ScriptOf(["君の名前を", "呼んでいる"]));
        Assert.Equal(KaraokeType.Script.Korean, KaraokeType.ScriptOf(["노래방에서", "같이 불러"]));
        Assert.Equal(KaraokeType.Script.SimplifiedChinese, KaraokeType.ScriptOf(["我们一起唱这首歌", "这是我们的时间"]));
        Assert.Equal(KaraokeType.Script.TraditionalChinese, KaraokeType.ScriptOf(["我們一起唱這首歌", "這是我們的時間"]));
        Assert.Equal(KaraokeType.Script.Latin, KaraokeType.ScriptOf(["Sing it loud"]));
        // Windows' faces for the Mac's Apple SD Gothic Neo, PingFang SC and TC, and Hiragino Maru Gothic.
        Assert.Equal(KaraokeType.Korean, KaraokeType.FaceFor(KaraokeType.Role.Lyric, KaraokeType.Script.Korean).Cascade[0]);
        Assert.Equal(KaraokeType.SimplifiedChinese, KaraokeType.FaceFor(KaraokeType.Role.Lyric, KaraokeType.Script.SimplifiedChinese).Cascade[0]);
        Assert.Equal(KaraokeType.TraditionalChinese, KaraokeType.FaceFor(KaraokeType.Role.Lyric, KaraokeType.Script.TraditionalChinese).Cascade[0]);
        Assert.Equal(KaraokeType.RoundedFamily, KaraokeType.FaceFor(KaraokeType.Role.Reading, KaraokeType.Script.Japanese).Cascade[0]);
    }
}
