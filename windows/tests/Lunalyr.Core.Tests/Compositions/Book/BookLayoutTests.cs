// The Book layout (the Mac's BookLayoutTests.swift, Test Build 203): lyrics set inside prose on a book page, a
// highlighter timed to the words, and a camera that jumps across an endless wall of text from line to line. Same inputs
// and expected outputs as the Mac's, measured with the test face (BookTestFaces) in place of Iowan Old Style.

using Lunalyr.Core.Colour;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Compositions.Book;
using Lunalyr.Core.Lyrics;

namespace Lunalyr.Core.Tests.Compositions.Book;

public sealed class BookLayoutTests
{
    /// <summary>Pinned to the book's own metrics, whatever the host's stored font.</summary>
    private static readonly BookMetrics Metrics = BookMetrics.Book;
    private static readonly BookTestFaces Faces = BookTestFaces.Shared;

    /// <summary>An invented line, each word <paramref name="step"/> seconds.</summary>
    private static LyricLine Line(string text, double start, double step = 0.3, Dictionary<int, double>? gaps = null)
    {
        var at = start;
        var words = new List<LyricWord>();
        var parts = text.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        for (var index = 0; index < parts.Length; index++)
        {
            at += gaps?.GetValueOrDefault(index) ?? 0;
            words.Add(new LyricWord(parts[index], at, at + step - 0.02));
            at += step;
        }
        return new LyricLine { Start = start, End = words.Count > 0 ? words[^1].End : start, Text = text, Words = words, WordTimed = true };
    }

    private static LyricLine Shifted(LyricLine line, double by) => line with
    {
        Start = line.Start + by, End = line.End + by,
        Words = line.Words.Select(word => new LyricWord(word.Text, word.Start + by, word.End + by)).ToList(),
    };

    private static readonly List<LyricLine> Song =
    [
        Line("the kettle hums at half past nine", 1),
        Line("I kept your jacket by the door", 4),
        Line("all the streetlights know my name", 7),
        new LyricLine { Start = 9.5, End = 15, Text = "", IsInstrumental = true },
        Line("paper boats along the kerb", 15),
        Line("every one a thing you said", 18),
    ];

    private static BookPage Page(IReadOnlyList<LyricLine>? song = null, long seed = 7, bool prose = true,
                                 Dictionary<int, IReadOnlyList<bool>>? glue = null) =>
        BookPage.Compose(song ?? Song, Faces, seed, glue, "Half Past Nine", prose, Metrics);

    /// <summary>The page's parts in reading order.</summary>
    private static List<BookPage.Part> Reading(BookPage page) => page.Lines.SelectMany(line => line.Parts).ToList();

    private static double Hypot(double x, double y) => Math.Sqrt(x * x + y * y);

    // MARK: Placing the lyric in the prose

    [Fact]
    public void EachLyricIsSetWholeAndInOrderInsideTheProse()
    {
        // Ported from BookLayoutTests.swift: testEachLyricIsSetWholeAndInOrderInsideTheProse
        var page = Page();
        var parts = Reading(page);
        Assert.True(parts.Count(part => part.Lyric is null) > 20, "prose around the lyrics");
        foreach (var row in new[] { 0, 1, 2, 4, 5 })
        {
            var indices = Enumerable.Range(0, parts.Count).Where(i => parts[i].Lyric?.Row == row).ToList();
            Assert.NotEmpty(indices);
            // Contiguous: no prose inside a lyric.
            Assert.Equal(indices.Count, indices[^1] - indices[0] + 1);
            Assert.Equal(Song[row].Text, string.Join(" ", indices.Select(i => parts[i].Text)));
            Assert.Equal(Enumerable.Range(0, indices.Count), indices.Select(i => parts[i].Lyric!.Value.Index));
        }
        // The instrumental is not set, and the lines come in the order sung.
        Assert.Null(page.PlaceOf(3));
        Assert.Equal([0, 1, 2, 4, 5], page.Places.Select(place => place.Row));
        var firsts = page.Places.Select(place => parts.FindIndex(part => part.Lyric?.Row == place.Row)).ToList();
        Assert.Equal(firsts.Order(), firsts);
    }

    [Fact]
    public void TheSamePageForTheSameSongEveryTime()
    {
        // Ported from BookLayoutTests.swift: testTheSamePageForTheSameSongEveryTime
        Assert.Equal(Page(seed: 7), Page(seed: 7));
        Assert.NotEqual(Reading(Page(seed: 7)).Select(part => part.Text), Reading(Page(seed: 8)).Select(part => part.Text));
    }

    [Fact]
    public void ShortLyricsSitOnOneLineOfType()
    {
        // Ported from BookLayoutTests.swift: testShortLyricsSitOnOneLineOfType
        for (var seed = 0; seed < 12; seed++)
            foreach (var place in Page(seed: seed).Places)
                Assert.True(place.Lines.Count == 1, $"seed {seed}, line {place.Row}");
    }

    [Fact]
    public void ALyricLongerThanTheMeasureWrapsAndItsFrameCoversEveryLine()
    {
        // Ported from BookLayoutTests.swift: testALyricLongerThanTheMeasureWrapsAndItsFrameCoversEveryLine
        var longText = string.Join(" ", Enumerable.Repeat("and the long road ran down to the sea", 6));
        var page = Page([Line(longText, 1, step: 0.1)]);
        var place = page.PlaceOf(0)!;
        Assert.True(place.Lines.Count >= 2);
        foreach (var number in place.Lines)
        {
            var line = page.Lines[number];
            foreach (var part in line.Parts.Where(part => part.Lyric is not null))
            {
                var (x, y) = (line.X + part.X, line.Baseline);
                var f = place.Frame;
                Assert.True(x >= f.X - 0.001 && x < f.X + f.Width + 0.001 && y >= f.Y - 0.001 && y < f.Y + f.Height + 0.001);
            }
        }
    }

    [Fact]
    public void LinesAreJustifiedToTheMeasureExceptAParagraphsLast()
    {
        // Ported from BookLayoutTests.swift: testLinesAreJustifiedToTheMeasureExceptAParagraphsLast
        var page = Page();
        var justified = 0;
        for (var number = 0; number < page.Lines.Count; number++)
        {
            var line = page.Lines[number];
            var end = line.Parts[^1].MaxX;
            Assert.True(end <= Metrics.Column + 0.01, $"line {number} stays in the column");
            var next = number + 1 < page.Lines.Count ? page.Lines[number + 1] : null;
            var paragraphEnds = next is null || next.Parts[0].X > 0.5;
            if (!paragraphEnds)
            {
                Assert.Equal(Metrics.Column, end, 0.01);
                justified++;
            }
        }
        Assert.True(justified >= page.Lines.Count - 1);
    }

    [Fact]
    public void GluedSyllablesStayTogetherWithNoSpace()
    {
        // Ported from BookLayoutTests.swift: testGluedSyllablesStayTogetherWithNoSpace
        var page = Page([Line("beau ti ful morning", 1)], glue: new() { [0] = [false, true, true, false] });
        var parts = Reading(page).Where(part => part.Lyric?.Row == 0).ToList();
        Assert.Equal([false, false, true], parts.Skip(1).Select(part => part.Spaced));
        Assert.Equal(parts[0].MaxX, parts[1].X, 0.001);
        Assert.Equal(parts[1].MaxX, parts[2].X, 0.001);
    }

    [Fact]
    public void ALineTimedLineSharesItsTimeAcrossItsWords()
    {
        // Ported from BookLayoutTests.swift: testALineTimedLineSharesItsTimeAcrossItsWords
        var line = new LyricLine { Start = 10, End = 13, Text = "carry me out to the sea" };
        var words = BookPage.TimedWords(line);
        Assert.Equal(["carry", "me", "out", "to", "the", "sea"], words.Select(word => word.Text));
        Assert.Equal(10, words[0].Start, 0.0001);
        Assert.Equal(13, words[^1].End, 0.0001);
        Assert.Equal(0, words.Zip(words.Skip(1)).Count(pair => pair.First.End > pair.Second.Start + 0.0001));
        // Timed only at its start: swept at a speaking pace, not across the whole gap.
        var open = line with { End = 40, EndFromNextLine = true };
        Assert.True(BookPage.TimedWords(open)[^1].End < 13);
    }

