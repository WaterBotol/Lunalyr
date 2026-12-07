// The tray panel's karaoke rows (the Mac's MenuBarKaraokeRows, MenuBarKaraoke.swift, Test Builds 180–191). Windows' own
// tests: the Mac checks its panel by snapshot (MenuBarSnapshots), which has no counterpart here.

using Lunalyr.Core.Compositions;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

public sealed class KaraokePanelTests
{
    private sealed class FakeMics : IKaraokeMicrophones
    {
        public string Value => "USB Mic";
        public string? ScoringCaption { get; init; }
        public List<string> Chosen { get; } = [];
        public IReadOnlyList<KaraokeMenuItem> MenuItems() => [new("usb#0", "USB Mic", true)];
        public void Choose(string id) => Chosen.Add(id);
        public event EventHandler? Changed { add { } remove { } }
    }

    private sealed class FakeScreen : IKaraokeFullScreen
    {
        public KaraokeDisplay? Raised { get; init; }
        public IReadOnlyList<KaraokeDisplay> Displays() => [new("d1", "DELL U2720Q"), new("d2", "Built-in Display")];
        public void Choose(string? displayId) { }
        public event EventHandler? Changed { add { } remove { } }
    }

    private static readonly AppSettings On = new AppSettings { Karaoke = true }.Normalized();

    private static IReadOnlyList<string> Ids(IReadOnlyList<KaraokeRow> rows) => [.. rows.Select(r => r.Id)];

    [Fact]
    public void TheRowsAreTheMacsInItsOrder()
    {
        var rows = KaraokePanel.Rows(On, new KaraokePanelSources());
        Assert.Equal(["layout", "font", "readings", "title", "background", "scoring"], Ids(rows));
        // Readings: nothing picked, so Settings' readings decide (on as shipped).
        Assert.Equal(["Stage", "Karaoke", "Romanisation", "Intro, then corner", "Music Video"], rows.Take(5).Select(r => r.Value));
        Assert.False(rows[5].IsOn);
        // With the parts there: Full screen after Background, Microphones (and its notes) while scoring, Controls last.
        var all = KaraokePanel.Rows(On with { KaraokeScoring = true }, new KaraokePanelSources
        {
            Screen = new FakeScreen { Raised = new KaraokeDisplay("d1", "DELL U2720Q") },
            Microphones = new FakeMics { ScoringCaption = "Sing to start scoring" },
            HasControls = true,
        });
        Assert.Equal(["layout", "font", "readings", "title", "background", "fullScreen", "fullScreenCaption", "scoring", "microphones",
                      "scoringCaption", "privacy", "controls"], Ids(all));
        Assert.Equal("DELL U2720Q", all[5].Value);
        Assert.Equal(KaraokePanel.FullScreenNote, all[6].Title);
        Assert.True(all[7].IsOn);
        Assert.Equal("USB Mic", all[8].Value);
        Assert.Equal(KaraokePanel.PrivacyLine, all[10].Title);
        Assert.Equal(KaraokePanel.ControlsTitle, all[11].Title);
    }

    [Fact]
    public void MicrophonesShowWhileScoringOrHearingMics()
    {
        var sources = new KaraokePanelSources { Microphones = new FakeMics() };
        Assert.DoesNotContain("microphones", Ids(KaraokePanel.Rows(On, sources)));
        Assert.Contains("microphones", Ids(KaraokePanel.Rows(On with { KaraokeHearMics = true }, sources)));
        // Scoring's caption only while scoring.
        var hearing = KaraokePanel.Rows(On with { KaraokeHearMics = true }, new KaraokePanelSources { Microphones = new FakeMics { ScoringCaption = "x" } });
        Assert.DoesNotContain("scoringCaption", Ids(hearing));
        Assert.Contains("privacy", Ids(hearing));
    }

    [Fact]
    public void LayoutOffersTheLooksThisBuildDraws()
    {
        var items = KaraokePanel.LayoutItems(On with { KaraokeLook = "band" });
        Assert.Equal(["Stage", "Neon", "Band", "Scroll"], items.Select(i => i.Title));
        Assert.Equal("band", Assert.Single(items, i => i.Checked).Id);
        var chosen = KaraokePanel.Choose(On, KaraokePanel.LayoutRow, "scroll", new KaraokePanelSources());
        Assert.Equal(KaraokeLook.Scroll, chosen.Settings!.KaraokeLookChoice);
    }

    [Fact]
    public void FontSwitchesBetweenTheRoundedFaceAndTheLyricFont()
    {
        var items = KaraokePanel.FontItems(On);
        Assert.Equal([KaraokePanel.FontRounded, KaraokePanel.FontLyric], items.Select(i => i.Title));
        Assert.True(items[0].Checked);
        var lyric = KaraokePanel.Choose(On, KaraokePanel.FontRow, "lyric", new KaraokePanelSources()).Settings!;
        Assert.True(lyric.KaraokeLyricFont);
        Assert.Equal(KaraokePanel.FontLyric, KaraokePanel.Rows(lyric, new KaraokePanelSources())[1].Value);
        Assert.False(KaraokePanel.Choose(lyric, KaraokePanel.FontRow, "karaoke", new KaraokePanelSources()).Settings!.KaraokeLyricFont);
    }

