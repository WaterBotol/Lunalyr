using Lunalyr.Core.Karaoke.HearMics;
using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Tests.Karaoke.HearMics;

/// <summary>
/// Hear mics through this PC: the sliders' mapping, the presets, the meter, when a mic is heard, and the monitor behind
/// fake chains. No microphone and no output is ever opened; the effects run on buffers of numbers.
/// </summary>
public class KaraokeControlsTests
{
    // ---- Sliders to the effects ----

    // Ported from KaraokeControlsTests.swift: testTheSlidersMapToTheAudioUnits
    [Fact]
    public void TheSlidersMapToTheAudioUnits()
    {
        var off = new KaraokeEffectParameters(KaraokeMicEffects.Off);
        Assert.Equal(0, off.Gain);
        Assert.True(off.DelayBypass);
        Assert.True(off.ReverbBypass);
        Assert.Equal(0.28, off.DelayTime);
        Assert.Equal(KaraokeReverbRoom.MediumRoom, off.ReverbRoom);

        var hall = new KaraokeEffectParameters(new KaraokeMicEffects(0.7, 0.2, 0.35, KaraokeEffectPreset.Hall));
        Assert.Equal(0.49, hall.Gain, 6);
        Assert.Equal(0.28, hall.DelayTime);
        Assert.Equal(8, hall.DelayFeedback, 5);
        Assert.Equal(10, hall.DelayMix, 5);
        Assert.Equal(6_000, hall.DelayLowPass);
        Assert.False(hall.DelayBypass);
        Assert.Equal(KaraokeReverbRoom.LargeHall, hall.ReverbRoom);
        Assert.Equal(17.5, hall.ReverbMix, 5);
        Assert.False(hall.ReverbBypass);

        var full = new KaraokeEffectParameters(new KaraokeMicEffects(1, 1, 1, KaraokeEffectPreset.Stadium));
        Assert.Equal(1, full.Gain);
        Assert.Equal(40, full.DelayFeedback);
        Assert.Equal(50, full.DelayMix);
        Assert.Equal(50, full.ReverbMix);
        Assert.Equal(KaraokeReverbRoom.Cathedral, full.ReverbRoom);
        Assert.Equal(KaraokeReverbRoom.MediumRoom, new KaraokeEffectParameters(new KaraokeMicEffects(reverb: 0.5, preset: KaraokeEffectPreset.Room)).ReverbRoom);
    }

    // Ported from KaraokeControlsTests.swift: testValuesAreClampedAndPresetsSetEchoAndReverb
    [Fact]
    public void ValuesAreClampedAndPresetsSetEchoAndReverb()
    {
        Assert.Equal(new KaraokeMicEffects(1, 0, 0), new KaraokeMicEffects(3, -1, double.NaN));
        var mine = new KaraokeMicEffects(0.6, 0.9, 0.1);
        Assert.Equal(new KaraokeMicEffects(0.6, 0.2, 0.35, KaraokeEffectPreset.Hall), mine.Choosing(KaraokeEffectPreset.Hall));
        Assert.Equal(new KaraokeMicEffects(0.6, 0.1, 0.25, KaraokeEffectPreset.Room), mine.Choosing(KaraokeEffectPreset.Room));
        Assert.Equal(new KaraokeMicEffects(0.6, 0.3, 0.5, KaraokeEffectPreset.Stadium), mine.Choosing(KaraokeEffectPreset.Stadium));
        Assert.Equal(new KaraokeMicEffects(0.6, preset: KaraokeEffectPreset.None), mine.Choosing(KaraokeEffectPreset.None));
        Assert.Equal(["None", "Hall", "Room", "Stadium"], KaraokeEffectPresets.All.Select(p => p.Title()));
    }

    // Windows only: the saved names are the Mac's raw values, and anything unknown reads as None.
    [Fact]
    public void PresetsAreSavedByTheMacsNames()
    {
        Assert.Equal(["none", "hall", "room", "stadium"], KaraokeEffectPresets.All.Select(p => p.Id()));
        Assert.All(KaraokeEffectPresets.All, p => Assert.Equal(p, KaraokeEffectPresets.Parse(p.Id())));
        Assert.Equal(KaraokeEffectPreset.None, KaraokeEffectPresets.Parse("disco"));
        Assert.Equal(KaraokeEffectPreset.None, KaraokeEffectPresets.Parse(null));
    }