    [Fact]
    public void EachLineHasARowOfTheWallAndTheNextIsInAnotherArea()
    {
        // Ported from BookLayoutTests.swift: testEachLineHasARowOfTheWallAndTheNextIsInAnotherArea
        var page = Page();
        var wall = page.Wall!;
        Assert.Equal(page.Places.Count, wall.Rows.Count);
        foreach (var place in page.Places)
        {
            var line = page.Lines[place.Lines[0]];
            var cell = new BookWall.Cell((int)Math.Round(line.X / wall.Pitch, MidpointRounding.AwayFromZero),
                                         (int)Math.Round(line.Baseline / Metrics.Leading, MidpointRounding.AwayFromZero));
            Assert.Contains(cell, wall.Kept);
            // The page's line is the wall's line there.
            Assert.Equal(line, wall.Line(cell));
        }
        foreach (var (a, b) in page.Places.Zip(page.Places.Skip(1)))
        {
            var far = Hypot(b.Frame.X - a.Frame.X, b.Frame.MidY - a.Frame.MidY);
            Assert.True(far > 50, $"line {b.Row} is several screens away ({far})");
            Assert.True(far < 150, $"but not lost across the wall ({far})");
        }
    }

    /// <summary>A row's text across the chunks, as one run.</summary>
    private static string Run(BookWall wall, int row, int from, int to) =>
        string.Join(" ", Enumerable.Range(from, to - from + 1).Select(chunk =>
            string.Concat(wall.Line(new BookWall.Cell(chunk, row)).Parts.Select(part => (part.Spaced ? " " : "") + part.Text))));

    [Fact]
    public void TheWallRunsOnInEveryDirectionAndReadsOnAcrossTheLines()
    {
        // Ported from BookLayoutTests.swift: testTheWallRunsOnInEveryDirectionAndReadsOnAcrossTheLines
        var page = Page();
        var wall = page.Wall!;
        foreach (var cell in wall.Cells(new RectD(-80, -20, 160, 40)))
        {
            var line = wall.Line(cell);
            Assert.Equal(line, wall.Line(cell));
            Assert.Equal(wall.Left(cell.X), line.X, 0.001);
            Assert.Equal(wall.Baseline(cell.Y), line.Baseline, 0.001);
            // Full to the measure, so the lines run on edge to edge.
            Assert.Equal(Metrics.Column, line.Parts[^1].MaxX, 0.01);
        }
        // Each row is one run of whole sentences, either side of its anchor.
        foreach (var row in new[] { -7, 0, 3, 11 })
        {
            var text = Run(wall, row, -4, 4);
            Assert.True(BookProse.Bridges.Count(text.Contains) >= 6, $"row {row}: {text}");
        }
        // And a lyric's row: its lead, lyric and closing read on whole too.
        var first = page.Places[0];
        var kept = page.Lines[first.Lines[0]];
        var lyricRow = (int)Math.Round(kept.Baseline / Metrics.Leading, MidpointRounding.AwayFromZero);
        var chunk = (int)Math.Round(kept.X / wall.Pitch, MidpointRounding.AwayFromZero);
        var run = Run(wall, lyricRow, chunk - 2, chunk + 2);
        Assert.Contains("the kettle hums at half past nine.", run);
        Assert.True(BookProse.Bridges.Count(run.Contains) >= 2, run);
    }

    [Fact]
    public void ReadingsSitUnderTheirWordsWithoutRunningIntoEachOther()
    {
        // Ported from BookLayoutTests.swift: testReadingsSitUnderTheirWordsWithoutRunningIntoEachOther
        var song = Song.ToList();
        song[1] = Line("海の 見える 町", song[1].Start, step: 0.45);
        var romanized = new Dictionary<int, IReadOnlyList<LyricWord>>
        {
            [1] = [new LyricWord("umi no", 0, 0), new LyricWord("mieru", 0, 0), new LyricWord("machi", 0, 0)],
        };
        var readings = BookReading.Lines(song, romanized);
        Assert.Equal(new BookReading.Line.Words(["umi no", "mieru", "machi"]), readings[1]);
        var page = Page(song);
        var notes = BookReading.Notes(readings[1], 1, page, BookTestFaces.PencilWidth);
        Assert.Equal(["umi no", "mieru", "machi"], notes.Select(note => note.Text));
        var place = page.PlaceOf(1)!;
        var line = page.Lines[place.Lines[0]];
        var parts = line.Parts.Where(part => part.Lyric?.Row == 1).ToList();
        foreach (var (note, part) in notes.Zip(parts))
        {
            Assert.Equal(line.Baseline + BookReading.Drop, note.Baseline, 1e-9);
            // Under its word: overlapping it, starting no further left than centred.
            var wide = BookTestFaces.PencilWidth(note.Text);
            Assert.True(note.X < line.X + part.MaxX);
            Assert.True(note.X + 1e-9 >= line.X + part.X + part.Width / 2 - wide / 2);
        }
        foreach (var (a, b) in notes.Zip(notes.Skip(1)))
            Assert.True(b.X > a.X + BookTestFaces.PencilWidth(a.Text), $"{a.Text} and {b.Text} don't touch");
    }

    [Fact]
    public void AReadingThatCannotBeSplitByWordGoesUnderTheWholeLine()
    {
        // Ported from BookLayoutTests.swift: testAReadingThatCannotBeSplitByWordGoesUnderTheWholeLine
        var romanized = new Dictionary<int, IReadOnlyList<LyricWord>> { [0] = [new LyricWord("a reading of the line", 0, 0)] };
        Assert.Equal(new BookReading.Line.Whole("a reading of the line"), BookReading.Lines(Song, romanized)[0]);
        // A word that reads as itself gets none.
        var same = Song[0].Words.Select(word => new LyricWord(word.Text, 0, 0)).ToList();
        Assert.False(BookReading.Lines(Song, new Dictionary<int, IReadOnlyList<LyricWord>> { [0] = same }).ContainsKey(0));
    }

    [Fact]
    public void EachWordInksInJustAheadOfBeingSungInAWaveAlongTheLine()
    {
        // Ported from BookLayoutTests.swift: testEachWordInksInJustAheadOfBeingSungInAWaveAlongTheLine
        var page = Page();
        foreach (var place in page.Places)
        {
            var lyrics = place.Lines.SelectMany(n => page.Lines[n].Parts).Where(part => part.Lyric?.Row == place.Row)
                              .Select(part => part.Lyric!.Value).ToList();
            var last = double.NegativeInfinity;
            foreach (var lyric in lyrics)
            {
                Assert.Equal(0, BookInk.Progress(lyric, place, place.Start - 2));
                Assert.Equal(1, BookInk.Progress(lyric, place, lyric.Start));
                // Each word starts after the one before.
                var from = lyric.Start;
                for (var t = place.Start - 2; t < lyric.Start; t += 0.01)
                    if (BookInk.Progress(lyric, place, t) > 0) { from = t; break; }
                Assert.True(from >= last);
                last = from;
                var before = 0.0;
                for (var t = place.Start - 2; t <= lyric.Start + 1e-9; t += 0.02)
                {
                    var p = BookInk.Progress(lyric, place, t);
                    Assert.True(p >= before, "it only darkens");
                    before = p;
                }
            }
            Assert.True(last - (place.Start - 1) < 1.6, "the whole line comes in quickly");
        }
    }

