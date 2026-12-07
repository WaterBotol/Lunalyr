using Lunalyr.Core.Compositions;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// Text messages in the settings (the settings half of the Mac's TextMessagesLayoutTests; the layout's own half is in
/// Lunalyr.Core.Tests). Settings live in memory only.
/// </summary>
public class TextMessagesSettingsTests
{
    // Ported from TextMessagesLayoutTests.swift: testTheLayoutIsListedAndRevealsWordsAsSung (the settings half; the
    // reveal lock, Settings.wordRevealLock(in: .textMessages) == .layout(.textMessages), is WP1's to add)
    [Fact]
    public void TheLayoutIsListedAndRevealsWordsAsSung()
    {
        Assert.Contains("textMessages", AppSettings.Compositions);
        Assert.Equal(CompositionKind.TextMessages, SettingsCopy.Kind("textMessages"));
        Assert.True(new AppSettings().RevealsWords(CompositionKind.TextMessages));
        foreach (var arrival in Enum.GetValues<WordArrival>())
            Assert.True(EntranceSupport.AppliesToSungWords(arrival, CompositionKind.TextMessages), arrival.ToString());
    }
}
