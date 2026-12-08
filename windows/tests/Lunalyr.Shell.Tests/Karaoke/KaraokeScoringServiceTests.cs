using System.Collections.Concurrent;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Lyrics;
using Lunalyr.Shell.Karaoke;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests.Karaoke;

/// <summary>
/// Karaoke scoring wired to the app, with fakes for everything outside: the settings live in memory, the song is made up,
/// the microphones are a fake list and fake inputs, and the model runs on a dispatcher the test pumps. No device is listed
/// or opened, and nothing listens to the PC's audio.
/// </summary>
public class KaraokeScoringServiceTests
{
    private sealed class Dispatcher : IKaraokeDispatcher
    {
        private readonly ConcurrentQueue<Action> _queue = new();
        public void Post(Action action) => _queue.Enqueue(action);
        public void PostAfter(double seconds, Action action) => _queue.Enqueue(action);

        public void Pump()
        {
            for (var guard = 0; guard < 10_000 && _queue.TryDequeue(out var action); guard++) action();
        }
    }

    private sealed class Input : IKaraokeAudioInput
    {
        public KaraokeMicPick? Started { get; private set; }
        public int Stops { get; private set; }
        public bool IsRunning => Started is not null;
        public void Authorize(Action<bool> done) => done(true);
        public void Start(KaraokeMicPick pick, Action<KaraokeInputFrame> onFrame) => Started = pick;

        public void Stop()
        {
            if (Started is not null) Stops++;
            Started = null;
        }
    }

    private sealed class Devices(params KaraokeInputDevice[] devices) : IKaraokeInputDevices
    {
        public IReadOnlyList<KaraokeInputDevice> InputDevices() => devices;
    }

    private sealed class World
    {
        public AppSettings Settings = new AppSettings { Karaoke = true, KaraokeScoring = true }.Normalized();
        public KaraokeSongNow Song = KaraokeSongNow.None;
        public readonly List<Input> Inputs = [];
        public readonly Dispatcher Dispatcher = new();
        public KaraokeScoringService Service = null!;

        public void Change(Func<AppSettings, AppSettings> change)
        {
            var old = Settings;
            Settings = change(old).Normalized();
            if (Service is not null && !ReferenceEquals(old, Settings)) Service.SettingsChanged(old, Settings);
        }
    }

    private static readonly IReadOnlyList<LyricLine> Lines =
    [
        new LyricLine { Start = 2, End = 4, Text = "we sing the night" },
        new LyricLine { Start = 5, End = 7, Text = "under the moon" },
    ];

    private static World Make(params KaraokeInputDevice[] devices)
    {
        var world = new World();
        world.Service = new KaraokeScoringService(new KaraokeScoringService.Wiring
        {
            Settings = () => world.Settings,
            UpdateSettings = world.Change,
            Song = () => world.Song,
            MakeInput = () =>
            {
                var input = new Input();
                world.Inputs.Add(input);
                return input;
            },
            Devices = new Devices(devices),
            Dispatcher = world.Dispatcher,
            Ticks = false,
        });
        return world;
    }

    private static readonly KaraokeInputDevice Shure = new("shure", "Shure MV7", 1, KaraokeTransport.Usb);
    private static readonly KaraokeInputDevice Scarlett = new("scarlett", "Scarlett 4i4", 4, KaraokeTransport.Usb);

    // Windows' own: the Microphones row picks and unpicks through the settings, and unpicking drops the mic's effects.
    [Fact]
    public void The_microphones_row_picks_through_the_settings()
    {
        var world = Make(Shure, Scarlett);
        var service = world.Service;
        var changes = 0;
        service.Changed += (_, _) => changes++;
        Assert.Equal("None", service.Value);
        var items = service.MenuItems();
        Assert.Equal("Microphones", items[0].Title);
        Assert.Equal(KaraokeMenuItemKind.Header, items[0].Kind);
        service.Choose("scarlett#1");
        service.Choose("shure");
        Assert.Equal(["scarlett#1", "shure"], service.Picks().Select(p => p.Id));
        Assert.Equal("2 Mics", service.Value);
        Assert.True(changes > 0);
        world.Change(s => s with
        {
            KaraokeMicEffects = new Dictionary<string, KaraokeMicEffectsSetting> { ["scarlett#1"] = new(Volume: 0.7) },
        });
        var again = service.MenuItems();
        var picked = again.Single(i => i.Id == "scarlett#1");
        Assert.True(picked.Checked);
        Assert.Equal("Mic 1", picked.Badge);
        Assert.Null(picked.Help);
        Assert.False(picked.Greyed);
        service.Choose("scarlett#1");
        Assert.Equal(["shure"], service.Picks().Select(p => p.Id));
        Assert.Empty(world.Settings.KaraokeMicEffects);
        Assert.Equal("Shure MV7", service.Value);
        service.Choose("header.microphones"); // not an item: nothing happens
        service.Choose("unknown");
        Assert.Single(service.Picks());
    }

