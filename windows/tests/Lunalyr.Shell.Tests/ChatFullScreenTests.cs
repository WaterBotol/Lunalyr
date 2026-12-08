using Lunalyr.Shell.ChatScreen;

namespace Lunalyr.Shell.Tests;

/// <summary>
/// The chat screen's full screen (the Mac's ChatScreenTests, Test Builds 192–203): which displays are raised, and the
/// choice to leave kept. The store is injected and in memory.
/// </summary>
public class ChatFullScreenTests
{
    // Ported from ChatScreenTests.swift: testFullScreenCoversEveryChatDisplay
    /// <summary>Every display showing the chat screen goes full screen by itself, the main one too.</summary>
    [Fact]
    public void FullScreenCoversEveryChatDisplay()
    {
        var choices = new ChatFullScreen.Choices();
        Assert.Equal(["laptop"], choices.Raised(["laptop"]));
        Assert.Equal(new HashSet<string> { "laptop", "external" }, choices.Raised(["laptop", "external"]));
        Assert.Empty(choices.Raised([]));
    }

    // Ported from ChatScreenTests.swift: testLeavingFullScreenSticks
    /// <summary>
    /// Left on purpose (Esc or the button), a display stays out until its button is pressed again, and the choice is kept
    /// (in memory here: the store is injected).
    /// </summary>
    [Fact]
    public void LeavingFullScreenSticks()
    {
        var choices = new ChatFullScreen.Choices();
        choices.Leave("external");
        Assert.Empty(choices.Raised(["external"]));
        choices.Toggle("external", raised: false);
        Assert.Equal(["external"], choices.Raised(["external"]));
        choices.Toggle("external", raised: true);
        Assert.Empty(choices.Raised(["external"]));
        // Kept in the store it was given.
        IReadOnlyList<string>? kept = null;
        var screen = new ChatFullScreen(() => kept, off => kept = off);
        screen.Leave("external");
        Assert.Equal(["external"], kept);
        Assert.Empty(new ChatFullScreen(() => kept).Raised); // nothing raised before it follows the displays
    }

    // Windows' own: the full screen follows the displays showing the chat screen, says when it changes, and the button
    // takes a display out and back in.
    [Fact]
    public void FullScreenFollowsTheChatScreenAndItsButton()
    {
        IReadOnlyList<string>? kept = null;
        var screen = new ChatFullScreen(() => kept, off => kept = off);
        var changes = 0;
        screen.Changed += () => changes++;
        screen.Update(["main"]);
        Assert.Equal(["main"], screen.Raised);
        screen.Update(["main"]);
        Assert.Equal(1, changes);
        screen.Toggle("main");
        Assert.Empty(screen.Raised);
        Assert.Equal(["main"], kept);
        // Left, it stays out when the chat screen comes back, and across a new instance.
        screen.Update([]);
        screen.Update(["main"]);
        Assert.Empty(screen.Raised);
        var next = new ChatFullScreen(() => kept);
        next.Update(["main"]);
        Assert.Empty(next.Raised);
        screen.Toggle("main");
        Assert.Equal(["main"], screen.Raised);
        Assert.Empty(kept!);
        Assert.Equal(3, changes);
    }
}
