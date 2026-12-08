using Lunalyr.Core.Karaoke.Scoring;
using static Lunalyr.Core.Tests.Karaoke.Scoring.KaraokeScoringFixtures;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>Karaoke scoring, round 3: picks, the shared note window, the song's one score. Pure values: no microphone.</summary>
public class KaraokeMicsTests
{
    // ---- Picks ----

    // Ported from KaraokeMicsTests.swift: testPickIdentityAndNames
    [Fact]
    public void Pick_identity_and_names()
    {
        var whole = new KaraokeMicPick("usb-mic");
        var input2 = new KaraokeMicPick("scarlett", 1, "Alto");
        Assert.Equal("usb-mic", whole.Id);
        Assert.Equal("scarlett#1", input2.Id);
        var renamed = input2 with { Name = "Bass" };
        Assert.Equal(input2.Id, renamed.Id); // a rename keeps the id
        Assert.Equal("Mic 1", whole.DisplayName(0));
        Assert.Equal("Alto", input2.DisplayName(1));
        Assert.Equal("Mic 3", new KaraokeMicPick("x", Name: "   ").DisplayName(2)); // blank falls back
        Assert.Equal(1, KaraokeMicPick.ColourIndex(5, 4));
        Assert.Equal([whole, input2], KaraokeMicPick.Unique([whole, input2, new KaraokeMicPick("usb-mic", Name: "dup")]));
    }

    // ---- MIDI ----

    // Ported from KaraokeMicsTests.swift: testMIDI
    [Fact]
    public void Midi()
    {
        Assert.Equal(69, KaraokePitch.Midi(440), 1e-12);
        Assert.Equal(60, KaraokePitch.Midi(261.6256), 1e-4);
        Assert.Equal(81, KaraokePitch.Midi(880), 1e-12);
        Assert.Equal(220, KaraokePitch.Hz(57), 1e-9);
    }

    // Ported from KaraokeMicsTests.swift: testTrailCarriesAbsoluteMIDI
    [Fact]
    public void Trail_carries_absolute_midi()
    {
        var scorer = new KaraokeScorer(Song);
        scorer.Add(new KaraokeFrame(1, 220, 0.1));
        scorer.Add(new KaraokeFrame(1.01, null, 0.0005));
        scorer.Add(new KaraokeFrame(1.02, 440, 0.1));
        var trail = scorer.Live.Trail;
        Assert.Equal(57, trail[0].Midi!.Value, 1e-9);
        Assert.Null(trail[1].Midi);
        Assert.Equal(69, trail[2].Midi!.Value, 1e-9);
        Assert.Equal(69, scorer.Live.Midi!.Value, 1e-9);
    }

    // ---- The shared window ----

    /// <summary>A live state singing <paramref name="note"/> (MIDI), one every 10 ms up to <paramref name="until"/>.</summary>
    internal static KaraokeLiveState State(Func<double, double?> note, double until, double from = 0)
    {
        var trail = new List<KaraokeLivePoint>();
        for (var t = from; t <= until + 1e-9; t += 0.01)
        {
            var midi = note(t);
            trail.Add(new KaraokeLivePoint(t, midi * 100, midi));
        }
        return new KaraokeLiveState { Trail = trail, Time = until, Midi = trail.Count > 0 ? trail[^1].Midi : null };
    }

    // Ported from KaraokeMicsTests.swift: testVoiceIsTheLastSecondAndAHalf
    [Fact]
    public void Voice_is_the_last_second_and_a_half()
    {
        // Two seconds: 1 s on C4, then 1 s on G4. The median of the last 1.5 s is G4 (100 of 151 frames); the head is G4.
        var state = State(t => t < 1 ? 60 : 67, 2);
        var voice = KaraokeViewFollow.VoiceOf("a", 0, state, 2);
        Assert.NotNull(voice);
        Assert.Equal(67, voice!.Value.Median);
        Assert.Equal(67, voice.Value.Head);
        // Silent for 1.5 s: left out.
        var silent = State(t => t < 0.4 ? 60 : null, 2);
        Assert.Null(KaraokeViewFollow.VoiceOf("b", 1, silent, 2));
    }

    // Ported from KaraokeMicsTests.swift: testStartsOnDSharp4AndSnapsToTheFirstTarget
    [Fact]
    public void Starts_on_d_sharp_4_and_snaps_to_the_first_target()
    {
        var follow = KaraokeViewFollow.Start;
        Assert.Equal(63, follow.Centre);
        follow = follow.Step([], 0.1);
        Assert.Equal(63, follow.Centre); // nobody singing: it stays
        Assert.False(follow.Started);
        follow = follow.Step([new("a", 0, 50, 50)], 0.01);
        Assert.Equal(50, follow.Centre); // the first target is taken at once
        Assert.Equal(35, follow.Low);
        Assert.Equal(65, follow.High);
    }

