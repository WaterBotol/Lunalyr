// Karaoke scoring's microphones on Windows: listing the capture endpoints and capturing the picked ones with WASAPI in
// shared mode. Written for Windows after the Mac's KaraokeMicrophone.swift (a201739, 58b3bfc, 929bb9e; Test Builds
// 180–191), whose Core Audio parts don't carry over:
//   * Listing reads each active capture endpoint's name, bus and engine format from its property store. It opens no
//     stream and activates nothing, so it never turns a microphone on.
//   * A microphone opens only when a pick's input is started (Scoring on, the mic picked, Karaoke on), and closes when
//     the last pick on it stops. Each endpoint is opened once however many of its inputs are picked; its buffers are
//     decoded once, split per pick (KaraokeChannelSplit), cut into 10 ms frames and analysed (KaraokeFrameCutter), and
//     dropped. Nothing is recorded, saved or uploaded, and nothing is ever played: there is no render client.
//   * Frames are stamped on the performance counter (WASAPI's QPC position, the same clock as Stopwatch), so devices
//     line up on the song.
//   * Never under --demo or --no-playback: the host passes a gate that refuses to open anything then.

using System.Buffers.Binary;
using System.Runtime.InteropServices;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Logging;
using Lunalyr.Core.Visualisers.Capture;

namespace Lunalyr.Platform.Audio;

/// <summary>The PC's microphones for Karaoke scoring: the list, and one input per pick.</summary>
/// <param name="mayOpen">False while nothing may be opened (--demo, --no-playback): starting an input then fails.</param>
public sealed class WasapiMicrophones(Logger? logger = null, Func<bool>? mayOpen = null) : IKaraokeInputDevices
{
    public const string ClosedMessage = "Microphones aren't opened in this mode.";

    private readonly CategoryLogger _log = (logger ?? Logger.Null).App;
    private readonly Func<bool> _mayOpen = mayOpen ?? (() => true);
    private readonly Lock _lock = new();
    private readonly Dictionary<string, MicrophoneEndpoint> _open = new(StringComparer.Ordinal);

    /// <summary>The active capture endpoints, as Windows lists them. Opens nothing.</summary>
    public IReadOnlyList<KaraokeInputDevice> InputDevices()
    {
        var com = WasapiNative.CoInitializeEx(0, 0);
        IMMDeviceEnumerator? enumerator = null;
        IMMDeviceCollection? collection = null;
        var devices = new List<KaraokeInputDevice>();
        try
        {
            enumerator = WasapiNative.CreateEnumerator();
            WasapiNative.Check(enumerator.EnumAudioEndpoints(DataFlow.Capture, WasapiNative.DeviceStateActive, out var list), "listing the microphones");
            collection = WasapiNative.Wrap<IMMDeviceCollection>(list);
            WasapiNative.Check(collection.GetCount(out var count), "counting the microphones");
            for (var index = 0u; index < count; index++)
            {
                if (collection.Item(index, out var device) < 0 || device is null) continue;
                try
                {
                    if (Describe(device) is { } described) devices.Add(described);
                }
                finally
                {
                    WasapiNative.Release(device);
                }
            }
        }
        catch (Exception ex)
        {
            _log.Warn("Karaoke: couldn't list the microphones.", ex);
        }
        finally
        {
            WasapiNative.Release(collection);
            WasapiNative.Release(enumerator);
            if (com >= 0) WasapiNative.CoUninitialize();
        }
        return devices;
    }

    /// <summary>A pick's input: it opens its device when started.</summary>
    public IKaraokeAudioInput MakeInput() => new Input(this);

    /// <summary>Closes every open microphone (quit).</summary>
    public void CloseAll()
    {
        MicrophoneEndpoint[] open;
        lock (_lock)
        {
            open = [.. _open.Values];
            _open.Clear();
        }
        foreach (var endpoint in open) endpoint.Dispose();
    }

