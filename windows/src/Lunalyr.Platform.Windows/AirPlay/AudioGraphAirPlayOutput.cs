// The real AirPlay audio output: a MediaStreamSource fed on demand (each SampleRequested is answered from the queue,
// or deferred until the next frame arrives) → MediaSource → AudioGraph media-source input node → the default output
// device. Windows' own decoders do the work: AAC-LC as ADTS frames, ALAC configured by its magic cookie. AudioGraph
// doesn't register a system media session, so Lunalyr never sees its own receiver as a player. Sample timestamps run
// from the first frame's RTP timestamp, so the node's Position (less the graph's latency) maps back to the RTP
// timestamp leaving the speakers. Pause stops the node; Flush replaces the source and node; Dispose tears down the graph.
// Not exercised by tests (it would make sound); only AirPlayReceiver.Start's default factory creates one.

using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices.WindowsRuntime;
using Lunalyr.Core.AirPlay.Audio;
using Lunalyr.Core.Logging;
using Windows.Media.Audio;
using Windows.Media.Core;
using Windows.Media.MediaProperties;
using Windows.Media.Render;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Plays one AirPlay stream through AudioGraph.</summary>
public sealed class AudioGraphAirPlayOutput(Logger? logger = null) : IAirPlayAudioOutput
{
    /// <summary>The ADTS bit rate AudioEncodingProperties asks for (the decoder reads the real one from the frames).</summary>
    private const uint AacBitRate = 256_000;

    private readonly CategoryLogger _log = (logger ?? Logger.Null).Player;
    private readonly Lock _gate = new();
    private readonly Queue<AirPlayAudioFrame> _pending = new();
    private Task _chain = Task.CompletedTask;
    private AirPlayAudioFormat? _format;
    private AudioGraph? _graph;
    private AudioDeviceOutputNode? _device;
    private Source? _source;
    private bool _playing;
    private double _gain = AudioFormats.GainFromDecibels(0);
    private bool _broken;
    private bool _disposed;

    public event Action? FramesWanted;

    public int PendingFrames
    {
        get
        {
            lock (_gate) return _pending.Count;
        }
    }

    public uint? RtpNowPlaying
    {
        get
        {
            MediaSourceAudioInputNode? node;
            AudioGraph? graph;
            uint? baseRtp;
            int sampleRate;
            lock (_gate)
            {
                if (!_playing || _broken || _source is not { Node: { } n, BaseRtp: { } b } || _graph is null || _format is null) return null;
                node = n;
                graph = _graph;
                baseRtp = b;
                sampleRate = _format.SampleRate;
            }
            try
            {
                var graphRate = graph.EncodingProperties.SampleRate;
                var latency = graphRate > 0 ? TimeSpan.FromSeconds(graph.LatencyInSamples / (double)graphRate) : TimeSpan.Zero;
                var heard = node.Position - latency;
                if (heard < TimeSpan.Zero) return null;
                return unchecked(baseRtp.Value + (uint)Math.Round(heard.TotalSeconds * sampleRate));
            }
            catch (Exception e) when (e is ObjectDisposedException or InvalidOperationException or System.Runtime.InteropServices.COMException)
            {
                return null;
            }
        }
    }

    public void Start(AirPlayAudioFormat format)
    {
        ArgumentNullException.ThrowIfNull(format);
        lock (_gate)
        {
            if (_format is not null) throw new InvalidOperationException("The output was already started.");
            _format = format;
        }
        Serialized(BuildGraphAsync);
    }

    public void Enqueue(AirPlayAudioFrame frame)
    {
        Answer? answer;
        lock (_gate)
        {
            if (_disposed) return;
            if (_source is { Waiting: { } waiting } source && !_broken)
            {
                source.Waiting = null;
                answer = new Answer(waiting, Sample(source, frame));
                NoteWait(source, Stopwatch.GetElapsedTime(waiting.Since));
            }
            else
            {
                _pending.Enqueue(frame);
                answer = null;
            }
        }
        answer?.Complete(_log);
    }

