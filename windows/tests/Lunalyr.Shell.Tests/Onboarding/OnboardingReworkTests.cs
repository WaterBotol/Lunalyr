using Lunalyr.Core.Compositions;
using Lunalyr.Core.Extras;
using Lunalyr.Core.Lyrics;
using Lunalyr.Core.MusicVideo;
using Lunalyr.Shell.Cards;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Onboarding;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests.Onboarding;

/// <summary>
/// The welcome rebuilt as the Mac's "Stage" (Test Build 203: seven dark steps over recordings of the app), its glass logo
/// opening and recordings, and the Settings loader: WelcomeTests.swift's tests of the steps, WelcomeGlassTests.swift and
/// SettingsLoaderTests.swift, with the same inputs and expected values. Nothing is played: the media are checked by
/// reading their files.
/// </summary>
public sealed class OnboardingReworkTests
{
    // ---- The steps ----

    // Ported from WelcomeTests.swift: testTheNewStepsSayWhatIsSentAndWhere
    // (the Mac's library videos are Windows' video file chosen for a song, so the line says "needs nothing sent".)
    [Fact]
    public void TheNewStepsSayWhatIsSentAndWhere()
    {
        Assert.StartsWith("Off by default", OnboardingCopy.YouTubePrivacy);
        Assert.Contains("title and artist are sent to YouTube", OnboardingCopy.YouTubePrivacy);
        Assert.Contains("needs nothing sent", OnboardingCopy.VideoWallpaperCaption);
        Assert.StartsWith("Off by default", OnboardingCopy.DiscordPrivacy);
        Assert.Contains("only to the Discord app on this PC", OnboardingCopy.DiscordPrivacy);
        Assert.Contains("clears when playback stops", OnboardingCopy.DiscordPrivacy);
        Assert.Contains("Apple", OnboardingCopy.DiscordPrivacy); // the cover lookup is named
        Assert.Equal(["Fill the screen", "Show the whole video", "Whole video, ambient glow"], MusicVideoFramings.All.Select(f => f.Title()));
        Assert.Equal("Custom Mix picks a layout to suit each song.", OnboardingCopy.LayoutCaption(null));
        Assert.Equal("Custom Mix picks a layout to suit each song.", OnboardingCopy.LayoutCaption("automatic"));
        Assert.Equal(SettingsCopy.Layouts.Single(l => l.Value == "hinge").Detail, OnboardingCopy.LayoutCaption("hinge"));
        Assert.Equal(["Wallpaper", "Layout", "Typeface", "Video"], OnboardingSteps.LookParts.Select(p => p.Title()));
        // Sentence case, no periods in titles.
        foreach (var step in OnboardingSteps.All)
        {
            Assert.False(step.Title().EndsWith('.'), step.Title());
            Assert.NotEqual(step.Title().ToUpperInvariant(), step.Title());
        }
    }

    // Ported from WelcomeTests.swift: testTheNewSwitchesAreBoundToTheirSettings
    // (Windows' settings are one record saved by the store: the Discord key's round trip is SettingsAndOptionsTests'.)
    [Fact]
    public void TheNewSwitchesAreBoundToTheirSettings()
    {
        var settings = new AppSettings();
        Assert.False(settings.DiscordPresence); // off by default
        Assert.True((settings with { DiscordPresence = true }).Normalized().DiscordPresence);
        Assert.False(settings.MusicVideoOnline); // searching YouTube is off by default

        var pattern = settings with { BackgroundMode = "pattern" };
        Assert.NotEqual("musicVideo", pattern.BackgroundMode);
        var on = OnboardingCopy.WithVideoWallpaper(pattern, on: true);
        Assert.Equal("musicVideo", on.BackgroundMode);
        var off = OnboardingCopy.WithVideoWallpaper(on, on: false);
        Assert.Equal("pattern", off.BackgroundMode); // back to the look chosen before
        Assert.Same(pattern, OnboardingCopy.WithVideoWallpaper(pattern, on: false)); // off while off changes nothing
        Assert.Same(on, OnboardingCopy.WithVideoWallpaper(on, on: true));
        var whole = settings with { MusicVideoFraming = MusicVideoFraming.Whole.Value() };
        Assert.Equal(MusicVideoFraming.Whole, whole.YouTubeFraming);
    }