    private static KaraokeInputDevice? Describe(IMMDevice device)
    {
        if (WasapiNative.Id(device) is not { } id) return null;
        if (device.OpenPropertyStore(WasapiNative.StgmRead, out var storePointer) < 0 || storePointer == 0) return null;
        var store = WasapiNative.Wrap<IPropertyStore>(storePointer);
        try
        {
            var name = ReadString(store, WasapiNative.DeviceFriendlyName) ?? "Microphone";
            var transport = TransportOf(ReadString(store, WasapiNative.DeviceEnumeratorName));
            var channels = ReadBlob(store, WasapiNative.AudioEngineDeviceFormat) is { } blob ? ChannelsOf(blob) : null;
            return new KaraokeInputDevice(id, name, channels ?? 1, transport);
        }
        finally
        {
            WasapiNative.Release(store);
        }
    }

    private static string? ReadString(IPropertyStore store, PropertyKey key)
    {
        if (store.GetValue(key, out var value) < 0) return null;
        try
        {
            return value.Type == WasapiNative.VtLpwstr && value.First != 0 ? Marshal.PtrToStringUni(value.First) : null;
        }
        finally
        {
            WasapiNative.PropVariantClear(ref value);
        }
    }

    private static byte[]? ReadBlob(IPropertyStore store, PropertyKey key)
    {
        if (store.GetValue(key, out var value) < 0) return null;
        try
        {
            // A BLOB's union is its size (32 bits, padded) then its data pointer.
            var size = (int)(uint)value.First;
            if (value.Type != WasapiNative.VtBlob || value.Second == 0 || size is <= 0 or > 4096) return null;
            var bytes = new byte[size];
            Marshal.Copy(value.Second, bytes, 0, size);
            return bytes;
        }
        finally
        {
            WasapiNative.PropVariantClear(ref value);
        }
    }

    /// <summary>How a device is connected, from the bus its driver enumerates it on.</summary>
    internal static KaraokeTransport TransportOf(string? enumerator) => enumerator?.ToUpperInvariant() switch
    {
        "USB" => KaraokeTransport.Usb,
        "BTHENUM" or "BTHHFENUM" or "BTHLE" or "BTHLEDEVICE" => KaraokeTransport.Bluetooth,
        "HDAUDIO" or "INTELAUDIO" or "ACPI" => KaraokeTransport.BuiltIn,
        "PCI" => KaraokeTransport.Pci,
        "1394" => KaraokeTransport.FireWire,
        _ => KaraokeTransport.Other,
    };

    /// <summary>The channel count of a <c>WAVEFORMATEX</c> (null when the blob is too short or says none).</summary>
    internal static int? ChannelsOf(ReadOnlySpan<byte> waveFormat)
    {
        if (waveFormat.Length < 16) return null;
        var channels = BinaryPrimitives.ReadUInt16LittleEndian(waveFormat[2..]);
        return channels > 0 ? channels : null;
    }

    /// <summary>
    /// The format of a <c>WAVEFORMATEX</c> (its extensible sub-format resolved), keeping every channel: null for what
    /// capture can't decode.
    /// </summary>
    internal static PcmFormat? FormatOf(ReadOnlySpan<byte> waveFormat)
    {
        if (waveFormat.Length < 16) return null;
        var tag = BinaryPrimitives.ReadUInt16LittleEndian(waveFormat);
        var channels = BinaryPrimitives.ReadUInt16LittleEndian(waveFormat[2..]);
        var rate = BinaryPrimitives.ReadUInt32LittleEndian(waveFormat[4..]);
        var blockAlign = BinaryPrimitives.ReadUInt16LittleEndian(waveFormat[12..]);
        var bits = BinaryPrimitives.ReadUInt16LittleEndian(waveFormat[14..]);
        var isFloat = tag == WasapiNative.WaveFormatIeeeFloat;
        int valid = bits;
        var known = tag is WasapiNative.WaveFormatPcm or WasapiNative.WaveFormatIeeeFloat;
        if (tag == WasapiNative.WaveFormatExtensible)
        {
            if (waveFormat.Length < 40 || BinaryPrimitives.ReadUInt16LittleEndian(waveFormat[16..]) < 22) return null;
            valid = BinaryPrimitives.ReadUInt16LittleEndian(waveFormat[18..]);
            var subtype = new Guid(waveFormat.Slice(24, 16));
            isFloat = subtype == WasapiNative.SubtypeIeeeFloat;
            known = isFloat || subtype == WasapiNative.SubtypePcm;
        }
        return known ? PcmFormat.From(isFloat, bits, valid, channels, blockAlign, rate) : null;
    }

