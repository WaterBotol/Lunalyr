// Book's factory before its own layer lands: the id resolves to a layer that draws the lyrics (the plain flow) and logs
// no error. Book's own drawing tests replace this with its layer.

using System.Numerics;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Readings;
using Lunalyr.Render.Scene;
using Lunalyr.Tools.CompositionPreview;

namespace Lunalyr.Render.Compositions.Tests;

[Collection(GpuCollection.Name)]
public sealed class BookStandInRenderTests : IDisposable
{
    private const int Width = 960, Height = 540;
    private readonly Offscreen _stage = new(Width, Height);
    private readonly Sink _sink = new();

    public void Dispose() => _stage.Dispose();

    private sealed class Sink : ILogSink
    {
        public List<string> Entries { get; } = [];
        public void Write(in LogEntry entry) => Entries.Add(entry.ToString() ?? "");
    }

    [Fact]
    public void TheBookIdDrawsTheLyricsWithoutAnError()
    {
        var factory = new BookFactory(SimpleWordBreaker.Instance, new Logger(LogLevel.Warn, _sink));
        Assert.Equal("book", factory.Id);
        Assert.Equal(CompositionKind.Book.Id(), factory.Id);
        using var layer = factory.Create();
        layer.CreateResources(_stage.Dc, _stage.DWrite, new Vector2(Width, Height), 1);
        var words = new[] { "turn", "the", "page", "slowly" }
            .Select((text, i) => new LyricWord(text + (i < 3 ? " " : ""), 1 + i * 0.5, 1.45 + i * 0.5)).ToList();
        var line = new LyricLine
        {
            Start = 1, End = 4, Text = string.Concat(words.Select(w => w.Text)), WordTimed = true, Words = words,
        };
        var scene = new SceneSnapshot
        {
            Title = "Book", Artist = "Test",
            Lyrics = new LyricResult.Synced([line], new LyricProvenance("Word-by-word", "Test")),
            Palette = Fixtures.Night,
        };
        _stage.Render(layer, scene, 0, 100, 1, Fixtures.Night.Base);
        var blank = _stage.Pixels();
        _stage.Render(layer, scene, 2.6, 102.6, 1, Fixtures.Night.Base);
        var drawn = _stage.Pixels();
        var changed = 0;
        for (var i = 0; i < drawn.Length; i += 4)
            if (Math.Abs(drawn[i] - blank[i]) + Math.Abs(drawn[i + 1] - blank[i + 1]) + Math.Abs(drawn[i + 2] - blank[i + 2]) > 30) changed++;
        Assert.True(changed > 200, $"only {changed} pixels drawn");
        Assert.Empty(_sink.Entries);
    }
}
