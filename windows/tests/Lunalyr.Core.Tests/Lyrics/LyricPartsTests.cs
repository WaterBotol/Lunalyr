using Lunalyr.Core.Lyrics;
using Lunalyr.Core.Lyrics.Parsing;
using Lunalyr.Core.Lyrics.Sources;
using Lunalyr.Core.Lyrics.Storage;
using Lunalyr.Core.Tests.Lyrics.Ranking;
using TempFolder = Lunalyr.Core.Tests.Lyrics.Ranking.TempFolder;
using Lunalyr.Core.Tests.Lyrics.Sources;

namespace Lunalyr.Core.Tests.Lyrics;

/// <summary>
/// Duet parts from the lyrics' own singer marks (TTML <c>ttm:agent</c>, Lyrics+'s singer): the first seven tests of the
/// Mac's KaraokeLyricsRound3Tests.swift, which are the parsing unit's (cd3d983). The rest of that file (duet colours,
/// readings, voice-lit) is the karaoke lyrics package's.
/// </summary>
public sealed class LyricPartsTests : IDisposable
{
    private readonly TempFolder _folder = new();

    public void Dispose() => _folder.Dispose();

    private static string Ttml(string body, string agents) =>
        "<tt xmlns=\"http://www.w3.org/ns/ttml\" xmlns:itunes=\"http://music.apple.com/lyric-ttml-internal\" "
        + "xmlns:ttm=\"http://www.w3.org/ns/ttml#metadata\" itunes:timing=\"Word\" xml:lang=\"en\"><head><metadata>"
        + agents + "</metadata></head><body dur=\"1:00.000\">" + body + "</body></tt>";

