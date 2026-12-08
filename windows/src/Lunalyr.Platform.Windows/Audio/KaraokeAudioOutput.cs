// Karaoke's two sounds through the PC's output (U7), with WASAPI in shared mode: Hear mics (each picked mic played back
// with its echo and reverb, the Mac's AVAudioEngine chain in KaraokeMonitor.swift) and the Cheer pad's player (the Mac's
// KaraokeCheerEnginePlayer: four voices, stopped 3 s after the last sound ends). Written for Windows after b9f8b37 and
// 0dfd93e (Test Builds 180–191); Lunalyr's own lines.
//
// THIS CODE IS NEVER RUN BY A TEST OR A CHECK, and was not run while it was written: it opens a microphone and the
// default output. Tests use Core's silent chain and player (KaraokeSilentChain, KaraokeCheerSilentPlayer); the host hands
// these in only while the app may make sound (not under --demo or --no-playback, nor while PlaybackGuard blocks), and
// each class checks that again itself before opening anything.
//
// Both render in the stream's own format (mono 32-bit float at the source's rate) and let Windows convert to the
// endpoint's mix format (AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | SRC_DEFAULT_QUALITY, from audioclient.h and
// Audiosessiontypes.h of SDK 10.0.26100), so there is no resampler here. Hear mics opens its own capture of the mic in
// shared mode beside scoring's (scoring's endpoint hands out analysed frames, not samples); Windows shares the device.
//
// Where a heard mic plays (the Mac's KaraokeMonitorRoute, 1ae7ae1, Test Build 192): through the PC's default output, not
// into the mic. The Mac joins the mic and its default output into a private aggregate device, because an AVAudioEngine's
// input and output are one device; WASAPI opens the capture and the render endpoints apart, so there is nothing to join
// and only the behaviour is ported (KaraokeMonitorRoute below): the default render endpoint, a mic's own outputs (a
// headphone jack on the same device container) only when they are the default (a headset, used as it is), and, when
// the default output changes, the chain closes and the monitor opens it again on the new one (IMMNotificationClient).

using System.Runtime.InteropServices;
using System.Runtime.InteropServices.Marshalling;
using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.HearMics;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Playback;
using Lunalyr.Core.Visualisers.Capture;

namespace Lunalyr.Platform.Audio;

/// <summary>IAudioRenderClient (audioclient.h): the two methods after IUnknown's.</summary>
[GeneratedComInterface, Guid("F294ACFC-3146-4483-A7BF-ADDCA7C260E2")]
internal partial interface IAudioRenderClient
{
    [PreserveSig] int GetBuffer(uint framesRequested, out nint data);
    [PreserveSig] int ReleaseBuffer(uint framesWritten, uint flags);
}

/// <summary>Opening the default output for a mono float stream that Windows converts.</summary>
internal static unsafe class KaraokeRender
{
    public static readonly Guid IidAudioRenderClient = new("F294ACFC-3146-4483-A7BF-ADDCA7C260E2");
    public const uint StreamFlagsAutoConvertPcm = 0x80000000;
    public const uint StreamFlagsSrcDefaultQuality = 0x08000000;

    /// <summary>Whether sound may be made now: the host's gate and the process's playback guard.</summary>
    public static bool MayPlay(Func<bool> mayPlay) => mayPlay() && !PlaybackGuard.Process.IsBlocked;

    /// <summary>The device container an endpoint belongs to (<c>PKEY_Device_ContainerId</c>, functiondiscoverykeys_devpkey.h).</summary>
    public static readonly PropertyKey DeviceContainerId = new() { FormatId = new("8c7ed206-3f8a-4827-b3ab-ae9e1faefc6c"), PropertyId = 2 };
    private const ushort VtClsid = 72;

