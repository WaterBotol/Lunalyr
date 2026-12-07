// Hear mics' effects as plain arithmetic on float buffers: the gain, the echo and the reverb that the Mac gets from
// AVAudioMixerNode, AVAudioUnitDelay and AVAudioUnitReverb. Windows has no such units in the box, so they are written
// here (a Windows adaptation; the parameters are the Mac's, KaraokeEffectParameters), and Lunalyr.Platform.Windows'
// monitor chain runs them between its capture and its render stream. Nothing here opens a device: the tests feed buffers
// of numbers and read numbers back.
//
// - Echo: a delay line of EchoTime with feedback, its repeats darkened by a one-pole low-pass, crossfaded with the dry
//   voice by the wet share (as wetDryMix does).
// - Reverb: Schroeder's room (four damped combs in parallel, two all-passes after), its size and decay by the room, the
//   same crossfade.
//
// Process runs on the audio thread; Parameters may be set from any thread (the newest set is read once per buffer).

namespace Lunalyr.Core.Karaoke.HearMics;

/// <summary>A delay with feedback and darkened repeats: the echo.</summary>
public sealed class KaraokeEcho
{
    private readonly float[] _line;
    private readonly double _lowPass;
    private int _at;
    private double _dark;

    public KaraokeEcho(double sampleRate, double lowPassHz = KaraokeEffectParameters.EchoLowPass)
    {
        if (!(sampleRate > 0)) throw new ArgumentOutOfRangeException(nameof(sampleRate));
        SampleRate = sampleRate;
        _line = new float[Math.Max(1, (int)Math.Round(KaraokeEffectParameters.EchoTime * sampleRate))];
        _lowPass = 1 - Math.Exp(-2 * Math.PI * Math.Min(lowPassHz, sampleRate * 0.45) / sampleRate);
    }

    public double SampleRate { get; }

    /// <summary>The repeat, in samples.</summary>
    public int Delay => _line.Length;

    /// <summary>Runs the echo over <paramref name="buffer"/> in place: <paramref name="feedback"/> and <paramref name="mix"/> are percent.</summary>
    public void Process(Span<float> buffer, double feedback, double mix)
    {
        var fb = Math.Clamp(feedback / 100, 0, 0.95);
        var wet = Math.Clamp(mix / 100, 0, 1);
        for (var i = 0; i < buffer.Length; i++)
        {
            var x = (double)buffer[i];
            _dark += (_line[_at] - _dark) * _lowPass;
            _line[_at] = (float)(x + fb * _dark);
            _at = (_at + 1) % _line.Length;
            buffer[i] = (float)(x * (1 - wet) + _dark * wet);
        }
    }

    /// <summary>Forgets the repeats (bypassed, or reopened).</summary>
    public void Clear()
    {
        Array.Clear(_line);
        _at = 0;
        _dark = 0;
    }
}

/// <summary>Schroeder's room, sized and damped by <see cref="KaraokeReverbRoom"/>: the reverb.</summary>
public sealed class KaraokeReverb
{
    /// <summary>The combs' lengths (s) in a medium room; larger rooms scale them.</summary>
    private static readonly double[] CombSeconds = [0.0297, 0.0371, 0.0411, 0.0437];
    private static readonly double[] AllPassSeconds = [0.005, 0.0017];
    private const double LargestScale = 1.6;

    private readonly float[][] _combs;
    private readonly int[] _combAt;
    private readonly double[] _damp;
    private readonly float[][] _allPasses;
    private readonly int[] _allPassAt;
    private readonly int[] _combLength;
    private KaraokeReverbRoom? _room;
    private double _feedback;
    private double _damping;

    public KaraokeReverb(double sampleRate)
    {
        if (!(sampleRate > 0)) throw new ArgumentOutOfRangeException(nameof(sampleRate));
        SampleRate = sampleRate;
        _combs = [.. CombSeconds.Select(s => new float[Math.Max(1, (int)(s * LargestScale * sampleRate))])];
        _combLength = new int[CombSeconds.Length];
        _combAt = new int[CombSeconds.Length];
        _damp = new double[CombSeconds.Length];
        _allPasses = [.. AllPassSeconds.Select(s => new float[Math.Max(1, (int)(s * sampleRate))])];
        _allPassAt = new int[AllPassSeconds.Length];
        Load(KaraokeReverbRoom.MediumRoom);
    }

    public double SampleRate { get; }

