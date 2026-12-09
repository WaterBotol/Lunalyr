using System.Text.Json.Nodes;
using Lunalyr.Core.Colour;
using Lunalyr.Core.Logging;
using Lunalyr.Platform.Settings;

namespace Lunalyr.Shell.Settings;

/// <summary>Opens the app's settings file, <c>{dataRoot}\settings.json</c>.</summary>
public static class AppSettingsStore
{
    public const string FileName = "settings";

    /// <summary>Loads (recovering or migrating as needed) and normalises the settings in <paramref name="dataRoot"/>.</summary>
    public static SettingsStore<AppSettings> Open(string dataRoot, Logger logger, TimeProvider? time = null)
    {
        ArgumentException.ThrowIfNullOrEmpty(dataRoot);
        var store = SettingsStore<AppSettings>.Open(new SettingsStoreOptions<AppSettings>
        {
            Folder = dataRoot,
            Name = FileName,
            TypeInfo = AppSettingsJsonContext.Default.AppSettings,
            // A new install (no file yet) starts with the owner's look (ShippedDefaults); an existing file keeps its own values.
            CreateDefaults = ShippedDefaults.ForNewInstall,
            // A key an existing file lacks keeps the default it had (the record's own), never the new install's: the file
            // is laid over these, maps included, so a stored empty map must not pick up the new install's entries.
            MissingKeyDefaults = () => new AppSettings(),
            SchemaVersion = AppSettings.SchemaVersion,
            Migrations = [new SettingsMigration(1, PastelForEveryMode)],
            Logger = logger,
            TimeProvider = time ?? TimeProvider.System,
        });

        // Values a hand-edited or newer file got wrong are repaired once, here, so everything after can trust them.
        var normalized = store.Current.Normalized();
        if (!SameValues(normalized, store.Current))
        {
            logger.Settings.Warn("Some settings were out of range or unknown and were reset to their defaults.");
            store.Set(normalized);
        }

        return store;
    }

    /// <summary>
    /// Schema 1 to 2: "Make the colours pastel" used to apply only to the custom gradient, so a stored false on any
    /// other mode (the Desktop look shipped one) changed nothing. It now turns pastel off for every mode, so those
    /// falses become true: nobody's colours change on upgrade. Checked at the top level and in every saved style
    /// (the desktop and floating styles, Looks), each by its own colour mode; a saved style without one counts as a
    /// cover mode.
    /// </summary>
    internal static void PastelForEveryMode(JsonObject json)
    {
        Repair(json);
        foreach (var key in new[] { "lyricStyleDesktop", "lyricStyleFloating" })
            if (json[key] is JsonObject style) Repair(style);
        if (json["looks"] is JsonObject looks)
            foreach (var (_, look) in looks)
                if (look is JsonObject saved) Repair(saved);

        static void Repair(JsonObject style)
        {
            if (style["lyricColourPastel"] is not JsonValue value || !value.TryGetValue<bool>(out var pastel) || pastel) return;
            var mode = style["lyricColourMode"] is JsonValue raw && raw.TryGetValue<string>(out var text) ? text : null;
            if (mode != LyricColourMode.CustomGradient.RawValue()) style["lyricColourPastel"] = true;
        }
    }

    // Records compare collections by reference, so compare the JSON instead.
    private static bool SameValues(AppSettings a, AppSettings b) =>
        System.Text.Json.JsonSerializer.Serialize(a, AppSettingsJsonContext.Default.AppSettings)
        == System.Text.Json.JsonSerializer.Serialize(b, AppSettingsJsonContext.Default.AppSettings);
}