    public void Play()
    {
        MediaSourceAudioInputNode? node;
        lock (_gate)
        {
            _playing = true;
            node = _source?.Node;
        }
        Try(() => node?.Start(), "start");
    }

    public void Pause()
    {
        MediaSourceAudioInputNode? node;
        lock (_gate)
        {
            _playing = false;
            node = _source?.Node;
        }
        Try(() => node?.Stop(), "pause");
    }

    public void Flush()
    {
        Source? old;
        lock (_gate)
        {
            if (_disposed) return;
            _pending.Clear();
            old = _source;
            _source = null;
        }
        if (old is null) return;
        // Answer the old source's waiting request now: its node's creation may be waiting on it, and the chain with it.
        EndWaiting(old);
        Serialized(async () =>
        {
            Retire(old);
            await BuildSourceAsync().ConfigureAwait(false);
        });
    }

    public void SetVolume(double decibels)
    {
        MediaSourceAudioInputNode? node;
        double gain;
        lock (_gate)
        {
            _gain = gain = AudioFormats.GainFromDecibels(decibels);
            node = _source?.Node;
        }
        Try(() =>
        {
            if (node is not null) node.OutgoingGain = gain;
        }, "set the volume");
    }

    public void Dispose()
    {
        Source? source;
        AudioGraph? graph;
        AudioDeviceOutputNode? device;
        lock (_gate)
        {
            if (_disposed) return;
            _disposed = true;
            _pending.Clear();
            source = _source;
            graph = _graph;
            device = _device;
            _source = null;
            _graph = null;
            _device = null;
        }
        Try(() => graph?.Stop(), "stop the audio graph");
        if (source is not null) Retire(source);
        Try(() => device?.Dispose(), "close the output device node");
        Try(() => graph?.Dispose(), "close the audio graph");
    }

    private async Task BuildGraphAsync()
    {
        var settings = new AudioGraphSettings(AudioRenderCategory.Media);
        var created = await AudioGraph.CreateAsync(settings).AsTask().ConfigureAwait(false);
        if (created.Status != AudioGraphCreationStatus.Success)
        {
            Fail($"AirPlay: could not create the audio graph ({created.Status})", created.ExtendedError);
            return;
        }
        var graph = created.Graph;
        graph.UnrecoverableErrorOccurred += (_, args) => Fail($"AirPlay: the audio graph failed ({args.Error})", null);
        var output = await graph.CreateDeviceOutputNodeAsync().AsTask().ConfigureAwait(false);
        if (output.Status != AudioDeviceNodeCreationStatus.Success)
        {
            graph.Dispose();
            Fail($"AirPlay: could not open the audio device ({output.Status})", output.ExtendedError);
            return;
        }
        lock (_gate)
        {
            if (!_disposed)
            {
                _graph = graph;
                _device = output.DeviceOutputNode;
                graph = null!;
            }
        }
        if (graph is not null)
        {
            output.DeviceOutputNode.Dispose();
            graph.Dispose();
            return;
        }
        AudioGraph? running;
        lock (_gate) running = _graph;
        if (running is not null)
        {
            var rate = running.EncodingProperties.SampleRate;
            _log.Info(string.Create(System.Globalization.CultureInfo.InvariantCulture,
                $"AirPlay: audio graph ready on the default output: {running.LatencyInSamples} samples latency at {rate} Hz ({(rate > 0 ? running.LatencyInSamples * 1000.0 / rate : 0):0.#} ms)"));
        }
        running?.Start(); // nodes can join a running graph
        await BuildSourceAsync().ConfigureAwait(false);
    }