    // Ported from WelcomeTests.swift: testTheLookStepShowsTheLayoutInUse
    // (Windows has no Echo-only rework: its Echo is the same id, so the Mac's case reads the same.)
    [Fact]
    public void TheLookStepShowsTheLayoutInUse()
    {
        Assert.Equal(["portal", "mosaic", "torque", "textMessages"], LayoutChoices.Featured);
        Assert.Equal(LayoutChoices.Featured, LayoutChoices.Shown(null));
        Assert.Equal(LayoutChoices.Featured, LayoutChoices.Shown("automatic")); // Windows' Custom Mix is the Mac's nil
        Assert.Equal(LayoutChoices.Featured, LayoutChoices.Shown("portal"));
        Assert.Equal(["echo", "portal", "mosaic", "textMessages"], LayoutChoices.Shown("echo")); // the one in use leads; Text messages stays
        Assert.Equal(LayoutChoices.AllCount - LayoutChoices.Featured.Count, LayoutChoices.More(LayoutChoices.Featured)); // the rest, Custom Mix aside
        Assert.Equal(0, LayoutThumbnail.Time(0));
        Assert.Equal(1, LayoutThumbnail.Time(LayoutThumbnail.Cycle + 1), 4);
        Assert.Equal(LayoutThumbnail.Held, LayoutThumbnail.Time(LayoutThumbnail.Cycle * LayoutThumbnail.Plays + 1));
        Assert.Equal(LayoutThumbnail.SampleLines.SelectMany(l => l).Count(), LayoutThumbnail.Words.Count);

        var flow = new OnboardingFlow(firstRun: true, OnboardingStep.Look);
        Assert.Equal(OnboardingLookPart.Wallpaper, flow.LookPart);
        flow.LookPart = OnboardingLookPart.Typeface;
        flow.Advance();
        flow.Back();
        Assert.Equal(OnboardingLookPart.Typeface, flow.LookPart); // Back returns to the part that was showing
    }

    // ---- Windows' own, for the layouts ----

    [Fact]
    public void TheLayoutsFeaturedAreRealAndTheRestAreCounted()
    {
        Assert.All(LayoutChoices.Featured, id => Assert.Contains(id, AppSettings.Compositions));
        Assert.Equal(14, LayoutChoices.AllCount); // Road, Text messages and Book are the last three
        Assert.Equal("10 more in Settings", OnboardingCopy.MoreLayouts(LayoutChoices.More(LayoutChoices.Featured)));
        Assert.Equal(LayoutChoices.Featured, LayoutChoices.Shown("no-such-layout")); // an unknown id leads nothing
    }

    /// <summary>Road and Book, the Mac's revision 3 layouts, have tiles: in use, each leads the look step's row.</summary>
    [Fact]
    public void RoadAndBookLeadTheLayoutsWhenInUse()
    {
        foreach (var layout in new[] { "road", "book" })
        {
            var shown = LayoutChoices.Shown(layout);
            Assert.Equal(layout, shown[0]);
            Assert.Equal([layout, "portal", "mosaic", "textMessages"], shown);
            Assert.Contains(SettingsCopy.Layouts, l => l.Value == layout); // a title and a line for its tile
            Assert.Equal(LayoutChoices.AllCount - shown.Count, LayoutChoices.More(shown));
        }
    }

    [Fact]
    public void TheSampleLineIsOneWordTimedLine()
    {
        var scene = LayoutThumbnail.Scene();
        var synced = Assert.IsType<LyricResult.Synced>(scene.Lyrics);
        var line = Assert.Single(synced.Lines);
        Assert.Equal("Static on the radio, gold across the bay", line.Text);
        Assert.Equal(1, line.Start, 3);
        Assert.True(LayoutThumbnail.StillTime > LayoutThumbnail.Words[^1].End); // every word sung
        Assert.True(LayoutThumbnail.StillTime < LayoutThumbnail.Held);
        Assert.Null(scene.Title); // no opening title card over the thumbnail
        Assert.True(scene.Style.SizeFraction > Lunalyr.Render.Scene.LyricStyle.Default.SizeFraction); // a small stage, a large line
    }

