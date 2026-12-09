using Lunalyr.Core.Logging;
using Lunalyr.Shell.Settings;
using Lunalyr.Shell.Tests.Fakes;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// "Make the colours pastel" now applies to every colour mode; a schema-1 false on a cover mode (which did nothing)
/// becomes true so nobody's colours change on upgrade. A custom gradient's false is kept: it already meant pastel off.
/// </summary>
public sealed class PastelMigrationTests
{
    [Fact]
    public async Task AStoredFalseOnACoverModeBecomesTrueAndTheCustomGradientKeepsItsOwn()
    {
        using var temp = new TempFolder();
        const string v1 = """
            {
              "schemaVersion": 1,
              "lyricColourMode": "sungSweep",
              "lyricColourPastel": false,
              "lyricStyleFloating": { "lyricColourMode": "customGradient", "lyricColourPastel": false },
              "lyricStyleDesktop": { "lyricColourMode": "albumDrift", "lyricColourPastel": false },
              "looks": { "a": { "lyricColourMode": "customGradient", "lyricColourPastel": false },
                         "b": { "lyricColourMode": "musicReactive", "lyricColourPastel": false } }
            }
            """;
        await File.WriteAllTextAsync(Path.Combine(temp.Path, "settings.json"), v1, TestContext.Current.CancellationToken);

        await using var store = AppSettingsStore.Open(temp.Path, Logger.Null);
        Assert.True(store.Current.LyricColourPastel);
        Assert.False(store.Current.LyricStyleFloating!["lyricColourPastel"].GetBoolean());
        Assert.True(store.Current.LyricStyleDesktop!["lyricColourPastel"].GetBoolean());
        Assert.False(store.Current.Looks!["a"]["lyricColourPastel"].GetBoolean());
        Assert.True(store.Current.Looks!["b"]["lyricColourPastel"].GetBoolean());
    }

    [Fact]
    public async Task ACustomGradientWithPastelOffStaysOff()
    {
        using var temp = new TempFolder();
        await File.WriteAllTextAsync(Path.Combine(temp.Path, "settings.json"),
            """{ "schemaVersion": 1, "lyricColourMode": "customGradient", "lyricColourPastel": false }""",
            TestContext.Current.CancellationToken);
        await using var store = AppSettingsStore.Open(temp.Path, Logger.Null);
        Assert.False(store.Current.LyricColourPastel);
    }

    [Fact]
    public void TheDesktopLookShipsWithPastelOn() => Assert.True(ShippedDefaults.ForNewInstall().LyricColourPastel);
}