    /// <summary>
    /// The default output (multimedia role), initialised for mono float at <paramref name="rate"/> with a buffer of
    /// <paramref name="bufferSeconds"/>, not yet started. On the calling thread, which has initialised COM.
    /// </summary>
    public static (IMMDevice Device, IAudioClient Client, IAudioRenderClient Render, uint Frames) Open(IMMDeviceEnumerator enumerator, double rate,
                                                                                                       double bufferSeconds) =>
        Open(Default(enumerator) ?? throw new KaraokeMicrophoneException("There is no sound output."), rate, bufferSeconds);

    /// <summary>The default output (multimedia role), or null for none.</summary>
    public static IMMDevice? Default(IMMDeviceEnumerator enumerator)
    {
        var hr = enumerator.GetDefaultAudioEndpoint(DataFlow.Render, DeviceRole.Multimedia, out var device);
        if (hr == WasapiNative.ENotFound) return null;
        WasapiNative.Check(hr, "finding the output");
        return device;
    }

    /// <summary>
    /// <paramref name="device"/> (an output, owned from here: released if this throws), initialised for mono float at
    /// <paramref name="rate"/> with a buffer of <paramref name="bufferSeconds"/>, not yet started.
    /// </summary>
    public static (IMMDevice Device, IAudioClient Client, IAudioRenderClient Render, uint Frames) Open(IMMDevice device, double rate, double bufferSeconds)
    {
        IAudioClient? client = null;
        try
        {
            WasapiNative.Check(device.Activate(WasapiNative.IidAudioClient, WasapiNative.ClsctxAll, 0, out var pointer), "opening the output");
            client = WasapiNative.Wrap<IAudioClient>(pointer);
            // WAVEFORMATEX, 18 bytes: tag, channels, rate, bytes a second, block, bits, extra.
            var format = stackalloc byte[18];
            *(ushort*)format = WasapiNative.WaveFormatIeeeFloat;
            *(ushort*)(format + 2) = 1;
            *(uint*)(format + 4) = (uint)Math.Round(rate);
            *(uint*)(format + 8) = (uint)Math.Round(rate) * 4;
            *(ushort*)(format + 12) = 4;
            *(ushort*)(format + 14) = 32;
            *(ushort*)(format + 16) = 0;
            WasapiNative.Check(client.Initialize(WasapiNative.SharedMode, StreamFlagsAutoConvertPcm | StreamFlagsSrcDefaultQuality,
                                                 (long)(bufferSeconds * 10_000_000), 0, (nint)format, 0), "opening the output");
            WasapiNative.Check(client.GetBufferSize(out var frames), "reading the output's buffer");
            WasapiNative.Check(client.GetService(IidAudioRenderClient, out var render), "getting the render client");
            return (device, client, WasapiNative.Wrap<IAudioRenderClient>(render), frames);
        }
        catch
        {
            WasapiNative.Release(client);
            WasapiNative.Release(device);
            throw;
        }
    }

    /// <summary><paramref name="device"/> as Hear mics chooses among outputs: its id and its device container.</summary>
    public static KaraokeOutputEndpoint? Endpoint(IMMDevice device) =>
        WasapiNative.Id(device) is { } id ? new KaraokeOutputEndpoint(id, ContainerOf(device)) : null;

    /// <summary>The device container <paramref name="device"/> belongs to, or null when it doesn't say.</summary>
    public static Guid? ContainerOf(IMMDevice device)
    {
        if (device.OpenPropertyStore(WasapiNative.StgmRead, out var storePointer) < 0 || storePointer == 0) return null;
        var store = WasapiNative.Wrap<IPropertyStore>(storePointer);
        try
        {
            if (store.GetValue(DeviceContainerId, out var value) < 0) return null;
            try
            {
                return value.Type == VtClsid && value.First != 0 ? *(Guid*)value.First : null;
            }
            finally
            {
                WasapiNative.PropVariantClear(ref value);
            }
        }
        finally
        {
            WasapiNative.Release(store);
        }
    }

