// The Cheer pad's recordings, decoded (the Mac's KaraokeCheerEnginePlayer.recording, f990254, Test Build 192; Lunalyr's
// own lines): four CC0 crowd recordings from Freesound, bundled as Assets\Cheer\Cheer-<Title>.m4a next to Lunalyr.exe
// (credited in THIRD-PARTY-NOTICES), AAC, mono at 44.1 kHz. A Media Foundation Source Reader decodes each to float
// samples once, the first time its tile is pressed; KaraokeCheerOutput takes them through its source. A recording that
// is missing or can't be read gives way to the sound made in code (KaraokeCheerSynth), as on the Mac.
//
// Nothing here plays anything: the Source Reader only decodes, into memory.

using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.Media;

namespace Lunalyr.Platform.Audio;

/// <summary>The Cheer pad's bundled recordings, read as float samples.</summary>
public static unsafe class KaraokeCheerRecordings
{
    /// <summary>Longer than any of them by far: a file this long isn't one of the pad's sounds.</summary>
    private const double MostSeconds = 30;

    /// <summary>Where the recordings are: Assets\Cheer next to Lunalyr.exe.</summary>
    public static string Folder { get; } = Path.Combine(AppContext.BaseDirectory, "Assets", "Cheer");

    /// <summary><paramref name="sound"/>'s recording in <paramref name="folder"/> (default <see cref="Folder"/>).</summary>
    public static string PathOf(KaraokeCheerSound sound, string? folder = null) =>
        Path.Combine(folder ?? Folder, KaraokeCheerSounds.Recording(sound) + ".m4a");

    /// <summary>
    /// The recording at <paramref name="path"/> as mono float samples at <paramref name="rate"/>, read as is (the files
    /// are mono at 44.1 kHz, so nothing is resampled or mixed down); null when it is missing, can't be decoded, or isn't
    /// mono at that rate.
    /// </summary>
    public static float[]? Read(string path, double rate = KaraokeCheerSynth.SampleRate)
    {
        if (!File.Exists(path)) return null;
        var reader = MfInterop.OpenReader(path, out _);
        if (reader == 0) return null;
        nint type = 0;
        try
        {
            if (!MfInterop.SelectOnly(reader, MfInterop.FirstAudioStream)) return null;
            // Decoded to 32-bit float in the file's own channels and rate.
            type = MfInterop.CreateMediaType();
            MfInterop.SetGuid(type, MfInterop.MF_MT_MAJOR_TYPE, MfInterop.MFMediaType_Audio);
            MfInterop.SetGuid(type, MfInterop.MF_MT_SUBTYPE, MfInterop.MFAudioFormat_Float);
            // IMFSourceReader: 6 GetCurrentMediaType, 7 SetCurrentMediaType, 9 ReadSample.
            if (((delegate* unmanaged[Stdcall]<nint, uint, uint*, nint, int>)MfInterop.Slot(reader, 7))(reader, MfInterop.FirstAudioStream, null, type) < 0)
                return null;
            MfInterop.Release(type);
            type = 0;
            nint current;
            if (((delegate* unmanaged[Stdcall]<nint, uint, nint*, int>)MfInterop.Slot(reader, 6))(reader, MfInterop.FirstAudioStream, &current) < 0)
                return null;
            type = current;
            if (MfInterop.GetUInt32(type, MfInterop.MF_MT_AUDIO_NUM_CHANNELS) != 1
                || MfInterop.GetUInt32(type, MfInterop.MF_MT_AUDIO_SAMPLES_PER_SECOND) != (uint)Math.Round(rate)
                || MfInterop.GetUInt32(type, MfInterop.MF_MT_AUDIO_BITS_PER_SAMPLE) != 32)
                return null;
            var most = (int)(MostSeconds * rate);
            var samples = new float[(int)(rate * 6)];
            var count = 0;
            while (true)
            {
                uint index, flags;
                long time;
                nint sample = 0;
                var hr = ((delegate* unmanaged[Stdcall]<nint, uint, uint, uint*, uint*, long*, nint*, int>)MfInterop.Slot(reader, 9))(
                    reader, MfInterop.FirstAudioStream, 0, &index, &flags, &time, &sample);
                try
                {
                    if (hr < 0 || (flags & MfInterop.ReadErrorFlag) != 0) return null;
                    if (sample != 0 && !Append(sample, ref samples, ref count, most)) return null;
                }
                finally
                {
                    MfInterop.Release(sample);
                }
                if ((flags & MfInterop.ReadEndOfStreamFlag) != 0) break;
            }
            return count > 0 ? samples[..count] : null;
        }
        finally
        {
            MfInterop.Release(type);
            MfInterop.Release(reader);
        }
    }

    /// <summary>A decoded sample's floats added to <paramref name="samples"/>; false past <paramref name="most"/> or on a failed read.</summary>
    private static bool Append(nint sample, ref float[] samples, ref int count, int most)
    {
        nint buffer;
        // IMFSample: 41 ConvertToContiguousBuffer.
        if (((delegate* unmanaged[Stdcall]<nint, nint*, int>)MfInterop.Slot(sample, 41))(sample, &buffer) < 0) return false;
        try
        {
            byte* data;
            uint length;
            // IMFMediaBuffer: 3 Lock, 4 Unlock.
            if (((delegate* unmanaged[Stdcall]<nint, byte**, uint*, uint*, int>)MfInterop.Slot(buffer, 3))(buffer, &data, null, &length) < 0) return false;
            try
            {
                var floats = (int)(length / sizeof(float));
                if (count + floats > most) return false;
                if (count + floats > samples.Length) Array.Resize(ref samples, Math.Max(samples.Length * 2, count + floats));
                new ReadOnlySpan<float>(data, floats).CopyTo(samples.AsSpan(count));
                count += floats;
                return true;
            }
            finally
            {
                ((delegate* unmanaged[Stdcall]<nint, int>)MfInterop.Slot(buffer, 4))(buffer);
            }
        }
        finally
        {
            MfInterop.Release(buffer);
        }
    }

    /// <summary>
    /// <see cref="KaraokeCheerOutput"/>'s source: each sound's recording in <paramref name="folder"/> (default
    /// <see cref="Folder"/>), or, when it can't be read, the one made in code, said once in the log.
    /// </summary>
    public static Func<KaraokeCheerSound, float[]> Source(string? folder = null, Logger? logger = null)
    {
        var log = (logger ?? Logger.Null).App;
        return sound =>
        {
            if (Read(PathOf(sound, folder)) is { } recording) return recording;
            log.Warn($"Karaoke: the Cheer pad's {KaraokeCheerSounds.Recording(sound)}.m4a can't be read; it plays the sound made in code.");
            return KaraokeCheerSynth.Samples(sound);
        };
    }
}