    [Fact]
    public void TheVerseAsAParagraphHasNoProse()
    {
        // Ported from BookLayoutTests.swift: testTheVerseAsAParagraphHasNoProse
        var page = Page(prose: false);
        Assert.All(Reading(page), part => Assert.NotNull(part.Lyric));
        Assert.Equal(5, page.Places.Count);
    }

    // MARK: Timing the highlight

    [Fact]
    public void TheStrokeFollowsTheWordsAsTheyAreSung()
    {
        // Ported from BookLayoutTests.swift: testTheStrokeFollowsTheWordsAsTheyAreSung
        var page = Page();
        var parts = Reading(page).Where(part => part.Lyric?.Row == 1).ToList();
        var first = parts[0].Lyric!.Value;
        var last = parts[^1].Lyric!.Value;
        Assert.Empty(BookHighlight.Strokes(page, 1, first.Start - 0.01));

        var midFirst = BookHighlight.Strokes(page, 1, (first.Start + first.End) / 2);
        Assert.Single(midFirst);
        Assert.True(midFirst[0].To > parts[0].X);
        Assert.True(midFirst[0].To < parts[0].MaxX);
        Assert.False(midFirst[0].Finished);

        // Each word is covered once it has been sung, and not before.
        for (var k = 0; k < parts.Count; k++)
        {
            var lyric = parts[k].Lyric!.Value;
            var after = BookHighlight.Strokes(page, 1, lyric.End + 0.001);
            Assert.True(after.Max(stroke => stroke.To) >= parts[k].MaxX, $"word {k} covered");
            if (k + 1 < parts.Count) Assert.True(after.Max(stroke => stroke.To) < parts[k + 1].MaxX, $"word {k + 1} not yet");
        }
        var done = BookHighlight.Strokes(page, 1, last.End + 5);
        Assert.All(done, stroke => Assert.True(stroke.Finished));
        Assert.True(done.Max(stroke => stroke.To) > parts[^1].MaxX);
    }

    [Fact]
    public void TheStrokeOnlyGrowsAndIsAPureFunctionOfTime()
    {
        // Ported from BookLayoutTests.swift: testTheStrokeOnlyGrowsAndIsAPureFunctionOfTime
        var page = Page();
        var reach = double.NegativeInfinity;
        for (var step = 0; step <= 400; step++)
        {
            var time = 3.9 + step * 0.01;
            var strokes = BookHighlight.Strokes(page, 1, time);
            var to = strokes.Count > 0 ? strokes.Max(stroke => stroke.To) : double.NegativeInfinity;
            Assert.True(to >= reach - 1e-9, $"at {time}");
            reach = to;
            Assert.Equal(strokes, BookHighlight.Strokes(page, 1, time));
        }
    }

    [Fact]
    public void ThePenLiftsAtALongPauseAndTheStrokesOverlap()
    {
        // Ported from BookLayoutTests.swift: testThePenLiftsAtALongPauseAndTheStrokesOverlap
        var page = Page([Line("hold the line and hold your breath", 1, gaps: new() { [4] = 0.8 })]);
        var strokes = BookHighlight.Strokes(page, 0, 10);
        Assert.Equal(2, strokes.Count);
        Assert.True(strokes[1].From < strokes[0].To, "the second starts back over the first");
        Assert.NotEqual(strokes[0].Seed, strokes[1].Seed);
    }

    [Fact]
    public void InTheParagraphOnlyTheWordBeingSungIsHighlighted()
    {
        // Ported from BookLayoutTests.swift: testInTheParagraphOnlyTheWordBeingSungIsHighlighted
        var page = Page(prose: false);
        var parts = Reading(page).Where(part => part.Lyric?.Row == 0).ToList();
        var third = parts[2].Lyric!.Value;
        var strokes = BookHighlight.Strokes(page, 0, (third.Start + third.End) / 2, BookHighlight.Mode.Word);
        var shown = strokes.Where(stroke => stroke.Opacity > 0.5).ToList();
        Assert.Single(shown);
        Assert.True(shown[0].To > parts[2].X);
        Assert.True(shown[0].From < parts[2].X);
        // Long after, nothing stays.
        Assert.Empty(BookHighlight.Strokes(page, 0, 30, BookHighlight.Mode.Word));
    }

    [Fact]
    public void TheHighlighterIsAPastelOfTheCoverOrYellow()
    {
        // Ported from BookLayoutTests.swift: testTheHighlighterIsAPastelOfTheCoverOrYellow
        Assert.Equal(BookHighlight.Yellow, BookHighlight.Colour(null));
        Assert.Equal(BookHighlight.Yellow, BookHighlight.Colour(OkLab.FromLch(0.5, 0.01, 1)));
        var pastel = BookHighlight.Colour(OkLab.FromLch(0.45, 0.2, 4.2));
        Assert.True(pastel.L > 0.85);
        Assert.True(pastel.Chroma <= 0.111);
        // The same hue, however the angle is written.
        Assert.Equal(Math.Cos(4.2), Math.Cos(pastel.Hue), 0.05);
        Assert.Equal(Math.Sin(4.2), Math.Sin(pastel.Hue), 0.05);
    }

    // MARK: The camera

    /// <summary>Where a point of the page lands on the stage (no tilt or roll).</summary>
    private static PointD OnStage(PointD point, BookCamera camera, double em, SizeD stage)
    {
        var scale = em * camera.Zoom;
        return new PointD(stage.Width / 2 + (point.X - camera.Centre.X) * scale,
                          stage.Height * BookCamera.FocusHeight + (point.Y - camera.Centre.Y) * scale);
    }

    private static (double Em, SizeD View) Frame(SizeD stage)
    {
        var em = BookCamera.TypeSize(stage, BookCamera.Framing.CloseUp);
        return (em, new SizeD(stage.Width / em, stage.Height / em));
    }

    private static readonly SizeD Laptop = new(1728, 1117);
    private static readonly SizeD Monitor = new(2560, 1440);

    private static PointD TopLeft(BookPage.Place place) => new(place.Frame.X, place.Frame.Y);
    private static PointD BottomRight(BookPage.Place place) => new(place.Frame.X + place.Frame.Width, place.Frame.Y + place.Frame.Height);

    [Fact]
    public void TheSungLineIsInViewOnTheLaptopAndTheMonitor()
    {
        // Ported from BookLayoutTests.swift: testTheSungLineIsInViewOnTheLaptopAndTheMonitor
        var longer = Song.Concat([
            Line("if the morning asks for us and the evening never answers back", 21),
            Line("and if the morning asks for us again and the evening never answers back I will keep on walking past the harbour lights until the tide comes in", 26, step: 0.2),
        ]).ToList();
        var page = Page(longer);
        foreach (var stage in new[] { Laptop, Monitor })
        {
            var (em, view) = Frame(stage);
            foreach (var place in page.Places)
            {
                // From the line's start (the camera has all but arrived) to its end.
                foreach (var time in new[] { place.Start, place.Start + 0.5, place.End })
                {
                    var camera = BookCamera.At(time, page, view, drift: true);
                    var topLeft = OnStage(TopLeft(place), camera, em, stage);
                    var bottomRight = OnStage(BottomRight(place), camera, em, stage);
                    Assert.True(topLeft.X > stage.Width * 0.04, $"{stage} line {place.Row} at {time}");
                    Assert.True(bottomRight.X < stage.Width * 0.96, $"{stage} line {place.Row} at {time}");
                    Assert.True(topLeft.Y > stage.Height * 0.2);
                    Assert.True(bottomRight.Y < stage.Height * 0.8);
                }
            }
        }
    }