    // Windows' own: the mics open only while Scoring and Karaoke are on and a song with timed lines plays, and close when
    // either switch goes off; the caption follows the model's status only while Scoring is on.
    [Fact]
    public void The_mics_open_only_while_scoring_and_karaoke_are_on()
    {
        var world = Make(Shure);
        var service = world.Service;
        service.Start();
        world.Dispatcher.Pump();
        Assert.Equal(KaraokeScoringStatusKind.NoMicrophone, service.Model.Status.Kind);
        Assert.Equal(KaraokeScoringStatus.NoMicrophone.Caption, service.ScoringCaption);
        service.MenuItems();
        service.Choose("shure");
        world.Dispatcher.Pump();
        Assert.DoesNotContain(world.Inputs, i => i.IsRunning); // nothing plays yet
        world.Song = new KaraokeSongNow("song-1", Lines, 1.0, true, new KaraokeNowPlaying("Night", "Tides", 200, 1.0));
        service.SongChanged();
        world.Dispatcher.Pump();
        var input = Assert.Single(world.Inputs);
        Assert.Equal("shure", input.Started?.Id);
        Assert.Equal(KaraokeScoringStatusKind.Listening, service.Model.Status.Kind);
        Assert.Equal("Listening", service.ScoringCaption);
        world.Change(s => s with { Karaoke = false });
        world.Dispatcher.Pump();
        Assert.False(input.IsRunning);
        Assert.Equal(KaraokeScoringStatusKind.Off, service.Model.Status.Kind);
        world.Change(s => s with { Karaoke = true, KaraokeScoring = false });
        world.Dispatcher.Pump();
        Assert.Null(service.ScoringCaption);
        Assert.DoesNotContain(world.Inputs, i => i.IsRunning);
        service.Dispose();
        world.Dispatcher.Pump();
    }

    // Windows' own: the ranking is kept in the settings, and Karaoke on at launch starts tonight, as turning it on does.
    [Fact]
    public void The_ranking_is_kept_in_the_settings_and_tonight_starts_with_karaoke()
    {
        var kept = new KaraokeRankingEntry(Guid.NewGuid(), 91, "Night", "Tides", ["Lead"], DateTimeOffset.Now.AddDays(-2));
        var world = Make();
        world.Settings = world.Settings with { KaraokeRanking = [KaraokeScoringService.ToSetting(kept)] };
        world.Service = new KaraokeScoringService(new KaraokeScoringService.Wiring
        {
            Settings = () => world.Settings,
            UpdateSettings = world.Change,
            Song = () => world.Song,
            MakeInput = () => new Input(),
            Dispatcher = world.Dispatcher,
            Ticks = false,
        });
        var service = world.Service;
        Assert.Equal(kept, Assert.Single(service.Ranking.Entries) with { Singers = kept.Singers });
        Assert.Equal(["Lead"], service.Ranking.Entries[0].Singers);
        Assert.Null(service.Ranking.TonightSince);
        service.Start();
        world.Dispatcher.Pump();
        Assert.NotNull(service.Ranking.TonightSince);
        var added = service.Ranking.Add(80, "Moon", "Tides", ["Alto"]);
        Assert.Equal(2, world.Settings.KaraokeRanking.Count);
        Assert.Contains(world.Settings.KaraokeRanking, e => e.Id == added.Id.ToString("D") && e.Score == 80);
        service.Ranking.Clear();
        Assert.Empty(world.Settings.KaraokeRanking);
        // A damaged id reads as a new entry rather than failing.
        Assert.NotEqual(Guid.Empty, KaraokeScoringService.ToEntry(new KaraokeRankingSetting("not a guid", 70, "x", "y", [], DateTimeOffset.Now)).Id);
    }
}
