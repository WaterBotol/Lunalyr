// Karaoke Controls' words, choices and edits (U7; the Mac's KaraokeControlsView.swift KaraokeControlsCopy and
// KaraokeBackgroundChoice, KaraokeCheerSection.swift KaraokeCheerCopy, KaraokeControlsWindow.swift
// KaraokeControlsPlacement, and KaraokeOptions' microphone and effects edits; Test Builds 180–191, Lunalyr's own lines).
// Pure: the window reads and changes the settings through these, so they are tested without a window, a microphone or
// an output. "this Mac" is "this PC" here.

using System.Globalization;
using Lunalyr.Core.Compositions;
using Lunalyr.Core.Karaoke.CheerPad;
using Lunalyr.Core.Karaoke.HearMics;
using Lunalyr.Core.Karaoke.Scoring;
using Lunalyr.Shell.Flyout;
using Lunalyr.Shell.Settings;

namespace Lunalyr.Shell.Karaoke;

/// <summary>The window's words (the Mac's <c>KaraokeControlsCopy</c>).</summary>
public static class KaraokeControlsCopy
{
    public const string Title = "Karaoke Controls";
    public const string HearMics = "Hear mics through this PC";
    public const string HearMicsCaption = "Use headphones or speakers away from the mics. Bluetooth adds a delay.";
    public const string NoMicrophone = "Pick at least one microphone to start scoring";
    public const string EachMic = "Each mic is scored on its own and shows by its name on the screen.";
    public const string AddMicrophone = "Add Microphone";
    public const string AddMicrophoneHelp = "Lists every input device, and each input of an audio interface";
    public const string TopScores = "Top Scores";
    public static readonly string LastDays = $"last {KaraokeRanking.KeptDays} days";
    public const string NoScores = "No scores yet. Each song’s score lands here when its card shows.";
    public const string ClearRanking = "Clear Ranking…";
    public const string ClearTitle = "Clear the ranking?";
    public static readonly string ClearMessage =
        $"Every score of the last {KaraokeRanking.KeptDays} days is removed from this PC. This can’t be undone.";
    public const string NothingPlaying = "Nothing playing";
    public const string PlayASong = "Play a song to sing along";

    /// <summary>The caption under the Scoring switch.</summary>
    public static string Scoring(bool on, bool karaoke, int picks, KaraokeScoringStatus status)
    {
        if (!on) return "Off. Scores each song from the picked microphones while Karaoke is on.";
        if (picks <= 0) return "On, but not listening: no microphone is picked.";
        if (!karaoke) return "Listens while Karaoke is on. Nothing is recorded or leaves this PC.";
        var mics = picks == 1 ? "1 microphone" : $"{picks} microphones";
        return status.Kind switch
        {
            KaraokeScoringStatusKind.Listening => $"Listening to {mics}. Nothing is recorded or leaves this PC.",
            KaraokeScoringStatusKind.Asking or KaraokeScoringStatusKind.Denied or KaraokeScoringStatusKind.Failed => status.Caption ?? "",
            _ => $"Listens to {mics} while a song with timed lyrics plays. Nothing is recorded or leaves this PC.",
        };
    }

    /// <summary>
    /// The line under a mic's name: "Mic 2 · Scarlett 4i4 · Input 2", by the device's name now (<paramref name="device"/>)
    /// or the one saved with the pick, and "(not connected)" while it isn't.
    /// </summary>
    public static string Source(KaraokeMicPick pick, int index, string? device, bool connected)
    {
        ArgumentNullException.ThrowIfNull(pick);
        return pick.SourceLine(index, device) + (connected ? "" : " (not connected)");
    }

    /// <summary>"70%", or "Off" at 0.</summary>
    public static string Percent(double value) => value < 0.005 ? "Off" : SettingsCopy.Percent(value);