    /// <summary>A fast verse: lines a second or so apart, quick words, one line straight after another, and one not timed
    /// by the word.</summary>
    private static List<LyricLine> Fast()
    {
        var lines = new List<LyricLine> { Line("the kettle hums at half past nine", 1) };
        var at = 4.0;
        string[] texts = ["run run run to the corner", "catch the bus before it goes", "jump the puddle", "grab the rail",
                          "say my name and say it twice", "never mind the rain"];
        for (var k = 0; k < texts.Length; k++)
        {
            lines.Add(Line(texts[k], at, step: 0.13));
            at = lines[^1].End + (k == 2 ? 0.02 : 0.35);
        }
        lines.Add(new LyricLine { Start = at, End = at + 1.1, Text = "hold on hold on", WordTimed = false });
        lines.Add(Line("and breathe again", at + 1.2, step: 0.3));
        return lines;
    }

    [Fact]
    public void AFastLineIsSetJustUnderTheLastOne()
    {
        // Ported from BookLayoutTests.swift: testAFastLineIsSetJustUnderTheLastOne
        var page = Page(Fast());
        Assert.Equal(9, page.Places.Count);
        foreach (var (a, b) in page.Places.Skip(1).Zip(page.Places.Skip(2)))
        {
            var across = Math.Max(a.Frame.X + a.Frame.Width, b.Frame.X + b.Frame.Width) - Math.Min(a.Frame.X, b.Frame.X);
            Assert.True(across < BookWall.Together, $"line {b.Row} under line {a.Row}, the two in view together");
            var rows = Math.Abs(b.Frame.MidY - a.Frame.MidY) / Metrics.Leading;
            Assert.True(rows > 1.5, $"line {b.Row}: a line of prose between");
            Assert.True(rows < 5.5, $"line {b.Row}: a few lines away, in view together");
        }
        // The first fast line came after a long gap: across the wall from the one before.
        var jump = Hypot(page.Places[1].Frame.MidX - page.Places[0].Frame.MidX, page.Places[1].Frame.MidY - page.Places[0].Frame.MidY);
        Assert.True(jump > 40);
    }

    [Fact]
    public void AFastLineIsInFrameAndHeldStillWhileItIsSung()
    {
        // Ported from BookLayoutTests.swift: testAFastLineIsInFrameAndHeldStillWhileItIsSung
        var page = Page(Fast());
        foreach (var stage in new[] { Laptop, Monitor })
        {
            var (em, view) = Frame(stage);
            var stops = BookCamera.Stops(page, view, BookCamera.Framing.CloseUp);
            foreach (var place in page.Places.Skip(1))
            {
                // Until the camera sets off for the next line (just under it, in view too).
                var leaving = stops.Where(stop => stop.Set > place.Start).Select(stop => stop.Set).DefaultIfEmpty(double.PositiveInfinity).First();
                // From just after the line starts to its end: the whole line in frame, with room, and the camera all but still.
                var times = new List<double>();
                for (var n = 0; place.Start + 0.15 + n * 0.05 <= place.End + 1e-9; n++) times.Add(place.Start + 0.15 + n * 0.05);
                if (times.Count == 0) times.Add(place.End);
                foreach (var time in times)
                {
                    var camera = BookCamera.At(time, page, view, drift: false);
                    var a = OnStage(TopLeft(place), camera, em, stage);
                    var b = OnStage(BottomRight(place), camera, em, stage);
                    // Once the camera sets off for the next, still on screen.
                    var margin = time < leaving ? 1.0 : 0.0;
                    Assert.True(a.X > stage.Width * 0.04 * margin, $"line {place.Row} at {time}");
                    Assert.True(b.X < stage.Width * (1 - 0.04 * margin), $"line {place.Row} at {time}");
                    Assert.True(a.Y > stage.Height * 0.2 * margin, $"line {place.Row} at {time}");
                    Assert.True(b.Y < stage.Height * (1 - 0.2 * margin), $"line {place.Row} at {time}");
                    if (!(time < leaving)) continue;
                    var before = BookCamera.At(time - 1.0 / 60, page, view, drift: false);
                    // In lines of type a second, whatever the screen.
                    var speed = Hypot(camera.Centre.X - before.Centre.X, camera.Centre.Y - before.Centre.Y) * 60 * camera.Zoom;
                    Assert.True(speed < 6, $"{stage} line {place.Row} at {time}: the camera sweeps {speed} ems/s");
                }
            }
        }
    }

    [Fact]
    public void TheCameraJumpsToEachLineQuicklyAndSettlesExactly()
    {
        // Ported from BookLayoutTests.swift: testTheCameraJumpsToEachLineQuicklyAndSettlesExactly
        var page = Page();
        var (_, view) = Frame(Laptop);
        // Still on a line (but for the hand), never a cut: each move is a fast travel of a second or so; in a break it drifts.
        var stops = BookCamera.Stops(page, view, BookCamera.Framing.CloseUp);
        var later = stops.Skip(1).ToList();
        var last = BookCamera.At(0, page, view, drift: false);
        for (var step = 1; step <= 2400; step++)
        {
            var time = step / 100.0;
            var camera = BookCamera.At(time, page, view, drift: false);
            var moved = Hypot(camera.Centre.X - last.Centre.X, camera.Centre.Y - last.Centre.Y);
            var latest = later.Where(stop => time > stop.Set).Cast<BookCamera.Stop?>().LastOrDefault();
            var travelling = later.Any(stop => stop.Way is null && time > stop.Set && time < stop.Set + stop.Span + 0.01);
            if (travelling || latest?.Way is not null) Assert.True(moved < 7, $"a travel, not a cut, at {time}");
            else Assert.True(Math.Abs(moved) < 1e-9, $"held on the line at {time} (moved {moved})");
            last = camera;
        }
        // Each line is framed exactly once the camera has arrived.
        foreach (var place in page.Places.Skip(1))
        {
            var stop = stops.First(s => s.Way is null && s.Focus == place.Start);
            var arrived = stop.Set + stop.Span + 0.01;
            var camera = BookCamera.At(arrived, page, view, drift: false);
            var target = BookCamera.Target(place, page, view, BookCamera.Framing.CloseUp);
            Assert.Equal(target.Centre.X, camera.Centre.X, 1e-9);
            Assert.Equal(target.Centre.Y, camera.Centre.Y, 1e-9);
            Assert.Equal(target.Zoom, camera.Zoom, 1e-9);
        }
    }

    [Fact]
    public void TheCameraDrawsBackALittleOnTheWayAcross()
    {
        // Ported from BookLayoutTests.swift: testTheCameraDrawsBackALittleOnTheWayAcross
        var page = Page();
        var (_, view) = Frame(Laptop);
        var second = page.PlaceOf(1)!;
        var arrived = BookCamera.Target(second, page, view, BookCamera.Framing.CloseUp);
        var set = second.Start - BookCamera.Lead;
        var zooms = Enumerable.Range(0, 161).Select(n => BookCamera.At(set + n / 100.0, page, view, drift: false).Zoom).ToList();
        Assert.True(zooms.Min() < arrived.Zoom * 0.85, "it draws back on the way");
        Assert.True(zooms.Min() > arrived.Zoom * 0.6, "but not far");
        Assert.True(zooms.Max() > arrived.Zoom * 1.005, "and punches in a little as it lands");
        Assert.True(zooms.Max() < arrived.Zoom * 1.1);
    }

    [Fact]
    public void EachJumpSwingsWellPastAndSettlesWithoutSwingingAgain()
    {
        // Ported from BookLayoutTests.swift: testEachJumpSwingsWellPastAndSettlesWithoutSwingingAgain
        var page = Page();
        var (_, view) = Frame(Laptop);
        var stops = BookCamera.Stops(page, view, BookCamera.Framing.CloseUp);
        // From line to line (a break's drift sets off from wherever it got to).
        foreach (var (from, to) in stops.Zip(stops.Skip(1)))
        {
            if (from.Way is not null || to.Way is not null) continue;
            var (a, b) = (from.Camera.Centre, to.Camera.Centre);
            var length = Hypot(b.X - a.X, b.Y - a.Y);
            // How far past the stop, along the way, through the move.
            var past = Enumerable.Range(0, 161).Select(step =>
            {
                var c = BookCamera.At(to.Set + step / 100.0, page, view, drift: false).Centre;
                return ((c.X - a.X) * (b.X - a.X) + (c.Y - a.Y) * (b.Y - a.Y)) / length - length;
            }).ToList();
            var furthest = past.Max();
            var top = past.IndexOf(furthest);
            Assert.True(furthest > 4, $"it swings well past, at {to.Set}");
            Assert.True(furthest < BookCamera.Overshoot + 1e-9, "by a set amount, however far it came");
            Assert.True(past.Skip(top).Min() > -0.05, "and settles back without swinging again");
            for (var i = top; i + 1 < past.Count; i++) Assert.True(past[i + 1] <= past[i] + 1e-9, "straight back");
            Assert.Equal(0, past[^1], 1e-9);
        }
    }

