// Karaoke Controls (U7) without its window: the placement rule, the words and choices, the picks' and effects' edits
// saved in the settings, and Hear mics' and the Cheer pad's services over fakes. No microphone, no output and no real
// settings folder is ever opened: the chains and players here are fakes or silent, and the settings live in a temp folder.

using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.HearMics;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Logging;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;
using Placement = Lunalyr.Shell.Karaoke.KaraokeControlsPlacement;

namespace Lunalyr.Shell.Tests.Karaoke;

public sealed class KaraokeControlsTests
{
    // ---- The window never sits on the raised display ----

    // The Mac's numbers (its y runs up; the rule doesn't care which way): a laptop (1470 × 956, menu bar and Dock) with a
    // TV to its right.
    private static readonly Placement.Screen Laptop = new(new(0, 0, 1470, 956), new(0, 66, 1470, 853));
    private static readonly Placement.Screen Tv = new(new(1470, 0, 1920, 1080), new(1470, 0, 1920, 1080));

    // Ported from KaraokeControlsTests.swift: testAWindowOffTheRaisedDisplayStays
    [Fact]
    public void AWindowOffTheRaisedDisplayStays()
    {
        var window = new KaraokeRect(100, 120, 960, 720);
        Assert.Equal(Placement.Action.Stay, Placement.Place(window, null, [Laptop, Tv])); // nothing raised
        Assert.Equal(Placement.Action.Stay, Placement.Place(window, Tv.Frame, [Laptop, Tv]));
        // Touching the TV's edge is not on it.
        var touching = new KaraokeRect(1470 - 960, 100, 960, 720);
        Assert.Equal(Placement.Action.Stay, Placement.Place(touching, Tv.Frame, [Laptop, Tv]));
    }

    // Ported from KaraokeControlsTests.swift: testAWindowOnTheRaisedDisplayMovesToTheMiddleOfAnother
    [Fact]
    public void AWindowOnTheRaisedDisplayMovesToTheMiddleOfAnother()
    {
        var onTv = new KaraokeRect(1700, 200, 960, 720);
        // Centred on the laptop's visible frame: x 255, y 66 + (853 − 720)/2.
        var middle = Placement.Action.Move(new KaraokeRect(255, 133, 960, 720));
        Assert.Equal(middle, Placement.Place(onTv, Tv.Frame, [Laptop, Tv]));
        // A sliver over the edge counts as on it.
        Assert.Equal(middle, Placement.Place(new KaraokeRect(1470 - 950, 100, 960, 720), Tv.Frame, [Laptop, Tv]));
        // The order of the screens doesn't matter: the TV is never the target.
        Assert.Equal(middle, Placement.Place(onTv, Tv.Frame, [Tv, Laptop]));
    }

    // Ported from KaraokeControlsTests.swift: testTheLaptopRaisedSendsItToTheTV
    [Fact]
    public void TheLaptopRaisedSendsItToTheTv()
    {
        var onLaptop = new KaraokeRect(100, 100, 960, 720);
        Assert.Equal(Placement.Action.Move(new KaraokeRect(1470 + 480, 180, 960, 720)), Placement.Place(onLaptop, Laptop.Frame, [Laptop, Tv]));
    }

    // Ported from KaraokeControlsTests.swift: testAWindowTooBigForTheOtherDisplayShrinksToFit
    [Fact]
    public void AWindowTooBigForTheOtherDisplayShrinksToFit()
    {
        var small = new Placement.Screen(new(-800, 0, 800, 600), new(-800, 0, 800, 575));
        var big = new KaraokeRect(1600, 100, 960, 720);
        // 800 − 40 by 575 − 40, centred.
        Assert.Equal(Placement.Action.Move(new KaraokeRect(-780, 20, 760, 535)), Placement.Place(big, Tv.Frame, [Tv, small]));
    }