    // Ported from WelcomeTests.swift: testOnboardingNamesThingsAsTheAppDoes
    // (the Mac's on-device translation row has no Windows counterpart; Windows' translations line is TranslationsCopy's.)
    [Fact]
    public void OnboardingNamesThingsAsTheAppDoes()
    {
        Assert.Contains(KaraokeControlsCopy.Title, OnboardingCopy.Karaoke);
        Assert.StartsWith(LyricCardCopy.OpenTitle, OnboardingCopy.Cards);
        Assert.Equal(ExtrasCopy.TrayTitle, OnboardingCopy.TrayLineTitle);
        Assert.Equal(TranslationsCopy.Onboarding, OnboardingCopy.Translations);
        Assert.Equal(["Stage", "Neon"], OnboardingCopy.KaraokeRecorded.Select(l => l.Title()));
        foreach (var look in Enum.GetValues<KaraokeLook>().Where(l => !OnboardingCopy.KaraokeRecorded.Contains(l)))
            Assert.Contains(look.Title(), OnboardingCopy.KaraokeOtherLooks);
        Assert.Equal(OnboardingClip.KaraokeStage, OnboardingClips.ForKaraoke(KaraokeLook.Stage));
        Assert.Equal(OnboardingClip.KaraokeNeon, OnboardingClips.ForKaraoke(KaraokeLook.Neon));
        Assert.Contains("tray panel", OnboardingCopy.Karaoke); // Karaoke is turned on in the tray panel, not here
        Assert.DoesNotContain("learn", OnboardingCopy.Karaoke, StringComparison.OrdinalIgnoreCase); // Windows learns no tunes
        Assert.StartsWith("Off by default", OnboardingCopy.DiscordPrivacy);
    }

    // Ported from WelcomeTests.swift: testTheDiscordChoiceWritesTheRealSettings
    // (the Mac's last line, global shortcuts off by default, has no Windows counterpart: they were removed.)
    [Fact]
    public void TheDiscordChoiceWritesTheRealSettings()
    {
        var settings = new AppSettings();
        Assert.Equal(DiscordStatusChoices.All.Count + 1, OnboardingChoices.DiscordChoices.Count);
        Assert.Null(OnboardingChoices.Discord(settings)); // off by default
        var song = OnboardingChoices.WithDiscord(settings, DiscordStatusChoice.Song);
        Assert.True(song.DiscordPresence);
        Assert.Equal(DiscordStatusText.Song.Raw(), song.DiscordStatusText);
        Assert.False(song.DiscordLyric);
        Assert.Equal(DiscordStatusChoice.Song, OnboardingChoices.Discord(song));
        var both = OnboardingChoices.WithDiscord(song, DiscordStatusChoice.SongAndLyric);
        Assert.Equal(DiscordStatusChoice.SongAndLyric, OnboardingChoices.Discord(both));
        var off = OnboardingChoices.WithDiscord(both, null);
        Assert.False(off.DiscordPresence);
        Assert.Null(OnboardingChoices.Discord(off));
        Assert.Equal(both.DiscordStatusText, off.DiscordStatusText); // what it showed is kept for turning it back on
    }

    /// <summary>The Mac's DiscordStatusChoice: the two stored settings read as one choice, and back.</summary>
    [Fact]
    public void TheDiscordChoiceReadsBothStoredSettings()
    {
        Assert.Equal(["Lyric line", "Song and lyric", "Song", "Artist"], DiscordStatusChoices.All.Select(c => c.Title()));
        Assert.Equal(DiscordStatusChoice.Lyric, DiscordStatusChoices.From(DiscordStatusText.Lyric, showsLyric: true));
        Assert.Equal(DiscordStatusChoice.Artist, DiscordStatusChoices.From(DiscordStatusText.Lyric, showsLyric: false)); // as it showed
        Assert.Equal(DiscordStatusChoice.SongAndLyric, DiscordStatusChoices.From(DiscordStatusText.Song, showsLyric: true));
        Assert.Equal(DiscordStatusChoice.Song, DiscordStatusChoices.From(DiscordStatusText.Song, showsLyric: false));
        Assert.Equal(DiscordStatusChoice.Artist, DiscordStatusChoices.From(DiscordStatusText.Artist, showsLyric: true));
        foreach (var choice in DiscordStatusChoices.All)
        {
            foreach (var keeping in new[] { false, true })
            {
                var (text, lyric) = choice.Stored(keeping);
                Assert.Equal(choice, DiscordStatusChoices.From(text, lyric));
            }
        }
        Assert.Equal((DiscordStatusText.Artist, true), DiscordStatusChoice.Artist.Stored(keepingLyric: true)); // the lyric setting kept
    }

