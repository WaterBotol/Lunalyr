// Karaoke follows AirPlay: the Mac's KaraokePlayerSwapRule and KaraokePlayerSwap (KaraokeGuide.swift, Test Build 179,
// a0868de; Lunalyr's own lines, blame-checked against a99fd65: none). Karaoke mode is for singing over a song whose
// vocals are turned down, which the PC can't do: an iPhone or iPad with Apple Music's Sing, AirPlayed here, or a karaoke
// video. So turning Karaoke on sets Player to AirPlay and remembers the choice before (karaokePlayerBefore); turning it
// off puts that back if Player is still AirPlay. A player picked by hand while Karaoke is on stays. Only changes count:
// Karaoke left on from the last run changes nothing at launch.
// Windows only (decided 29 Nov): the swap happens only while Receive AirPlay is on. With the receiver off Karaoke leaves
// the player alone (and follows, say, a karaoke video in a browser); switching the receiver off while Karaoke holds Player
// at AirPlay puts the remembered player back, as Karaoke off would; switching it on while Karaoke is already on changes
// nothing (only Karaoke's own change swaps).

using Lunalyr.Core.NowPlaying;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Extras;

/// <summary>The swap's rules on their own (the Mac's <c>KaraokePlayerSwapRule</c>): player choices in, choices out.</summary>
public static class KaraokePlayerSwapRule
{
    /// <summary>Karaoke turned on or off: the choice to set (null: leave it), and the choice to remember for later.</summary>
    public static (string? Set, string? Remember) Karaoke(bool on, string choice, string? remembered)
    {
        if (on)
        {
            // Already AirPlay: nothing to put back later.
            return choice == PlayerChoice.AirPlay ? (null, null) : (PlayerChoice.AirPlay, choice);
        }

        if (remembered is null || choice != PlayerChoice.AirPlay) return (null, null);
        return (remembered, null);
    }

    /// <summary>The player changed while Karaoke is <paramref name="karaokeOn"/>: what is still remembered. A hand-picked player other than AirPlay stays after Karaoke.</summary>
    public static string? ChoiceChanged(string choice, bool karaokeOn, string? remembered) =>
        karaokeOn && choice != PlayerChoice.AirPlay ? null : remembered;
}

/// <summary>What one settings change asks of the swap.</summary>
/// <param name="Update">The follow-up change to the settings (Player and karaokePlayerBefore), or null for none.</param>
/// <param name="ShowGuide">Karaoke was just turned on and its how-to isn't hidden: show it.</param>
public readonly record struct KaraokeSwapStep(Func<AppSettings, AppSettings>? Update, bool ShowGuide)
{
    public static KaraokeSwapStep None => default;
}

/// <summary>
/// Applies <see cref="KaraokePlayerSwapRule"/> as Karaoke, Receive AirPlay and the player change (the Mac's
/// <c>KaraokePlayerSwap</c>). Fed every settings value in order (<see cref="Observe"/>), it answers with the follow-up
/// change to make, which works on the settings as they are when it runs, and whether to show the how-to. Not thread-safe:
/// use it from one thread (the app's UI thread).
/// </summary>
public sealed class KaraokePlayerSwap
{
    private bool _karaoke;
    private bool _receiver;
    private string _player;

    /// <param name="initial">The settings at launch: what they say then changes nothing.</param>
    public KaraokePlayerSwap(AppSettings initial)
    {
        ArgumentNullException.ThrowIfNull(initial);
        _karaoke = initial.Karaoke;
        _receiver = initial.AirPlayReceiver;
        _player = PlayerChoice.Normalize(initial.Player);
    }

    /// <summary>Whether Karaoke switches Player to AirPlay with these settings: only while Receive AirPlay is on (Windows).</summary>
    public static bool Applies(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return settings.AirPlayReceiver;
    }

    /// <summary>Takes in the settings after a change and says what follows from it.</summary>
    public KaraokeSwapStep Observe(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        var player = PlayerChoice.Normalize(settings.Player);
        var karaokeChanged = settings.Karaoke != _karaoke;
        var receiverOff = _receiver && !settings.AirPlayReceiver;
        var playerChanged = player != _player;
        _karaoke = settings.Karaoke;
        _receiver = settings.AirPlayReceiver;
        _player = player;

        if (karaokeChanged)
        {
            var guide = settings.Karaoke && !settings.KaraokeGuideHidden;
            // On: swapped only while the receiver is on. Off: whatever is remembered goes back (if Player is still AirPlay).
            if (settings.Karaoke && !Applies(settings)) return new KaraokeSwapStep(null, guide);
            var on = settings.Karaoke;
            return new KaraokeSwapStep(s => Swap(s, on), guide);
        }

        // The receiver switched off while Karaoke holds Player at AirPlay: put the player back, as Karaoke off would.
        if (receiverOff && settings.Karaoke && settings.KaraokePlayerBefore is not null) return new KaraokeSwapStep(s => Swap(s, on: false), false);

        if (playerChanged && settings.KaraokePlayerBefore is not null)
        {
            return new KaraokeSwapStep(s =>
            {
                var remembered = KaraokePlayerSwapRule.ChoiceChanged(PlayerChoice.Normalize(s.Player), s.Karaoke, s.KaraokePlayerBefore);
                return remembered == s.KaraokePlayerBefore ? s : s with { KaraokePlayerBefore = remembered };
            }, false);
        }

        return KaraokeSwapStep.None;
    }

    // Karaoke on or off as the rule says, on the settings as they are now.
    private static AppSettings Swap(AppSettings s, bool on)
    {
        var choice = PlayerChoice.Normalize(s.Player);
        var (set, remember) = KaraokePlayerSwapRule.Karaoke(on, choice, s.KaraokePlayerBefore);
        var next = s with { KaraokePlayerBefore = remember };
        if (set is not null && set != choice) next = next with { Player = set };
        return next;
    }
}