    [Fact]
    public void ReadingsChecksTheChoiceInForceAndNamesSettingsLanguage()
    {
        // Nothing picked: Settings' readings decide (on as shipped).
        var items = KaraokePanel.ReadingsItems(On);
        Assert.Equal("romanisation", Assert.Single(items, i => i.Checked).Id);
        Assert.Equal(KaraokeChoices.ReadingsFootnote, items[^1].Title);
        Assert.Equal(KaraokeMenuItemKind.Header, items[^1].Kind);
        var both = KaraokePanel.Choose(On, KaraokePanel.ReadingsRow, "both", new KaraokePanelSources()).Settings!;
        Assert.Equal(KaraokeReadingsMode.Both, both.KaraokeReadingsInForce);
        Assert.Equal("Both", KaraokePanel.Rows(both, new KaraokePanelSources())[2].Value);
    }

    [Fact]
    public void TheCornerCanBePickedOnlyForAModeWithACorner()
    {
        var items = KaraokePanel.TitleItems(On);
        Assert.Equal(["Intro, then corner", "Intro only", "Corner only", "Off"], items.Take(4).Select(i => i.Title));
        Assert.Equal(["Corner: Top Left", "Corner: Top Right"], items.Skip(5).Select(i => i.Title));
        Assert.All(items.Skip(5), i => Assert.True(i.Enabled));
        var introOnly = KaraokePanel.Choose(On, KaraokePanel.TitleRow, "introOnly", new KaraokePanelSources()).Settings!;
        Assert.Equal(KaraokeTitleMode.IntroOnly, introOnly.KaraokeTitleChoice);
        Assert.All(KaraokePanel.TitleItems(introOnly).Skip(5), i => Assert.False(i.Enabled));
        Assert.Null(KaraokePanel.Choose(introOnly, KaraokePanel.TitleRow, "corner.topTrailing", new KaraokePanelSources()).Settings);
        var right = KaraokePanel.Choose(On, KaraokePanel.TitleRow, "corner.topTrailing", new KaraokePanelSources()).Settings!;
        Assert.Equal(KaraokeTitleCorner.TopTrailing, right.KaraokeCornerChoice);
    }

    [Fact]
    public void BackgroundPicksAFolderBeforePlayingMyVideos()
    {
        var items = KaraokePanel.BackgroundItems(On);
        Assert.Equal(["Music Video, Else Dramas", "Dramas", "Scene Only", "My Videos", "My Wallpaper"], items.Take(5).Select(i => i.Title));
        Assert.Equal("Choose Video Folder…", items[^1].Title);
        Assert.Contains(items, i => i.Id == "scene.aurora");
        // No usable folder: pick one first; with one, play it.
        var none = new KaraokePanelSources { FolderUsable = _ => false };
        Assert.True(KaraokePanel.Choose(On, KaraokePanel.BackgroundRow, "myVideos", none).PickFolder);
        var usable = new KaraokePanelSources { FolderUsable = _ => true };
        var videos = KaraokePanel.Choose(On with { KaraokeVideoFolder = @"C:\Videos\Karaoke" }, KaraokePanel.BackgroundRow, "myVideos", usable).Settings!;
        Assert.Equal(KaraokeBackground.MyVideos, videos.KaraokeBackgroundChoice);
        Assert.Equal("Karaoke", KaraokePanel.BackgroundValue(videos));
        Assert.True(KaraokePanel.Choose(On, KaraokePanel.BackgroundRow, KaraokePanel.FolderItem, usable).PickFolder);
        var picked = KaraokePanel.WithVideoFolder(On, @"D:\Clips");
        Assert.Equal((@"D:\Clips", KaraokeBackground.MyVideos), (picked.KaraokeVideoFolder, picked.KaraokeBackgroundChoice));
        // A scene is kept as the scene, and named as Background's value while it is the background.
        var rain = KaraokePanel.Choose(On with { KaraokeBackground = "scene" }, KaraokePanel.BackgroundRow, "scene.rain", usable).Settings!;
        Assert.Equal(KaraokeScene.Rain, rain.KaraokeSceneChoice);
        Assert.Equal(KaraokeScene.Rain.Title(), KaraokePanel.BackgroundValue(rain));
        Assert.Equal("My Wallpaper", KaraokePanel.BackgroundValue(On with { KaraokeBackground = "wallpaper" }));
    }

    [Fact]
    public void FullScreenListsOffThenEachDisplay()
    {
        var items = KaraokePanel.FullScreenItems(On with { KaraokeScreen = "d2" }, new FakeScreen().Displays());
        Assert.Equal(["Off", "", "DELL U2720Q", "Built-in Display"], items.Select(i => i.Title));
        Assert.Equal("d2", Assert.Single(items, i => i.Checked).Id);
        Assert.True(KaraokePanel.FullScreenItems(On, []).Single(i => i.Checked).Id == KaraokePanel.OffItem);
        // Nothing raised: the row says Off and has no note.
        var rows = KaraokePanel.Rows(On, new KaraokePanelSources { Screen = new FakeScreen() });
        Assert.Equal("Off", rows.Single(r => r.Id == "fullScreen").Value);
        Assert.DoesNotContain("fullScreenCaption", Ids(rows));
    }

    [Fact]
    public void ScoringSwitchesOnAndOff()
    {
        var on = KaraokePanel.Choose(On, KaraokePanel.ScoringRow, "on", new KaraokePanelSources()).Settings!;
        Assert.True(on.KaraokeScoring);
        Assert.False(KaraokePanel.Choose(on, KaraokePanel.ScoringRow, "off", new KaraokePanelSources()).Settings!.KaraokeScoring);
    }
}
