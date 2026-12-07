// The Microphones menu: one list for the tray panel's Microphones row and Karaoke Controls' Add Microphone. Ported from
// the Mac's KaraokeMicMenu.swift and MenuBarKaraokeSection.microphonesValue (8235b70, 26c7b1c; Test Builds 180–191,
// Lunalyr's own lines):
//
//     Microphones                       (header)
//     ✓ Shure MV7                 Mic 1
//       Microphone Array (Realtek)
//     ──────────
//     Scarlett 4i4 (4 inputs)           (header)
//       Scarlett 4i4 · Input 1
//     ✓ Scarlett 4i4 · Input 2    Mic 2
//
// Plain devices (built-in arrays, Bluetooth headsets, USB mics) are picked whole; an audio interface
// (KaraokeInputDevice.IsInterface) is picked an input at a time, under a header of its own. A picked device that is
// unplugged stays picked: it is listed at the end, greyed, "(not connected)". Numbers follow the pick order, as the
// engine's do. Pure: the menu is built from the device list and the picks, and choosing returns the new picks.

namespace Lunalyr.Core.Karaoke.Scoring;

/// <summary>The Microphones menu's entries and what choosing one does.</summary>
public static class KaraokeMicMenu
{
    public enum Mode
    {
        /// <summary>The panel: choosing an item picks it, or unpicks it.</summary>
        Toggle,
        /// <summary>Add Microphone: picked items are checked and can't be chosen.</summary>
        Add,
    }

    public enum EntryKind { Header, Item, Separator }

    /// <param name="Badge">"Mic 2" for a picked item.</param>
    /// <param name="Greyed">A pick whose device isn't connected.</param>
    /// <param name="Pick">What choosing it adds or removes.</param>
    public sealed record Entry(string Id, EntryKind Kind, string Title = "", bool Checked = false, bool Enabled = true,
        bool Greyed = false, string? Badge = null, KaraokeMicPick? Pick = null)
    {
        public static Entry Header(string title, string id) => new($"header.{id}", EntryKind.Header, title);

        public static Entry Separator(string id) => new($"separator.{id}", EntryKind.Separator, Enabled: false);
    }

    public const string Heading = "Microphones";
    public const string NoneFound = "No Microphones Found";

    /// <summary>Under the panel's Microphones row.</summary>
    public const string PrivacyLine = "Listens only while Scoring or Hear mics is on. Nothing is recorded or leaves this PC.";

    /// <summary>"Scarlett 4i4 (4 inputs)".</summary>
    public static string InterfaceHeading(KaraokeInputDevice device) => $"{device.Name} ({device.Channels} inputs)";

    /// <summary>The menu for <paramref name="devices"/> (as Windows lists them) and the <paramref name="picks"/>.</summary>
    public static IReadOnlyList<Entry> Entries(IReadOnlyList<KaraokeInputDevice> devices, IEnumerable<KaraokeMicPick> picks, Mode mode)
    {
        var unique = KaraokeMicPick.Unique(picks);
        var listed = new HashSet<string>(StringComparer.Ordinal);
        int? IndexOf(string id)
        {
            for (var i = 0; i < unique.Count; i++) if (unique[i].Id == id) return i;
            return null;
        }
        Entry Item(KaraokeMicPick pick, string title)
        {
            listed.Add(pick.Id);
            var index = IndexOf(pick.Id);
            return new Entry(pick.Id, EntryKind.Item, title, Checked: index is not null, Enabled: mode == Mode.Toggle || index is null,
                             Badge: index is { } i ? KaraokeMicPick.DefaultName(i) : null, Pick: index is { } at ? unique[at] : pick);
        }

        var entries = new List<Entry> { Entry.Header(Heading, "microphones") };
        foreach (var device in devices.Where(d => !d.IsInterface))
        {
            entries.Add(Item(new KaraokeMicPick(device.Uid, Device: device.Name), device.Name));
            // An input of a plain device picked before: listed under it, so it can be unpicked.
            foreach (var pick in unique.Where(p => p.Uid == device.Uid))
            {
                if (pick.Channel is not { } channel || channel >= device.Channels) continue;
                entries.Add(Item(new KaraokeMicPick(device.Uid, channel, Device: device.Name), device.InputName(channel)));
            }
        }
        foreach (var device in devices.Where(d => d.IsInterface))
        {
            entries.Add(Entry.Separator(device.Uid));
            entries.Add(Entry.Header(InterfaceHeading(device), device.Uid));
            // The whole interface, mixed, picked before.
            if (unique.Any(p => p.Uid == device.Uid && p.Channel is null))
                entries.Add(Item(new KaraokeMicPick(device.Uid, Device: device.Name), $"{device.Name} · All Inputs"));
            for (var channel = 0; channel < device.Channels; channel++)
                entries.Add(Item(new KaraokeMicPick(device.Uid, channel, Device: device.Name), device.InputName(channel)));
        }
        var missing = unique.Where(p => !listed.Contains(p.Id)).ToList();
        if (missing.Count > 0)
        {
            entries.Add(Entry.Separator("missing"));
            foreach (var pick in missing)
            {
                var index = IndexOf(pick.Id) ?? 0;
                entries.Add(new Entry(pick.Id, EntryKind.Item, $"{pick.SourceName()} (not connected)", Checked: true,
                                      Enabled: mode == Mode.Toggle, Greyed: true, Badge: KaraokeMicPick.DefaultName(index), Pick: pick));
            }
        }
        if (devices.Count == 0 && missing.Count == 0)
            entries.Add(new Entry("none", EntryKind.Item, NoneFound, Enabled: false));
        return entries;
    }

    /// <summary>The ids of the picks whose device is connected with that input.</summary>
    public static IReadOnlySet<string> Connected(IEnumerable<KaraokeMicPick> picks, IReadOnlyList<KaraokeInputDevice> devices) =>
        picks.Where(pick => devices.FirstOrDefault(d => d.Uid == pick.Uid) is { } device
                            && (pick.Channel is not { } channel || channel < device.Channels))
             .Select(p => p.Id).ToHashSet(StringComparer.Ordinal);

    /// <summary>
    /// The picks after choosing <paramref name="entry"/>: an unpicked one is added (the next Mic number, unless that
    /// device and input is picked already), a picked one removed. <paramref name="removed"/> is the id taken away, whose
    /// effects go with it.
    /// </summary>
    public static IReadOnlyList<KaraokeMicPick> Choose(Entry entry, IReadOnlyList<KaraokeMicPick> picks, out string? removed)
    {
        removed = null;
        if (entry.Pick is not { } pick) return picks;
        if (entry.Checked)
        {
            removed = pick.Id;
            return [.. picks.Where(p => p.Id != pick.Id)];
        }
        return picks.Any(p => p.Id == pick.Id) ? picks : [.. picks, pick];
    }

    /// <summary>The panel's Microphones value: "None", the one pick's name, or "2 Mics".</summary>
    public static string MicrophonesValue(IEnumerable<KaraokeMicPick> picks)
    {
        var unique = KaraokeMicPick.Unique(picks);
        switch (unique.Count)
        {
            case 0:
                return "None";
            case 1:
                var pick = unique[0];
                var name = pick.Name?.Trim() ?? "";
                if (name.Length > 0) return name;
                return pick.Device is null ? pick.DisplayName(0) : pick.SourceName();
            default:
                return $"{unique.Count} Mics";
        }
    }
}
