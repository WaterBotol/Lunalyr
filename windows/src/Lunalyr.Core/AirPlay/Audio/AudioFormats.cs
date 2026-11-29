// The small codec facts the decoder step needs: the 7-byte ADTS header that turns a raw AAC-LC frame from a buffered
// stream into something an AAC decoder accepts, the ALAC magic cookie for realtime streams, and the volume mapping.

using System.Buffers.Binary;

namespace Lunalyr.Core.AirPlay.Audio;

/// <summary>Codec helpers for AirPlay audio.</summary>
public static class AudioFormats
{
    public const int AdtsHeaderLength = 7;

    /// <summary>The AAC-LC AudioSpecificConfig for 44.1 kHz stereo.</summary>
    public static ReadOnlySpan<byte> AacLc44100StereoConfig => [0x12, 0x10];

    /// <summary>An ADTS header (no CRC) for one AAC-LC frame of <paramref name="payloadLength"/> bytes.</summary>
    public static byte[] AdtsHeader(int payloadLength, int sampleRate = 44100, int channels = 2)
    {
        var frequencyIndex = sampleRate switch
        {
            96000 => 0, 88200 => 1, 64000 => 2, 48000 => 3, 44100 => 4, 32000 => 5,
            24000 => 6, 22050 => 7, 16000 => 8, 12000 => 9, 11025 => 10, 8000 => 11,
            _ => throw new ArgumentOutOfRangeException(nameof(sampleRate)),
        };
        var length = payloadLength + AdtsHeaderLength;
        if (length > 0x1FFF) throw new ArgumentOutOfRangeException(nameof(payloadLength));
        const int profile = 2; // AAC-LC
        return
        [
            0xFF, 0xF9,
            (byte)(((profile - 1) << 6) | (frequencyIndex << 2) | (channels >> 2)),
            (byte)(((channels & 3) << 6) | (length >> 11)),
            (byte)((length >> 3) & 0xFF),
            (byte)(((length & 7) << 5) | 0x1F),
            0xFC,
        ];
    }

    /// <summary>The 24-byte ALACSpecificConfig for realtime streams: 352 frames, 16-bit, stereo.</summary>
    public static byte[] AlacMagicCookie(int framesPerPacket = 352, int sampleRate = 44100)
    {
        var cookie = new byte[24];
        BinaryPrimitives.WriteUInt32BigEndian(cookie, (uint)framesPerPacket);
        cookie[4] = 0;   // compatible version
        cookie[5] = 16;  // bit depth
        cookie[6] = 40;  // pb
        cookie[7] = 10;  // mb
        cookie[8] = 14;  // kb
        cookie[9] = 2;   // channels
        BinaryPrimitives.WriteUInt16BigEndian(cookie.AsSpan(10), 255); // max run
        // max frame bytes (12..15) and average bit rate (16..19) stay 0.
        BinaryPrimitives.WriteUInt32BigEndian(cookie.AsSpan(20), (uint)sampleRate);
        return cookie;
    }

    /// <summary>The sender's mute level.</summary>
    public const double MuteDecibels = -144;

    /// <summary>Linear gain for an AirPlay volume in dB: 0 → 1, -144 (or lower) → 0, else 10^(dB/20).</summary>
    public static double GainFromDecibels(double db)
    {
        if (double.IsNaN(db) || db <= MuteDecibels) return 0;
        return db >= 0 ? 1 : Math.Pow(10, db / 20);
    }
}
