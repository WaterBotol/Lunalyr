using Lunalyr.Core.Karaoke.Scoring;

namespace Lunalyr.Core.Tests.Karaoke.Scoring;

/// <summary>The Microphones menu, from a device list and picks: nothing is listed from, or opened on, this PC.</summary>
public class KaraokeMicMenuTests
{
    private static readonly KaraokeInputDevice Shure = new("shure", "Shure MV7", 1, KaraokeTransport.Usb);
    private static readonly KaraokeInputDevice BuiltIn = new("built-in", "Microphone Array", 3, KaraokeTransport.BuiltIn);
    private static readonly KaraokeInputDevice AirPods = new("airpods", "AirPods Pro", 1, KaraokeTransport.Bluetooth);
    private static readonly KaraokeInputDevice Scarlett = new("scarlett", "Scarlett 4i4", 4, KaraokeTransport.Usb);

    private static List<string> Shape(IEnumerable<KaraokeMicMenu.Entry> entries) =>
    [
        .. entries.Select(entry =>
        {
            switch (entry.Kind)
            {
                case KaraokeMicMenu.EntryKind.Header: return $"# {entry.Title}";
                case KaraokeMicMenu.EntryKind.Separator: return "---";
                default:
                    var line = (entry.Checked ? "✓ " : "  ") + entry.Title;
                    if (entry.Badge is { } badge) line += $" [{badge}]";
                    if (!entry.Enabled) line += " (off)";
                    if (entry.Greyed) line += " (grey)";
                    return line;
            }
        }),
    ];

    // Ported from KaraokeControlsTests.swift: testTheMenuAsDesigned
    [Fact]
    public void The_menu_as_designed()
    {
        KaraokeMicPick[] picks = [new("shure", Device: "Shure MV7"), new("scarlett", 1, "Alto", "Scarlett 4i4")];
        var entries = KaraokeMicMenu.Entries([Shure, BuiltIn, AirPods, Scarlett], picks, KaraokeMicMenu.Mode.Toggle);
        Assert.Equal(
        [
            "# Microphones",
            "✓ Shure MV7 [Mic 1]",
            "  Microphone Array",
            "  AirPods Pro",
            "---",
            "# Scarlett 4i4 (4 inputs)",
            "  Scarlett 4i4 · Input 1",
            "✓ Scarlett 4i4 · Input 2 [Mic 2]",
            "  Scarlett 4i4 · Input 3",
            "  Scarlett 4i4 · Input 4",
        ], Shape(entries));
        // Choosing an unpicked input adds it with its device's name.
        var input3 = entries.First(e => e.Title == "Scarlett 4i4 · Input 3");
        Assert.Equal(new KaraokeMicPick("scarlett", 2, Device: "Scarlett 4i4"), input3.Pick);
        // A picked one carries the pick as saved (its name), to remove it.
        Assert.Equal("Alto", entries.First(e => e.Badge == "Mic 2").Pick?.Name);
        Assert.Equal(entries.Count, entries.Select(e => e.Id).Distinct().Count()); // ids are unique
    }

    // Ported from KaraokeControlsTests.swift: testAddMicrophoneDisablesPicksAndUnpluggedPicksAreGreyed
    [Fact]
    public void Add_microphone_disables_picks_and_unplugged_picks_are_greyed()
    {
        KaraokeMicPick[] picks = [new("old-mic", Device: "Yeti"), new("scarlett", Device: "Scarlett 4i4"), new("gone-iface", 3, Device: "Volt 4")];
        var entries = KaraokeMicMenu.Entries([AirPods, Scarlett], picks, KaraokeMicMenu.Mode.Add);
        Assert.Equal(
        [
            "# Microphones",
            "  AirPods Pro",
            "---",
            "# Scarlett 4i4 (4 inputs)",
            "✓ Scarlett 4i4 · All Inputs [Mic 2] (off)",
            "  Scarlett 4i4 · Input 1",
            "  Scarlett 4i4 · Input 2",
            "  Scarlett 4i4 · Input 3",
            "  Scarlett 4i4 · Input 4",
            "---",
            "✓ Yeti (not connected) [Mic 1] (off) (grey)",
            "✓ Volt 4 · Input 4 (not connected) [Mic 3] (off) (grey)",
        ], Shape(entries));
        var toggled = KaraokeMicMenu.Entries([AirPods, Scarlett], picks, KaraokeMicMenu.Mode.Toggle);
        Assert.All(toggled.Where(e => e.Greyed), e => Assert.True(e.Enabled)); // the panel can unpick an unplugged mic
        Assert.Equal(["scarlett"], KaraokeMicMenu.Connected(picks, [AirPods, Scarlett]));
    }