    /// <summary>Decodes <paramref name="frames"/> interleaved frames of every channel into <paramref name="interleaved"/> (−1…1).</summary>
    internal static void Decode(ReadOnlySpan<byte> data, PcmFormat format, int frames, Span<float> interleaved)
    {
        var width = format.SampleBytes;
        var count = frames * format.Channels;
        for (var i = 0; i < count; i++)
        {
            var s = data.Slice(i / format.Channels * format.BlockAlign + i % format.Channels * width, width);
            var value = format.Encoding switch
            {
                PcmEncoding.Float32 => BinaryPrimitives.ReadSingleLittleEndian(s),
                PcmEncoding.Float64 => (float)BinaryPrimitives.ReadDoubleLittleEndian(s),
                PcmEncoding.Int16 => BinaryPrimitives.ReadInt16LittleEndian(s) / 32_768f,
                PcmEncoding.Int24 => ((s[0] | (s[1] << 8) | (s[2] << 16)) << 8 >> 8) / 8_388_608f,
                _ => BinaryPrimitives.ReadInt32LittleEndian(s) / 2_147_483_648f,
            };
            interleaved[i] = float.IsFinite(value) ? value : 0;
        }
    }

    /// <summary>The pick's endpoint, opened if it isn't yet. Throws <see cref="KaraokeMicrophoneException"/>.</summary>
    private MicrophoneEndpoint Acquire(KaraokeMicPick pick)
    {
        if (!_mayOpen()) throw new KaraokeMicrophoneException(ClosedMessage);
        lock (_lock)
        {
            if (_open.TryGetValue(pick.Uid, out var running) && running.Alive) return running;
            running?.Dispose();
            var endpoint = new MicrophoneEndpoint(pick, _log);
            _open[pick.Uid] = endpoint;
            try
            {
                endpoint.Start();
            }
            catch
            {
                _open.Remove(pick.Uid);
                endpoint.Dispose();
                throw;
            }
            return endpoint;
        }
    }

    private void Release(MicrophoneEndpoint endpoint)
    {
        lock (_lock)
        {
            if (!endpoint.Unused) return;
            if (_open.TryGetValue(endpoint.Uid, out var current) && current == endpoint) _open.Remove(endpoint.Uid);
        }
        endpoint.Dispose();
    }

    /// <summary>One pick's input: a subscriber on its endpoint's shared capture.</summary>
    private sealed class Input(WasapiMicrophones owner) : IKaraokeAudioInput
    {
        private MicrophoneEndpoint? _endpoint;
        private MicrophoneEndpoint.Subscriber? _subscriber;

        public bool IsRunning => _endpoint is { Alive: true } && _subscriber is not null;

        public void Authorize(Action<bool> done) => done(MicrophoneAccess.Allowed());

        public void Start(KaraokeMicPick pick, Action<KaraokeInputFrame> onFrame)
        {
            Stop();
            // The gate comes first: under --demo or --no-playback nothing is read or opened.
            if (!owner._mayOpen()) throw new KaraokeMicrophoneException(ClosedMessage);
            if (!MicrophoneAccess.Allowed()) throw new KaraokeMicrophoneException(MicrophoneAccess.DeniedMessage);
            var endpoint = owner.Acquire(pick);
            if (pick.Channel is { } channel && channel >= endpoint.Channels)
            {
                owner.Release(endpoint);
                throw new KaraokeMicrophoneException($"{endpoint.Name} has no Input {channel + 1}.");
            }
            _subscriber = endpoint.Subscribe(pick.Channel, onFrame);
            _endpoint = endpoint;
        }

        public void Stop()
        {
            if (_endpoint is not { } endpoint) return;
            if (_subscriber is { } subscriber) endpoint.Unsubscribe(subscriber);
            _endpoint = null;
            _subscriber = null;
            owner.Release(endpoint);
        }
    }
}