    // Ported from KaraokeControlsTests.swift: testWithNoOtherDisplayItIsPutAway
    [Fact]
    public void WithNoOtherDisplayItIsPutAway()
    {
        var window = new KaraokeRect(100, 100, 960, 720);
        Assert.Equal(Placement.Action.Hide, Placement.Place(window, Laptop.Frame, [Laptop]));
        // A mirrored TV is the same display: still nowhere else to go.
        var mirror = new Placement.Screen(Laptop.Frame, Laptop.Visible);
        Assert.Equal(Placement.Action.Hide, Placement.Place(window, Laptop.Frame, [Laptop, mirror]));
        // Full screen over: it comes back where it was.
        Assert.Equal(Placement.Action.Stay, Placement.Place(window, null, [Laptop]));
    }

    // ---- Saved settings ----

    // Ported from KaraokeControlsTests.swift: testHearMicsAndEffectsDefaultToOffAndAreSaved (the settings file for the
    // defaults; "nothing kept" is the entry gone from the saved effects)
    [Fact]
    public async Task HearMicsAndEffectsDefaultToOffAndAreSaved()
    {
        using var temp = new TempFolder();
        var lead = new KaraokeMicPick("usb", Device: "USB Mic");
        var hall = new KaraokeMicEffects(0.7, 0.2, 0.35, KaraokeEffectPreset.Hall);
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            var options = store.Current;
            Assert.False(options.KaraokeHearMics); // off by default
            Assert.Empty(options.KaraokeMicEffects);
            store.Update(s => KaraokeMicEdits.AddMicrophone(s, lead));
            Assert.Equal(KaraokeMicEffects.Fresh, KaraokeMicEdits.EffectsFor(store.Current, lead.Id)); // a new mic is heard at 70 %
            Assert.Equal(0.7, KaraokeMicEffects.Fresh.Volume);
            store.Update(s => KaraokeMicEdits.SetEffects(s with { KaraokeHearMics = true }, lead.Id, hall));
            Assert.True(await store.FlushAsync());
        }
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            var reread = store.Current;
            Assert.True(reread.KaraokeHearMics);
            Assert.Equal(hall, KaraokeMicEdits.EffectsFor(reread, lead.Id));
            Assert.Equal([lead], KaraokeMicEdits.Picks(reread));
            // Turned down to Off: kept, so it stays off.
            store.Update(s => KaraokeMicEdits.SetEffects(s, lead.Id, KaraokeMicEffects.Off));
            Assert.True(await store.FlushAsync());
        }
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            Assert.Equal(KaraokeMicEffects.Off, KaraokeMicEdits.EffectsFor(store.Current, lead.Id));
            // Back to a fresh mic's settings: nothing kept for it.
            store.Update(s => KaraokeMicEdits.SetEffects(s, lead.Id, KaraokeMicEffects.Fresh));
            Assert.Empty(store.Current.KaraokeMicEffects);
        }
    }

    // Ported from KaraokeControlsTests.swift: testRemovingAPickDropsItsEffectsAndRenamesAreTrimmed
    [Fact]
    public void RemovingAPickDropsItsEffectsAndRenamesAreTrimmed()
    {
        var options = new AppSettings();
        var lead = new KaraokeMicPick("usb");
        var alto = new KaraokeMicPick("iface", Channel: 1);
        options = KaraokeMicEdits.AddMicrophone(options, lead);
        options = KaraokeMicEdits.AddMicrophone(options, alto);
        options = KaraokeMicEdits.AddMicrophone(options, new KaraokeMicPick("usb", Name: "again"));
        Assert.Equal(["usb", "iface#1"], KaraokeMicEdits.Picks(options).Select(p => p.Id)); // picked once
        options = KaraokeMicEdits.SetEffects(options, alto.Id, new KaraokeMicEffects(0.5));
        options = KaraokeMicEdits.RenameMicrophone(options, "iface#1", "  Alto ");
        Assert.Equal("Alto", KaraokeMicEdits.Picks(options)[1].Name);
        options = KaraokeMicEdits.RenameMicrophone(options, "iface#1", "   ");
        Assert.Null(KaraokeMicEdits.Picks(options)[1].Name); // blank: back to Mic 2
        options = KaraokeMicEdits.RemoveMicrophone(options, "iface#1");
        Assert.Equal([lead], KaraokeMicEdits.Picks(options));
        Assert.Empty(options.KaraokeMicEffects);
    }

    // Ported from KaraokeCheerTests.swift: testCheerSettingsDefaultToOff (the settings file for the defaults; the Mac's
    // defaults keys, its settings catalogue and "nothing written by reading" have no counterpart here)
    [Fact]
    public async Task CheerSettingsDefaultToOff()
    {
        using var temp = new TempFolder();
        await using (var store = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            Assert.Equal(0, store.Current.KaraokeCheerVolume); // Sound volume is Off until set
            Assert.False(store.Current.KaraokeCheerAuto); // Cheer when a score is 90 or more is off
            store.Update(s => s with { KaraokeCheerVolume = 0.4, KaraokeCheerAuto = true });
            Assert.True(await store.FlushAsync());
        }
        await using (var again = AppSettingsStore.Open(temp.Path, Logger.Null))
        {
            Assert.Equal(0.4, again.Current.KaraokeCheerVolume, 9);
            Assert.True(again.Current.KaraokeCheerAuto);
        }
        Assert.Equal(1, (new AppSettings() with { KaraokeCheerVolume = 7 }).Normalized().KaraokeCheerVolume); // clamped
    }

    // ---- The window's words and choices ----

    // Ported from KaraokeControlsTests.swift: testThePanelsMicrophonesValue (the KaraokeControlsCopy.source half; WP4 ported
    // the microphonesValue half)
    [Fact]
    public void TheMicsSourceLines()
    {
        // A pick saved before device names (the old single mic) reads its device's name while connected.
        var old = new KaraokeMicPick("shure");
        Assert.Equal("Mic 1 · Shure MV7", KaraokeControlsCopy.Source(old, 0, "Shure MV7", connected: true));
        Assert.Equal("Mic 1 · Unknown Microphone (not connected)", KaraokeControlsCopy.Source(old, 0, null, connected: false));
        var alto = new KaraokeMicPick("scarlett", Channel: 1, Device: "Scarlett 4i4");
        Assert.Equal("Mic 2 · Scarlett 4i4 · Input 2 (not connected)", KaraokeControlsCopy.Source(alto, 1, null, connected: false));
    }

    // Ported from KaraokeControlsTests.swift: testScoringCaption ("this Mac" is "this PC")
    [Fact]
    public void ScoringCaption()
    {
        Assert.Equal("Listening to 2 microphones. Nothing is recorded or leaves this PC.",
                     KaraokeControlsCopy.Scoring(on: true, karaoke: true, picks: 2, KaraokeScoringStatus.Listening));
        Assert.Equal("On, but not listening: no microphone is picked.",
                     KaraokeControlsCopy.Scoring(on: true, karaoke: true, picks: 0, KaraokeScoringStatus.NoMicrophone));
        Assert.Equal("Listens to 1 microphone while a song with timed lyrics plays. Nothing is recorded or leaves this PC.",
                     KaraokeControlsCopy.Scoring(on: true, karaoke: true, picks: 1, KaraokeScoringStatus.Waiting));
        Assert.Equal(KaraokeScoringStatus.Denied.Caption, KaraokeControlsCopy.Scoring(on: true, karaoke: true, picks: 1, KaraokeScoringStatus.Denied));
        Assert.StartsWith("Off.", KaraokeControlsCopy.Scoring(on: false, karaoke: true, picks: 1, KaraokeScoringStatus.Off), StringComparison.Ordinal);
        Assert.Equal("Off", KaraokeControlsCopy.Percent(0));
        Assert.Equal(SettingsCopy.Percent(0.7), KaraokeControlsCopy.Percent(0.7));
    }

    // Ported from KaraokeControlsTests.swift: testFullScreenAndBackgroundChoices (displays by id; the choices on the settings)
    [Fact]
    public void FullScreenAndBackgroundChoices()
    {
        var tv = new KaraokeDisplay("tv", "LG TV");
        Assert.Equal("LG TV", KaraokeControlsCopy.FullScreen("tv", [tv]));
        Assert.Equal("Off", KaraokeControlsCopy.FullScreen("tv", [])); // not connected
        Assert.Equal("Off", KaraokeControlsCopy.FullScreen(null, [tv]));
        var options = new AppSettings();
        var sources = new KaraokePanelSources { FolderUsable = _ => false };
        Assert.Equal(KaraokeBackground.MusicVideo.Raw(), KaraokeBackgroundChoices.Current(options));
        options = KaraokeBackgroundChoices.Choose(options, "scene." + KaraokeScene.Aurora.Raw(), sources).Settings!;
        Assert.Equal(KaraokeBackground.Scene, options.KaraokeBackgroundChoice);
        Assert.Equal(KaraokeScene.Aurora, options.KaraokeSceneChoice);
        var current = KaraokeBackgroundChoices.Current(options);
        Assert.Equal("Aurora", KaraokeBackgroundChoices.All(options).Single(c => c.Id == current).Title);
        options = KaraokeBackgroundChoices.Choose(options, KaraokeBackground.Wallpaper.Raw(), sources).Settings!;
        Assert.Equal(KaraokeBackground.Wallpaper.Raw(), KaraokeBackgroundChoices.Current(options));
        Assert.Equal(4 + KaraokeChoices.Scenes.Count, KaraokeBackgroundChoices.All(options).Count);
        // My Videos without a usable folder asks for one first.
        Assert.True(KaraokeBackgroundChoices.Choose(options, KaraokeBackground.MyVideos.Raw(), sources).PickFolder);
    }

    // ---- Sounds: never a real output here ----

    // Ported from KaraokeCheerTests.swift: testTheTestHostNeverGetsARealPlayer (the host's "may make sound" is false in the
    // demo and while PlaybackGuard blocks; then the real maker is never called)
    [Fact]
    public void WithoutSoundAllowedNoRealPlayerOrChainIsMade()
    {
        var made = 0;
        var players = KaraokeAudio.Players(() => false, () =>
        {
            made++;
            return new KaraokeCheerSilentPlayer();
        });
        Assert.IsType<KaraokeCheerSilentPlayer>(players());
        var chains = KaraokeAudio.Chains(() => false, _ =>
        {
            made++;
            return new KaraokeSilentChain();
        });
        Assert.IsType<KaraokeSilentChain>(chains(new KaraokeMicPick("usb")));
        Assert.Equal(0, made);
        // Allowed, the host's own makers are used (here fakes).
        var fake = new KaraokeCheerSilentPlayer();
        Assert.Same(fake, KaraokeAudio.Players(() => true, () => fake)());
        Assert.IsType<KaraokeCheerSilentPlayer>(KaraokeAudio.Players(() => true, null)());
    }

    // Windows only: Hear mics follows the settings: opened with Hear mics and Karaoke on, retuned as the effects change,
    // closed when either goes off; scoring reads whether the singers are heard.
    [Fact]
    public void HearMicsFollowsTheSettings()
    {
        var lead = new KaraokeMicPick("usb");
        var settings = new AppSettings { Karaoke = true, KaraokeMicrophones = [KaraokeMicEdits.ToSetting(lead)] };
        var chains = new List<FakeChain>();
        using var service = new KaraokeMonitorService(() => settings, _ =>
        {
            var chain = new FakeChain();
            chains.Add(chain);
            return chain;
        }, inline: true);
        service.Start();
        Assert.DoesNotContain(chains, c => c.IsRunning); // Hear mics is off
        Assert.False(service.Audible);

        var old = settings;
        settings = settings with { KaraokeHearMics = true };
        service.SettingsChanged(old, settings);
        var running = Assert.Single(chains, c => c.IsRunning);
        Assert.Equal(new KaraokeEffectParameters(KaraokeMicEffects.Fresh), running.Started);
        Assert.True(service.Audible);
        Assert.IsType<KaraokeMonitorStatus.Hearing>(service.Status);

        old = settings;
        var hall = new KaraokeMicEffects(0.7).Choosing(KaraokeEffectPreset.Hall);
        settings = KaraokeMicEdits.SetEffects(settings, lead.Id, hall);
        service.SettingsChanged(old, settings);
        Assert.Equal([new KaraokeEffectParameters(hall)], running.Applied);

        old = settings;
        settings = settings with { Karaoke = false };
        service.SettingsChanged(old, settings);
        Assert.False(running.IsRunning);
        Assert.False(service.Audible);
    }

    // Windows only: the automatic cheer follows scoring's results: a score of 90 or more cheers once, a new song arms it again.
    [Fact]
    public void TheCheerFollowsScoringsResults()
    {
        var player = new KaraokeCheerSilentPlayer();
        var settings = new AppSettings { KaraokeCheerVolume = 0.5, KaraokeCheerAuto = true };
        var scoring = new FakeScoring();
        using var cheer = new KaraokeCheerService(() => settings, () => player, scoring, now: () => 1000);
        Assert.Empty(player.Played);
        scoring.Publish(Result(96));
        Assert.Equal([(KaraokeCheerSound.Applause, 0.5)], player.Played);
        Assert.Equal(KaraokeCheer.AutoBurst, cheer.Board.Floats.Select(f => f.Emoji));
        scoring.Publish(Result(96)); // the same song's result again: once
        Assert.Single(player.Played);
        scoring.Publish(null); // the next song
        scoring.Publish(Result(80)); // under 90
        Assert.Single(player.Played);
        // The tiles and emoji go through it too.
        cheer.Float("❤️");
        Assert.Equal("❤️", cheer.Board.Floats[^1].Emoji);
        cheer.Play(KaraokeCheerSound.Wow);
        Assert.Equal((KaraokeCheerSound.Wow, 0.5), player.Played[^1]);
    }

    // ---- Fakes ----

    private static KaraokeSongResult Result(int total) => KaraokeSongResult.Of([new("a", 0, "Lead", new KaraokeScore
    {
        Presence = new(28, KaraokeScoring.PresencePoints),
        Timing = new(24, KaraokeScoring.TimingPoints),
        Steadiness = new(23, KaraokeScoring.SteadinessPoints),
        Expression = new(total - 75, KaraokeScoring.ExpressionPoints),
        Pitch = new(0, 0),
        Details = new KaraokeScoreDetails { VoicedShare = 0.9 },
    })])!;

    private sealed class FakeScoring : IKaraokeScoring
    {
        public KaraokeScoringStatus Status => KaraokeScoringStatus.Listening;
        public KaraokeLiveBoard Live => KaraokeLiveBoard.Empty;
        public KaraokeSongResult? Result { get; private set; }
        public KaraokeRankingEntry? RankedEntry => null;
        public double? CardStart => null;
        public KaraokeRanking Ranking { get; } = new();
        public event EventHandler? Changed;
#pragma warning disable CS0067 // never raised: no live board here
        public event EventHandler? LiveChanged;
#pragma warning restore CS0067

        public void Publish(KaraokeSongResult? result)
        {
            Result = result;
            Changed?.Invoke(this, EventArgs.Empty);
        }
    }

    /// <summary>A chain that records what it is asked and plays nothing.</summary>
    private sealed class FakeChain : IKaraokeMonitorChain
    {
        public bool IsRunning { get; private set; }
        public KaraokeEffectParameters? Started { get; private set; }
        public List<KaraokeEffectParameters> Applied { get; } = [];

        public void Authorize(Action<bool> done) => done(true);

        public void Start(KaraokeMicPick pick, KaraokeEffectParameters parameters, Action<double> level, Action stopped)
        {
            Started = parameters;
            IsRunning = true;
        }

        public void Apply(KaraokeEffectParameters parameters) => Applied.Add(parameters);

        public void Stop() => IsRunning = false;
    }
}