    [Fact]
    public void InABreakTheCameraDriftsOnOverTheProseFindingNothing()
    {
        // Ported from BookLayoutTests.swift: testInABreakTheCameraDriftsOnOverTheProseFindingNothing
        var page = Page();
        var stage = Laptop;
        var (em, view) = Frame(stage);
        bool InView(BookPage.Place place, BookCamera camera)
        {
            var a = OnStage(TopLeft(place), camera, em, stage);
            var b = OnStage(BottomRight(place), camera, em, stage);
            return b.X > 0 && a.X < stage.Width && b.Y > 0 && a.Y < stage.Height;
        }
        // The test song's break: "all the streetlights" ends before 9, the next line is at 15.
        Assert.Equal(2, page.Rests.Count);
        Assert.All(page.Rests, rest => Assert.NotNull(rest.Roam));
        var stops = BookCamera.Stops(page, view, BookCamera.Framing.CloseUp);
        var next = page.PlaceOf(4)!;
        var back = stops.First(stop => stop.Focus == next.Start).Set;
        foreach (var rest in page.Rests)
        {
            var until = ReferenceEquals(rest, page.Rests[^1]) ? rest.Set + 30 : back;
            for (var n = 0; rest.Set + 0.05 + n * 0.05 < until; n++)
            {
                var time = rest.Set + 0.05 + n * 0.05;
                var camera = BookCamera.At(time, page, view, drift: false);
                // Away from the line it left within a few seconds, and onto no other.
                foreach (var place in page.Places.Where(place => InView(place, camera)))
                {
                    Assert.True(time < rest.Set + 3.5, $"line {place.Row} still in view at {time}");
                    Assert.True(place.End < rest.Set && place.End > rest.Set - 1, $"came on line {place.Row} at {time}");
                }
                // Never still and never fast: easing off, then a steady drift.
                var before = BookCamera.At(time - 0.05, page, view, drift: false);
                var speed = Hypot(camera.Centre.X - before.Centre.X, camera.Centre.Y - before.Centre.Y) / 0.05;
                Assert.True(speed < BookCamera.Roam.Pace * 1.6, $"at {time}");
                if (time > rest.Set + 1.5) Assert.True(speed > BookCamera.Roam.Pace * 0.6, $"still drifting at {time}");
                // The focus goes along with it.
                if (time > rest.Set + 1.5) Assert.Equal(camera.Centre.Y, camera.Focus, 0.6);
            }
        }
        // Back on the next line as it is sung.
        var on = BookCamera.At(next.Start + 0.4, page, view, drift: false);
        Assert.True(Hypot(on.Centre.X - next.Frame.MidX, on.Centre.Y - next.Frame.MidY) < BookCamera.Overshoot);
        // A short gap between lines is not a break.
        Assert.DoesNotContain(page.Rests, rest => rest.Set > 2 && rest.Set < 7);
        // With Reduce Motion it holds on the line it left.
        var left = BookCamera.At(page.Rests[0].Set, page, view, drift: false, roams: false);
        foreach (var time in new[] { 11.0, 12.5 })
            Assert.Equal(left, BookCamera.At(time, page, view, drift: false, roams: false));
        // The app draws the drift at full rate, from where the page's lines end.
        Assert.True(BookPage.Roams(Song, 11));
        var timed = Song.ToList();
        timed[2] = new LyricLine { Start = 7, End = 15, EndFromNextLine = true, Text = "all the streetlights know my name" };
        timed.RemoveAt(3);
        Assert.True(BookPage.Roams(timed, 11), "a line timed at its start ends at a speaking pace");
        Assert.False(BookPage.Roams(timed, 8));
        Assert.False(BookPage.Roams(Song, 5));
        Assert.True(BookPage.Roams(Song, 30));
    }

    [Fact]
    public void CreditsAreStillCameToRestOn()
    {
        // Ported from BookLayoutTests.swift: testCreditsAreStillCameToRestOn
        var page = BookPage.Compose(Song.Select(line => Shifted(line, 8)).ToList(), Faces, 7, title: "Half Past Nine", metrics: Metrics,
                                    credits: ["Written by: A. Person"]);
        Assert.NotNull(page.Credits);
        Assert.Null(page.Rests[0].Roam);
        Assert.NotNull(page.Rests[1].Roam);
    }

    [Fact]
    public void TheCameraOvershootsALittleAndSettlesExactly()
    {
        // Ported from BookLayoutTests.swift: testTheCameraOvershootsALittleAndSettlesExactly
        Assert.Equal(0, BookCamera.Travel(0));
        Assert.Equal(1, BookCamera.Travel(1));
        var samples = Enumerable.Range(0, 1001).Select(n => BookCamera.Travel(n / 1000.0)).ToList();
        var peak = samples.Max();
        Assert.True(peak > 1.15, "it is springy");
        Assert.True(peak < 1.3);
        // It has all but arrived when the line begins.
        Assert.Equal(1, BookCamera.Travel(BookCamera.Lead / BookCamera.Move), 0.12);
        foreach (var (a, b) in samples.Zip(samples.Skip(1))) Assert.True(Math.Abs(b - a) < 0.01, "no step");
    }

    [Fact]
    public void TheHandHeldCameraMovesVisiblyOnALine()
    {
        // Ported from BookLayoutTests.swift: testTheHandHeldCameraMovesVisiblyOnALine
        var page = Page();
        var (_, view) = Frame(Laptop);
        var second = page.PlaceOf(1)!;
        var third = page.PlaceOf(2)!;
        var still = BookCamera.Target(second, page, view, BookCamera.Framing.CloseUp);
        var held = new List<PointD>();
        for (var n = 0; second.Start - BookCamera.Lead + BookCamera.Move + n * 0.02 < third.Start - BookCamera.Lead; n++)
            held.Add(BookCamera.At(second.Start - BookCamera.Lead + BookCamera.Move + n * 0.02, page, view).Centre);
        var xs = held.Select(p => p.X - still.Centre.X).ToList();
        var ys = held.Select(p => p.Y - still.Centre.Y).ToList();
        Assert.True(Math.Max(xs.Max() - xs.Min(), ys.Max() - ys.Min()) > 0.1, "it moves about while on the line");
        Assert.True(xs.Max(Math.Abs) < 1.6, "but keeps the line in view");
        Assert.True(ys.Max(Math.Abs) < 1.0);
        // And quicker than a slow drift: it shakes a little within each second.
        var wobble = held.Zip(held.Skip(1)).Sum(pair => Hypot(pair.Second.X - pair.First.X, pair.Second.Y - pair.First.Y)) / held.Count / 0.02;
        Assert.True(wobble > 0.2, "ems a second");
    }

    [Fact]
    public void TheHandHeldDriftIsBoundedContinuousAndNotPeriodic()
    {
        // Ported from BookLayoutTests.swift: testTheHandHeldDriftIsBoundedContinuousAndNotPeriodic
        var last = BookCamera.Wander(0, 1);
        var values = new List<double>();
        for (var step = 1; step <= 6000; step++)
        {
            var value = BookCamera.Wander(step / 100.0, 1);
            Assert.True(Math.Abs(value) <= 1);
            Assert.True(Math.Abs(value - last) < 0.05, $"no jump at {step}");
            last = value;
            values.Add(value);
        }
        Assert.NotEqual(BookCamera.Wander(3.3, 1), BookCamera.Wander(3.3, 2));
        Assert.True(values.Max() - values.Min() > 0.8, "it does wander");
    }

