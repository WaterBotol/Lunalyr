using Lunalyr.Core.AirPlay.Advertising;
using Lunalyr.Core.Tests.AirPlay;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

public sealed class AirPlayBonjourTests
{
    private static readonly AirPlayIdentity Identity = AirPlayIdentity.Create(new SeededRandom(3));

    private static string Txt(DnsServiceDescription service, string key) => service.Txt.Single(p => p.Key == key).Value;

    [Fact]
    public async Task PublishesTheAirPlayAndRaopServicesOnTheRtspPort()
    {
        var advertiser = new FakeServiceAdvertiser();
        using var bonjour = new AirPlayBonjour(advertiser, "Lunalyr", Identity, "0.1.0", "studio-pc.local", 7000);
        bonjour.Publish(inUse: false);
        await bonjour.Idle;

        var live = advertiser.Live;
        Assert.Equal(2, live.Count);
        var airplay = live.Single(s => s.ServiceType == "_airplay._tcp");
        var raop = live.Single(s => s.ServiceType == "_raop._tcp");
        Assert.Equal("Lunalyr._airplay._tcp.local", airplay.FullName);
        Assert.Equal(Identity.DeviceIdHex + "@Lunalyr._raop._tcp.local", raop.FullName);
        Assert.All(live, s => Assert.Equal(7000, s.Port));
        Assert.All(live, s => Assert.Equal("studio-pc.local", s.HostName));

        var advertisement = new AirPlayAdvertisement("Lunalyr", Identity, "0.1.0");
        Assert.Equal(advertisement.AirPlayTxt(), airplay.Txt);
        Assert.Equal(advertisement.RaopTxt(), raop.Txt);
        Assert.Equal("0x4", Txt(airplay, "flags"));
        Assert.Equal("0x4", Txt(raop, "sf"));
    }

    [Fact]
    public async Task RepublishesBothWhenTheSlotIsTakenAndGivenBack()
    {
        var advertiser = new FakeServiceAdvertiser();
        using var bonjour = new AirPlayBonjour(advertiser, "Lunalyr", Identity, "0.1.0", "studio-pc.local", 7000);
        bonjour.Publish(inUse: false);
        bonjour.Publish(inUse: true);
        await bonjour.Idle;

        Assert.Equal(4, advertiser.Registered.Count);
        Assert.Equal(2, advertiser.Live.Count);
        Assert.Equal("0x20004", Txt(advertiser.Live.Single(s => s.ServiceType == "_airplay._tcp"), "flags"));
        Assert.Equal("0x20004", Txt(advertiser.Live.Single(s => s.ServiceType == "_raop._tcp"), "sf"));

        bonjour.Publish(inUse: true); // unchanged: nothing re-registered
        await bonjour.Idle;
        Assert.Equal(4, advertiser.Registered.Count);

        bonjour.Publish(inUse: false);
        await bonjour.Idle;
        Assert.Equal(6, advertiser.Registered.Count);
        Assert.All(advertiser.Live, s => Assert.Equal("0x4", Txt(s, s.ServiceType == "_raop._tcp" ? "sf" : "flags")));
    }

    [Fact]
    public async Task WithdrawRemovesEverythingAndLaterPublishesDoNothing()
    {
        var advertiser = new FakeServiceAdvertiser();
        var bonjour = new AirPlayBonjour(advertiser, "Lunalyr", Identity, "0.1.0", "studio-pc.local", 7000);
        bonjour.Publish(inUse: false);
        bonjour.Withdraw();
        Assert.Empty(advertiser.Live);

        bonjour.Publish(inUse: true);
        await bonjour.Idle;
        Assert.Empty(advertiser.Live);
        Assert.Equal(2, advertiser.Registered.Count);
        bonjour.Dispose();
    }

    [Fact]
    public void InstanceLabelsEscapeDots()
    {
        var service = new DnsServiceDescription("Living.Room", "_airplay._tcp", "pc.local", 7000, []);
        Assert.Equal("Living\\.Room._airplay._tcp.local", service.FullName);
    }
}