    // Ported from KaraokeControlsTests.swift: testNoDevicesAndPlainDeviceInputsPickedBefore (the Core Audio transport
    // constant is the Mac's; Windows' enumerator names are mapped in WasapiCaptureTests)
    [Fact]
    public void No_devices_and_plain_device_inputs_picked_before()
    {
        Assert.Equal(["# Microphones", "  No Microphones Found (off)"], Shape(KaraokeMicMenu.Entries([], [], KaraokeMicMenu.Mode.Toggle)));
        // A built-in array or a Bluetooth mic is picked whole; an input of it picked from an old list stays listed under it.
        var entries = KaraokeMicMenu.Entries([BuiltIn], [new KaraokeMicPick("built-in", 1)], KaraokeMicMenu.Mode.Toggle);
        Assert.Equal(["# Microphones", "  Microphone Array", "✓ Microphone Array · Input 2 [Mic 1]"], Shape(entries));
        Assert.False(BuiltIn.IsInterface);
        Assert.True(Scarlett.IsInterface);
        Assert.False(new KaraokeInputDevice("a", "Virtual Cable", 4).IsInterface);
    }

    // Ported from KaraokeControlsTests.swift: testChoosingAddsOrRemoves (the picks are returned to the settings rather
    // than written to KaraokeOptions)
    [Fact]
    public void Choosing_adds_or_removes()
    {
        IReadOnlyList<KaraokeMicPick> picks = [];
        var entries = KaraokeMicMenu.Entries([Shure, Scarlett], picks, KaraokeMicMenu.Mode.Toggle);
        picks = KaraokeMicMenu.Choose(entries.First(e => e.Title == "Scarlett 4i4 · Input 2"), picks, out _);
        picks = KaraokeMicMenu.Choose(entries.First(e => e.Title == "Shure MV7"), picks, out var none);
        Assert.Null(none);
        Assert.Equal(["scarlett#1", "shure"], picks.Select(p => p.Id)); // numbered in the order picked
        Assert.Equal("Mic 1 · Scarlett 4i4 · Input 2", picks[0].SourceLine(0));
        // Choosing an unpicked entry again (a menu read before) picks it once.
        Assert.Same(picks, KaraokeMicMenu.Choose(entries.First(e => e.Title == "Shure MV7"), picks, out _));
        var again = KaraokeMicMenu.Entries([Shure, Scarlett], picks, KaraokeMicMenu.Mode.Toggle);
        picks = KaraokeMicMenu.Choose(again.First(e => e.Badge == "Mic 1"), picks, out var removed);
        Assert.Equal(["shure"], picks.Select(p => p.Id));
        Assert.Equal("scarlett#1", removed); // its effects go with it
        Assert.Same(picks, KaraokeMicMenu.Choose(again.First(e => e.Kind == KaraokeMicMenu.EntryKind.Header), picks, out _));
    }

    // Ported from KaraokeControlsTests.swift: testThePanelsMicrophonesValue (the microphonesValue half; the
    // KaraokeControlsCopy.source half is Karaoke Controls' copy, WP5's)
    [Fact]
    public void The_panels_microphones_value()
    {
        Assert.Equal("None", KaraokeMicMenu.MicrophonesValue([]));
        Assert.Equal("Shure MV7", KaraokeMicMenu.MicrophonesValue([new KaraokeMicPick("a", Device: "Shure MV7")]));
        Assert.Equal("Lead", KaraokeMicMenu.MicrophonesValue([new KaraokeMicPick("a", Name: "Lead")]));
        Assert.Equal("Mic 1", KaraokeMicMenu.MicrophonesValue([new KaraokeMicPick("a")]));
        Assert.Equal("2 Mics", KaraokeMicMenu.MicrophonesValue([new KaraokeMicPick("a"), new KaraokeMicPick("b")]));
        Assert.Contains("Scoring or Hear mics", KaraokeMicMenu.PrivacyLine);
    }
}