    /// <summary>Writes as many of <paramref name="samples"/> as fit now; returns how many.</summary>
    public static int Write(IAudioClient client, IAudioRenderClient render, uint bufferFrames, ReadOnlySpan<float> samples)
    {
        WasapiNative.Check(client.GetCurrentPadding(out var padding), "reading the output's padding");
        var count = (int)Math.Min(bufferFrames - Math.Min(padding, bufferFrames), (uint)samples.Length);
        if (count <= 0) return 0;
        WasapiNative.Check(render.GetBuffer((uint)count, out var data), "getting an output buffer");
        samples[..count].CopyTo(new Span<float>((void*)data, count));
        WasapiNative.Check(render.ReleaseBuffer((uint)count, 0), "writing an output buffer");
        return count;
    }
}

/// <summary>An output as Hear mics chooses among them: its endpoint id and the device container it belongs to.</summary>
internal readonly record struct KaraokeOutputEndpoint(string Id, Guid? Container);

/// <summary>Where a heard mic plays: the output, and whether it is one of the mic's own (a headset that is the default).</summary>
internal readonly record struct KaraokeMonitorRouteChoice(KaraokeOutputEndpoint Output, bool MicsOwn);

/// <summary>
/// Where a heard mic plays (the Mac's <c>KaraokeMonitorRoute</c>, 1ae7ae1): the behaviour of its aggregate device, which
/// Windows doesn't need. Pure; the chain asks it with the endpoints it found.
/// </summary>
internal static class KaraokeMonitorRoute
{
    /// <summary>
    /// The container every built-in device shares (<c>{00000000-0000-0000-FFFF-FFFFFFFFFFFF}</c>, the PC itself): a
    /// built-in mic's container says nothing about which outputs are its own.
    /// </summary>
    public static readonly Guid ThisPc = new("00000000-0000-0000-ffff-ffffffffffff");

    /// <summary>
    /// The output a mic in <paramref name="micContainer"/> plays through: the PC's default output
    /// (<paramref name="defaultOutput"/>, multimedia role), even when it is the mic's own (a headset, used as it is, as
    /// the Mac uses a mic that is its default output); never another output, so never the mic's own outputs (a headphone
    /// jack) when they aren't the default. Null with no default output.
    /// </summary>
    public static KaraokeMonitorRouteChoice? Output(KaraokeOutputEndpoint? defaultOutput, Guid? micContainer)
    {
        if (defaultOutput is not { } output || string.IsNullOrEmpty(output.Id)) return null;
        var own = micContainer is { } container && container != Guid.Empty && container != ThisPc && output.Container == container;
        return new KaraokeMonitorRouteChoice(output, own);
    }

    /// <summary>
    /// Whether the default output moved away from <paramref name="playing"/> (an endpoint id): the chain closes, and the
    /// monitor opens it again on the new one (the Mac's default-output listener). Only the multimedia role's render
    /// default counts, the one the chain plays to.
    /// </summary>
    public static bool Moved(DataFlow flow, DeviceRole role, string? newDefault, string playing) =>
        flow == DataFlow.Render && role == DeviceRole.Multimedia && newDefault != playing;
}

/// <summary>Hears the PC's default output change, or the output in use go away, and says so once.</summary>
[GeneratedComClass]
internal sealed partial class KaraokeOutputNotifications(string playing, Action moved) : IMMNotificationClient
{
    private int _said;

    private void Say()
    {
        if (Interlocked.Exchange(ref _said, 1) == 0) moved();
    }

    public int OnDeviceStateChanged(nint id, uint state)
    {
        if (state != WasapiNative.DeviceStateActive && Marshal.PtrToStringUni(id) == playing) Say();
        return 0;
    }

    public int OnDeviceAdded(nint id) => 0;

    public int OnDeviceRemoved(nint id)
    {
        if (Marshal.PtrToStringUni(id) == playing) Say();
        return 0;
    }

    public int OnDefaultDeviceChanged(DataFlow flow, DeviceRole role, nint id)
    {
        if (KaraokeMonitorRoute.Moved(flow, role, id == 0 ? null : Marshal.PtrToStringUni(id), playing)) Say();
        return 0;
    }