    // Ported from KaraokeControlsTests.swift: testTheLevelMeter
    [Fact]
    public void TheLevelMeter()
    {
        Assert.Equal(0, KaraokeLevelMeter.Lit(0));
        Assert.Equal(16, KaraokeLevelMeter.Lit(1));
        Assert.Equal(11, KaraokeLevelMeter.Lit(0.1));
        Assert.Equal(0, KaraokeLevelMeter.Lit(0.0001));
        Assert.Equal(-60, KaraokeLevelMeter.Decibels(double.PositiveInfinity));
        var colours = Enumerable.Range(0, 16).Select(KaraokeLevelMeter.ColourOf).ToList();
        Assert.Equal(12, colours.Count(c => c == KaraokeLevelMeter.Colour.Green));
        Assert.Equal(3, colours.Count(c => c == KaraokeLevelMeter.Colour.Amber));
        Assert.Equal(KaraokeLevelMeter.Colour.Red, colours[^1]);
    }

    // ---- When the mics are heard ----

    // Ported from KaraokeControlsTests.swift: testTheMicsAreHeardOnlyWithHearMicsKaraokeAndAVolume
    [Fact]
    public void TheMicsAreHeardOnlyWithHearMicsKaraokeAndAVolume()
    {
        var lead = new KaraokeMicPick("usb");
        var alto = new KaraokeMicPick("iface", 1);
        var loud = new Dictionary<string, KaraokeMicEffects> { ["usb"] = new(0.5), ["iface#1"] = new(0.3) };
        Assert.Equal([lead, alto], KaraokeMonitorRule.Heard(true, true, [lead, alto], loud));
        Assert.Empty(KaraokeMonitorRule.Heard(false, true, [lead, alto], loud));
        Assert.Empty(KaraokeMonitorRule.Heard(true, false, [lead, alto], loud));
        Assert.Empty(KaraokeMonitorRule.Heard(true, true, [], loud));
        Assert.Equal([lead, alto], KaraokeMonitorRule.Heard(true, true, [lead, alto], new Dictionary<string, KaraokeMicEffects> { ["usb"] = new(0.5) }));
        Assert.Equal([lead], KaraokeMonitorRule.Heard(true, true, [lead, alto],
            new Dictionary<string, KaraokeMicEffects> { ["usb"] = new(0.5), ["iface#1"] = KaraokeMicEffects.Off }));
    }

    // Ported from KaraokeControlsTests.swift: testTheMonitorOpensRetunesAndClosesChains
    [Fact]
    public void TheMonitorOpensRetunesAndClosesChains()
    {
        var rig = new MonitorRig();
        var lead = new KaraokeMicPick("usb", Name: "Lead");
        var alto = new KaraokeMicPick("iface", 1);
        rig.Picks = [lead, alto];
        rig.Effects["usb"] = new(0.5);
        rig.Effects["iface#1"] = new(0.3, 0.5);
        rig.Monitor.Refresh();
        Assert.IsType<KaraokeMonitorStatus.Off>(rig.Monitor.Status);
        Assert.Empty(rig.Chains);

        rig.Hear = true;
        rig.Monitor.Refresh();
        Assert.Equal(new KaraokeMonitorStatus.Hearing(2), rig.Monitor.Status);
        Assert.Equal(["iface#1", "usb"], rig.Monitor.HeardIds);
        Assert.Equal(1, rig.Authorizations);
        var altoChain = rig.Chains["iface#1"];
        Assert.Equal(1, altoChain.Started[^1].Pick.Channel);
        Assert.Equal(new KaraokeEffectParameters(new KaraokeMicEffects(0.3, 0.5)), altoChain.Started[^1].Parameters);

        // A slider moved: retuned, not reopened.
        rig.Effects["iface#1"] = new(0.3, 0.5, 0.4);
        rig.Monitor.Refresh();
        Assert.Single(altoChain.Started);
        Assert.Equal(20, altoChain.Applied[^1].ReverbMix, 5);

        // Its volume to Off: closed. Karaoke off: everything closed.
        rig.Effects["usb"] = new();
        rig.Monitor.Refresh();
        Assert.Equal(["iface#1"], rig.Monitor.HeardIds);
        Assert.Equal(1, rig.Chains["usb"].Stops);
        rig.Karaoke = false;
        rig.Monitor.Refresh();
        Assert.IsType<KaraokeMonitorStatus.Off>(rig.Monitor.Status);
        Assert.Empty(rig.Monitor.HeardIds);
    }

