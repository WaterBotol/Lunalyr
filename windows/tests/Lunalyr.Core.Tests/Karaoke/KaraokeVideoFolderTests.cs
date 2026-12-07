// Karaoke mode's "My Videos" folder and the scenes' clock, ported from the Mac's KaraokeScenesTests.swift (ccc0e20,
// 8685563). No media is played here: the folder tests use empty files in a temp folder, and no player is made. The
// scenes' pixel tests are in Lunalyr.Render.Tests (KaraokeScenesTests).

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.Backdrop;

namespace Lunalyr.Core.Tests.Karaoke;

public sealed class KaraokeVideoFolderTests : IDisposable
{
    private readonly List<string> _folders = [];

    public void Dispose()
    {
        foreach (var folder in _folders)
        {
            try
            {
                Directory.Delete(folder, true);
            }
            catch (IOException)
            {
            }
        }
    }

    private string Folder(string[] names, string[]? directories = null)
    {
        var path = Path.Combine(Path.GetTempPath(), "karaoke-videos-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(path);
        _folders.Add(path);
        foreach (var name in names) File.WriteAllBytes(Path.Combine(path, name), []);
        foreach (var name in directories ?? []) Directory.CreateDirectory(Path.Combine(path, name));
        return path;
    }

    [Fact]
    public void TheFolderListsItsVideosOnlySortedByName()
    {
        // Ported from KaraokeScenesTests.swift: testTheFolderListsItsVideosOnlySortedByName
        var folder = Folder(["b.mov", "notes.txt", "a10.mp4", "a2.mp4", "C.M4V", ".hidden.mp4", "cover.jpg", "song.mp3", "clip.MP4"],
            ["folder.mp4", "inside"]);
        File.WriteAllBytes(Path.Combine(folder, "inside", "deep.mp4"), []);
        var names = KaraokeVideoFolder.Videos(folder).Select(Path.GetFileName);
        Assert.Equal(["a2.mp4", "a10.mp4", "b.mov", "C.M4V", "clip.MP4"], names);
    }

    [Fact]
    public void AFileMarkedHiddenIsSkipped()
    {
        // Windows' own hidden files (the Mac's isHidden): not only names starting with a dot.
        var folder = Folder(["shown.mp4", "secret.mp4"]);
        var secret = Path.Combine(folder, "secret.mp4");
        File.SetAttributes(secret, File.GetAttributes(secret) | FileAttributes.Hidden);
        Assert.Equal(["shown.mp4"], KaraokeVideoFolder.Videos(folder).Select(Path.GetFileName));
    }

    [Fact]
    public void AnEmptyOrMissingFolderIsNotUsable()
    {
        // Ported from KaraokeScenesTests.swift: testAnEmptyOrMissingFolderIsNotUsable
        Assert.False(KaraokeVideoFolder.IsUsable(null));
        Assert.False(KaraokeVideoFolder.IsUsable(Folder(["readme.txt"])));
        var missing = Path.Combine(Path.GetTempPath(), "no-such-" + Guid.NewGuid().ToString("N"));
        Assert.False(KaraokeVideoFolder.IsUsable(missing));
        Assert.Empty(KaraokeVideoFolder.Videos(missing));
        Assert.True(KaraokeVideoFolder.IsUsable(Folder(["one.mov"])));
    }

    [Fact]
    public void EachPassPlaysEveryVideoOnceShuffledAndNeverRepeatsAcrossTheSeam()
    {
        // Ported from KaraokeScenesTests.swift: testEachPassPlaysEveryVideoOnceShuffledAndNeverRepeatsAcrossTheSeam
        var videos = Enumerable.Range(1, 6).Select(i => $@"C:\videos\clip{i}.mp4").ToArray();
        var random = new Random(7);
        string? last = null;
        var orders = new HashSet<string>();
        for (var i = 0; i < 200; i++)
        {
            var pass = KaraokeVideoFolder.Order(videos, last, random);
            Assert.Equal(videos.ToHashSet(), pass.ToHashSet());
            Assert.Equal(videos.Length, pass.Count);
            if (last is not null) Assert.NotEqual(last, pass[0]);
            last = pass[^1];
            orders.Add(string.Join('|', pass));
        }
        Assert.True(orders.Count > 100, "the order changes from pass to pass");
        // One video loops on its own; none gives nothing.
        Assert.Equal([videos[0]], KaraokeVideoFolder.Order([videos[0]], videos[0], random));
        Assert.Empty(KaraokeVideoFolder.Order([], null, random));
    }

    // ---- The scenes' clock ----

    [Fact]
    public void LoopPhaseStaysInItsRangeForAnyTime()
    {
        // Ported from KaraokeScenesTests.swift: testLoopPhaseStaysInItsRangeForAnyTime
        foreach (var t in new[] { -90.0, -1e-9, 0, 59.999, 60, 1e7, double.PositiveInfinity, double.NaN })
        {
            var u = KaraokeScenes.LoopPhase(KaraokeScene.Rain, t);
            Assert.True(u >= 0 && u < 1, $"{t} → {u}");
        }
    }

    [Fact]
    public void ReduceMotionSlowsTimeToATenth()
    {
        // Ported from KaraokeScenesTests.swift: testReduceMotionSlowsTimeToATenth (the clock; the pictures are Render's)
        Assert.Equal(5, KaraokeScenes.SceneTime(50, reduceMotion: true), 12);
        Assert.Equal(KaraokeScenes.LoopPhase(KaraokeScene.Sea, 7.7), KaraokeScenes.LoopPhase(KaraokeScene.Sea, 77, reduceMotion: true), 9);
    }

    [Fact]
    public void EverySceneMovesAndRepeatsAfterItsPeriod()
    {
        foreach (var scene in KaraokeChoices.Scenes)
        {
            Assert.True(KaraokeScenes.Moves(scene));
            Assert.Equal(scene == KaraokeScene.City ? 240 : 60, KaraokeScenes.Period(scene));
        }
    }

    [Fact]
    public void TheErrorFunctionIsCloseEnough()
    {
        Assert.Equal(0, KaraokeScenes.Erf(0), 7);
        Assert.Equal(0.8427007929, KaraokeScenes.Erf(1), 6);
        Assert.Equal(-0.8427007929, KaraokeScenes.Erf(-1), 6);
        Assert.Equal(0.9953222650, KaraokeScenes.Erf(2), 6);
    }
}
