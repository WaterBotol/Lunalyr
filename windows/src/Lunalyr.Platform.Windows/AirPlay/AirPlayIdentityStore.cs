// The receiver's identity is made once and kept, so iPhones recognise the same receiver across restarts:
// <data folder>\AirPlay\identity.json (source-generated JSON). A file that can't be read is replaced by a new identity.

using System.Text.Json;
using System.Text.Json.Serialization;
using Lunalyr.Core.AirPlay;
using Lunalyr.Core.AirPlay.Advertising;
using Lunalyr.Core.Logging;

namespace Lunalyr.Platform.AirPlay;

/// <summary>Loads or makes the kept <see cref="AirPlayIdentity"/>.</summary>
public static class AirPlayIdentityStore
{
    public const int FileVersion = 1;

    /// <summary><c>{dataFolder}\AirPlay\identity.json</c>.</summary>
    public static string PathFor(string dataFolder) => Path.Combine(dataFolder, "AirPlay", "identity.json");

    /// <summary>The identity kept under <paramref name="dataFolder"/>, made and saved first when there is none.</summary>
    public static AirPlayIdentity LoadOrCreate(string dataFolder, IAirPlayRandom? random = null, Logger? logger = null)
    {
        ArgumentNullException.ThrowIfNull(dataFolder);
        var log = (logger ?? Logger.Null).Player;
        var path = PathFor(dataFolder);
        if (File.Exists(path))
        {
            try
            {
                if (FromFile(JsonSerializer.Deserialize(File.ReadAllBytes(path), AirPlayIdentityJson.Default.AirPlayIdentityFile)) is { } kept)
                    return kept;
                log.Warn("AirPlay: the kept identity is unreadable; making a new one");
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException or JsonException or FormatException or ArgumentException)
            {
                log.Warn("AirPlay: the kept identity is unreadable; making a new one", e);
            }
        }
        var identity = AirPlayIdentity.Create(random ?? SystemAirPlayRandom.Instance);
        Save(path, identity);
        return identity;
    }

    private static void Save(string path, AirPlayIdentity identity)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var file = new AirPlayIdentityFile(FileVersion, Convert.ToHexString(identity.DeviceId), identity.Pi, identity.Psi,
            Convert.ToBase64String(identity.Ed25519Seed));
        var temporary = path + ".tmp";
        File.WriteAllBytes(temporary, JsonSerializer.SerializeToUtf8Bytes(file, AirPlayIdentityJson.Default.AirPlayIdentityFile));
        File.Move(temporary, path, overwrite: true);
    }

    private static AirPlayIdentity? FromFile(AirPlayIdentityFile? file)
    {
        if (file is null || file.Version != FileVersion || file.DeviceId is null || file.Seed is null) return null;
        return new AirPlayIdentity(Convert.FromHexString(file.DeviceId), file.Pi, file.Psi, Convert.FromBase64String(file.Seed));
    }
}

internal sealed record AirPlayIdentityFile(int Version, string? DeviceId, Guid Pi, Guid Psi, string? Seed);

[JsonSourceGenerationOptions(WriteIndented = true, PropertyNamingPolicy = JsonKnownNamingPolicy.CamelCase)]
[JsonSerializable(typeof(AirPlayIdentityFile))]
internal sealed partial class AirPlayIdentityJson : JsonSerializerContext;