    // Ported from KaraokeControlsTests.swift: testTheMonitorReportsDeniedAccessAndFailures
    [Fact]
    public void TheMonitorReportsDeniedAccessAndFailures()
    {
        var rig = new MonitorRig { Hear = true, Picks = [new KaraokeMicPick("gone", Name: "Bass")], Granted = false };
        rig.Effects["gone"] = new(1);
        rig.Monitor.Refresh();
        Assert.IsType<KaraokeMonitorStatus.Denied>(rig.Monitor.Status);
        Assert.NotNull(rig.Monitor.Status.Caption);

        // Turned off and on again: asked again; now the device is missing.
        rig.Hear = false;
        rig.Monitor.Refresh();
        rig.Hear = true;
        rig.Granted = true;
        rig.Failing.Add("gone");
        rig.Monitor.Refresh();
        Assert.Equal(2, rig.Authorizations);
        Assert.Equal(new KaraokeMonitorStatus.Failed("Bass: The microphone isn't connected."), rig.Monitor.Status);
        Assert.Equal("Bass: The microphone isn't connected.", rig.Monitor.Failures["gone"]);
    }

    // Ported from KaraokeControlsTests.swift: testAChainThatStopsByItselfIsReopenedAFewTimes
    [Fact]
    public void AChainThatStopsByItselfIsReopenedAFewTimes()
    {
        var rig = new MonitorRig { Hear = true, Picks = [new KaraokeMicPick("usb")] };
        rig.Effects["usb"] = new(1);
        rig.Monitor.Refresh();
        var chain = rig.Chains["usb"];
        for (var i = 0; i < KaraokeMonitor.MaximumRestarts; i++) chain.EndByItself();
        Assert.Equal(1 + KaraokeMonitor.MaximumRestarts, chain.Started.Count);
        Assert.Equal(new KaraokeMonitorStatus.Hearing(1), rig.Monitor.Status);
        chain.EndByItself();
        Assert.Equal(1 + KaraokeMonitor.MaximumRestarts, chain.Started.Count);
        Assert.Equal(new KaraokeMonitorStatus.Failed("Mic 1: the microphone stopped. Check it is connected, then turn Hear mics off and on."),
                     rig.Monitor.Status);
    }

    // Ported from KaraokeControlsTests.swift: testALongRunStartsTheRestartCountAgain
    [Fact]
    public void ALongRunStartsTheRestartCountAgain()
    {
        var rig = new MonitorRig { Hear = true, Picks = [new KaraokeMicPick("usb")] };
        rig.Effects["usb"] = new(1);
        rig.Monitor.Refresh();
        var chain = rig.Chains["usb"];
        // Headphones swapped every few minutes all evening: never given up.
        for (var i = 0; i < KaraokeMonitor.MaximumRestarts * 3; i++)
        {
            rig.Time += KaraokeMonitor.StableRun;
            chain.EndByItself();
        }
        Assert.Equal(new KaraokeMonitorStatus.Hearing(1), rig.Monitor.Status);
        Assert.Equal(1 + KaraokeMonitor.MaximumRestarts * 3, chain.Started.Count);
    }

    // Ported from KaraokeControlsTests.swift: testLevelsComeFromTheChainAndFallAway
    [Fact]
    public void LevelsComeFromTheChainAndFallAway()
    {
        var now = 10.0;
        var levels = new KaraokeMicLevels(() => now);
        levels.Report(0.2, "usb", 10);
        levels.Report(0.05, "usb", 10.01);
        now = 10.01;
        Assert.Equal(0.2, levels.Level("usb"));
        levels.Report(0.05, "usb", 10.1);
        now = 10.1;
        Assert.Equal(0.05, levels.Level("usb"));
        levels.Expire(10.2);
        now = 10.2;
        Assert.Equal(0.05, levels.Level("usb"));
        levels.Expire(10.5);
        now = 10.5;
        Assert.Equal(0, levels.Level("usb"));
        levels.Report(4, "x", 11);
        now = 11;
        Assert.Equal(1, levels.Level("x"));
        levels.Expire(20);
    }