    // Ported from KaraokeMicsTests.swift: testEasesWithTauAndFasterNearAnEdge
    [Fact]
    public void Eases_with_tau_and_faster_near_an_edge()
    {
        var follow = KaraokeViewFollow.Start.Step([new("a", 0, 60, 60)], 0);
        // Target 64, head well inside: τ = 0.3, so dt = 0.3 goes 63 %.
        follow = follow.Step([new("a", 0, 64, 64)], 0.3);
        Assert.Equal(60 + 4 * (1 - Math.Exp(-1)), follow.Centre, 1e-9);
        // A leap of an octave and a half: the head is past the top edge, so τ = 0.12; the clamp keeps the head 3 inside.
        var leap = KaraokeViewFollow.Start.Step([new("a", 0, 60, 60)], 0);
        KaraokeViewFollow.Voice[] voices = [new("a", 0, 62, 78)];
        Assert.True(KaraokeViewFollow.IsFast(voices, 60, true));
        var aim = KaraokeViewFollow.Target(voices)!.Value;
        Assert.Equal(78 - 12, aim.Target); // clamped: the head 3 semitones inside the top
        leap = leap.Step(voices, 0.12);
        Assert.Equal(60 + 6 * (1 - Math.Exp(-1)), leap.Centre, 1e-9);
        Assert.Empty(leap.Chevrons); // 63.8 ± 15 holds 78
    }

    // Ported from KaraokeMicsTests.swift: testTheWindowGlidesBetweenUpdates
    [Fact]
    public void The_window_glides_between_updates()
    {
        // Between the board's updates the window goes on as its next step will, so the strip glides instead of
        // jerking 30 times a second.
        KaraokeViewFollow.Voice[] voice = [new("a", 0, 66, 66)];
        var follow = KaraokeViewFollow.Start;
        Assert.Equal(63, follow.CentreAfter(0.02)); // before anyone sings
        follow = follow.Step([new("a", 0, 60, 60)], 0);
        follow = follow.Step(voice, 0.03);
        Assert.Equal(follow.Centre, follow.CentreAfter(0));
        var expected = follow.CentreAfter(0.03);
        Assert.True(expected > follow.Centre);
        follow = follow.Step(voice, 0.03);
        Assert.Equal(expected, follow.Centre, 1e-9);
    }

    // Ported from KaraokeMicsTests.swift: testABlipDoesNotHeadTheWindow
    [Fact]
    public void A_blip_does_not_head_the_window()
    {
        // A slip an octave up for 30 ms neither heads nor moves the window.
        var state = State(t => t > 1.975 ? 72 : 60, 2);
        var voice = KaraokeViewFollow.VoiceOf("a", 0, state, 2);
        Assert.NotNull(voice);
        Assert.Equal(60, voice!.Value.Head);
    }

    // Ported from KaraokeMicsTests.swift: testSharedWindowTakesTheMidpointAndKeepsEveryoneIn
    [Fact]
    public void Shared_window_takes_the_midpoint_and_keeps_everyone_in()
    {
        // Lead round G3 (55), Alto an octave up (67): midpoint 61.
        var aim = KaraokeViewFollow.Target([new("t", 0, 55, 55), new("j", 1, 67, 67)])!.Value;
        Assert.Equal(61, aim.Target);
        Assert.True(aim.Fits);
        // Heads 24 apart still fit; the clamp holds both 3 inside.
        var tight = KaraokeViewFollow.Target([new("t", 0, 50, 48), new("j", 1, 60, 72)])!.Value;
        Assert.True(tight.Fits);
        Assert.Equal(60, tight.Target); // the only centre with both heads 3 inside
    }

    // Ported from KaraokeMicsTests.swift: testTooWideShowsChevrons
    [Fact]
    public void Too_wide_shows_chevrons()
    {
        // A third voice two octaves and more above Lead: the window holds the midpoint and Lead drops to a chevron below.
        var lead = new KaraokeViewFollow.Voice("t", 0, 43, 43);
        var alto = new KaraokeViewFollow.Voice("j", 1, 60, 60);
        var bass = new KaraokeViewFollow.Voice("s", 2, 77, 79);
        var aim = KaraokeViewFollow.Target([lead, alto, bass])!.Value;
        Assert.False(aim.Fits);
        Assert.Equal(60, aim.Target);
        Assert.False(KaraokeViewFollow.IsFast([lead, alto, bass], 60, false));
        var follow = KaraokeViewFollow.Start.Step([lead, alto, bass], 0.01);
        Assert.Equal(60, follow.Centre);
        Assert.Equal([new KaraokeViewFollow.Chevron("t", 0, KaraokeEdge.Below, 43), new KaraokeViewFollow.Chevron("s", 2, KaraokeEdge.Above, 79)],
                     follow.Chevrons);
        var lower = new KaraokeViewFollow.Voice("t", 0, 40, 40);
        follow = follow.Step([lower, bass], 10);
        Assert.Equal(58.5, follow.Centre, 1e-6);
        Assert.Equal([KaraokeEdge.Below, KaraokeEdge.Above], follow.Chevrons.Select(c => c.Edge));
    }

