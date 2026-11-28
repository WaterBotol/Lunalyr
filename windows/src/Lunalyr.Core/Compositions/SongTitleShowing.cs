// Ported from the Mac's SongTitleShowing (LyricStylePage.swift, 20ceaec; Lunalyr's own code): Settings › Lyric style ›
// Song title, one choice over the opening title's two stored switches.

namespace Lunalyr.Core.Compositions;

/// <summary>When the song title shows (Settings › Lyric style › Song title).</summary>
public enum SongTitleShowing
{
    /// <summary>No song title (<c>openingTitle</c> off, whatever <c>openingTitleAlways</c> holds).</summary>
    Off,

    /// <summary>The opening title as the song begins, gone before the first line (<c>openingTitle</c> on, kept off).</summary>
    AtStart,

    /// <summary>The title stays for the whole song, quieter once the singing starts (both on).</summary>
    WholeSong,
}

public static class SongTitleShowings
{
    /// <summary>Every choice, in the menu's order.</summary>
    public static IReadOnlyList<SongTitleShowing> All { get; } = [SongTitleShowing.Off, SongTitleShowing.AtStart, SongTitleShowing.WholeSong];

    /// <summary>The choice the two stored switches make: off whenever the title isn't shown.</summary>
    public static SongTitleShowing Of(bool shows, bool keeps) =>
        !shows ? SongTitleShowing.Off : keeps ? SongTitleShowing.WholeSong : SongTitleShowing.AtStart;

    /// <summary>
    /// The two switches for <paramref name="choice"/>. Off leaves "whole song" (<paramref name="keeps"/>) as it was, so
    /// turning the title back on returns to the last choice's switches as set.
    /// </summary>
    public static (bool Shows, bool Keeps) Switches(this SongTitleShowing choice, bool keeps) => choice switch
    {
        SongTitleShowing.AtStart => (true, false),
        SongTitleShowing.WholeSong => (true, true),
        _ => (false, keeps),
    };

    public static string Title(this SongTitleShowing choice) => choice switch
    {
        SongTitleShowing.AtStart => "At the start",
        SongTitleShowing.WholeSong => "Whole song",
        _ => "Off",
    };

    /// <summary>The Mac's raw value ("off", "atStart", "wholeSong"): the menu's tag; nothing stores it.</summary>
    public static string Value(this SongTitleShowing choice) => choice switch
    {
        SongTitleShowing.AtStart => "atStart",
        SongTitleShowing.WholeSong => "wholeSong",
        _ => "off",
    };

    /// <summary>A menu tag back to its choice (off for anything else).</summary>
    public static SongTitleShowing Parse(string? value) => value switch
    {
        "atStart" => SongTitleShowing.AtStart,
        "wholeSong" => SongTitleShowing.WholeSong,
        _ => SongTitleShowing.Off,
    };
}