    public int OnPropertyValueChanged(nint id, PropertyKey key) => 0;
}

/// <summary>
/// Hear mics' chain for one pick: its input captured, run through its volume, echo and reverb, and played through the
/// PC's default output (<see cref="KaraokeMonitorRoute"/>); its level reported for the meters. One thread per pick.
/// </summary>
public sealed unsafe class KaraokeMonitorOutput : IKaraokeMonitorChain
{
    /// <summary>More than this much queued for the output (s) and new input is dropped: the singer is never heard late.</summary>
    public const double MostLatency = 0.06;

    private readonly Func<bool> _mayPlay;
    private readonly CategoryLogger _log;
    private Thread? _thread;
    private volatile bool _stopping;
    private volatile bool _running;
    /// <summary>The default output changed under the chain: it closes, and the monitor opens it again there.</summary>
    private volatile bool _moved;
    private KaraokeMonitorEffects? _effects;

    /// <param name="mayPlay">False while nothing may be opened or played (--demo, --no-playback).</param>
    public KaraokeMonitorOutput(Func<bool> mayPlay, Logger? logger = null)
    {
        _mayPlay = mayPlay ?? throw new ArgumentNullException(nameof(mayPlay));
        _log = (logger ?? Logger.Null).App;
    }

    public bool IsRunning => _running;

    public void Authorize(Action<bool> done)
    {
        ArgumentNullException.ThrowIfNull(done);
        done(KaraokeRender.MayPlay(_mayPlay) && MicrophoneAccess.Allowed());
    }

    public void Start(KaraokeMicPick pick, KaraokeEffectParameters parameters, Action<double> level, Action stopped)
    {
        ArgumentNullException.ThrowIfNull(pick);
        ArgumentNullException.ThrowIfNull(level);
        ArgumentNullException.ThrowIfNull(stopped);
        if (!KaraokeRender.MayPlay(_mayPlay)) throw new KaraokeMicrophoneException(WasapiMicrophones.ClosedMessage);
        Stop();
        _stopping = false;
        _moved = false;
        var started = new Started();
        var thread = new Thread(() => Run(pick, parameters, level, stopped, started))
        {
            IsBackground = true, Name = "Lunalyr Hear mics", Priority = ThreadPriority.AboveNormal,
        };
        _thread = thread;
        thread.Start();
        if (!started.Ready.Wait(TimeSpan.FromSeconds(5)))
        {
            Stop();
            throw new KaraokeMicrophoneException($"{pick.Device ?? "The microphone"} didn't start in time.");
        }
        if (started.Error is { } error)
        {
            thread.Join(2000);
            throw error as KaraokeMicrophoneException ?? new KaraokeMicrophoneException($"{pick.Device ?? "The microphone"} couldn't be played: {error.Message}");
        }
    }

    public void Apply(KaraokeEffectParameters parameters)
    {
        if (_effects is { } effects) effects.Parameters = parameters;
    }

    public void Stop()
    {
        _stopping = true;
        var thread = _thread;
        _thread = null;
        if (thread is not null && thread != Thread.CurrentThread) thread.Join(2000);
        _running = false;
    }

    private sealed class Started
    {
        public ManualResetEventSlim Ready { get; } = new();
        public Exception? Error { get; set; }
    }