    [Fact]
    public void TheFocusPullsOntoEachLineAsItBegins()
    {
        // Ported from BookLayoutTests.swift: testTheFocusPullsOntoEachLineAsItBegins
        var page = Page();
        var (_, view) = Frame(Laptop);
        var first = page.PlaceOf(0)!;
        var second = page.PlaceOf(1)!;
        var before = BookCamera.At(second.Start - BookCamera.PullLead - 0.01, page, view, drift: false);
        Assert.Equal(first.Frame.MidY, before.Focus, 0.001);
        var after = BookCamera.At(second.Start - BookCamera.PullLead + BookCamera.Pull + 0.01, page, view, drift: false);
        Assert.Equal(second.Frame.MidY, after.Focus, 0.001);
    }

    [Fact]
    public void TheParagraphFramingShowsTheWholeColumn()
    {
        // Ported from BookLayoutTests.swift: testTheParagraphFramingShowsTheWholeColumn
        var stage = new SizeD(800, 500);
        Assert.Equal(BookCamera.Framing.Paragraph, BookCamera.Automatic(stage));
        Assert.Equal(BookCamera.Framing.CloseUp, BookCamera.Automatic(Laptop));
        var em = BookCamera.TypeSize(stage, BookCamera.Framing.Paragraph);
        Assert.True(Metrics.Column * em < stage.Width);
    }

    // MARK: Highlighters and prose

    [Fact]
    public void HighlightsVaryFromLineToLineAndAChorusKeepsItsOwn()
    {
        // Ported from BookLayoutTests.swift: testHighlightsVaryFromLineToLineAndAChorusKeepsItsOwn
        string[] words = ["paper boats along the kerb", "every one a thing you said", "I kept your jacket by the door",
                          "all the streetlights know my name", "lights on the river", "half past nine and counting"];
        var song = new List<LyricLine>();
        for (var k = 0; k < 24; k++)
        {
            var text = k % 4 == 3 ? "and still the chorus comes around" : words[k * 5 % words.Length] + $" {k}";
            song.Add(Line(text, 4 + k * 3.0));
        }
        var page = Page(song);
        var marks = page.Places.Select(place => page.Marks[place.Row]).ToList();
        Assert.Equal(24, marks.Count);
        foreach (var (a, b) in marks.Zip(marks.Skip(1))) Assert.NotEqual(a.Colour, b.Colour);
        Assert.True(marks.Select(mark => mark.Colour).Distinct().Count() >= 4, "a set of colours");
        Assert.Equal(3, marks.Select(mark => mark.Kind).Distinct().Count());
        Assert.Contains(marks, mark => mark.Double);
        // The chorus line keeps its mark wherever the line before allows it.
        var chorus = page.Places.Where(place => song[place.Row].Text.StartsWith("and still", StringComparison.Ordinal))
                         .Select(place => page.Marks[place.Row]).ToList();
        Assert.True(chorus.GroupBy(mark => mark.Colour).Max(group => group.Count()) >= 4);
        // The same page every time.
        var again = Page(song).Marks;
        Assert.Equal(page.Marks.Count, again.Count);
        Assert.All(page.Marks, pair => Assert.Equal(pair.Value, again[pair.Key]));
    }

    [Fact]
    public void TheProseLeadsIntoALineWithoutAColon()
    {
        // Ported from BookLayoutTests.swift: testTheProseLeadsIntoALineWithoutAColon
        foreach (var lead in BookProse.Leads) Assert.DoesNotContain(":", lead);
        var parts = Reading(Page());
        for (var index = 1; index < parts.Count; index++)
            if (parts[index].Lyric?.Index == 0) Assert.False(parts[index - 1].Text.EndsWith(':'), $"no colon before {parts[index].Text}");
    }

    // MARK: A book in the song's language

    [Fact]
    public void TheBookIsWrittenInTheSongsLanguage()
    {
        // Ported from BookLayoutTests.swift: testTheBookIsWrittenInTheSongsLanguage
        static BookLanguage Of(string[] texts) => BookLanguages.Of(texts.Select((text, i) => Line(text, i * 3.0)).ToList());
        Assert.Equal(BookLanguage.English, Of(["I kept your jacket by the door", "all the streetlights know my name"]));
        Assert.Equal(BookLanguage.Japanese, Of(["海の見える町で", "君の名前を呼んだ", "夜明けまで歩いた"]));
        Assert.Equal(BookLanguage.SimplifiedChinese, Of(["我在海边等你", "风吹过这座城市", "灯一盏一盏亮起来"]));
        Assert.Equal(BookLanguage.Korean, Of(["바다가 보이는 마을에서", "너의 이름을 불렀어", "새벽까지 걸었어"]));
        Assert.Equal(BookLanguage.Spanish, Of(["caminaba sola por la playa", "y el viento me decía tu nombre", "hasta que llegó la mañana"]));
        // An English song with one line in Japanese stays English.
        Assert.Equal(BookLanguage.English, Of(["I kept your jacket by the door", "all the streetlights know my name", "paper boats along the kerb",
                                               "every one a thing you said", "and still the chorus comes around", "海の見える町"]));
        Assert.Equal(BookLanguage.English, Page().Metrics.Language);
    }

    [Fact]
    public void EachLanguageHasItsOwnQuietProseWithoutColons()
    {
        // Ported from BookLayoutTests.swift: testEachLanguageHasItsOwnQuietProseWithoutColons
        foreach (var language in Enum.GetValues<BookLanguage>())
        {
            Assert.True(language.Bridges().Count >= 30, $"{language}");
            Assert.True(language.Leads().Count >= 6, $"{language}");
            Assert.Equal(language.Bridges().Count, language.Bridges().Distinct().Count());
            foreach (var lead in language.Leads()) Assert.False(lead.Contains(':') || lead.Contains('：'), $"{language}: {lead}");
            if (language != BookLanguage.English) Assert.NotEqual(BookProse.Bridges, language.Bridges());
        }
        // Traditional Chinese is its own, in corner brackets.
        Assert.Contains(BookLanguage.TraditionalChinese.Bridges(), bridge => bridge.Contains("車站"));
        Assert.All(BookLanguage.TraditionalChinese.Leads(), lead => Assert.EndsWith("「", lead));
    }

