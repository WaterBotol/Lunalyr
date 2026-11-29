using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

/// <summary>
/// TCP keepalive on every accepted connection, so a phone that drops off Wi-Fi frees the receiver within about half a
/// minute. Only the values are checked: no socket is opened here.
/// </summary>
public sealed class AirPlayKeepAliveTests
{
    [Fact]
    public void AVanishedSenderIsNoticedWithinHalfAMinute()
    {
        var keepAlive = AirPlayKeepAlive.Default;
        Assert.Equal(TimeSpan.FromSeconds(10), keepAlive.Time);
        Assert.Equal(TimeSpan.FromSeconds(5), keepAlive.Interval);
        Assert.Equal(3, keepAlive.RetryCount);
        Assert.Equal((10, 5, 3), keepAlive.SocketValues);
        Assert.Equal(TimeSpan.FromSeconds(25), keepAlive.DeadPeerNoticedWithin);
        Assert.True(keepAlive.DeadPeerNoticedWithin <= TimeSpan.FromSeconds(30));
    }

    [Fact]
    public void TheTransportUsesItUnlessToldOtherwise()
    {
        Assert.Same(AirPlayKeepAlive.Default, new SocketAirPlayTransport().KeepAlive); // constructing opens nothing
        var custom = new AirPlayKeepAlive(TimeSpan.FromMilliseconds(1500), TimeSpan.Zero, 0);
        Assert.Same(custom, new SocketAirPlayTransport(custom).KeepAlive);
        Assert.Equal((2, 1, 1), custom.SocketValues); // whole seconds, never 0
    }
}