    private async Task BuildSourceAsync()
    {
        AudioGraph graph;
        AudioDeviceOutputNode device;
        AirPlayAudioFormat format;
        lock (_gate)
        {
            if (_disposed || _broken || _graph is null || _device is null || _format is null || _source is not null) return;
            graph = _graph;
            device = _device;
            format = _format;
        }
        var source = new Source(NewStreamSource(format), format.SampleRate);
        source.Stream.SampleRequested += (_, args) => OnSampleRequested(source, args);
        source.Media = MediaSource.CreateFromMediaStreamSource(source.Stream);
        lock (_gate)
        {
            if (_disposed || _source is not null)
            {
                source.Media.Dispose();
                return;
            }
            _source = source; // frames may be answered from here on, before the node exists
        }
        CreateMediaSourceAudioInputNodeResult created;
        try
        {
            created = await graph.CreateMediaSourceAudioInputNodeAsync(source.Media).AsTask().ConfigureAwait(false);
        }
        catch (Exception e) when (IsStale(source))
        {
            _log.Debug($"AirPlay: a replaced audio source failed to open: {e.Message}");
            return;
        }
        if (IsStale(source))
        {
            Try(() => created.Node?.Dispose(), "close a replaced source node");
            return;
        }
        if (created.Status != MediaSourceAudioInputNodeCreationStatus.Success)
        {
            Fail($"AirPlay: the decoder refused the stream ({created.Status}, {format.Codec})", created.ExtendedError);
            return;
        }
        var node = created.Node;
        node.MediaSourceCompleted += (_, _) => _log.Debug("AirPlay: the audio source ended");
        bool playing;
        double gain;
        lock (_gate)
        {
            if (_source != source)
            {
                node.Dispose();
                return;
            }
            source.Node = node;
            playing = _playing;
            gain = _gain;
        }
        node.OutgoingGain = gain;
        node.AddOutgoingConnection(device);
        _log.Info($"AirPlay: decoder node open ({format.Codec}, {format.SampleRate} Hz, {format.Channels} ch)");
        if (playing) node.Start();
        else node.Stop();
    }

    private static MediaStreamSource NewStreamSource(AirPlayAudioFormat format)
    {
        AudioEncodingProperties properties;
        if (format.Codec == AirPlayCodec.AacAdts)
        {
            properties = AudioEncodingProperties.CreateAacAdts((uint)format.SampleRate, (uint)format.Channels, AacBitRate);
        }
        else
        {
            // TODO(realtime): CreateAlac with the ALACSpecificConfig as format user data is what Windows' ALAC decoder
            // documents; never checked against a live realtime sender.
            properties = AudioEncodingProperties.CreateAlac((uint)format.SampleRate, (uint)format.Channels, 16);
            properties.SetFormatUserData(format.MagicCookie ?? AudioFormats.AlacMagicCookie(format.FramesPerPacket, format.SampleRate));
        }
        return new MediaStreamSource(new AudioStreamDescriptor(properties))
        {
            BufferTime = TimeSpan.Zero,
            CanSeek = false,
            IsLive = true,
        };
    }

    private void OnSampleRequested(Source source, MediaStreamSourceSampleRequestedEventArgs args)
    {
        var request = args.Request;
        lock (_gate)
        {
            if (_disposed || _source != source)
            {
                request.Sample = null; // end of this stream: it has been replaced
                return;
            }
            if (_pending.TryDequeue(out var frame))
            {
                request.Sample = Sample(source, frame);
            }
            else
            {
                source.Waiting = new Waiting(request, request.GetDeferral(), Stopwatch.GetTimestamp());
                // Ask for more now, off this thread: the player may already hold minutes of audio (a buffered sender
                // sends far ahead, then pauses), and waiting for the sender's next packet instead would leave the
                // speakers silent in the meantime.
                ThreadPool.QueueUserWorkItem(static output => output.FramesWanted?.Invoke(), this, preferLocal: false);
                return;
            }
        }
        FramesWanted?.Invoke();
    }