    // Ported from WelcomeTests.swift: testOutsideSwitchesWriteOnlyThroughWhatTheyAreGiven
    // (Windows keeps Floating in the settings record, so the Mac's OnboardingSwitch is OnboardingChoices.WithFloating:
    // setting what it already is writes nothing.)
    [Fact]
    public void OutsideSwitchesWriteOnlyThroughWhatTheyAreGiven()
    {
        var settings = new AppSettings();
        Assert.False(settings.IsFloating);
        Assert.Same(settings, OnboardingChoices.WithFloating(settings, on: false));
        var floating = OnboardingChoices.WithFloating(settings, on: true);
        Assert.True(floating.IsFloating);
        Assert.Same(floating, OnboardingChoices.WithFloating(floating, on: true));
        Assert.False(OnboardingChoices.WithFloating(floating, on: false).IsFloating);
    }

    // ---- Recordings and the opening ----

    // Ported from WelcomeTests.swift: testTheRecordingsAreBundledSilentAndSmall
    // (Windows draws its layout tiles and the tray panel rather than shipping stills of them: their part of the sum is
    // nothing.)
    [Fact]
    public void TheRecordingsAreBundledSilentAndSmall()
    {
        long bytes = 0;
        foreach (var clip in OnboardingClips.All)
        {
            var video = AppFile(clip.VideoPath());
            var poster = AppFile(clip.PosterPath());
            Assert.True(File.Exists(video), $"{clip.Resource()}.mp4 is bundled");
            Assert.True(File.Exists(poster), $"{clip.Resource()}.jpg is bundled");
            var movie = Mp4.Read(video);
            Assert.DoesNotContain("soun", movie.Handlers); // no audio track
            Assert.Equal(["vide"], movie.Handlers);
            Assert.True(movie.Duration <= 8.05, $"{clip}: 8 s at most ({movie.Duration:0.00})");
            Assert.True(movie.Width <= 960, clip.ToString());
            Assert.Equal(clip.Aspect(), movie.Width / movie.Height, 2);
            bytes += new FileInfo(video).Length + new FileInfo(poster).Length;
        }
        bytes += new FileInfo(AppFile(OnboardingAssets.DiscordStatus)).Length;
        var glass = AppFile(OnboardingAssets.GlassVideo);
        bytes += new FileInfo(glass).Length;
        Assert.True(bytes <= 6_000_000, $"onboarding's media: {bytes} bytes");
        Assert.DoesNotContain("soun", Mp4.Read(glass).Handlers); // the opening has no audio track either
    }

    /// <summary>The Mac's 7cf6149 deleted the hero and floating recordings; Windows ships neither.</summary>
    [Fact]
    public void TheOldRecordingsAreGone()
    {
        Assert.Equal([OnboardingClip.Welcome, OnboardingClip.KaraokeStage, OnboardingClip.KaraokeNeon, OnboardingClip.Readings], OnboardingClips.All);
        foreach (var old in new[] { "OnboardingHero.jpg", "OnboardingHero.mp4", "OnboardingFloating.mp4", "OnboardingFloating.jpg" })
            Assert.False(File.Exists(AppFile(Path.Combine("Assets", "Onboarding", old))), old);
    }