    private void Run(KaraokeMicPick pick, KaraokeEffectParameters parameters, Action<double> level, Action stopped, Started started)
    {
        WasapiNative.CoInitializeEx(0, 0); // multithreaded
        IMMDeviceEnumerator? enumerator = null;
        IMMDevice? input = null, output = null;
        IAudioClient? capture = null, playback = null;
        IAudioCaptureClient? captureClient = null;
        IAudioRenderClient? renderClient = null;
        KaraokeOutputNotifications? notifications = null;
        nint wake = 0, mix = 0;
        var capturing = false;
        var playing = false;
        var name = pick.Device ?? "The microphone";
        try
        {
            enumerator = WasapiNative.CreateEnumerator();
            if (enumerator.GetDevice(pick.Uid, out input) < 0 || input is null
                || input.GetState(out var state) < 0 || state != WasapiNative.DeviceStateActive)
                throw new KaraokeMicrophoneException($"{name} isn't connected.");
            var hr = input.Activate(WasapiNative.IidAudioClient, WasapiNative.ClsctxAll, 0, out var pointer);
            if (hr == WasapiNative.EAccessDenied) throw new KaraokeMicrophoneException(MicrophoneAccess.DeniedMessage);
            WasapiNative.Check(hr, "opening the microphone");
            capture = WasapiNative.Wrap<IAudioClient>(pointer);
            WasapiNative.Check(capture.GetMixFormat(out mix), "reading the microphone's format");
            var size = 18 + *(ushort*)(mix + 16);
            var format = WasapiMicrophones.FormatOf(new ReadOnlySpan<byte>((void*)mix, Math.Clamp(size, 16, 64)))
                         ?? throw new KaraokeMicrophoneException($"{name} uses a format Lunalyr can't read.");
            hr = capture.Initialize(WasapiNative.SharedMode, WasapiNative.StreamFlagsEventCallback, 200_000, 0, mix, 0);
            if (hr == WasapiNative.EAccessDenied) throw new KaraokeMicrophoneException(MicrophoneAccess.DeniedMessage);
            WasapiNative.Check(hr, "opening the microphone");
            wake = WasapiNative.CreateEvent(0, false, false, 0);
            WasapiNative.Check(capture.SetEventHandle(wake), "setting the microphone's event");
            WasapiNative.Check(capture.GetService(WasapiNative.IidAudioCaptureClient, out var captureInstance), "getting the capture client");
            captureClient = WasapiNative.Wrap<IAudioCaptureClient>(captureInstance);

            // The PC's default output, never the mic's own outputs unless they are it (KaraokeMonitorRoute).
            output = KaraokeRender.Default(enumerator);
            var route = KaraokeMonitorRoute.Output(output is null ? null : KaraokeRender.Endpoint(output), KaraokeRender.ContainerOf(input))
                        ?? throw new KaraokeMicrophoneException("No sound output is available.");
            IAudioClient client;
            uint frames;
            var chosen = output!;
            output = null; // owned by Open from here
            (output, client, renderClient, frames) = KaraokeRender.Open(chosen, format.SampleRate, 0.1);
            playback = client;
            notifications = new KaraokeOutputNotifications(route.Output.Id, () => _moved = true);
            if (enumerator.RegisterEndpointNotificationCallback(notifications) < 0) notifications = null;
            _effects = new KaraokeMonitorEffects(format.SampleRate, parameters);

            WasapiNative.Check(playback.Start(), "starting the output");
            playing = true;
            WasapiNative.Check(capture.Start(), "starting the microphone");
            capturing = true;
            _running = true;
            _log.Info($"Karaoke: Hear mics plays {name} through the PC's default output{(route.MicsOwn ? ", the mic's own" : "")} "
                      + $"({(int)format.SampleRate} Hz). Nothing is recorded.");
            started.Ready.Set();
            Loop(captureClient, playback, renderClient, frames, wake, format, pick.Channel, level);
            if (_moved && !_stopping) _log.Info($"Karaoke: the PC's sound output changed; Hear mics opens {name} again there.");
        }
        catch (Exception ex) when (!started.Ready.IsSet)
        {
            started.Error = ex;
            started.Ready.Set();
        }
        catch (Exception ex)
        {
            if (!_stopping) _log.Warn($"Karaoke: Hear mics stopped playing {name}.", ex);
        }
        finally
        {
            var byItself = _running && !_stopping;
            _running = false;
            if (capturing) capture?.Stop();
            if (playing) playback?.Stop();
            if (mix != 0) WasapiNative.CoTaskMemFree(mix);
            if (wake != 0) WasapiNative.CloseHandle(wake);
            if (notifications is not null) enumerator?.UnregisterEndpointNotificationCallback(notifications);
            WasapiNative.Release(captureClient);
            WasapiNative.Release(renderClient);
            WasapiNative.Release(capture);
            WasapiNative.Release(playback);
            WasapiNative.Release(input);
            WasapiNative.Release(output);
            WasapiNative.Release(enumerator);
            WasapiNative.CoUninitialize();
            _effects = null;
            if (byItself) stopped();
        }
    }