    /// <summary>The Full screen pop-up's value: the chosen display while connected.</summary>
    public static string FullScreen(string? chosen, IReadOnlyList<KaraokeDisplay> displays)
    {
        ArgumentNullException.ThrowIfNull(displays);
        return chosen is not null && displays.FirstOrDefault(d => d.Id == chosen) is { Id: not null } display ? display.Name : "Off";
    }

    /// <summary>The Microphones header's value: "2 picked", or nothing with none.</summary>
    public static string? Picked(int picks) => picks > 0 ? $"{picks} picked" : null;
}

/// <summary>Karaoke Controls › Cheer Pad's words (the Mac's <c>KaraokeCheerCopy</c>).</summary>
public static class KaraokeCheerCopy
{
    public const string Title = "Cheer Pad";
    public const string Place = "sounds on this PC";
    public const string Volume = "Sound volume";
    public const string VolumeCaption = "Short sounds play through this PC, mixed with the song. Off until you set a volume.";
    public const string Float = "Float on the TV";
    public const string FloatCaption = "Emoji rise up the right edge of the TV for 3 seconds. Silent.";
    public const string FloatOff = "Emoji show on the karaoke screen while Karaoke is on.";
    public static readonly string Auto = $"Cheer when a score is {KaraokeAutoCheerGate.Threshold} or more";
    public static readonly string AutoCaption =
        $"Plays Applause and floats {string.Join(' ', KaraokeCheer.AutoBurst.Take(2))} as the end card shows the score.";

    /// <summary>A sound tile's tooltip.</summary>
    public static string TileHelp(KaraokeCheerSound sound, bool silent) =>
        silent ? $"Set a Sound volume to play {KaraokeCheerSounds.Title(sound)}" : $"Play {KaraokeCheerSounds.Title(sound)} through this PC";
}

/// <summary>
/// The Background pop-up's choices (the Mac's <c>KaraokeBackgroundChoice</c>): the music video (dramas while there is
/// none), dramas, each scene alone, my videos, or my wallpaper. Ids are the tray's (<see cref="KaraokePanel.BackgroundItems"/>).
/// </summary>
public static class KaraokeBackgroundChoices
{
    public const string ScenePrefix = "scene.";

    /// <summary>Every choice, in the Mac's order: (id, title).</summary>
    public static IReadOnlyList<(string Id, string Title)> All(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return
        [
            (KaraokeBackground.MusicVideo.Raw(), "Music Video"),
            (KaraokeBackground.Dramas.Raw(), "Dramas"),
            .. KaraokeChoices.Scenes.Select(scene => (ScenePrefix + scene.Raw(), scene.Title())),
            // The folder's name once one is chosen.
            (KaraokeBackground.MyVideos.Raw(), KaraokePanel.BackgroundValue(settings with { KaraokeBackground = KaraokeBackground.MyVideos.Raw() })),
            (KaraokeBackground.Wallpaper.Raw(), "My Wallpaper"),
        ];
    }

    /// <summary>The choice in force.</summary>
    public static string Current(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        var background = settings.KaraokeBackgroundChoice;
        return background == KaraokeBackground.Scene ? ScenePrefix + settings.KaraokeSceneChoice.Raw() : background.Raw();
    }

    /// <summary>Chooses <paramref name="id"/>: a scene is chosen and shown alone; My Videos without a usable folder asks for one first.</summary>
    public static KaraokeChoice Choose(AppSettings settings, string id, KaraokePanelSources sources)
    {
        ArgumentNullException.ThrowIfNull(settings);
        ArgumentNullException.ThrowIfNull(id);
        if (id.StartsWith(ScenePrefix, StringComparison.Ordinal))
            return KaraokeChoices.ParseScene(id[ScenePrefix.Length..]) is { } scene
                ? new(settings with { KaraokeScene = scene.Raw(), KaraokeBackground = KaraokeBackground.Scene.Raw() })
                : new(null);
        return KaraokePanel.Choose(settings, KaraokePanel.BackgroundRow, id, sources);
    }
}