    // Ported from WelcomeTests.swift: testRecordingsPlayOnlyWhenAllowedAndFillTheirBox
    // (the Mac's default "isUnitTesting" argument has no Windows counterpart: tests pass it.)
    [Fact]
    public void RecordingsPlayOnlyWhenAllowedAndFillTheirBox()
    {
        Assert.True(OnboardingClips.Plays(live: true, reduceMotion: false, windowActive: true, isUnitTesting: false));
        Assert.False(OnboardingClips.Plays(live: true, reduceMotion: true, windowActive: true, isUnitTesting: false));
        Assert.False(OnboardingClips.Plays(live: false, reduceMotion: false, windowActive: true, isUnitTesting: false));
        Assert.False(OnboardingClips.Plays(live: true, reduceMotion: false, windowActive: false, isUnitTesting: false));
        Assert.False(OnboardingClips.Plays(live: true, reduceMotion: false, windowActive: true, isUnitTesting: true));
        foreach (var clip in OnboardingClips.All)
        {
            Assert.True(File.Exists(AppFile(clip.PosterPath())), clip.ToString());
            foreach (var (width, height) in new[] { (392.0, 253.0), (196.0, 64.0), (176.0, 104.0), (640.0, 112.0), (640.0, 340.0) })
            {
                var frame = clip.Frame(width, height);
                Assert.True(frame.X <= 0.001, $"{clip} {width}x{height}");
                Assert.True(frame.Y <= 0.001, $"{clip} {width}x{height}");
                Assert.True(frame.Right >= width - 0.001, $"{clip} {width}x{height}");
                Assert.True(frame.Bottom >= height - 0.001, $"{clip} {width}x{height}");
                Assert.Equal(clip.Aspect(), frame.Width / frame.Height, 3);
            }
        }
    }

    // Ported from WelcomeTests.swift: testTheOpeningPlaysOnceOnTheWelcomeAndFillsHalfTheWindow
    // (the Mac's default "never in the test host" argument is passed explicitly.)
    [Fact]
    public void TheOpeningPlaysOnceOnTheWelcomeAndFillsHalfTheWindow()
    {
        Assert.True(WelcomeGlass.OpensOnIntro(OnboardingStep.Welcome, reduceMotion: false, alreadyPlayed: false, isUnitTesting: false, hasVideo: true));
        Assert.False(WelcomeGlass.OpensOnIntro(OnboardingStep.Music, reduceMotion: false, alreadyPlayed: false, isUnitTesting: false, hasVideo: true));
        Assert.False(WelcomeGlass.OpensOnIntro(OnboardingStep.Welcome, reduceMotion: true, alreadyPlayed: false, isUnitTesting: false, hasVideo: true));
        Assert.False(WelcomeGlass.OpensOnIntro(OnboardingStep.Welcome, reduceMotion: false, alreadyPlayed: true, isUnitTesting: false, hasVideo: true));
        Assert.False(WelcomeGlass.OpensOnIntro(OnboardingStep.Welcome, reduceMotion: false, alreadyPlayed: false, isUnitTesting: false, hasVideo: false));
        Assert.False(WelcomeGlass.OpensOnIntro(OnboardingStep.Welcome, reduceMotion: false, alreadyPlayed: false, isUnitTesting: true, hasVideo: true));
        var (width, height) = (OnboardingCopy.WindowWidth, OnboardingCopy.WindowHeight);
        var side = WelcomeGlass.VideoSide(width, height);
        Assert.True(side <= height);
        Assert.Equal(0.5, side * WelcomeGlass.TileShare / height, 2);
    }

    // Ported from WelcomeGlassTests.swift: testPlaysOncePerLaunchWithMotionAllowedOutsideTests
    [Fact]
    public void PlaysOncePerLaunchWithMotionAllowedOutsideTests()
    {
        Assert.True(WelcomeGlass.ShouldPlay(reduceMotion: false, alreadyPlayed: false, isUnitTesting: false, hasVideo: true));
        Assert.False(WelcomeGlass.ShouldPlay(reduceMotion: true, alreadyPlayed: false, isUnitTesting: false, hasVideo: true)); // straight to the welcome
        Assert.False(WelcomeGlass.ShouldPlay(reduceMotion: false, alreadyPlayed: true, isUnitTesting: false, hasVideo: true)); // Back doesn't replay it
        Assert.False(WelcomeGlass.ShouldPlay(reduceMotion: false, alreadyPlayed: false, isUnitTesting: true, hasVideo: true));
        Assert.False(WelcomeGlass.ShouldPlay(reduceMotion: false, alreadyPlayed: false, isUnitTesting: false, hasVideo: false));
    }

    // Ported from WelcomeGlassTests.swift: testTheBundledVideoIsSilentSquareAndShort
    [Fact]
    public void TheBundledVideoIsSilentSquareAndShort()
    {
        var path = AppFile(OnboardingAssets.GlassVideo);
        Assert.True(File.Exists(path), "WelcomeGlass.mp4 is in the app");
        var movie = Mp4.Read(path);
        Assert.DoesNotContain("soun", movie.Handlers); // no sound track at all
        Assert.Contains("vide", movie.Handlers);
        Assert.Equal(movie.Width, movie.Height); // square
        Assert.True(movie.Duration < 5, "an opening, not a wait");
        Assert.True(new FileInfo(path).Length < 2_000_000, "small enough to ship");
    }