    private static string Paragraph(string text, int start, string? agent)
    {
        var attribute = agent is null ? "" : $" ttm:agent=\"{agent}\"";
        return $"<p begin=\"{start}\" end=\"{start + 2}\"{attribute}><span begin=\"{start}\" end=\"{start + 1}\">{text}</span></p>";
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testAppleAgentsBecomeMainDuetAndBothParts
    [Fact]
    public void AppleAgentsBecomeMainDuetAndBothParts()
    {
        var xml = Ttml(
            "<div begin=\"0\" end=\"60\">" + Paragraph("One", 1, "v1") + Paragraph("Two", 4, "v2")
            + Paragraph("Both", 7, "v1000") + Paragraph("Again", 10, "v1") + "</div>",
            """<ttm:agent type="person" xml:id="v1"/><ttm:agent type="person" xml:id="v2"/><ttm:agent type="group" xml:id="v1000"/>""");
        var lines = TtmlParser.Parse(xml, 60);
        Assert.Equal(["One", "Two", "Both", "Again"], lines.Select(line => line.Text));
        Assert.Equal([LyricPart.Main, LyricPart.Duet, LyricPart.Both, LyricPart.Main], lines.Select(line => line.Part));
        Assert.True(LyricParts.HasParts(lines));
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testOneSingerIsNoParts
    [Fact]
    public void OneSingerIsNoParts()
    {
        var xml = Ttml("<div>" + Paragraph("One", 1, "v1") + Paragraph("Two", 4, "v1") + "</div>",
            """<ttm:agent type="person" xml:id="v1"/>""");
        var lines = TtmlParser.Parse(xml, 60);
        Assert.Equal([null, null], lines.Select(line => line.Part));
        Assert.False(LyricParts.HasParts(lines));
        // No agents at all, as most sources: no parts.
        var plain = TtmlParser.Parse(Ttml("<div>" + Paragraph("One", 1, null) + "</div>", ""), 60);
        Assert.Equal([null], plain.Select(line => line.Part));
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testTheFirstDeclaredPersonIsMainEvenWhenTheOtherSingsFirst
    [Fact]
    public void TheFirstDeclaredPersonIsMainEvenWhenTheOtherSingsFirst()
    {
        var xml = Ttml("<div>" + Paragraph("Her", 1, "v2") + Paragraph("Him", 4, "v1") + "</div>",
            """<ttm:agent type="person" xml:id="v1"/><ttm:agent type="person" xml:id="v2"/>""");
        Assert.Equal([LyricPart.Duet, LyricPart.Main], TtmlParser.Parse(xml, 60).Select(line => line.Part));
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testADivsAgentReachesItsLinesAndAnUndeclaredGroupIsBoth
    [Fact]
    public void ADivsAgentReachesItsLinesAndAnUndeclaredGroupIsBoth()
    {
        var xml = Ttml(
            "<div begin=\"0\" end=\"6\" ttm:agent=\"v1\">" + Paragraph("One", 1, null) + "</div>"
            + "<div begin=\"6\" end=\"20\" ttm:agent=\"v2\">" + Paragraph("Two", 7, null) + Paragraph("All", 10, "v1000") + "</div>",
            "");
        Assert.Equal([LyricPart.Main, LyricPart.Duet, LyricPart.Both], TtmlParser.Parse(xml, 60).Select(line => line.Part));
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testPartsByTheDeclaredTypeNotTheName
    [Fact]
    public void PartsByTheDeclaredTypeNotTheName()
    {
        var parts = LyricParts.Parts(["lead", "crowd", "guest", null],
            [new("lead", "person"), new("crowd", "group"), new("guest", "person")]);
        Assert.Equal([LyricPart.Main, LyricPart.Both, LyricPart.Duet, null], parts);
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testAPartLessCacheStillDecodesAndPartsRoundTrip (through the saved
    // lyrics files, Windows' cache of a line)
    [Fact]
    public void APartLessCacheStillDecodesAndPartsRoundTrip()
    {
        var saved = new SavedLyrics(_folder.Path, new FakeClock());
        Directory.CreateDirectory(_folder.Path);
        const string old = """
            {"result":{"kind":"synced","precision":"Line by line","source":"LRCLIB","lines":[{"start":1,"end":2,"text":"Hi","words":[],"isInstrumental":false,"wordTimed":false}]},"storedAt":"2026-11-01T00:00:00+00:00"}
            """;
        File.WriteAllText(Path.Combine(_folder.Path, SavedLyrics.FileName("old", pin: true)), old);
        var decoded = Assert.IsType<LyricResult.Synced>(saved.Read("old", pin: true));
        Assert.Null(decoded.Lines[0].Part);
        var duet = decoded with { Lines = [decoded.Lines[0] with { Part = LyricPart.Both }] };
        Assert.True(saved.Save(duet, "duet", pin: true));
        var again = Assert.IsType<LyricResult.Synced>(saved.Read("duet", pin: true));
        Assert.Equal(LyricPart.Both, again.Lines[0].Part);
        Assert.True(saved.Save(decoded, "plain", pin: true));
        Assert.DoesNotContain("part", File.ReadAllText(Path.Combine(_folder.Path, SavedLyrics.FileName("plain", pin: true))),
            StringComparison.Ordinal); // a line without a part writes none
        // Every part's saved name round-trips; one this version doesn't know is none.
        foreach (var part in new[] { LyricPart.Main, LyricPart.Duet, LyricPart.Both })
            Assert.Equal(part, LyricParts.FromRawValue(part.RawValue()));
        Assert.Null(LyricParts.FromRawValue("trio"));
    }

    // Ported from KaraokeLyricsRound3Tests.swift: testLyricsPlusSingersBecomeParts (the node's reply through the source
    // and the parser; the Mac's provider does both)
    [Fact]
    public async Task LyricsPlusSingersBecomeParts()
    {
        const string body = """
            {"type":"Line","metadata":{"source":"Apple","agents":{"v2":{"type":"person"},"v1":{"type":"person"},"v1000":{"type":"group"}}},
            "lyrics":[{"time":1000,"duration":1500,"text":"Mine","element":{"key":"L1","singer":"v1"}},
            {"time":3000,"duration":1500,"text":"Yours","element":{"key":"L2","singer":"v2"}},
            {"time":5000,"duration":1500,"text":"Ours","element":{"key":"L3","singer":"v1000"}},
            {"time":7000,"duration":1500,"text":"Odd","element":"not an object"}]}
            """;
        var handler = new FixtureHandler().Set("kpoe-parts.lyricsplus.test/v2/lyrics/get", Reply.Text(200, body));
        var source = new LyricsPlusSource(handler.Client(), new LyricsPlusOptions
        {
            Hosts = ["https://kpoe-parts.lyricsplus.test"],
            RequestTimeout = TimeSpan.FromSeconds(4),
        });
        var raw = await source.FetchAsync(new LyricQuery("Song", "Artist", null, 60), TestContext.Current.CancellationToken);
        Assert.NotNull(raw);
        var hit = Assert.IsType<LyricResult.Synced>(LyricParser.Parse(raw));
        Assert.Equal(["Mine", "Yours", "Ours", "Odd"], hit.Lines.Select(line => line.Text));
        Assert.Equal([LyricPart.Main, LyricPart.Duet, LyricPart.Both, null], hit.Lines.Select(line => line.Part));
    }

    // Windows' own: the agents Lyrics+ lists are taken in their natural order, as the Mac's localizedStandardCompare.
    [Fact]
    public void AgentIdsSortNaturally()
    {
        List<string> ids = ["v1000", "v10", "v2", "v1", "V3"];
        ids.Sort(LyricParts.NaturalCompare);
        Assert.Equal(["v1", "v2", "V3", "v10", "v1000"], ids);
    }

    // Windows' own: an agents list of another shape declares nobody (as the Mac's failed decode), an empty singer is none,
    // and neither fails the reply.
    [Fact]
    public void AnAgentsListOfAnotherShapeIsNoneAndNeverFailsTheReply()
    {
        const string body = """
            {"type":"Line","metadata":{"source":"Apple","agents":{"v1":"person"}},
            "lyrics":[{"time":1000,"duration":1500,"text":"Mine","element":{"singer":"v1"}},
            {"time":3000,"duration":1500,"text":"Yours","element":{"singer":"v2"}},
            {"time":5000,"duration":1500,"text":"Nobody","element":{"singer":""}}]}
            """;
        var hit = KPoeJsonParser.Parse(body);
        Assert.NotNull(hit);
        // Undeclared people: the first to sing is the main part.
        Assert.Equal([LyricPart.Main, LyricPart.Duet, null], hit.Lines.Select(line => line.Part));
    }
}
