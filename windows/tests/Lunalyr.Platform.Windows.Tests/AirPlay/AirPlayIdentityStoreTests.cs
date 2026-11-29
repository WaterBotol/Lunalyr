using Lunalyr.Core.Tests.AirPlay;
using Lunalyr.Platform.AirPlay;

namespace Lunalyr.Platform.Windows.Tests.AirPlay;

public sealed class AirPlayIdentityStoreTests
{
    [Fact]
    public void TheIdentityIsMadeOnceAndReloaded()
    {
        using var folder = new TempFolder();
        var path = AirPlayIdentityStore.PathFor(folder.Path);
        Assert.Equal(Path.Combine(folder.Path, "AirPlay", "identity.json"), path);
        Assert.False(File.Exists(path));

        var made = AirPlayIdentityStore.LoadOrCreate(folder.Path, new SeededRandom(11));
        Assert.True(File.Exists(path));
        Assert.False(File.Exists(path + ".tmp"));

        var reloaded = AirPlayIdentityStore.LoadOrCreate(folder.Path, new SeededRandom(99));
        Assert.Equal(made, reloaded);
        Assert.Equal(made.PublicKeyHex, reloaded.PublicKeyHex);
        Assert.Equal(made.DeviceIdText, reloaded.DeviceIdText);
    }

    [Fact]
    public void AnUnreadableFileIsReplacedByANewIdentity()
    {
        using var folder = new TempFolder();
        var path = AirPlayIdentityStore.PathFor(folder.Path);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        File.WriteAllText(path, "{ not json");

        var made = AirPlayIdentityStore.LoadOrCreate(folder.Path, new SeededRandom(5));
        Assert.Equal(made, AirPlayIdentityStore.LoadOrCreate(folder.Path, new SeededRandom(6)));
    }

    [Fact]
    public void TheFileHoldsNamedFields()
    {
        using var folder = new TempFolder();
        var made = AirPlayIdentityStore.LoadOrCreate(folder.Path, new SeededRandom(11));
        var json = File.ReadAllText(AirPlayIdentityStore.PathFor(folder.Path));
        Assert.Contains("\"version\": 1", json, StringComparison.Ordinal);
        Assert.Contains("\"deviceId\": \"" + made.DeviceIdHex + "\"", json, StringComparison.Ordinal);
        Assert.Contains("\"pi\": \"" + made.Pi.ToString("D") + "\"", json, StringComparison.Ordinal);
    }
}