    [Fact]
    public void AJapaneseSongIsSetInJapaneseWithoutSpacesAndWithKinsoku()
    {
        // Ported from BookLayoutTests.swift: testAJapaneseSongIsSetInJapaneseWithoutSpacesAndWithKinsoku
        var song = new[] { "海の見える町で", "君の名前を呼んだ", "夜明けまで歩いた", "誰もいない駅で", "また明日って言った" }
            .Select((text, i) => Line(text, 4 + i * 3.5)).ToList();
        var page = Page(song);
        Assert.Equal(BookLanguage.Japanese, page.Metrics.Language);
        // Windows: the bundled Mincho the owner chose for Hiragino Mincho.
        Assert.Equal("Noto Serif JP", page.Metrics.Face);
        Assert.Equal(5, page.Places.Count);
        var lines = page.Lines.ToList();
        // And the prose around them, from the wall.
        if (page.Wall is { } wall)
            foreach (var place in page.Places)
                for (var k = -3; k <= 3; k++)
                    lines.Add(wall.Line(new BookWall.Cell(k, (int)Math.Round(place.Frame.MidY / page.Metrics.Leading, MidpointRounding.AwayFromZero) + 2)));
        var prose = 0;
        foreach (var line in lines)
        {
            var text = string.Concat(line.Parts.Select(part => part.Text));
            Assert.False(line.Parts.Any(part => part.Spaced && part.Lyric is null), $"no spaces in Japanese prose: {text}");
            if (line.Parts.Count > 0 && line.Parts[0].Text.Length > 0)
                Assert.False(BookLanguages.ClosingMarks.Contains(BookText.FirstElement(line.Parts[0].Text)), $"starts with a closing mark: {text}");
            if (line.Parts.Count > 0 && line.Parts[^1].Text.Length > 0)
                Assert.False(BookLanguages.Opening.Contains(BookText.LastElement(line.Parts[^1].Text)), $"ends with an opening mark: {text}");
            prose += line.Parts.Count(part => part.Lyric is null);
            // Justified to the measure, give or take a hanging stop.
            if (line.Parts.Count > 4) Assert.True(line.Parts[^1].MaxX < page.Metrics.Column + 1.05);
        }
        Assert.True(prose > 100);
        // A lyric a lead runs into is quoted, and the quotation closed.
        var parts = page.Lines.SelectMany(line => line.Parts).ToList();
        foreach (var place in page.Places)
        {
            var first = parts.FindIndex(part => part.Lyric?.Row == place.Row);
            var last = parts.FindLastIndex(part => part.Lyric?.Row == place.Row);
            Assert.True(first >= 0 && last >= 0);
            var opened = first > 0 && parts[first - 1].Text.EndsWith('「');
            if (opened) Assert.Equal("」", parts[last + 1].Text);
            else if (last + 1 < parts.Count) Assert.Equal("。", parts[last + 1].Text);
        }
        // Windows: the ascent is the face's own (the test face stands in for the Mincho's).
        Assert.True(page.Ascent > 0.8);
        Assert.True(page.Ascent < 0.95);
    }

    [Fact]
    public void JapaneseProseRunsOnAcrossTheWallWithoutGaps()
    {
        // Ported from BookLayoutTests.swift: testJapaneseProseRunsOnAcrossTheWallWithoutGaps
        var song = new[] { "夜明け まで 歩いた", "君の 名前を 呼んだ", "海の 見える 町で", "また 明日って 言った", "誰も いない 駅で",
                           "ひとり 傘を さした", "窓の 外は 雨", "あの 歌を 覚えてる" }.Select((text, i) => Line(text, 4 + i * 3.0)).ToList();
        var glue = Enumerable.Range(0, song.Count).ToDictionary(row => row,
            row => (IReadOnlyList<bool>)song[row].Words.Select((_, i) => i > 0).ToList());
        var page = BookPage.Compose(song, Faces, 41, glue, prose: true, metrics: Metrics);
        var wall = page.Wall!;
        var rows = page.Lines.Select(line => (int)Math.Round(line.Baseline / page.Metrics.Leading, MidpointRounding.AwayFromZero)).ToList();
        for (var y = rows.Min() - 30; y <= rows.Max() + 30; y++)
        {
            for (var x = -7; x <= 7; x++)
            {
                var line = wall.Line(new BookWall.Cell(x, y));
                var text = string.Concat(line.Parts.Select(part => part.Text));
                Assert.True(line.Parts.Count > 0, $"row {y} chunk {x} empty");
                // Each line of type fills its chunk, and the next chunk starts where it ends.
                Assert.True(Math.Abs(line.Parts[0].X) < 0.01, $"row {y} chunk {x} starts late: {text}");
                Assert.True(line.Parts[^1].MaxX > page.Metrics.Column - 0.01, $"row {y} chunk {x} ends short: {text}");
                Assert.Equal(page.Metrics.Column, wall.Left(x + 1) - wall.Left(x), 0.001);
                // Spread evenly: no gap much wider than the rest.
                var gaps = line.Parts.Zip(line.Parts.Skip(1)).Select(pair => pair.Second.X - pair.First.MaxX).ToList();
                if (gaps.Count > 0) Assert.True(gaps.Max() - gaps.Min() < 0.3, $"row {y} chunk {x} has a gap: {text}");
            }
        }
    }

    [Fact]
    public void EachWordOfALineInksInFromItsOwnDirection()
    {
        // Ported from BookLayoutTests.swift: testEachWordOfALineInksInFromItsOwnDirection
        for (var row = 0; row < 6; row++)
        {
            var fades = Enumerable.Range(0, 8).Select(index => BookInk.FadeOf(row, index)).ToList();
            foreach (var (a, b) in fades.Zip(fades.Skip(1))) Assert.NotEqual(a, b);
            Assert.True(fades.Distinct().Count() > 4);
        }
        foreach (var fade in Enum.GetValues<BookInk.Fade>())
            foreach (var count in new[] { 1, 2, 5, 9 })
                for (var index = 0; index < count; index++)
                {
                    Assert.Equal(0, BookInk.Letter(index, count, 0, fade), 1e-9);
                    Assert.Equal(1, BookInk.Letter(index, count, 1, fade), 1e-9);
                }
        Assert.True(BookInk.Letter(7, 8, 0.4, BookInk.Fade.FromRight) > 0.9);
        Assert.True(BookInk.Letter(0, 8, 0.4, BookInk.Fade.FromRight) < 0.05);
        Assert.True(BookInk.Letter(4, 9, 0.4, BookInk.Fade.FromMiddle) > 0.9);
        Assert.True(BookInk.Letter(0, 9, 0.4, BookInk.Fade.FromMiddle) < 0.05);
        // Across the height: nothing shows at the start, all of it at the end.
        Assert.Equal(0, BookInk.Sweep(0).Clear, 1e-9);
        Assert.Equal(1, BookInk.Sweep(1).Solid, 1e-9);
    }

    [Fact]
    public void EachWordInksInALetterAtATime()
    {
        // Ported from BookLayoutTests.swift: testEachWordInksInALetterAtATime
        foreach (var count in new[] { 1, 2, 5, 12 })
            for (var index = 0; index < count; index++)
            {
                Assert.Equal(0, BookInk.Letter(index, count, 0), 1e-9);
                Assert.Equal(1, BookInk.Letter(index, count, 1), 1e-9);
                var last = 0.0;
                for (var step = 0; step <= 50; step++)
                {
                    var value = BookInk.Letter(index, count, step / 50.0);
                    Assert.True(value >= last - 1e-9, "fades up, never back");
                    last = value;
                }
            }
        // Along the word: the first letter is in while the last is still coming.
        Assert.True(BookInk.Letter(0, 8, 0.4) > 0.9);
        Assert.True(BookInk.Letter(7, 8, 0.4) < 0.05);
        // And they come one after another, not all at once.
        var mid = Enumerable.Range(0, 8).Select(index => BookInk.Letter(index, 8, 0.5)).ToList();
        Assert.Equal(mid.OrderByDescending(value => value), mid);
        Assert.True(mid.Select(value => Math.Round(value * 10, MidpointRounding.AwayFromZero)).Distinct().Count() >= 4);
    }

    [Fact]
    public void TheHighlightersArePastelsOfTheWallpaper()
    {
        // Ported from BookLayoutTests.swift: testTheHighlightersArePastelsOfTheWallpaper
        // A teal and coral cover, with greys.
        Double3[] cover = [new(0.1, 0.55, 0.6), new(0.95, 0.45, 0.35), new(0.5, 0.5, 0.5), new(0.12, 0.5, 0.58), new(0.2, 0.2, 0.2)];
        var pens = BookHighlight.Pastels(cover);
        Assert.Equal(BookHighlight.Slots, pens.Count);
        var teal = Perceptual.ToOkLab(new Double3(0.1, 0.55, 0.6)).Hue;
        var coral = Perceptual.ToOkLab(new Double3(0.95, 0.45, 0.35)).Hue;
        static double Apart(double a, double b)
        {
            var d = Math.Abs(a - b) % (2 * Math.PI);
            return Math.Min(d, 2 * Math.PI - d);
        }
        Assert.Contains(pens, pen => Apart(pen.Hue, teal) < 0.05);
        Assert.Contains(pens, pen => Apart(pen.Hue, coral) < 0.05);
        foreach (var pen in pens)
        {
            Assert.True(pen.L > 0.83, "light, as a highlighter");
            Assert.True(pen.Chroma <= 0.116);
            // Kin of the cover's colours, not the whole wheel.
            Assert.True(Math.Min(Apart(pen.Hue, teal), Apart(pen.Hue, coral)) < 1.7);
        }
        for (var a = 0; a < pens.Count; a++)
            for (var b = a + 1; b < pens.Count; b++) Assert.True(Apart(pens[a].Hue, pens[b].Hue) > 0.35);
        // A grey cover gets the reader's set.
        Assert.Equal(BookHighlight.Palette, BookHighlight.Pastels([new(0.5, 0.5, 0.5), new(0.1, 0.1, 0.1)]));
        Assert.Equal(BookHighlight.Palette, BookHighlight.Pastels([]));
    }

