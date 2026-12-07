using System.Buffers.Binary;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Core.Visualisers.Capture;
using Lunalyr.Platform.Audio;

namespace Lunalyr.Platform.Windows.Tests.Audio;

/// <summary>
/// Karaoke's microphones on Windows, through their pure parts only: no device is listed or opened, nothing is captured,
/// and the registry isn't read.
/// </summary>
public class WasapiCaptureTests
{
    // Windows' own: the bus a capture endpoint's driver enumerates it on says how it is connected, and so whether a
    // device with several inputs is an interface picked an input at a time.
    [Fact]
    public void The_bus_says_how_a_microphone_is_connected()
    {
        Assert.Equal(KaraokeTransport.Usb, WasapiMicrophones.TransportOf("USB"));
        Assert.Equal(KaraokeTransport.Bluetooth, WasapiMicrophones.TransportOf("BTHENUM"));
        Assert.Equal(KaraokeTransport.Bluetooth, WasapiMicrophones.TransportOf("BTHHFENUM"));
        Assert.Equal(KaraokeTransport.Bluetooth, WasapiMicrophones.TransportOf("BTHLEDevice"));
        Assert.Equal(KaraokeTransport.BuiltIn, WasapiMicrophones.TransportOf("HDAUDIO"));
        Assert.Equal(KaraokeTransport.BuiltIn, WasapiMicrophones.TransportOf("INTELAUDIO"));
        Assert.Equal(KaraokeTransport.Pci, WasapiMicrophones.TransportOf("PCI"));
        Assert.Equal(KaraokeTransport.Other, WasapiMicrophones.TransportOf("SWD"));
        Assert.Equal(KaraokeTransport.Other, WasapiMicrophones.TransportOf(null));
        Assert.True(new KaraokeInputDevice("x", "Scarlett 4i4", 4, WasapiMicrophones.TransportOf("USB")).IsInterface);
        Assert.False(new KaraokeInputDevice("x", "Headset", 2, WasapiMicrophones.TransportOf("BTHHFENUM")).IsInterface);
    }

    private static byte[] WaveFormat(ushort tag, ushort channels, uint rate, ushort bits, ushort validBits = 0, Guid? subtype = null)
    {
        var extensible = tag == 0xFFFE;
        var data = new byte[extensible ? 40 : 18];
        var blockAlign = (ushort)(channels * bits / 8);
        BinaryPrimitives.WriteUInt16LittleEndian(data, tag);
        BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(2), channels);
        BinaryPrimitives.WriteUInt32LittleEndian(data.AsSpan(4), rate);
        BinaryPrimitives.WriteUInt32LittleEndian(data.AsSpan(8), rate * blockAlign);
        BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(12), blockAlign);
        BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(14), bits);
        if (extensible)
        {
            BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(16), 22);
            BinaryPrimitives.WriteUInt16LittleEndian(data.AsSpan(18), validBits == 0 ? bits : validBits);
            subtype!.Value.TryWriteBytes(data.AsSpan(24));
        }
        return data;
    }

    private static readonly Guid Float = new("00000003-0000-0010-8000-00aa00389b71");
    private static readonly Guid Pcm = new("00000001-0000-0010-8000-00aa00389b71");

    // Windows' own: an endpoint's engine format gives its inputs, and a mix format every channel capture decodes.
    [Fact]
    public void Formats_keep_every_input()
    {
        Assert.Equal(4, WasapiMicrophones.ChannelsOf(WaveFormat(0xFFFE, 4, 48_000, 32, subtype: Float)));
        Assert.Null(WasapiMicrophones.ChannelsOf(new byte[8]));
        var four = WasapiMicrophones.FormatOf(WaveFormat(0xFFFE, 4, 48_000, 32, subtype: Float))!.Value;
        Assert.Equal(new PcmFormat(PcmEncoding.Float32, 4, 48_000, 16), four);
        Assert.Equal(PcmEncoding.Int16, WasapiMicrophones.FormatOf(WaveFormat(1, 1, 44_100, 16))!.Value.Encoding);
        Assert.Equal(PcmEncoding.Int32, WasapiMicrophones.FormatOf(WaveFormat(0xFFFE, 2, 96_000, 32, 24, Pcm))!.Value.Encoding);
        Assert.Null(WasapiMicrophones.FormatOf(WaveFormat(0xFFFE, 2, 48_000, 32, subtype: Guid.NewGuid()))); // not PCM or float
        Assert.Null(WasapiMicrophones.FormatOf(WaveFormat(0xFFFE, 2, 48_000, 32, subtype: Float)[..30])); // truncated
    }

    // Windows' own: every channel is decoded in place, interleaved, for the channel split; each pick then reads its own.
    [Fact]
    public void Every_channel_is_decoded_for_the_split()
    {
        var format = new PcmFormat(PcmEncoding.Int16, 3, 48_000, 6);
        var data = new byte[2 * 6];
        short[] values = [16_384, -16_384, 0, 8_192, 32_767, -32_768];
        for (var i = 0; i < values.Length; i++) BinaryPrimitives.WriteInt16LittleEndian(data.AsSpan(i * 2), values[i]);
        var samples = new float[6];
        WasapiMicrophones.Decode(data, format, 2, samples);
        Assert.Equal([0.5f, -0.5f, 0f, 0.25f, 32_767 / 32_768f, -1f], samples);
        Assert.Equal([-0.5f, 32_767 / 32_768f], KaraokeChannelSplit.Samples(samples, 3, 2, 1)!);
        var floats = new PcmFormat(PcmEncoding.Float32, 2, 48_000, 8);
        var nan = new byte[8];
        BinaryPrimitives.WriteSingleLittleEndian(nan, float.NaN);
        BinaryPrimitives.WriteSingleLittleEndian(nan.AsSpan(4), 0.75f);
        var two = new float[2];
        WasapiMicrophones.Decode(nan, floats, 1, two);
        Assert.Equal([0f, 0.75f], two); // a non-finite sample reads as silence
    }

    // Windows' own: only an explicit "Deny" in the consent store refuses; absent or unreadable values allow.
    [Fact]
    public void Only_a_switch_turned_off_refuses_the_microphone()
    {
        Assert.True(MicrophoneAccess.Decide(null, null, null));
        Assert.True(MicrophoneAccess.Decide("Allow", "Allow", "Allow"));
        Assert.False(MicrophoneAccess.Decide("Deny", "Allow", "Allow")); // the device-wide switch
        Assert.False(MicrophoneAccess.Decide(null, "Deny", null)); // the user's switch
        Assert.False(MicrophoneAccess.Decide("Allow", "Allow", "deny")); // desktop apps
        Assert.Contains("Privacy & security › Microphone", MicrophoneAccess.DeniedMessage);
    }

    // Windows' own: under --demo or --no-playback the gate refuses before anything is read or opened.
    [Fact]
    public void The_gate_refuses_before_anything_opens()
    {
        var microphones = new WasapiMicrophones(mayOpen: () => false);
        var input = microphones.MakeInput();
        var error = Assert.Throws<KaraokeMicrophoneException>(() => input.Start(new KaraokeMicPick("any"), _ => { }));
        Assert.Equal(WasapiMicrophones.ClosedMessage, error.Message);
        Assert.False(input.IsRunning);
        input.Stop();
    }
}