    private void Loop(IAudioCaptureClient capture, IAudioClient playback, IAudioRenderClient render, uint renderFrames, nint wake, PcmFormat format,
                      int? channel, Action<double> level)
    {
        var interleaved = new float[format.Channels * 4_096];
        var most = (uint)(MostLatency * format.SampleRate);
        while (!_stopping && !_moved)
        {
            WasapiNative.WaitForSingleObject(wake, 20);
            while (!_stopping && !_moved)
            {
                WasapiNative.Check(capture.GetNextPacketSize(out var next), "reading the next packet");
                if (next == 0) break;
                WasapiNative.Check(capture.GetBuffer(out var data, out var frames, out var flags, out _, out _), "reading a packet");
                float[]? mono;
                try
                {
                    var count = (int)frames;
                    if (count <= 0) continue;
                    if (interleaved.Length < count * format.Channels) interleaved = new float[count * format.Channels];
                    var samples = interleaved.AsSpan(0, count * format.Channels);
                    if ((flags & WasapiNative.BufferFlagsSilent) != 0 || data == 0) samples.Clear();
                    else WasapiMicrophones.Decode(new ReadOnlySpan<byte>((void*)data, count * format.BlockAlign), format, count, samples);
                    mono = KaraokeChannelSplit.Samples(samples, format.Channels, count, channel);
                }
                finally
                {
                    capture.ReleaseBuffer(frames);
                }
                if (mono is null) continue;
                level(KaraokeMonitorEffects.Rms(mono));
                _effects?.Process(mono);
                // Behind (the output's clock runs slower, or a stall): this packet is dropped rather than heard late.
                WasapiNative.Check(playback.GetCurrentPadding(out var padding), "reading the output's padding");
                if (padding > most) continue;
                KaraokeRender.Write(playback, render, renderFrames, mono);
            }
        }
    }
}

/// <summary>
/// The Cheer pad's player through the default output: up to four sounds at once (a fifth replaces the oldest), each at its
/// volume, mixed with the song by Windows; the output closes 3 s after the last sound ends. The sounds come from
/// <c>source</c>: the bundled recordings (KaraokeCheerRecordings, the Mac's f990254), or the ones made in code
/// (KaraokeCheerSynth) when a recording can't be read.
/// </summary>
public sealed unsafe class KaraokeCheerOutput : IKaraokeCheerPlayer, IDisposable
{
    public const int Voices = 4;
    public const double IdleStop = 3.0;

    private readonly Func<bool> _mayPlay;
    private readonly Func<KaraokeCheerSound, float[]> _source;
    private readonly double _rate;
    private readonly CategoryLogger _log;
    private readonly Lock _lock = new();
    private readonly Dictionary<KaraokeCheerSound, float[]> _sounds = [];
    private readonly List<Voice> _voices = [];
    private bool _running;
    private volatile bool _disposed;

    private sealed class Voice(float[] samples, float volume)
    {
        public float[] Samples { get; } = samples;
        public float Volume { get; } = volume;
        public int Position { get; set; }
    }