    // Ported from KaraokeControlsTests.swift: testTheTestHostsMonitorCanNeverPlay
    [Fact]
    public void TheTestHostsMonitorCanNeverPlay()
    {
        var chain = new KaraokeSilentChain();
        bool? answer = null;
        chain.Authorize(granted => answer = granted);
        Assert.False(answer);
        Assert.Throws<KaraokeMicrophoneException>(() =>
            chain.Start(new KaraokeMicPick("x"), new KaraokeEffectParameters(KaraokeMicEffects.Off), _ => { }, () => { }));
        Assert.False(chain.IsRunning);
    }

    // Windows only: the monitor is audible only while hearing, for scoring's UseHearMics.
    [Fact]
    public void TheMonitorIsAudibleOnlyWhileHearing()
    {
        var rig = new MonitorRig { Picks = [new KaraokeMicPick("usb")] };
        rig.Monitor.Refresh();
        Assert.False(rig.Monitor.Audible);
        rig.Hear = true;
        rig.Monitor.Refresh();
        Assert.True(rig.Monitor.Audible);
        rig.Monitor.Stop();
        Assert.False(rig.Monitor.Audible);
        Assert.Empty(rig.Monitor.HeardIds);
    }

    // ---- The effects, as numbers (Windows only: the Mac's are Apple's audio units) ----

    private const double Rate = 48_000;

    private static float[] Run(KaraokeMicEffects effects, float[] input, int block = 480)
    {
        var chain = new KaraokeMonitorEffects(Rate, new KaraokeEffectParameters(effects));
        var buffer = (float[])input.Clone();
        for (var i = 0; i < buffer.Length; i += block) chain.Process(buffer.AsSpan(i, Math.Min(block, buffer.Length - i)));
        return buffer;
    }

    private static float[] Impulse(int length)
    {
        var x = new float[length];
        x[0] = 1;
        return x;
    }

    [Fact]
    public void TheGainIsTheVolumeSquaredAndOffIsSilent()
    {
        var steady = Enumerable.Repeat(0.5f, 960).ToArray();
        Assert.All(Run(new KaraokeMicEffects(0.5), steady), y => Assert.Equal(0.125f, y, 1e-6f));
        Assert.All(Run(new KaraokeMicEffects(1), steady), y => Assert.Equal(0.5f, y, 1e-6f));
        Assert.All(Run(KaraokeMicEffects.Off, steady), y => Assert.Equal(0f, y));
    }

    [Fact]
    public void TheEchoRepeatsAfterItsTimeAndTheDryVoiceStays()
    {
        var delay = (int)Math.Round(KaraokeEffectParameters.EchoTime * Rate);
        var output = Run(new KaraokeMicEffects(1, echo: 1), Impulse(3 * delay));
        Assert.Equal(0.5f, output[0], 1e-6f);
        for (var i = 1; i < delay; i++) Assert.Equal(0f, output[i]);
        var repeat = output.AsSpan(delay, delay).ToArray().Sum(x => Math.Abs(x));
        Assert.True(repeat > 0.2, "the first repeat, darkened");
        // At steady state the echo adds mix / (1 − feedback): (1 − 0.1) + 0.1 / 0.92 for Hall's echo.
        var hall = new KaraokeMicEffects(1, 0.2, 0, KaraokeEffectPreset.Hall);
        var dc = Run(hall, Enumerable.Repeat(1f, 40 * delay).ToArray());
        Assert.Equal(0.9 + 0.1 / 0.92, dc[^1], 3);
    }

    [Fact]
    public void BypassedEffectsLeaveTheVoiceAlone()
    {
        var random = new Random(3);
        var noise = Enumerable.Range(0, 4800).Select(_ => (float)(random.NextDouble() * 2 - 1)).ToArray();
        Assert.Equal(noise, Run(new KaraokeMicEffects(1), noise));
    }