/// <summary>One capture endpoint opened in shared mode on its own thread, feeding every pick on it.</summary>
internal sealed unsafe class MicrophoneEndpoint : IDisposable
{
    private readonly KaraokeMicPick _pick;
    private readonly CategoryLogger _log;
    private readonly ManualResetEventSlim _ready = new();
    private readonly Lock _lock = new();
    private Subscriber[] _subscribers = [];
    private volatile bool _stopping, _dead;
    private Thread? _thread;
    private Exception? _startError;

    public MicrophoneEndpoint(KaraokeMicPick pick, CategoryLogger log)
    {
        _pick = pick;
        _log = log;
        Name = pick.Device ?? "The microphone";
    }

    public string Uid => _pick.Uid;

    public string Name { get; }

    public int Channels { get; private set; }

    /// <summary>The capture thread runs.</summary>
    public bool Alive => !_dead && !_stopping;

    public bool Unused
    {
        get { lock (_lock) return _subscribers.Length == 0; }
    }

    /// <summary>One pick reading this endpoint: its channel (null = mixed), its own frame cutter and its callback.</summary>
    internal sealed class Subscriber(int? channel, Action<KaraokeInputFrame> onFrame)
    {
        public int? Channel { get; } = channel;
        public KaraokeFrameCutter Cutter { get; } = new();
        public Action<KaraokeInputFrame> OnFrame { get; } = onFrame;
    }

    public Subscriber Subscribe(int? channel, Action<KaraokeInputFrame> onFrame)
    {
        var subscriber = new Subscriber(channel, onFrame);
        lock (_lock) _subscribers = [.. _subscribers, subscriber];
        return subscriber;
    }

    public void Unsubscribe(Subscriber subscriber)
    {
        lock (_lock) _subscribers = [.. _subscribers.Where(s => s != subscriber)];
    }

    /// <summary>Opens the endpoint and returns once it captures; throws <see cref="KaraokeMicrophoneException"/>.</summary>
    public void Start()
    {
        _thread = new Thread(Run) { IsBackground = true, Name = "Lunalyr microphone", Priority = ThreadPriority.AboveNormal };
        _thread.Start();
        if (!_ready.Wait(TimeSpan.FromSeconds(5)))
        {
            Dispose();
            throw new KaraokeMicrophoneException($"{Name} didn't start in time.");
        }
        if (_startError is { } error)
        {
            _thread.Join(2000);
            throw error as KaraokeMicrophoneException ?? new KaraokeMicrophoneException($"{Name} couldn't be opened: {error.Message}");
        }
    }