    /// <param name="mayPlay">False while nothing may be played (--demo, --no-playback).</param>
    /// <param name="source">Each sound's samples, mono at <paramref name="sampleRate"/> (default: its recording, or made in code).</param>
    public KaraokeCheerOutput(Func<bool> mayPlay, Logger? logger = null, Func<KaraokeCheerSound, float[]>? source = null,
                              double sampleRate = KaraokeCheerSynth.SampleRate)
    {
        _mayPlay = mayPlay ?? throw new ArgumentNullException(nameof(mayPlay));
        _source = source ?? KaraokeCheerRecordings.Source(logger: logger);
        _rate = sampleRate;
        _log = (logger ?? Logger.Null).App;
    }

    public void Play(KaraokeCheerSound sound, double volume)
    {
        if (_disposed || !(volume > 0.005) || !KaraokeRender.MayPlay(_mayPlay)) return;
        lock (_lock)
        {
            if (!_sounds.TryGetValue(sound, out var samples)) _sounds[sound] = samples = _source(sound);
            if (_voices.Count >= Voices) _voices.RemoveAt(0);
            _voices.Add(new Voice(samples, (float)Math.Clamp(volume, 0, 1)));
            if (_running) return;
            _running = true;
        }
        new Thread(Run) { IsBackground = true, Name = "Lunalyr Cheer pad" }.Start();
    }

    public void Dispose() => _disposed = true;

    private void Run()
    {
        WasapiNative.CoInitializeEx(0, 0);
        IMMDeviceEnumerator? enumerator = null;
        IMMDevice? device = null;
        IAudioClient? client = null;
        IAudioRenderClient? render = null;
        var started = false;
        var idle = false;
        try
        {
            enumerator = WasapiNative.CreateEnumerator();
            uint frames;
            (device, client, render, frames) = KaraokeRender.Open(enumerator, _rate, 0.1);
            var mix = new float[frames];
            var quietSince = double.NaN;
            var clock = System.Diagnostics.Stopwatch.StartNew();
            while (!_disposed)
            {
                WasapiNative.Check(client.GetCurrentPadding(out var padding), "reading the output's padding");
                var free = (int)(frames - Math.Min(padding, frames));
                int written;
                lock (_lock)
                {
                    if (_voices.Count == 0)
                    {
                        if (double.IsNaN(quietSince)) quietSince = clock.Elapsed.TotalSeconds;
                        if (clock.Elapsed.TotalSeconds - quietSince >= IdleStop)
                        {
                            // Quiet: a Play from now on starts a new thread, so nothing below touches the voices again.
                            _running = false;
                            idle = true;
                            break;
                        }
                    }
                    else quietSince = double.NaN;
                    written = Mix(mix.AsSpan(0, free));
                }
                if (written > 0)
                {
                    KaraokeRender.Write(client, render, frames, mix.AsSpan(0, written));
                    if (!started)
                    {
                        WasapiNative.Check(client.Start(), "starting the output");
                        started = true;
                    }
                }
                Thread.Sleep(10);
            }
        }
        catch (Exception ex)
        {
            _log.Warn("Karaoke: the Cheer pad couldn't play.", ex);
        }
        finally
        {
            if (!idle)
            {
                lock (_lock)
                {
                    _running = false;
                    _voices.Clear();
                }
            }
            if (started) client?.Stop();
            WasapiNative.Release(render);
            WasapiNative.Release(client);
            WasapiNative.Release(device);
            WasapiNative.Release(enumerator);
            WasapiNative.CoUninitialize();
        }
    }

    /// <summary>Mixes the voices into <paramref name="into"/> (under the lock); the frames written, 0 when none play.</summary>
    private int Mix(Span<float> into)
    {
        if (_voices.Count == 0 || into.IsEmpty) return 0;
        into.Clear();
        foreach (var voice in _voices)
        {
            var left = Math.Min(into.Length, voice.Samples.Length - voice.Position);
            for (var i = 0; i < left; i++) into[i] += voice.Samples[voice.Position + i] * voice.Volume;
            voice.Position += left;
        }
        _voices.RemoveAll(v => v.Position >= v.Samples.Length);
        for (var i = 0; i < into.Length; i++) into[i] = Math.Clamp(into[i], -1f, 1f);
        return into.Length;
    }
}