    // ---- The song's one score ----

    internal static KaraokeScore ScoreOf(int total, double voiced) => KaraokeScore.Zero with
    {
        Presence = new KaraokeScoreItem(total, 100),
        Details = KaraokeScore.Zero.Details with { VoicedShare = voiced },
    };

    // Ported from KaraokeMicsTests.swift: testOneScoreIsTheMeanOfTheMicsThatSang
    [Fact]
    public void One_score_is_the_mean_of_the_mics_that_sang()
    {
        var result = KaraokeSongResult.Of([
            new("j", 1, "Alto", ScoreOf(99, 0.78)),
            new("t", 0, "Lead", ScoreOf(93, 0.76)),
            new("x", 2, "Mic 3", ScoreOf(12, 0.19)),
        ]);
        Assert.NotNull(result);
        Assert.Equal(96, result!.Total);
        Assert.Equal(["Lead", "Alto"], result.SingerNames); // in mic order; the idle mic left out
        Assert.Equal("Lead & Alto", result.Who);
        Assert.Equal(["t", "j", "x"], result.Mics.Select(m => m.Id));
        Assert.Null(KaraokeSongResult.Of([new("x", 0, "Mic 1", ScoreOf(40, 0.1))])); // nobody sang: no card
        Assert.Equal(96, KaraokeSongResult.Combined([93, 98])); // 95.5 rounds away from zero
        Assert.Equal(81, KaraokeSongResult.Combined([80, 81, 81]));
        Assert.Null(KaraokeSongResult.Combined([]));
        Assert.Equal("Lead, Alto & Bass", KaraokeSongResult.Joined(["Lead", "Alto", "Bass"]));
        Assert.Equal(0.20, KaraokeSongResult.SangShare);
    }
}

/// <summary>The 30-day ranking, saved through a callback (Windows keeps it in the app's settings).</summary>
public class KaraokeRankingTests
{
    private DateTimeOffset _now = DateTimeOffset.FromUnixTimeSeconds(1_800_000_000);
    private IReadOnlyList<KaraokeRankingEntry>? _saved;

    private KaraokeRanking Store() => new(_saved, saved => _saved = saved, () => _now);

    // Ported from KaraokeMicsTests.swift: testAddRanksAndSaves
    [Fact]
    public void Add_ranks_and_saves()
    {
        var ranking = Store();
        var a = ranking.Add(88, "Neon Harbour", "A", ["Alto"]);
        _now += TimeSpan.FromSeconds(60);
        var b = ranking.Add(96, "City Lights", "B", ["Lead", "Alto"]);
        _now += TimeSpan.FromSeconds(60);
        var c = ranking.Add(88, "Golden Hour Static", "C", ["Bass"]);
        Assert.Equal([b.Id, a.Id, c.Id], ranking.Entries.Select(e => e.Id)); // best first; a tie keeps the earlier first
        Assert.Equal(3, ranking.Rank(c.Id));
        Assert.Equal(["City Lights", "Neon Harbour"], ranking.Top(2).Select(e => e.Title));
        Assert.Equal("Lead & Alto", b.Who);
        // Saved: a new store from what was saved reads it back.
        Assert.NotNull(_saved);
        Assert.Equal(ranking.Entries, Store().Entries);
    }

    // Ported from KaraokeMicsTests.swift: testKeepsThirtyDays
    [Fact]
    public void Keeps_thirty_days()
    {
        var ranking = Store();
        var old = ranking.Add(99, "Old", "", ["Mic 1"]);
        _now += TimeSpan.FromDays(29);
        Assert.Equal([old.Id], ranking.Top(5).Select(e => e.Id)); // 29 days on: still kept
        _now += TimeSpan.FromDays(2);
        Assert.Empty(ranking.Top(5)); // 31 days on: gone from the list
        Assert.Null(ranking.Rank(old.Id));
        ranking.Prune();
        Assert.Empty(ranking.Entries);
        Assert.Empty(_saved!); // and from the saved list
        // Reading old saved data drops it too.
        var stale = new KaraokeRankingEntry(Guid.NewGuid(), 70, "Stale", "", [], _now - TimeSpan.FromDays(40));
        var fresh = new KaraokeRankingEntry(Guid.NewGuid(), 60, "Fresh", "", [], _now - TimeSpan.FromDays(1));
        _saved = [stale, fresh];
        Assert.Equal(["Fresh"], Store().Entries.Select(e => e.Title));
        Assert.Equal(["Fresh"], _saved.Select(e => e.Title)); // re-saved without it
    }

    // Ported from KaraokeMicsTests.swift: testClearAndBadData (the clearing half: the saved form is the app settings' own)
    [Fact]
    public void Clear()
    {
        var ranking = Store();
        ranking.Add(80, "One", "", ["Mic 1"]);
        ranking.Clear();
        Assert.Empty(ranking.Entries);
        Assert.Empty(_saved!);
        Assert.Empty(new KaraokeRanking().Entries); // in memory only
    }
}