    // Ported from WelcomeTests.swift: testEverySymbolOnboardingNamesExists (the Discord recording's part: SF Symbols have
    // no Windows counterpart to look up, and Windows draws its layout tiles and tray panel instead of shipping stills)
    [Fact]
    public void TheDiscordStatusRecordingIsThere()
    {
        var gif = File.ReadAllBytes(AppFile(OnboardingAssets.DiscordStatus));
        Assert.Equal("GIF8", System.Text.Encoding.ASCII.GetString(gif, 0, 4));
        Assert.Equal(254, gif[6] | gif[7] << 8); // drawn at 2x: 127 points wide
        Assert.True(File.Exists(AppFile(OnboardingAssets.Icon)), "Lunalyr's icon for the guide's picture");
    }

    // ---- The Settings loader ----

    // Ported from SettingsLoaderTests.swift: testShowsOncePerLaunchWithMotionAllowedOutsideTests
    [Fact]
    public void ShowsOncePerLaunchWithMotionAllowedOutsideTests()
    {
        // Every opening, not only the first of a launch (the Mac's 5525d62): having shown already isn't asked at all.
        Assert.True(SettingsLoader.ShouldShow(reduceMotion: false, isUnitTesting: false, hasVideo: true));
        Assert.False(SettingsLoader.ShouldShow(reduceMotion: true, isUnitTesting: false, hasVideo: true));
        Assert.False(SettingsLoader.ShouldShow(reduceMotion: false, isUnitTesting: true, hasVideo: true));
        Assert.False(SettingsLoader.ShouldShow(reduceMotion: false, isUnitTesting: false, hasVideo: false));
    }

    // Ported from SettingsLoaderTests.swift: testNeverAWaitOfItsOwnMaking
    [Fact]
    public void NeverAWaitOfItsOwnMaking()
    {
        Assert.Equal(SettingsLoader.MinimumShown, SettingsLoader.Remaining(0));
        Assert.Equal(SettingsLoader.MinimumShown - 0.5, SettingsLoader.Remaining(0.5), 9);
        Assert.Equal(0, SettingsLoader.Remaining(2)); // a slow build is not held up further
        Assert.True(SettingsLoader.MinimumShown <= 1, "under a second on a fast PC");
        Assert.True(SettingsLoader.Rate > 1, "faster than the welcome");
    }

    [Fact]
    public void QuietChecksSkipTheLoaderUnlessACaptureAsksForIt()
    {
        Assert.True(SettingsLoader.ShouldShow(reduceMotion: false, alreadyShown: false, hasVideo: true, quiet: false, capture: false));
        Assert.False(SettingsLoader.ShouldShow(reduceMotion: false, alreadyShown: false, hasVideo: true, quiet: true, capture: false));
        Assert.False(SettingsLoader.ShouldShow(reduceMotion: true, alreadyShown: false, hasVideo: true, quiet: false, capture: false));
        Assert.True(SettingsLoader.ShouldShow(reduceMotion: true, alreadyShown: false, hasVideo: true, quiet: true, capture: true));
        Assert.False(SettingsLoader.ShouldShow(reduceMotion: false, alreadyShown: true, hasVideo: true, quiet: true, capture: true));
        Assert.False(SettingsLoader.ShouldShow(reduceMotion: false, alreadyShown: false, hasVideo: false, quiet: true, capture: true));
        Assert.Equal(1600 * SettingsLoader.Zoom, SettingsLoader.VideoSide(2000, 1600), 6); // the shorter side, zoomed
    }

    /// <summary>A file the app ships next to Lunalyr.exe, read from the repo's copy (src\Lunalyr.App\…).</summary>
    internal static string AppFile(string relative)
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
        {
            if (File.Exists(Path.Combine(dir.FullName, "Lunalyr.slnx"))) return Path.Combine(dir.FullName, "src", "Lunalyr.App", relative);
        }
        throw new DirectoryNotFoundException("The repo's root (Lunalyr.slnx) wasn't found above the test's folder.");
    }
}
