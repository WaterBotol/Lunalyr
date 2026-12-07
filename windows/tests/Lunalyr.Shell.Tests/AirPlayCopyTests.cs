using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Extras;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>What the tray, Settings and the how-to say about AirPlay (the Mac's SystemNowPlayingTests, TB179, in Windows terms).</summary>
public sealed class AirPlayCopyTests
{
    private static AppStatus AirPlaySong(string? artist = "YOASOBI") => new()
    {
        Player = "AirPlay",
        PlayerAppId = MediaSourceApp.AirPlayAppId,
        Playback = PlaybackStatus.Playing,
        Title = "Encore",
        Artist = artist,
        Status = StatusText.Showing,
    };

    private static FlyoutInputs Inputs(AppStatus? status, AppSettings? settings = null) => new()
    {
        Status = status,
        Settings = settings ?? new AppSettings(),
        Capabilities = status is null ? PlayerCapabilities.None
            : PlayerCapabilities.From(MediaControls.None, PlaybackStatus.Playing, MediaSourceApp.FromAppId(status.PlayerAppId)),
        SongTimingAvailable = status is not null,
    };

    // Ported from SystemNowPlayingTests.swift: testThePanelSaysWhereTheSongComesFrom (the Mac's followingLine for its
    // installed players has no Windows counterpart: the tray names no players).
    [Fact]
    public void TestThePanelSaysWhereTheSongComesFrom()
    {
        Assert.Equal("YOASOBI · AirPlay", FlyoutText.WithSource("YOASOBI", "AirPlay"));
        Assert.Equal("YOASOBI", FlyoutText.WithSource("YOASOBI", null));
        Assert.Equal("AirPlay", FlyoutText.WithSource("", "AirPlay"));
        Assert.Equal("Control AirPlay on the iPhone or iPad playing it", FlyoutText.SystemHelp("AirPlay"));

        var state = TrayFlyoutState.From(Inputs(AirPlaySong()));
        Assert.True(state.FromAirPlay);
        Assert.Equal("Encore", state.Title);
        Assert.Equal("YOASOBI · AirPlay", state.Subtitle);
        Assert.Equal("AirPlay", state.Player);
        Assert.Null(state.IdleLine);
        Assert.False(state.PlayPause.Enabled);
        Assert.False(state.Next.Enabled);
        Assert.False(state.Previous.Enabled);
        Assert.Equal("Control AirPlay on the iPhone or iPad playing it", state.TransportNote);
        Assert.Equal("AirPlay", TrayFlyoutState.From(Inputs(AirPlaySong(artist: null))).Subtitle);
    }

    // Before the sender gives its remote control (DACP), every control says to use the iPhone.
    [Fact]
    public void WithoutTheRemoteControlEveryControlSaysToUseTheIPhone()
    {
        var caps = PlayerCapabilities.From(MediaControls.None, PlaybackStatus.Playing, MediaSourceApp.AirPlay);
        foreach (var control in Enum.GetValues<PlayerControl>())
        {
            Assert.False(caps[control].IsSupported);
            Assert.Equal(PlayerCapabilities.AirPlayHelp, caps[control].Reason);
        }
        Assert.Equal(MediaControls.None, caps.Controls);
    }

    // With it, what the remote control takes works (owner's choice, 7 Dec 2026); rate, shuffle and repeat still say to use
    // the iPhone.
    [Fact]
    public void WithTheRemoteControlItsControlsWork()
    {
        const MediaControls remote = MediaControls.Play | MediaControls.Pause | MediaControls.Next | MediaControls.Previous | MediaControls.Seek;
        var caps = PlayerCapabilities.From(remote | MediaControls.Shuffle | MediaControls.PlaybackRate, PlaybackStatus.Playing, MediaSourceApp.AirPlay);
        Assert.True(caps.CanPlayPause);
        Assert.True(caps.CanSkipNext);
        Assert.True(caps.CanSkipPrevious);
        Assert.True(caps.CanSeek);
        foreach (var control in new[] { PlayerControl.PlaybackRate, PlayerControl.Shuffle, PlayerControl.Repeat })
        {
            Assert.False(caps[control].IsSupported);
            Assert.Equal(PlayerCapabilities.AirPlayHelp, caps[control].Reason);
        }
        Assert.Equal(remote, caps.Controls);

        // Play/pause follows the state: paused needs Play, playing needs Pause.
        var pauseOnly = PlayerCapabilities.From(MediaControls.Pause, PlaybackStatus.Paused, MediaSourceApp.AirPlay);
        Assert.False(pauseOnly.CanPlayPause);
        Assert.Equal(PlayerCapabilities.AirPlayHelp, pauseOnly[PlayerControl.PlayPause].Reason);

        // The tray: the buttons are on and there's no note.
        var state = TrayFlyoutState.From(Inputs(AirPlaySong()) with { Capabilities = caps });
        Assert.True(state.FromAirPlay);
        Assert.True(state.PlayPause.Enabled);
        Assert.True(state.Next.Enabled);
        Assert.True(state.Previous.Enabled);
        Assert.Null(state.TransportNote);
        Assert.Equal("YOASOBI · AirPlay", state.Subtitle);
    }

    // Ported from SystemNowPlayingTests.swift: testWithAirPlayChosenTheIdleLineSaysSo (the words; the following is
    // AirPlayMediaSessionTests'). Windows only: with Receive AirPlay off the prompt says how to turn it on.
    [Fact]
    public void TestWithAirPlayChosenTheIdleLineSaysSo()
    {
        Assert.Equal("AirPlay a song to this PC", FlyoutText.IdlePromptFor(PlayerChoice.AirPlay, receiverOn: true));
        Assert.Equal("Turn on Receive AirPlay in Settings", FlyoutText.IdlePromptFor(PlayerChoice.AirPlay, receiverOn: false));
        Assert.Equal(FlyoutText.IdlePrompt, FlyoutText.IdlePromptFor(PlayerChoice.Automatic, receiverOn: true));
        Assert.Equal(FlyoutText.IdlePrompt, FlyoutText.IdlePromptFor("spotify", receiverOn: false));
        Assert.Equal("Following AirPlay", FlyoutText.IdleLine(PlayerChoice.AirPlay));
        Assert.Null(FlyoutText.IdleLine(PlayerChoice.Automatic));

        var idle = TrayFlyoutState.From(Inputs(null, new AppSettings { Player = PlayerChoice.AirPlay }.WithAirPlayReceiver(true)));
        Assert.Equal(FlyoutText.NothingPlaying, idle.Title);
        Assert.Equal("AirPlay a song to this PC", idle.Subtitle);
        Assert.Equal("Following AirPlay", idle.IdleLine);
        Assert.Equal("Turn on Receive AirPlay in Settings",
            TrayFlyoutState.From(Inputs(null, new AppSettings { Player = PlayerChoice.AirPlay })).Subtitle);
        var automatic = TrayFlyoutState.From(Inputs(null));
        Assert.Equal(FlyoutText.IdlePrompt, automatic.Subtitle);
        Assert.Null(automatic.IdleLine);
    }

    // The Karaoke caption, hint and tooltip mention AirPlay only while Karaoke switches Player to it (Receive AirPlay on).
    [Fact]
    public void KaraokeMentionsAirPlayOnlyWhenItSwitchesToIt()
    {
        Assert.Equal("Lyrics as karaoke rooms show them, over any wallpaper.", LyricsOnScreenCopy.KaraokeDescriptionFor(false));
        Assert.Equal("Lyrics as karaoke rooms show them, over any wallpaper. Player switches to AirPlay while it’s on.",
            LyricsOnScreenCopy.KaraokeDescriptionFor(true));
        Assert.Equal("Returns the lyrics to their layout and the player you had", FlyoutText.KaraokeHintFor(true, followsAirPlay: true));
        Assert.Equal("Shows the lyrics as karaoke, two lines at the foot, and follows AirPlay", FlyoutText.KaraokeHintFor(false, followsAirPlay: true));
        Assert.Equal(FlyoutText.KaraokeOnHint, FlyoutText.KaraokeHintFor(true));
        Assert.Equal(FlyoutText.KaraokeHint, FlyoutText.KaraokeHintFor(false));
        Assert.Equal("Player switches to AirPlay while Karaoke is on", FlyoutText.KaraokeTooltipFor(false, followsAirPlay: true));
        Assert.Equal(FlyoutText.KaraokeTitle, FlyoutText.KaraokeTooltipFor(true, followsAirPlay: true));
        Assert.Equal(FlyoutText.KaraokeTitle, FlyoutText.KaraokeTooltipFor(false, followsAirPlay: false));

        var off = TrayFlyoutState.From(Inputs(null, new AppSettings()));
        Assert.Equal(FlyoutText.KaraokeHint, off.KaraokeHint);
        Assert.False(off.ShowsSingAlong);
        var on = TrayFlyoutState.From(Inputs(null, new AppSettings { Karaoke = true }.WithAirPlayReceiver(true)));
        Assert.Equal(FlyoutText.KaraokeAirPlayOnHint, on.KaraokeHint);
        Assert.True(on.ShowsSingAlong); // How to Sing Along… in the tray while Karaoke is on
        Assert.Equal("How to Sing Along…", FlyoutText.HowToSingAlong);
    }

    // Ported from SystemNowPlayingTests.swift: testTheHowToSaysTheMacCantLowerVocals (Windows' words: the PC, and Lunalyr's
    // own Receive AirPlay switch for macOS's AirPlay Receiver).
    [Fact]
    public void TestTheHowToSaysWindowsCantLowerVocals()
    {
        Assert.Contains("can’t lower a song’s vocals", KaraokeGuideCopy.Lead, StringComparison.Ordinal);
        Assert.StartsWith("Windows", KaraokeGuideCopy.Lead, StringComparison.Ordinal);
        var text = string.Join(" ", KaraokeGuideCopy.Steps.Select(s => s.Title + " " + s.Detail));
        Assert.Contains("Sing", text, StringComparison.Ordinal);
        Assert.Contains("turn on Receive AirPlay in Lunalyr’s Settings", text, StringComparison.Ordinal);
        Assert.Contains("karaoke or instrumental video", KaraokeGuideCopy.Video, StringComparison.Ordinal);
        Assert.DoesNotContain("Mac", text + KaraokeGuideCopy.Lead + KaraokeGuideCopy.Video, StringComparison.Ordinal);

        Assert.Equal("Sing along with Karaoke", KaraokeGuideCopy.Title);
        Assert.Equal(["Turn on Sing on an iPhone or iPad", "AirPlay it to this PC", "Lunalyr follows along"], KaraokeGuideCopy.Steps.Select(s => s.Title));
        Assert.Equal("Play the song in Apple Music, then turn on Sing to lower the vocals.", KaraokeGuideCopy.Steps[0].Detail);
        Assert.Equal("Open Control Center, tap AirPlay and choose Lunalyr. If Lunalyr isn’t listed, turn on Receive AirPlay in Lunalyr’s Settings.",
            KaraokeGuideCopy.Steps[1].Detail);
        Assert.Equal("While Karaoke is on, Player is set to AirPlay and the words appear in time. Your player comes back when you turn Karaoke off.",
            KaraokeGuideCopy.Steps[2].Detail);
        Assert.Equal("A karaoke or instrumental video works too: play it in a browser on this PC, and Lunalyr follows it the same way.", KaraokeGuideCopy.Video);
        Assert.Equal("Don’t show this again", KaraokeGuideCopy.DontShow);
        Assert.Equal("Done", KaraokeGuideCopy.Done);
        Assert.Equal("How to Sing Along…", KaraokeGuideCopy.Reopen);
        Assert.Equal("Step 2: AirPlay it to this PC. " + KaraokeGuideCopy.Steps[1].Detail, KaraokeGuideCopy.Spoken(1));
    }

    [Fact]
    public void ReceiveAirPlaySaysWhatItDoes()
    {
        Assert.Equal("Receive AirPlay", MusicPlayersCopy.ReceiveAirPlay);
        Assert.Equal("Lets an iPhone, iPad or Mac play to this PC: choose Lunalyr in its AirPlay list. Lunalyr plays the sound and shows the lyrics. Windows may ask to let Lunalyr use your network.",
            MusicPlayersCopy.ReceiveAirPlayDescription);
        Assert.Null(MusicPlayersCopy.ReceiveAirPlayNote(null));
        Assert.Equal("Couldn't start AirPlay: Port 7000 is in use", MusicPlayersCopy.ReceiveAirPlayNote("Couldn't start AirPlay: Port 7000 is in use"));

        // The Music player card: what is followed now.
        Assert.Equal("Following Spotify: Midnight Rain. Automatic follows whichever player is playing.",
            MusicPlayersCopy.PlayerDescription("Spotify", "Midnight Rain", PlayerChoice.Automatic, receiverOn: false));
        Assert.Equal("No player is sharing what it plays right now. Automatic follows whichever player is playing.",
            MusicPlayersCopy.PlayerDescription(null, null, PlayerChoice.Automatic, receiverOn: false));
        Assert.Equal("Following AirPlay. AirPlay a song to this PC.",
            MusicPlayersCopy.PlayerDescription(null, null, PlayerChoice.AirPlay, receiverOn: true));
        Assert.Equal("Following AirPlay. Turn on Receive AirPlay below.",
            MusicPlayersCopy.PlayerDescription(null, null, PlayerChoice.AirPlay, receiverOn: false));
        Assert.Equal("Following AirPlay: Encore.", MusicPlayersCopy.PlayerDescription("AirPlay", "Encore", PlayerChoice.AirPlay, receiverOn: true));
    }
}