    private void Run()
    {
        WasapiNative.CoInitializeEx(0, 0); // multithreaded
        IMMDeviceEnumerator? enumerator = null;
        IMMDevice? device = null;
        IAudioClient? client = null;
        IAudioCaptureClient? capture = null;
        nint wake = 0, mix = 0;
        var started = false;
        try
        {
            enumerator = WasapiNative.CreateEnumerator();
            if (enumerator.GetDevice(_pick.Uid, out device) < 0 || device is null
                || device.GetState(out var state) < 0 || state != WasapiNative.DeviceStateActive)
                throw new KaraokeMicrophoneException($"{Name} isn't connected.");
            var hr = device.Activate(WasapiNative.IidAudioClient, WasapiNative.ClsctxAll, 0, out var clientPointer);
            if (hr == WasapiNative.EAccessDenied) throw new KaraokeMicrophoneException(MicrophoneAccess.DeniedMessage);
            WasapiNative.Check(hr, "opening the microphone");
            client = WasapiNative.Wrap<IAudioClient>(clientPointer);
            WasapiNative.Check(client.GetMixFormat(out mix), "reading the microphone's format");
            var size = 18 + *(ushort*)(mix + 16);
            var format = WasapiMicrophones.FormatOf(new ReadOnlySpan<byte>((void*)mix, Math.Clamp(size, 16, 64)))
                         ?? throw new KaraokeMicrophoneException($"{Name} uses a format Lunalyr can't read.");
            Channels = format.Channels;
            hr = client.Initialize(WasapiNative.SharedMode, WasapiNative.StreamFlagsEventCallback, 2_000_000, 0, mix, 0);
            if (hr == WasapiNative.EAccessDenied) throw new KaraokeMicrophoneException(MicrophoneAccess.DeniedMessage);
            WasapiNative.Check(hr, "opening the microphone");
            wake = WasapiNative.CreateEvent(0, false, false, 0);
            WasapiNative.Check(client.SetEventHandle(wake), "setting the microphone's event");
            WasapiNative.Check(client.GetService(WasapiNative.IidAudioCaptureClient, out var captureInstance), "getting the capture client");
            capture = WasapiNative.Wrap<IAudioCaptureClient>(captureInstance);
            WasapiNative.Check(client.Start(), "starting the microphone");
            started = true;
            _log.Info($"Karaoke: listening to {Name} ({(int)format.SampleRate} Hz, {format.Channels} ch). Analysed in memory only; nothing is recorded.");
            _ready.Set();
            Loop(capture, wake, format);
        }
        catch (Exception ex) when (!_ready.IsSet)
        {
            _startError = ex;
            _ready.Set();
        }
        catch (Exception ex)
        {
            if (!_stopping) _log.Warn($"Karaoke: {Name} stopped.", ex);
        }
        finally
        {
            _dead = true;
            if (started) client?.Stop();
            if (mix != 0) WasapiNative.CoTaskMemFree(mix);
            if (wake != 0) WasapiNative.CloseHandle(wake);
            WasapiNative.Release(capture);
            WasapiNative.Release(client);
            WasapiNative.Release(device);
            WasapiNative.Release(enumerator);
            WasapiNative.CoUninitialize();
            if (started) _log.Info($"Karaoke: {Name} closed.");
        }
    }

    private void Loop(IAudioCaptureClient capture, nint wake, PcmFormat format)
    {
        var rate = format.SampleRate;
        var interleaved = new float[format.Channels * 4_096];
        while (!_stopping)
        {
            WasapiNative.WaitForSingleObject(wake, 20);
            while (!_stopping)
            {
                WasapiNative.Check(capture.GetNextPacketSize(out var next), "reading the next packet");
                if (next == 0) break;
                WasapiNative.Check(capture.GetBuffer(out var data, out var frames, out var flags, out _, out var qpc), "reading a packet");
                try
                {
                    var count = (int)frames;
                    if (count <= 0) continue;
                    var now = KaraokeSongClock.HostNow();
                    // The first frame's capture time on the performance counter (100 ns units); a time far from now is not trusted.
                    var first = qpc > 0 ? qpc / 1e7 : now - count / rate;
                    if (Math.Abs(first - now) > 1) first = now - count / rate;
                    if (interleaved.Length < count * format.Channels) interleaved = new float[count * format.Channels];
                    var samples = interleaved.AsSpan(0, count * format.Channels);
                    if ((flags & WasapiNative.BufferFlagsSilent) != 0 || data == 0) samples.Clear();
                    else Decode(data, format, count, samples);
                    Deliver(samples, format.Channels, count, rate, first);
                }
                finally
                {
                    capture.ReleaseBuffer(frames);
                }
            }
        }
    }

    private static void Decode(nint data, PcmFormat format, int frames, Span<float> samples) =>
        WasapiMicrophones.Decode(new ReadOnlySpan<byte>((void*)data, frames * format.BlockAlign), format, frames, samples);

    private void Deliver(ReadOnlySpan<float> interleaved, int width, int count, double rate, double host)
    {
        Subscriber[] subscribers;
        lock (_lock) subscribers = _subscribers;
        foreach (var subscriber in subscribers)
        {
            if (KaraokeChannelSplit.Samples(interleaved, width, count, subscriber.Channel) is not { } mono) continue;
            foreach (var frame in subscriber.Cutter.Push(mono, rate, host)) subscriber.OnFrame(frame);
        }
    }

    public void Dispose()
    {
        _stopping = true;
        if (_thread is { } thread && thread != Thread.CurrentThread) thread.Join(3000);
        if (!(_thread?.IsAlive ?? false)) _ready.Dispose();
    }
}