/// <summary>The picks and their Hear mics effects, edited in the settings (the Mac's <c>KaraokeOptions</c> edits).</summary>
public static class KaraokeMicEdits
{
    /// <summary>The picks, repeats dropped, in Mic order.</summary>
    public static IReadOnlyList<KaraokeMicPick> Picks(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return KaraokeMicPick.Unique((settings.KaraokeMicrophones ?? []).Select(ToPick));
    }

    public static KaraokeMicPick ToPick(KaraokeMicPickSetting saved)
    {
        ArgumentNullException.ThrowIfNull(saved);
        return new(saved.Uid, saved.Channel, saved.Name, saved.Device);
    }

    public static KaraokeMicPickSetting ToSetting(KaraokeMicPick pick)
    {
        ArgumentNullException.ThrowIfNull(pick);
        return new(pick.Uid, pick.Channel, pick.Name, pick.Device);
    }

    /// <summary>Adds <paramref name="pick"/> after the others; a device and channel already picked is left as it is.</summary>
    public static AppSettings AddMicrophone(AppSettings settings, KaraokeMicPick pick)
    {
        ArgumentNullException.ThrowIfNull(pick);
        var picks = Picks(settings);
        if (picks.Any(p => p.Id == pick.Id)) return settings;
        return settings with { KaraokeMicrophones = [.. picks.Append(pick).Select(ToSetting)] };
    }

    /// <summary>Names the pick <paramref name="id"/>, trimmed; blank goes back to "Mic N".</summary>
    public static AppSettings RenameMicrophone(AppSettings settings, string id, string? name)
    {
        var trimmed = name?.Trim();
        var next = Picks(settings).Select(p => p.Id == id ? p with { Name = string.IsNullOrEmpty(trimmed) ? null : trimmed } : p).ToList();
        return settings with { KaraokeMicrophones = [.. next.Select(ToSetting)] };
    }

    /// <summary>Removes the pick <paramref name="id"/>, and its effects with it.</summary>
    public static AppSettings RemoveMicrophone(AppSettings settings, string id)
    {
        var picks = Picks(settings).Where(p => p.Id != id).Select(ToSetting).ToList();
        return settings with { KaraokeMicrophones = picks, KaraokeMicEffects = Without(settings, id) };
    }

    /// <summary>The pick's effects: those saved, or a fresh mic's (heard at 70 %).</summary>
    public static KaraokeMicEffects EffectsFor(AppSettings settings, string id)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return settings.KaraokeMicEffects is { } saved && saved.TryGetValue(id, out var effects) ? ToEffects(effects) : KaraokeMicEffects.Fresh;
    }

    /// <summary>Sets the pick's effects. Off is kept (so it stays off); a fresh mic's are not kept at all.</summary>
    public static AppSettings SetEffects(AppSettings settings, string id, KaraokeMicEffects effects)
    {
        ArgumentNullException.ThrowIfNull(id);
        if (effects == KaraokeMicEffects.Fresh) return settings with { KaraokeMicEffects = Without(settings, id) };
        var next = new Dictionary<string, KaraokeMicEffectsSetting>(settings.KaraokeMicEffects ?? new Dictionary<string, KaraokeMicEffectsSetting>(),
                                                                     StringComparer.Ordinal) { [id] = ToSetting(effects) };
        return settings with { KaraokeMicEffects = next };
    }

    /// <summary>Every saved pick's effects, for Hear mics' monitor (picks with none saved are fresh).</summary>
    public static IReadOnlyDictionary<string, KaraokeMicEffects> Effects(AppSettings settings)
    {
        ArgumentNullException.ThrowIfNull(settings);
        return Effects(settings.KaraokeMicEffects);
    }

    public static IReadOnlyDictionary<string, KaraokeMicEffects> Effects(IReadOnlyDictionary<string, KaraokeMicEffectsSetting>? saved) =>
        (saved ?? new Dictionary<string, KaraokeMicEffectsSetting>()).ToDictionary(e => e.Key, e => ToEffects(e.Value), StringComparer.Ordinal);

    public static KaraokeMicEffects ToEffects(KaraokeMicEffectsSetting saved)
    {
        ArgumentNullException.ThrowIfNull(saved);
        return new(saved.Volume, saved.Echo, saved.Reverb, KaraokeEffectPresets.Parse(saved.Preset));
    }

    public static KaraokeMicEffectsSetting ToSetting(KaraokeMicEffects effects) =>
        new(effects.Volume, effects.Echo, effects.Reverb, effects.Preset.Id());

    private static Dictionary<string, KaraokeMicEffectsSetting> Without(AppSettings settings, string id) =>
        (settings.KaraokeMicEffects ?? new Dictionary<string, KaraokeMicEffectsSetting>())
            .Where(e => e.Key != id).ToDictionary(e => e.Key, e => e.Value, StringComparer.Ordinal);
}

