using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Remote;

namespace Lunalyr.Core.Tests.AirPlay;

/// <summary>The sender's remote control: the header pair, its Bonjour name, and each command's request target.</summary>
public sealed class DacpRemoteTests
{
    [Fact]
    public void ThePairNamesTheSendersBonjourService()
    {
        var remote = DacpRemote.FromHeaders(" 1A2B3C4D5E6F7081 ", "1986535575");
        Assert.NotNull(remote);
        Assert.Equal("1A2B3C4D5E6F7081", remote.DacpId);
        Assert.Equal("1986535575", remote.ActiveRemote);
        Assert.Equal("iTunes_Ctrl_1A2B3C4D5E6F7081", remote.InstanceName);
        Assert.Equal("iTunes_Ctrl_1A2B3C4D5E6F7081._dacp._tcp.local", remote.ServiceName);
        Assert.Equal(new DacpRemote("1a2b3c4d5e6f7081", "1986535575"), remote);
        Assert.NotEqual(new DacpRemote("1A2B3C4D5E6F7081", "1"), remote);
    }

    [Theory]
    [InlineData(null, "1")]
    [InlineData("1A2B", null)]
    [InlineData("", "1")]
    [InlineData("1A2B", " ")]
    [InlineData("1A2B3C4D5E6F70819", "1")] // longer than 64 bits
    [InlineData("1A2B.local", "1")] // not hex: it would change the Bonjour name
    [InlineData("1A2B", "-1")]
    [InlineData("1A2B", "4294967296")] // more than 32 bits
    public void AnythingButAWholePairIsNoRemote(string? id, string? activeRemote) =>
        Assert.Null(DacpRemote.FromHeaders(id, activeRemote));

    [Fact]
    public void ActiveRemoteNeverReachesText()
    {
        var remote = new DacpRemote("1A2B3C4D5E6F7081", "1986535575");
        Assert.DoesNotContain("1986535575", remote.ToString(), StringComparison.Ordinal);
        Assert.DoesNotContain("1986535575", new AirPlayRemoteControlChanged(remote).ToString(), StringComparison.Ordinal);
        Assert.Contains("1A2B3C4D5E6F7081", remote.ToString(), StringComparison.Ordinal);
    }

    [Fact]
    public void EachCommandHasItsRequestTarget()
    {
        Assert.Equal("/ctrl-int/1/play", DacpCommand.Play.PathAndQuery);
        Assert.Equal("/ctrl-int/1/pause", DacpCommand.Pause.PathAndQuery);
        Assert.Equal("/ctrl-int/1/playpause", DacpCommand.PlayPause.PathAndQuery);
        Assert.Equal("/ctrl-int/1/nextitem", DacpCommand.NextItem.PathAndQuery);
        Assert.Equal("/ctrl-int/1/previtem", DacpCommand.PreviousItem.PathAndQuery);
        Assert.Equal("/ctrl-int/1/setproperty?dacp.playingtime=83500", DacpCommand.SeekTo(TimeSpan.FromSeconds(83.5)).PathAndQuery);
        Assert.Equal("/ctrl-int/1/setproperty?dacp.playingtime=1235", DacpCommand.SeekTo(TimeSpan.FromMilliseconds(1234.6)).PathAndQuery);
        Assert.Equal("/ctrl-int/1/setproperty?dacp.playingtime=0", DacpCommand.SeekTo(TimeSpan.FromSeconds(-3)).PathAndQuery);
        Assert.Equal("pause", DacpCommand.Pause.Name);
        Assert.Equal("seek to 83.5 s", DacpCommand.SeekTo(TimeSpan.FromSeconds(83.5)).Name);
    }

    [Theory]
    [InlineData(204, true)]
    [InlineData(200, true)]
    [InlineData(403, false)]
    [InlineData(404, false)]
    [InlineData(500, false)]
    public void OnlyNoContentOrOkIsTaken(int status, bool taken) => Assert.Equal(taken, DacpCommand.IsSuccess(status));
}