    // MARK: Backing vocals, duets and credits

    [Fact]
    public void BackingVocalsAreSetInItalicAndLeftOutOfTheHighlighter()
    {
        // Ported from BookLayoutTests.swift: testBackingVocalsAreSetInItalicAndLeftOutOfTheHighlighter
        var song = Song.ToList();
        song[1] = Line("hold me (oh oh) tonight", 4, step: 0.4);
        var page = BookPage.Compose(song, Faces, 7, metrics: Metrics);
        var parts = page.Lines.SelectMany(line => line.Parts).Where(part => part.Lyric?.Row == 1).ToList();
        Assert.Equal(["hold", "me", "(oh", "oh)", "tonight"], parts.Select(part => part.Text));
        Assert.Equal([false, false, true, true, false], parts.Select(part => part.Lyric!.Value.Backing));
        // Measured in the italic, so the justified line lands where it is drawn.
        var ohs = parts.Where(part => part.Lyric!.Value.Backing).ToList();
        Assert.Equal(Faces.Measure(BookLanguage.English).ItalicWidth("(oh"), ohs[0].Width, 0.0001);
        // Sung through: the pen goes over "hold me", lifts over the brackets, and comes down again for "tonight".
        var strokes = BookHighlight.Strokes(page, 1, 10);
        Assert.Equal(2, strokes.Count);
        foreach (var oh in ohs)
            Assert.DoesNotContain(strokes, stroke => stroke.From < oh.X + oh.Width / 2 && stroke.To > oh.X + oh.Width / 2);
        // A line all in brackets is all backing, and never swiped.
        song[2] = Line("(ooh ooh ooh)", 7);
        var all = BookPage.Compose(song, Faces, 7, metrics: Metrics);
        Assert.All(all.Lines.SelectMany(line => line.Parts).Where(part => part.Lyric?.Row == 2), part => Assert.True(part.Lyric!.Value.Backing));
        Assert.Empty(BookHighlight.Strokes(all, 2, 12));
    }

    [Fact]
    public void ADuetsSingersEachKeepTheirOwnHighlighter()
    {
        // Ported from BookLayoutTests.swift: testADuetsSingersEachKeepTheirOwnHighlighter (Windows: the singers come in as
        // BookVoice by line, mapped from LyricLine.Part by BookHighlight.VoicesOf)
        BookVoice?[] parts = [BookVoice.Main, BookVoice.Duet, BookVoice.Both, null, BookVoice.Main, BookVoice.Duet];
        var page = BookPage.Compose(Song, Faces, 7, metrics: Metrics, voices: BookHighlight.Voices(parts));
        Assert.Equal(BookVoice.Main, page.Marks[0].Voice);
        Assert.Equal(BookVoice.Duet, page.Marks[1].Voice);
        Assert.Equal(BookVoice.Both, page.Marks[2].Voice);
        Assert.True(page.Marks[2].Double, "sung together: gone over in both pens");
        Assert.All(new[] { 0, 1, 2, 4, 5 }, row => Assert.Equal(BookHighlight.Kind.Band, page.Marks[row].Kind));
        // The two pens are the page's furthest apart.
        var pastels = BookHighlight.Palette;
        var pair = BookHighlight.Duet(pastels);
        Assert.NotEqual(pair.First, pair.Second);
        Assert.True(Math.Abs(pastels[pair.First].Hue - pastels[pair.Second].Hue) > 1.2);
        // A song with one singer marks as before.
        Assert.All(BookPage.Compose(Song, Faces, 7, metrics: Metrics).Marks.Values, mark => Assert.Null(mark.Voice));
    }

    [Fact]
    public void TheLinesPartsAreTheDuetsVoices()
    {
        // Windows only: Book's voices come from each line's LyricLine.Part.
        LyricPart?[] parts = [LyricPart.Main, LyricPart.Duet, LyricPart.Both, null];
        var song = parts.Select((part, row) => Line($"line {row}", row * 4) with { Part = part }).ToList();
        var voices = BookHighlight.VoicesOf(song);
        Assert.Equal([BookVoice.Main, BookVoice.Duet, BookVoice.Both, BookVoice.Main], Enumerable.Range(0, 4).Select(row => voices[row]));
        // No duet part named: one singer, no voices.
        Assert.Empty(BookHighlight.VoicesOf([.. song.Select(line => line with { Part = line.Part == LyricPart.Duet ? null : line.Part })]));
    }

    [Fact]
    public void CreditsAreSetAsAColophonWhereTheCameraWaitsBeforeTheSinging()
    {
        // Ported from BookLayoutTests.swift: testCreditsAreSetAsAColophonWhereTheCameraWaitsBeforeTheSinging
        var song = Song.Where(line => !line.IsInstrumental).Select(line => Shifted(line, 12)).ToList();
        string[] credits = ["Written by: Ada Fenwick", "Produced by: Tom Hale & Iris Moor", "Strings by the Harbour Quartet"];
        var page = BookPage.Compose(song, Faces, 7, metrics: Metrics, credits: credits);
        var colophon = page.Credits!;
        Assert.Equal(["Written by", "Produced by", null], colophon.Credits.Select(credit => credit.Role));
        Assert.Equal(["Ada Fenwick", "Tom Hale & Iris Moor", "Strings by the Harbour Quartet"], colophon.Credits.Select(credit => credit.Names));
        // Inked one after another as the song opens, before the first line.
        Assert.Equal(colophon.Credits.Select(credit => credit.Start).Order(), colophon.Credits.Select(credit => credit.Start));
        Assert.True(colophon.Credits[^1].Start < page.Places[0].Start - BookCamera.Lead);
        // The camera waits on it, and the wall is cleared around it.
        var rest = page.Rests[0];
        Assert.True(rest.Set < 0);
        Assert.Equal(colophon.Centre, rest.Centre.X, 0.001);
        var wall = page.Wall!;
        var row = (int)Math.Round(colophon.Credits[1].Baseline / wall.Metrics.Leading, MidpointRounding.AwayFromZero);
        Assert.Contains(new BookWall.Cell((int)Math.Floor(colophon.Centre / wall.Pitch), row), wall.Cleared);
        // It never covers a lyric.
        Assert.False(wall.Cleared.Overlaps(wall.Kept));
        // Singing from the start: the colophon comes at the end instead.
        var atOnce = BookPage.Compose(Song, Faces, 7, metrics: Metrics, credits: credits);
        var late = atOnce.Credits!;
        Assert.True(late.Start > atOnce.Places[^1].End);
        // Inked close together there, all in within a few seconds of the last line.
        Assert.True(late.Credits[^1].Start + BookInk.Soak * 1.6 - atOnce.Places[^1].End < 4);
        // No credits, no colophon.
        Assert.Null(BookPage.Compose(song, Faces, 7, metrics: Metrics).Credits);
        Assert.Equal("作词", BookPage.Colophon.Split("作词：林夕").Role);
    }
}