    /// <summary>Each room's size (against a medium room's combs), decay (comb feedback) and damping of the highs.</summary>
    public static (double Scale, double Feedback, double Damping) Shape(KaraokeReverbRoom room) => room switch
    {
        KaraokeReverbRoom.LargeHall => (1.3, 0.84, 0.35),
        KaraokeReverbRoom.Cathedral => (LargestScale, 0.90, 0.25),
        _ => (1.0, 0.74, 0.5),
    };

    /// <summary>Sets the room (a new room starts empty, as loading a factory preset does).</summary>
    public void Load(KaraokeReverbRoom room)
    {
        if (_room == room) return;
        _room = room;
        var (scale, feedback, damping) = Shape(room);
        _feedback = feedback;
        _damping = damping;
        for (var c = 0; c < _combs.Length; c++) _combLength[c] = Math.Clamp((int)(CombSeconds[c] * scale * SampleRate), 1, _combs[c].Length);
        Clear();
    }

    /// <summary>Runs the reverb over <paramref name="buffer"/> in place, <paramref name="mix"/> percent wet.</summary>
    public void Process(Span<float> buffer, double mix)
    {
        var wet = Math.Clamp(mix / 100, 0, 1);
        for (var i = 0; i < buffer.Length; i++)
        {
            var x = (double)buffer[i];
            var sum = 0.0;
            for (var c = 0; c < _combs.Length; c++)
            {
                var line = _combs[c];
                var at = _combAt[c];
                var y = (double)line[at];
                _damp[c] += (y - _damp[c]) * (1 - _damping);
                line[at] = (float)(x + _damp[c] * _feedback);
                _combAt[c] = (at + 1) % _combLength[c];
                sum += y * 0.25;
            }
            for (var a = 0; a < _allPasses.Length; a++)
            {
                var line = _allPasses[a];
                var at = _allPassAt[a];
                var buffered = (double)line[at];
                var y = -0.7 * sum + buffered;
                line[at] = (float)(sum + 0.7 * y);
                _allPassAt[a] = (at + 1) % line.Length;
                sum = y;
            }
            buffer[i] = (float)(x * (1 - wet) + sum * wet);
        }
    }

    public void Clear()
    {
        foreach (var line in _combs) Array.Clear(line);
        foreach (var line in _allPasses) Array.Clear(line);
        Array.Clear(_combAt);
        Array.Clear(_allPassAt);
        Array.Clear(_damp);
    }
}

/// <summary>One heard mic's effects: gain → echo → reverb, on mono buffers at one sample rate.</summary>
public sealed class KaraokeMonitorEffects
{
    private readonly KaraokeEcho _echo;
    private readonly KaraokeReverb _reverb;
    private volatile Box _parameters;
    private bool _echoOn, _reverbOn;

    private sealed record Box(KaraokeEffectParameters Value);

    public KaraokeMonitorEffects(double sampleRate, KaraokeEffectParameters parameters)
    {
        _echo = new KaraokeEcho(sampleRate);
        _reverb = new KaraokeReverb(sampleRate);
        _parameters = new Box(parameters);
    }

    /// <summary>The sliders' values; set from any thread, read by the next buffer.</summary>
    public KaraokeEffectParameters Parameters
    {
        get => _parameters.Value;
        set => _parameters = new Box(value);
    }

    /// <summary>Runs the chain over <paramref name="buffer"/> in place. The audio thread.</summary>
    public void Process(Span<float> buffer)
    {
        var p = _parameters.Value;
        var gain = (float)Math.Clamp(p.Gain, 0, 1);
        for (var i = 0; i < buffer.Length; i++) buffer[i] *= gain;
        if (p.DelayBypass)
        {
            if (_echoOn) _echo.Clear();
            _echoOn = false;
        }
        else
        {
            _echoOn = true;
            _echo.Process(buffer, p.DelayFeedback, p.DelayMix);
        }
        _reverb.Load(p.ReverbRoom);
        if (p.ReverbBypass)
        {
            if (_reverbOn) _reverb.Clear();
            _reverbOn = false;
        }
        else
        {
            _reverbOn = true;
            _reverb.Process(buffer, p.ReverbMix);
        }
    }

    /// <summary>The RMS of <paramref name="buffer"/> (0…1 for full-scale audio), for the meters.</summary>
    public static double Rms(ReadOnlySpan<float> buffer)
    {
        if (buffer.IsEmpty) return 0;
        var sum = 0.0;
        foreach (var x in buffer) sum += (double)x * x;
        return Math.Sqrt(sum / buffer.Length);
    }
}
