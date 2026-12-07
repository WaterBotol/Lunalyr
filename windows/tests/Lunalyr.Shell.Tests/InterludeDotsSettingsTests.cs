using System.Text.Json;
using System.Text.Json.Nodes;
using Lunalyr.Core.Floating;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>The orbs and their style went on 3 Dec 2026 (the Mac's d41c2ee): only the typing dots' on/off switch is left.</summary>
public sealed class InterludeDotsSettingsTests
{
    // Ported from InterludeDotsTests.swift: testASavedBreakStyleIsIgnored (settings.json for UserDefaults: a style saved
    // by an earlier build, at the top and in a kept lyric style, is never read, and is not written back)
    [Fact]
    public void ASavedBreakStyleIsIgnored()
    {
        // A whole file, as the app writes it (every key), from a build that still had the orbs.
        var old = JsonSerializer.SerializeToNode(new AppSettings { LyricComposition = "spoken" }, AppSettingsJsonContext.Default.AppSettings)!.AsObject();
        old["thinkingOrbStyle"] = "weaving";
        old["interludeStyle"] = "weaving";
        old["lyricStyleDesktop"] = JsonNode.Parse("""{ "lyricComposition": "echo", "thinkingOrbStyle": "weaving" }""");
        old["lyricStyleFloating"] = JsonNode.Parse("""{ "lyricComposition": "hinge", "thinkingOrbStyle": "weaving" }""");
        var settings = JsonSerializer.Deserialize(old.ToJsonString(), AppSettingsJsonContext.Default.AppSettings)!.Normalized();
        foreach (var key in new[] { "interludeStyle", "thinkingOrbStyle" })
        {
            Assert.DoesNotContain(key, LyricStyleProfiles.Keys);
            Assert.False(LyricStyleProfiles.Current(settings).ContainsKey(key));
            Assert.False(LyricStyleProfiles.Current(ShippedDefaults.FloatingLook(ShippedDefaults.ForNewInstall())).ContainsKey(key));
            // Applying a kept style that still holds it reads only the style's own keys.
            var kept = LyricStyleProfiles.Applied(settings, LyricStyleProfiles.Saved(settings, LyricsSurface.Floating)!, LyricStyleProfiles.Keys);
            Assert.False(LyricStyleProfiles.Current(kept).ContainsKey(key));
            Assert.Equal("hinge", kept.LyricComposition);
            // Written back, the file no longer has it at the top.
            var written = JsonDocument.Parse(JsonSerializer.Serialize(settings, AppSettingsJsonContext.Default.AppSettings)).RootElement;
            Assert.False(written.TryGetProperty(key, out _));
        }
        Assert.True(settings.ShowInterludes);
        // The on/off switch stays.
        var off = settings with { ShowInterludes = false };
        var again = JsonSerializer.Deserialize(JsonSerializer.Serialize(off, AppSettingsJsonContext.Default.AppSettings),
                                               AppSettingsJsonContext.Default.AppSettings)!.Normalized();
        Assert.False(again.ShowInterludes);
        Assert.False(again.Style().Interludes);
    }
}