    // A frame as a sample on this source's timeline, which starts at its first frame. Caller holds the lock.
    private static MediaStreamSample Sample(Source source, AirPlayAudioFrame frame)
    {
        var baseRtp = source.BaseRtp ??= frame.RtpTimestamp;
        var offset = unchecked((int)(frame.RtpTimestamp - baseRtp));
        var rate = source.SampleRate;
        var sample = MediaStreamSample.CreateFromBuffer(frame.Data.AsBuffer(), Ticks(Math.Max(0, offset), rate));
        sample.Duration = Ticks(frame.Samples, rate);
        return sample;
    }

    private static TimeSpan Ticks(long samples, int sampleRate) => TimeSpan.FromTicks(samples * TimeSpan.TicksPerSecond / sampleRate);

    private bool IsStale(Source source)
    {
        lock (_gate) return _disposed || _source != source;
    }

    // Answers a replaced source's waiting request with "no more samples".
    private void EndWaiting(Source source)
    {
        Waiting? waiting;
        lock (_gate)
        {
            waiting = source.Waiting;
            source.Waiting = null;
        }
        if (waiting is not null) new Answer(waiting, null).Complete(_log);
    }

    // Ends a source: answers its waiting request and closes its node.
    private void Retire(Source source)
    {
        EndWaiting(source);
        var node = source.Node;
        Try(() => node?.Stop(), "stop the source node");
        Try(() => node?.Dispose(), "close the source node");
        Try(() => source.Media?.Dispose(), "close the media source");
    }

    private void Serialized(Func<Task> work)
    {
        lock (_gate)
        {
            _chain = _chain.ContinueWith(async _ =>
            {
                try
                {
                    await work().ConfigureAwait(false);
                }
                catch (Exception e)
                {
                    Fail("AirPlay: setting up audio playback failed", e);
                }
            }, CancellationToken.None, TaskContinuationOptions.None, TaskScheduler.Default).Unwrap();
        }
    }

    private void Fail(string message, Exception? error)
    {
        lock (_gate) _broken = true;
        _log.Error(message, error);
    }

    private void Try(Action action, string what)
    {
        try
        {
            action();
        }
        catch (Exception e)
        {
            _log.Debug($"AirPlay: could not {what}: {e.Message}");
        }
    }

    private sealed class Source(MediaStreamSource stream, int sampleRate)
    {
        public MediaStreamSource Stream { get; } = stream;
        public int SampleRate { get; } = sampleRate;
        public MediaSource? Media { get; set; }
        public MediaSourceAudioInputNode? Node { get; set; }
        public uint? BaseRtp { get; set; }
        public Waiting? Waiting { get; set; }
        public int Gaps { get; set; }
    }

    private sealed record Waiting(MediaStreamSourceSampleRequest Request, MediaStreamSourceSampleRequestDeferral Deferral, long Since);

    // The decoder waited for audio: past ~40 ms (a 1024-sample AAC frame is 23 ms) that can be a gap you hear. The
    // first five per stream are logged, then every 50th, so a cut-out can be told from one downstream (e.g. Parsec).
    private void NoteWait(Source source, TimeSpan waited)
    {
        if (source.BaseRtp is null || waited < GapThreshold) return; // the very first sample always waits
        var gaps = ++source.Gaps;
        if (gaps <= 5 || gaps % 50 == 0)
        {
            _log.Info(string.Create(CultureInfo.InvariantCulture,
                $"AirPlay: the decoder waited {waited.TotalMilliseconds:0} ms for audio ({gaps} such waits on this stream)"));
        }
    }

    private static readonly TimeSpan GapThreshold = TimeSpan.FromMilliseconds(40);

    private sealed record Answer(Waiting Waiting, MediaStreamSample? Sample)
    {
        public void Complete(CategoryLogger log)
        {
            try
            {
                Waiting.Request.Sample = Sample;
                Waiting.Deferral.Complete();
            }
            catch (Exception e)
            {
                log.Debug($"AirPlay: could not answer a sample request: {e.Message}");
            }
        }
    }
}