/// <summary>A rectangle on the desktop, in pixels.</summary>
public readonly record struct KaraokeRect(double X, double Y, double Width, double Height)
{
    public double MidX => X + Width / 2;
    public double MidY => Y + Height / 2;

    /// <summary>A positive area in common.</summary>
    public bool Overlaps(KaraokeRect other) =>
        Math.Min(X + Width, other.X + other.Width) - Math.Max(X, other.X) > 0
        && Math.Min(Y + Height, other.Y + other.Height) - Math.Max(Y, other.Y) > 0;

    public KaraokeRect Inset(double by) => new(X + by, Y + by, Math.Max(0, Width - 2 * by), Math.Max(0, Height - 2 * by));

    public override string ToString() => string.Create(CultureInfo.InvariantCulture, $"({X}, {Y}, {Width} × {Height})");
}

/// <summary>
/// Where the window goes while a display is raised (the Mac's <c>KaraokeControlsPlacement</c>): it never sits on the
/// karaoke screen (the TV). The rule doesn't care which way y runs.
/// </summary>
public static class KaraokeControlsPlacement
{
    /// <summary>A display's whole frame, and the part clear of the taskbar.</summary>
    public readonly record struct Screen(KaraokeRect Frame, KaraokeRect Visible);

    public enum Kind { Stay, Move, Hide }

    /// <summary>Stay where it is; move to <see cref="Frame"/>; or be put away until full screen ends.</summary>
    public readonly record struct Action(Kind Kind, KaraokeRect Frame = default)
    {
        public static Action Stay => new(Kind.Stay);
        public static Action Hide => new(Kind.Hide);
        public static Action Move(KaraokeRect frame) => new(Kind.Move, frame);
    }

    /// <summary>Kept this far inside the other display's visible frame.</summary>
    public const double Margin = 20;

    /// <summary>
    /// The rule. Any overlap with the raised display counts as on it (the raised screen covers its whole display, taskbar
    /// and all, so even a sliver would be lost under it). The other display is the first in <paramref name="screens"/>
    /// order (the primary first) that doesn't overlap the raised one; the window keeps its size, made smaller only to fit
    /// that display's visible frame less <see cref="Margin"/>, and is centred there.
    /// </summary>
    public static Action Place(KaraokeRect window, KaraokeRect? raised, IReadOnlyList<Screen> screens)
    {
        ArgumentNullException.ThrowIfNull(screens);
        if (raised is not { } tv || !window.Overlaps(tv)) return Action.Stay;
        if (screens.FirstOrDefault(s => !s.Frame.Overlaps(tv)) is not { Visible.Width: > 0 } target) return Action.Hide;
        var room = target.Visible.Inset(Margin);
        var width = Math.Max(1, Math.Min(window.Width, room.Width));
        var height = Math.Max(1, Math.Min(window.Height, room.Height));
        return Action.Move(new KaraokeRect(Math.Round(target.Visible.MidX - width / 2, MidpointRounding.AwayFromZero),
                                           Math.Round(target.Visible.MidY - height / 2, MidpointRounding.AwayFromZero), width, height));
    }
}