    [Fact]
    public void LargerRoomsRingLongerAndNothingRunsAway()
    {
        double Tail(KaraokeEffectPreset preset)
        {
            var output = Run(new KaraokeMicEffects(1, reverb: 1, preset: preset), Impulse((int)Rate * 2));
            return KaraokeMonitorEffects.Rms(output.AsSpan((int)(Rate * 0.4), (int)(Rate * 0.4)));
        }
        var room = Tail(KaraokeEffectPreset.Room);
        var hall = Tail(KaraokeEffectPreset.Hall);
        var cathedral = Tail(KaraokeEffectPreset.Stadium);
        Assert.True(room < hall && hall < cathedral, $"{room} < {hall} < {cathedral}");
        var random = new Random(5);
        var loud = Enumerable.Range(0, (int)Rate * 3).Select(_ => (float)(random.NextDouble() * 2 - 1)).ToArray();
        var full = Run(new KaraokeMicEffects(1, 1, 1, KaraokeEffectPreset.Stadium), loud);
        Assert.All(full, y => Assert.True(float.IsFinite(y) && Math.Abs(y) < 4));
        Assert.All(Run(new KaraokeMicEffects(1, 1, 1, KaraokeEffectPreset.Stadium), new float[4800]), y => Assert.Equal(0f, y));
    }

    [Fact]
    public void ParametersSetBetweenBuffersTakeEffectAtTheNext()
    {
        var chain = new KaraokeMonitorEffects(Rate, new KaraokeEffectParameters(new KaraokeMicEffects(1)));
        var buffer = Enumerable.Repeat(1f, 4).ToArray();
        chain.Process(buffer);
        Assert.Equal(1f, buffer[0]);
        chain.Parameters = new KaraokeEffectParameters(new KaraokeMicEffects(0.5));
        buffer = Enumerable.Repeat(1f, 4).ToArray();
        chain.Process(buffer);
        Assert.Equal(0.25f, buffer[0], 1e-6f);
        Assert.Equal(Math.Sqrt(0.5), KaraokeMonitorEffects.Rms([1f, -0f, 1f, 0f]), 9);
    }

    /// <summary>A monitor over fake chains and plain values.</summary>
    private sealed class MonitorRig
    {
        public bool Hear { get; set; }
        public bool Karaoke { get; set; } = true;
        public IReadOnlyList<KaraokeMicPick> Picks { get; set; } = [];
        public Dictionary<string, KaraokeMicEffects> Effects { get; } = [];
        public bool Granted { get; set; } = true;
        public HashSet<string> Failing { get; } = [];
        public int Authorizations { get; set; }
        public double Time { get; set; } = 1_000;
        public Dictionary<string, FakeChain> Chains { get; } = [];
        public KaraokeMonitor Monitor { get; }

        public MonitorRig() =>
            Monitor = new KaraokeMonitor(new KaraokeMonitor.Options
            {
                HearMics = () => Hear,
                Karaoke = () => Karaoke,
                Picks = () => Picks,
                Effects = () => Effects,
                MakeChain = pick =>
                {
                    var chain = new FakeChain(this);
                    Chains[pick.Id] = chain;
                    return chain;
                },
                Clock = () => Time,
            });
    }

    private sealed class FakeChain(MonitorRig rig) : IKaraokeMonitorChain
    {
        private Action? _stopped;

        public bool Running { get; private set; }
        public List<(KaraokeMicPick Pick, KaraokeEffectParameters Parameters)> Started { get; } = [];
        public List<KaraokeEffectParameters> Applied { get; } = [];
        public int Stops { get; private set; }

        public bool IsRunning => Running;

        public void Authorize(Action<bool> done)
        {
            rig.Authorizations++;
            done(rig.Granted);
        }

        public void Start(KaraokeMicPick pick, KaraokeEffectParameters parameters, Action<double> level, Action stopped)
        {
            if (rig.Failing.Contains(pick.Id)) throw new KaraokeMicrophoneException("The microphone isn't connected.");
            Started.Add((pick, parameters));
            Running = true;
            _stopped = stopped;
        }

        public void Apply(KaraokeEffectParameters parameters) => Applied.Add(parameters);

        public void Stop()
        {
            Stops++;
            Running = false;
        }

        /// <summary>The device went away.</summary>
        public void EndByItself()
        {
            Running = false;
            _stopped?.Invoke();
        }
    }
}
