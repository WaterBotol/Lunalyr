using Lunalyr.Platform.Audio;

namespace Lunalyr.Platform.Windows.Tests.Audio;

/// <summary>
/// Where a heard mic plays (the Mac's KaraokeMonitorRoute, 1ae7ae1), through its pure choice only, against made-up
/// endpoints: no device is listed or opened, nothing is captured or played.
/// </summary>
public class KaraokeMonitorRouteTests
{
    private static readonly Guid UsbMic = new("6f1b4d1e-2a6c-4c3e-9a51-1d2b3c4d5e6f");
    private static readonly Guid Headset = new("0a9e8d7c-6b5a-4f3e-8d2c-1b0a9f8e7d6c");
    private static readonly Guid Monitor = new("3c2b1a09-8f7e-4d6c-9b5a-4a3b2c1d0e0f");

    // Ported from KaraokeControlsTests.swift: testAHeardMicIsJoinedToTheMacsOutputMicFirst
    // (Windows opens the mic and the output apart, so there is no device to join: what it checks is that the mic plays
    // through the PC's output, and that a mic that is the output is used as it is.)
    [Fact]
    public void A_heard_mic_plays_through_the_PCs_default_output()
    {
        var speakers = new KaraokeOutputEndpoint("{0.0.0.00000000}.{speakers}", KaraokeMonitorRoute.ThisPc);
        var choice = KaraokeMonitorRoute.Output(speakers, UsbMic);
        Assert.Equal(speakers, choice?.Output);
        Assert.False(choice?.MicsOwn);
        // A headset that is the default output: its own output, used as it is.
        var headset = new KaraokeOutputEndpoint("{0.0.0.00000000}.{headset}", Headset);
        Assert.Equal(new KaraokeMonitorRouteChoice(headset, MicsOwn: true), KaraokeMonitorRoute.Output(headset, Headset));
        // A built-in mic and the built-in speakers share the PC's container: that doesn't make them the mic's own.
        Assert.False(KaraokeMonitorRoute.Output(speakers, KaraokeMonitorRoute.ThisPc)?.MicsOwn);
        // No output: nothing to play through.
        Assert.Null(KaraokeMonitorRoute.Output(null, UsbMic));
    }

    // Ported from KaraokeControlsTests.swift: testTheMixNeverPlaysIntoTheMicsOwnOutputs
    // (The Mac maps the mix away from the mic's own channels of its aggregate; here the mic's own outputs are separate
    // endpoints on its device container, and only the default is ever chosen.)
    [Fact]
    public void The_mix_never_plays_into_the_mics_own_outputs()
    {
        var jack = new KaraokeOutputEndpoint("{0.0.0.00000000}.{usb-mic-jack}", UsbMic);
        var tv = new KaraokeOutputEndpoint("{0.0.0.00000000}.{tv}", Monitor);
        // A mic with a headphone jack, the PC playing through a TV: the TV.
        Assert.Equal(tv, KaraokeMonitorRoute.Output(tv, UsbMic)?.Output);
        Assert.NotEqual(jack, KaraokeMonitorRoute.Output(tv, UsbMic)?.Output);
        // Only when the jack is itself the default does the mix go there.
        Assert.Equal(new KaraokeMonitorRouteChoice(jack, MicsOwn: true), KaraokeMonitorRoute.Output(jack, UsbMic));
        // The default output moving away closes the chain to open it again there; another role or flow, or the same
        // output, doesn't.
        Assert.True(KaraokeMonitorRoute.Moved(DataFlow.Render, DeviceRole.Multimedia, jack.Id, tv.Id));
        Assert.True(KaraokeMonitorRoute.Moved(DataFlow.Render, DeviceRole.Multimedia, null, tv.Id));
        Assert.False(KaraokeMonitorRoute.Moved(DataFlow.Render, DeviceRole.Multimedia, tv.Id, tv.Id));
        Assert.False(KaraokeMonitorRoute.Moved(DataFlow.Render, DeviceRole.Communications, jack.Id, tv.Id));
        Assert.False(KaraokeMonitorRoute.Moved(DataFlow.Capture, DeviceRole.Multimedia, jack.Id, tv.Id));
    }
}
